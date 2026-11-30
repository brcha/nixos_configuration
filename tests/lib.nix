# Test hosts built from the shared modules alone, without any machine
{ self, inputs, flakeArgs }:

let
  # The least a NixOS system needs to evaluate
  stub = {
    nixpkgs.hostPlatform = "x86_64-linux";
    boot.loader.grub.devices = [ "nodev" ];
    fileSystems."/" = { device = "none"; fsType = "tmpfs"; };
    system.stateVersion = "25.11";
  };
in
rec {
  # A server: the core and every switchable module, no home-manager
  bare = inputs.nixpkgs.lib.nixosSystem {
    specialArgs = flakeArgs;
    modules = [ self.nixosModules.default self.nixosModules.linux stub ];
  };

  # A desktop-like host with the user's home-manager setup
  withHome = inputs.nixpkgs.lib.nixosSystem {
    specialArgs = flakeArgs;
    modules = [ self.nixosModules.default self.nixosModules.linux self.nixosModules.home stub ];
  };

  # Configuration of the bare host with extra modules
  bareWith = modules: (bare.extendModules { inherit modules; }).config;

  # Configuration of the home-manager host with extra modules
  withHomeWith = modules: (withHome.extendModules { inherit modules; }).config;
}
