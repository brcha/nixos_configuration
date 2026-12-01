# Feature switches shared by NixOS and home-manager. On NixOS the machine sets
# them and nixosModules.home forwards them to the user; standalone homes get
# them from buildSystem.
{ config, lib, ... }:

let
  group = import ../lib/group.nix lib config;
in
{
  options.my = {
    # Set by buildSystem
    platform = {
      os = lib.mkOption {
        type = lib.types.enum [ "linux" "darwin" "wsl" ];
        description = "The platform this configuration is built for.";
      };
      osManaged = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Whether Nix manages the operating system.";
      };
      homeManaged = lib.mkOption {
        type = lib.types.bool;
        default = true;
        description = "Whether home-manager manages the user's home.";
      };
    };

    hyprland.enable = lib.mkEnableOption "the Hyprland session";
    kde.enable = lib.mkEnableOption "the KDE Plasma session";
    hardware.razer.enable = lib.mkEnableOption "Razer device support";

    tools.hardware = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Whether to install the hardware, disk and file system tools (useless on WSL).";
    };

    tools.tex = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = "Whether to install TeX Live and the TeX helpers (several gigabytes).";
    };

    dev = group "dev" "all development modules" [
      "ai"
      "cpp"
      "databases"
      "devops"
      "git"
      "git-tools"
      "haskell"
      "neovim"
      "python"
      "rust"
      "tools"
      "vcs"
      "web"
    ];

    apps = group "apps" "all application modules" [
      "cloud-storage"
      "communication"
      "dev-tools"
      "editors"
      "firefox"
      "fonts"
      "gaming"
      "graphics"
      "livecoding"
      "multimedia"
      "networking"
      "productivity"
      "security"
      "system"
    ];
  };
}
