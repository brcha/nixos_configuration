# System modules: the files in os/ are shared by NixOS and nix-darwin, os/linux/ holds
# the NixOS-only ones (as do gui/, hardware/, servers/ and virtualisation/), os/wsl/ and
# os/darwin/ the WSL- and Darwin-only ones
{ self, inputs, ... }:
let
  shared = [
    ../options
    ./sops.nix
    ./nix.nix
    ./zsh.nix
  ];
in
{
  flake = {
    nixosModules = {
      common.imports = [
        inputs.sops-nix.nixosModules.default
      ] ++ shared;

      home = import ./home.nix inputs.home-manager.nixosModules.home-manager;

      linux.imports = [
        ./linux
      ];

      wsl.imports = [
        inputs.nixos-wsl.nixosModules.default
        ./wsl
      ];

      hardware.imports = [
        ./hardware
      ];

      virtualisation.imports = [
        ./virtualisation
      ];

      servers.imports = [
        ./servers
      ];

      # Everything a machine can switch on; the switches are all off by default
      default.imports = [
        self.nixosModules.common
        self.nixosModules.gui
        self.nixosModules.kde
        self.nixosModules.hyprland
        self.nixosModules.hardware
        self.nixosModules.virtualisation
        self.nixosModules.servers
      ];
    };

    darwinModules = {
      default.imports = [
        inputs.sops-nix.darwinModules.sops
      ] ++ shared ++ [
        ./darwin
      ];

      home = import ./home.nix inputs.home-manager.darwinModules.home-manager;
    };
  };
}
