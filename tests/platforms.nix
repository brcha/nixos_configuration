# Configurations for platforms this repository has no host for yet: home-only systems for
# Darwin and WSL, and a nix-darwin system with the user's home
{ buildSystem }:

{
  homes = {
    darwin = buildSystem {
      platform = { os = "darwin"; osManaged = false; };
      system = "aarch64-darwin";
      modules = [ ];
    };
    wsl = buildSystem {
      platform = { os = "wsl"; osManaged = false; };
      system = "x86_64-linux";
      modules = [ ];
    };
  };

  systems.darwin = buildSystem {
    platform.os = "darwin";
    modules = [{
      nixpkgs.hostPlatform = "aarch64-darwin";
      system.stateVersion = 7;
    }];
  };
}
