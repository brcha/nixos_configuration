# Configurations for platforms this repository has no host for yet: home-only systems for
# Darwin and WSL, and nix-darwin and NixOS-WSL systems with the user's home
{ buildSystem }:

{
  homes = {
    darwin = buildSystem {
      platform = { os = "darwin"; osManaged = false; };
      system = "aarch64-darwin";
      modules = [{ home.stateVersion = "26.05"; }];
    };
    wsl = buildSystem {
      platform = { os = "wsl"; osManaged = false; };
      system = "x86_64-linux";
      modules = [{ home.stateVersion = "26.05"; }];
    };
  };

  systems.darwin = buildSystem {
    platform.os = "darwin";
    modules = [
      ({ flake, ... }: {
        nixpkgs.hostPlatform = "aarch64-darwin";
        system.stateVersion = 7;
        home-manager.users.${flake.config.people.me}.home.stateVersion = "26.05";
      })
    ];
  };

  systems.wsl = buildSystem {
    platform.os = "wsl";
    modules = [
      ({ flake, ... }: {
        nixpkgs.hostPlatform = "x86_64-linux";
        system.stateVersion = "26.05";
        home-manager.users.${flake.config.people.me}.home.stateVersion = "26.05";
      })
    ];
  };
}
