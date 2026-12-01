{ inputs, ... }:

{
  flake = {
    homeModules = {
      # For use both in NixOS, WSL and Mac OS X
      common = {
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
      };
    };
  };
}
