{ inputs, ... }:

{
  flake = {
    homeModules = {
      # For use both in NixOS, WSL and Mac OS X; platform defaults follow my.platform.os,
      # and a host can still override them
      common = { config, lib, ... }: {
        home.stateVersion = "23.11";
        imports = [
          ../options
          ../lib/available.nix
          inputs.nix-index-database.homeModules.nix-index
          ./sops.nix
          ./development
          ./apps
          ./tools
        ];
        my = lib.mkMerge [
          (lib.mkIf (config.my.platform.os == "darwin") {
            dev.enable = lib.mkDefault true;
            apps.enable = lib.mkDefault true;
            # The Mac has a small drive and does no TeX work
            tools.tex = lib.mkDefault false;
          })
          # WSL runs without a GUI, so no desktop apps and no hardware tools
          (lib.mkIf (config.my.platform.os == "wsl") {
            dev.enable = lib.mkDefault true;
            apps.enable = lib.mkDefault false;
            tools.hardware = lib.mkDefault false;
          })
        ];
      };
    };
  };
}
