{ pkgs, ... }:

{
  home.packages = with pkgs; [
    floorp
    google-chrome

    vesktop
    slack

    vlc
    onlyoffice-desktopeditors

    nautilus
    loupe
    papers
    file-roller
  ];
}
