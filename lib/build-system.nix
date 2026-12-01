# Builds configurations from my.platform. buildSystem makes a system when Nix manages the
# OS (with the user's home when home-manager manages it), otherwise a standalone home; it
# takes a host name (machines/<host>, with its my.platform in machines/<host>/platform.nix;
# the name is also its host name) or { platform, modules, system } for configurations
# without a machine directory. platformModules gives the shared modules of an OS-managed
# platform, for systems that something else evaluates (VM test nodes)
flakeArgs:

let
  inherit (flakeArgs.flake) self inputs;
  inherit (inputs.nixpkgs) lib;
  me = flakeArgs.flake.config.people.me;

  withDefaults = platform: { osManaged = true; homeManaged = true; } // platform;

  platformModules = platform:
    let p = withDefaults platform; in
    if !p.osManaged then
      throw "platformModules: ${p.os} is not OS-managed"
    else if p.os == "linux" then
      [ self.nixosModules.default ]
      ++ lib.optional p.homeManaged self.nixosModules.home
      ++ [ self.nixosModules.linux { my.platform = p; } ]
    else if p.os == "wsl" then
      [ self.nixosModules.default ]
      ++ lib.optional p.homeManaged self.nixosModules.home
      ++ [ self.nixosModules.wsl { my.platform = p; } ]
    else if p.os == "darwin" then
      [ self.darwinModules.default ]
      ++ lib.optional p.homeManaged self.darwinModules.home
      ++ [{ my.platform = p; }]
    else
      throw "buildSystem: unknown os ${p.os}";

  build = { platform, modules, system ? null }:
    let p = withDefaults platform; in
    if !p.osManaged && !p.homeManaged then
      throw "buildSystem: a configuration needs osManaged or homeManaged"
    else if p.osManaged then
      (if p.os == "darwin" then inputs.nix-darwin.lib.darwinSystem else inputs.nixpkgs.lib.nixosSystem)
        {
          specialArgs = flakeArgs;
          modules = platformModules p ++ modules;
        }
    # shortcut: a host name passes no `system`, so a home-only host fails here; add it with the first home-only machine
    else if system == null then
      throw "buildSystem: a home-only system needs `system`"
    else
      inputs.home-manager.lib.homeManagerConfiguration {
        pkgs = import inputs.nixpkgs {
          inherit system;
          overlays = [ self.overlays.default ];
          config.allowUnfree = true;
        };
        extraSpecialArgs = flakeArgs;
        modules = [
          self.homeModules.common
          {
            home.username = me;
            home.homeDirectory = (if p.os == "darwin" then "/Users/" else "/home/") + me;
            my.platform = p;
          }
        ]
        ++ modules;
      };
in
{
  inherit platformModules;

  buildSystem = arg:
    if builtins.isString arg then
      build
        {
          platform = import (../machines + "/${arg}/platform.nix");
          modules = [ (../machines + "/${arg}") { networking.hostName = arg; } ];
        }
    else
      build arg;
}
