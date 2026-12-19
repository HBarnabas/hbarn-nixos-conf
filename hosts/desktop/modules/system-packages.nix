{ config, pkgs, ... }:

{
  programs.steam = {
    enable = true;
    remotePlay.openFirewall = true;
    dedicatedServer.openFirewall = true;
    localNetworkGameTransfers.openFirewall = true;
    gamescopeSession.enable = true;
  };

  programs.gamemode.enable = true;

  environment.systemPackages = with pkgs; [
    gnome-keyring
    gparted
    ntfs3g
    wlroots_0_19
    xdg-desktop-portal
    xdg-desktop-portal-wlr
    mangohud
    ps4-pkg-tools

    # greetd launches sway from the system PATH.
    config.home-manager.users.hbarn.wayland.windowManager.sway.package
  ];

  hardware.opentabletdriver.enable = true;
}
