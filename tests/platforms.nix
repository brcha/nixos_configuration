# Home configurations for platforms this repository has no host for yet: Darwin
# and WSL, as standalone home-manager setups of the user's bundles.
{ self, inputs, me, flakeArgs }:

let
  homeFor = system: bundle: home:
    let
      platformPkgs = import inputs.nixpkgs {
        inherit system;
        overlays = [ self.overlays.default ];
        config.allowUnfree = true;
      };
    in
    inputs.home-manager.lib.homeManagerConfiguration {
      pkgs = platformPkgs;
      extraSpecialArgs = flakeArgs;
      modules = [{
        imports = [ self.homeModules.${bundle} ];
        home = { username = me; } // home;
      }];
    };
in
{
  darwin = homeFor "aarch64-darwin" "common-darwin" {
    homeDirectory = "/Users/${me}";
    # Paths of a nix-darwin host
    sessionPath = [
      "/etc/profiles/per-user/$USER/bin"
      "/nix/var/nix/profiles/system/sw/bin"
      "/usr/local/bin"
    ];
  };
  wsl = homeFor "x86_64-linux" "common-wsl" {
    homeDirectory = "/home/${me}";
  };
}
