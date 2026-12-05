{ pkgs, ... }:

{
  boot.loader.efi.canTouchEfiVariables = true;

  # Limine signed with the sbctl keys in /var/lib/sbctl. With secureBoot,
  # the module forces enrollConfig + panicOnChecksumMismatch, so the signed
  # binary only boots a limine.conf whose hashes match the installed files.
  boot.loader.limine = {
    enable = true;
    maxGenerations = 5;
    secureBoot.enable = true;
  };

  boot.kernelPackages = pkgs.linuxPackages_latest;

  environment.systemPackages = [ pkgs.sbctl ];
}
