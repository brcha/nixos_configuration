# Test hosts built from the shared modules alone, which buildSystem adds, without any machine
{ buildSystem }:

let
  # The least a NixOS system needs to evaluate
  stub = {
    nixpkgs.hostPlatform = "x86_64-linux";
    boot.loader.grub.devices = [ "nodev" ];
    fileSystems."/" = { device = "none"; fsType = "tmpfs"; };
    system.stateVersion = "25.11";
    # Test hosts have no host name of their own, and the secrets file must exist
    sops.defaultSopsFile = ../secrets/hosts/wuwei.yaml;
  };
  # Separate from stub: bare has no home-manager option
  homeStub = { flake, ... }: {
    home-manager.users.${flake.config.people.me}.home.stateVersion = "23.11";
  };
in
rec {
  # A server: the core and every switchable module, no home-manager
  bare = buildSystem {
    platform = { os = "linux"; homeManaged = false; };
    modules = [ stub ];
  };

  # A desktop-like host with the user's home-manager setup
  withHome = buildSystem {
    platform.os = "linux";
    modules = [ stub homeStub ];
  };

  # Configuration of the bare host with extra modules
  bareWith = modules: (bare.extendModules { inherit modules; }).config;

  # Configuration of the home-manager host with extra modules
  withHomeWith = modules: (withHome.extendModules { inherit modules; }).config;
}
