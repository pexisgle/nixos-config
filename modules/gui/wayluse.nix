{
  inputs,
  lib,
  pkgs,
  ...
}:

let
  wayluse = inputs.wayluse.packages.${pkgs.stdenv.hostPlatform.system}.default;
in
{
  home.packages = [ wayluse ];
  home.file.".agents/skills/wayluse".source = "${inputs.wayluse}/skills/wayluse";

  systemd.user.services.wayluse = {
    Unit = {
      Description = "Wayluse session daemon";
      After = [ "graphical-session-pre.target" ];
      PartOf = [ "graphical-session.target" ];
    };
    Service = {
      ExecStart = "${lib.getExe wayluse} daemon -q";
      Restart = "on-failure";
    };
    Install.WantedBy = [ "graphical-session.target" ];
  };
}
