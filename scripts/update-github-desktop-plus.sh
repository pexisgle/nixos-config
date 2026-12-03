#!/usr/bin/env bash
# Update github-desktop-plus package to the latest release on GitHub
set -euo pipefail

script_dir="$(cd -- "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
root="$(cd -- "$script_dir/.." && pwd)"

log() { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m!!\033[0m %s\n' "$*" >&2; }
err()  { printf '\033[1;31mxx\033[0m %s\n' "$*" >&2; }

PKG_NIX="$root/packages/github-desktop-plus.nix"

if [[ ! -f "$PKG_NIX" ]]; then
  err "File not found: $PKG_NIX"
  exit 1
fi

log "Checking latest github-desktop-plus tag from GitHub..."
LATEST_TAG=$(curl -fsSL https://api.github.com/repos/pol-rivero/github-desktop-plus/tags | jq -er '.[].name' | grep -E '^v[0-9]+\.[0-9]+\.[0-9]+' | sort -V | tail -n 1)

if [[ -z "$LATEST_TAG" ]]; then
  err "Failed to fetch tags from GitHub API."
  exit 1
fi

LATEST_VERSION="${LATEST_TAG#v}"
CURRENT_VERSION=$(grep -oE 'version = "[^"]+"' "$PKG_NIX" | head -n 1 | cut -d'"' -f2)

log "Current version: $CURRENT_VERSION"
log "Latest version:  $LATEST_VERSION ($LATEST_TAG)"

if [[ "$CURRENT_VERSION" == "$LATEST_VERSION" ]]; then
  log "github-desktop-plus is already up to date ($CURRENT_VERSION)."
  exit 0
fi

log "Updating github-desktop-plus to $LATEST_VERSION..."

TMP_DIR=$(mktemp -d)
trap 'rm -rf "$TMP_DIR"' EXIT

log "Cloning repository for npm lock hash calculation..."
git clone --depth 1 --branch "$LATEST_TAG" https://github.com/pol-rivero/github-desktop-plus.git "$TMP_DIR/repo"

# 3.6.12.0 moved the fork from yarn to npm, so there is one lockfile per built
# tree (root build tooling and app/) instead of yarn.lock files.
if [[ ! -f "$TMP_DIR/repo/package-lock.json" || ! -f "$TMP_DIR/repo/app/package-lock.json" ]]; then
  err "github-desktop-plus $LATEST_TAG ships an unexpected lockfile layout; packages/github-desktop-plus.nix expects package-lock.json and app/package-lock.json."
  exit 1
fi

log "Prefetching git repository..."
PREFETCH_JSON=$(nix shell --inputs-from . nixpkgs#nix-prefetch-git --command nix-prefetch-git \
  --url https://github.com/pol-rivero/github-desktop-plus.git \
  --rev "$LATEST_TAG" \
  --fetch-submodules)
SRC_HASH=$(echo "$PREFETCH_JSON" | jq -r .hash)
log "Git source hash: $SRC_HASH"

# One prefetched npm cache per lockfile, matching the two fetchNpmDeps calls in
# the package definition. prefetch-npm-deps prints the store path it wrote; the
# hash is that path's hash, not the output of hashing the tree.
npm_hash() {
  local dir="$1"
  rm -rf "$TMP_DIR/cache"
  nix shell --inputs-from . nixpkgs#prefetch-npm-deps --command \
    prefetch-npm-deps "$dir/package-lock.json" "$TMP_DIR/cache" >/dev/null
  nix hash path "$TMP_DIR/cache"
}

log "Calculating root package-lock.json hash..."
ROOT_NPM_HASH=$(npm_hash "$TMP_DIR/repo")

log "Calculating app/package-lock.json hash..."
APP_NPM_HASH=$(npm_hash "$TMP_DIR/repo/app")

log "Root npm hash: $ROOT_NPM_HASH"
log "App npm hash:  $APP_NPM_HASH"

log "Updating $PKG_NIX..."
# Update version
sed -i -E "s|version = \".*\";|version = \"${LATEST_VERSION}\";|" "$PKG_NIX"

# Update source hash
sed -i -E "s|srcHash = \"sha256-.*\";|srcHash = \"${SRC_HASH}\";|" "$PKG_NIX"

# The build embeds the commit SHA because the Nix source has no .git.
REV=$(echo "$PREFETCH_JSON" | jq -r .rev)
sed -i -E "s|CIRCLE_SHA1 = \"[a-f0-9]*\";|CIRCLE_SHA1 = \"${REV}\";|" "$PKG_NIX"

# Update npm lock hashes (named bindings at the top of the let block)
sed -i -E "s|rootNpmHash = \"sha256-.*\";|rootNpmHash = \"${ROOT_NPM_HASH}\";|" "$PKG_NIX"
sed -i -E "s|appNpmHash = \"sha256-.*\";|appNpmHash = \"${APP_NPM_HASH}\";|" "$PKG_NIX"

log "Successfully updated github-desktop-plus to $LATEST_VERSION"
