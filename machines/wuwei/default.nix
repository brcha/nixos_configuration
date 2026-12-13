{ pkgs, lib, flake, ... }:

{
  imports = [
    ./filesystems.nix
    ./boot.nix
    ./persistence.nix
    ./hardware.nix
    ./networking.nix
    ./servers.nix
  ];

  my = {
    gui.enable = true;
    kde.enable = true;
    hyprland.enable = true;
    hardware = {
      sound.enable = true;
      printing.enable = true;
      razer.enable = true;
    };
    virtualisation.enable = true;
    dev.enable = true;
    apps.enable = true;
    servers = {
      avahi.enable = true;
      clamav.enable = true;
      smartdns-adblock.enable = true;
      smartdns-ui.enable = true;
      syncthing.enable = true;
      tailscale.enable = true;
      tor.enable = true;
    };
  };

  # Docker keeps its images in ZFS datasets on this machine
  virtualisation.docker.storageDriver = "zfs";

  nixpkgs = {
    hostPlatform = "x86_64-linux";
  };

  # Build limits for this machine's CPU and memory
  nix.settings = {
    max-jobs = 16;
    cores = 2;
  };

  system = {
    # Bumped with each release upgrade of this machine, never on its own
    stateVersion = "26.11";

    # Disable autoupgrade
    autoUpgrade = {
      enable = false;
      allowReboot = false;
    };
  };

  home-manager.users.${flake.config.people.me}.home.stateVersion = "26.11";

}
