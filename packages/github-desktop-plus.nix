{
  lib,
  stdenv,
  fetchFromGitHub,
  fetchNpmDeps,
  nodejs,
  electron_44,
  git,
  git-lfs,
  curl,
  gnome-keyring,
  libsecret,
  copyDesktopItems,
  makeDesktopItem,
  makeWrapper,
  node-gyp,
  pkg-config,
  python3,
}:

let
  version = "3.7.2.0";
  rev = "v${version}";

  # The fork pins this in package.json and app/.npmrc; its CI fails a release on any other.
  electron = electron_44;

  # Named hashes are the targets of scripts/update-github-desktop-plus.sh.
  srcHash = "sha256-fnS/7hiypFHKxcOJhqmuNY8fKitq+2tAMVyVnUi1XlE=";
  rootNpmHash = "sha256-n0YP6vpa3DctdnEc0kiagxvQuRn7BQ8gBddRo7NhC9o=";
  appNpmHash = "sha256-nOXM+isAmNL01JWhVVX+gZnuw7IqifRRL+t5Dg4C0Mc=";

  src = fetchFromGitHub {
    owner = "pol-rivero";
    repo = "github-desktop-plus";
    inherit rev;
    fetchSubmodules = true;
    hash = srcHash;
  };

  # Root build tooling and app/ (what ships) each keep their own lockfile.
  rootNpmDeps = fetchNpmDeps {
    name = "github-desktop-plus-root-npm-deps";
    inherit src;
    hash = rootNpmHash;
  };

  appNpmDeps = fetchNpmDeps {
    name = "github-desktop-plus-app-npm-deps";
    src = "${src}/app";
    hash = appNpmHash;
  };
in
stdenv.mkDerivation {
  pname = "github-desktop-plus";
  inherit version src;

  nativeBuildInputs = [
    copyDesktopItems
    makeWrapper
    nodejs
    git
    pkg-config
    python3
  ];

  buildInputs = [
    curl
    gnome-keyring
    libsecret
  ];

  env = {
    # The Nix source has no .git, so the build reads the SHA from here instead.
    CIRCLE_SHA1 = "5d425cd4743b89ea9cf9c6e365efb8f649694360";
    ELECTRON_SKIP_BINARY_DOWNLOAD = "1";
    APP_VERSION = version;
    # Nix replaces the fork's packaging and signing.
    DESKTOP_SKIP_PACKAGE = "1";
    # Native addons must target Electron's ABI, not Node's.
    npm_config_nodedir = electron.headers;
    npm_config_foreground_scripts = "true";
    npm_config_offline = "true";
    npm_config_progress = "false";
    # Skips Playwright's ffmpeg download, which the fork treats as non-fatal.
    OFFLINE = "1";
    # Stripping an Electron app this large dominates the build.
    dontStrip = "1";
  };

  postPatch = ''
    # Neither guard holds in the sandbox: Nix replaces dugite's bundled Git
    # (so there is no libcurl to rewrite) and its absolute store paths are
    # exactly what the relocatable-symlink check rejects.
    echo "export function removeCurlVersionRequirements(_gitDir: string): void {}" \
      > script/remove-curl-version-requirements.ts
    echo "export function assertRelocatableSymlinks(_root: string): void {}" \
      > script/verify-symlinks.ts
  '';

  configurePhase = ''
    runHook preConfigure

    export HOME="$TMPDIR"

    installNpmDeps() {
      local cache="$1" dir="$2" name="$3"
      cp -r "$cache" "$TMPDIR/npm-cache-$name"
      chmod -R u+w "$TMPDIR/npm-cache-$name"
      export npm_config_cache="$TMPDIR/npm-cache-$name"
      pushd "$dir"
      # The build tooling (webpack-cli, ts-node) is a devDependency.
      npm ci --include=dev --ignore-scripts --cpu "$(node -p 'process.arch')"
      patchShebangs node_modules
      popd
    }

    installNpmDeps ${rootNpmDeps} . root
    installNpmDeps ${appNpmDeps} app app

    for native in keytar fs-admin desktop-trampoline windows-argv-parser desktop-notifications; do
      pushd "app/node_modules/$native"
      npm rebuild
      popd
    done
    pushd node_modules/printenvz
    npm rebuild
    popd

    # Ship the store's Git instead of dugite's downloaded build. The app sets
    # LOCAL_GIT_DIRECTORY to this root, and dugite derives GIT_EXEC_PATH,
    # GIT_TEMPLATE_DIR and GIT_CONFIG_SYSTEM from it.
    gitRoot=app/node_modules/dugite/git
    rm -rf "$gitRoot"
    mkdir -p "$gitRoot/bin" "$gitRoot/libexec/git-core" "$gitRoot/etc" "$gitRoot/share/git-core"
    ln -s ${git}/bin/git "$gitRoot/bin/git"
    ln -s ${git-lfs}/bin/git-lfs "$gitRoot/bin/git-lfs"
    for script in ${git}/libexec/git-core/*; do
      ln -s "$script" "$gitRoot/libexec/git-core/$(basename "$script")"
    done
    ln -s ${git}/share/git-core/templates "$gitRoot/share/git-core/templates"
    touch "$gitRoot/etc/gitconfig"

    runHook postConfigure
  '';

  buildPhase = ''
    runHook preBuild

    export npm_config_cache="$TMPDIR/npm-cache-root"
    npm run build:prod

    runHook postBuild
  '';

  installPhase = ''
    runHook preInstall

    # The app sets LOCAL_GIT_DIRECTORY to <dirname of the bundled renderer>/git,
    # so the built tree is installed as-is rather than rearranged.
    appDir=$out/share/github-desktop-plus/resources/app
    mkdir -p "$appDir"
    cp -r out/. "$appDir/"

    makeWrapper ${lib.getExe electron} $out/bin/github-desktop-plus \
      --add-flag "$appDir" \
      --prefix PATH : ${
        lib.makeBinPath [
          git
          git-lfs
        ]
      } \
      --add-flags \
      "\''${NIXOS_OZONE_WL:+\''${WAYLAND_DISPLAY:+--ozone-platform-hint=auto --enable-features=WaylandWindowDecorations --enable-wayland-ime=true}}" \
      --inherit-argv0

    for icon in "$appDir"/static/logos/*.png; do
      install -Dm444 "$icon" -T "$out/share/icons/hicolor/$(basename "$icon" .png)/apps/github-desktop-plus.png"
    done

    runHook postInstall
  '';

  desktopItems = [
    (makeDesktopItem {
      name = "github-desktop-plus";
      desktopName = "GitHub Desktop Plus";
      genericName = "Git Client";
      comment = "GitHub Desktop fork with advanced functionality and improvements";
      exec = "github-desktop-plus %U";
      icon = "github-desktop-plus";
      mimeTypes = [
        "x-scheme-handler/x-github-client"
        "x-scheme-handler/x-github-desktop-auth"
        "x-scheme-handler/x-github-desktop-dev-auth"
      ];
      terminal = false;
      startupNotify = true;
      startupWMClass = "desktop-plus";
      categories = [ "Development" ];
      keywords = [
        "git"
        "github"
        "gitlab"
        "bitbucket"
      ];
    })
  ];

  meta = {
    description = "GitHub Desktop fork with advanced functionality and improvements";
    homepage = "https://github.com/pol-rivero/github-desktop-plus";
    changelog = "https://github.com/pol-rivero/github-desktop-plus/releases";
    license = lib.licenses.mit;
    mainProgram = "github-desktop-plus";
    platforms = lib.platforms.linux;
  };
}
