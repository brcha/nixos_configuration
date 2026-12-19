{
  description = "Brcha's NixOS configuration";

  inputs = {
    # NixOS Packages
    nixpkgs = {
      url = "github:nixos/nixpkgs/nixos-26.11";
    };
    nixpkgs-unstable = {
      url = "github:nixos/nixpkgs/nixos-unstable";
    };
    claude-desktop = {
      url = "github:aaddrick/claude-desktop-debian";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.flake-parts.follows = "flake-parts";
    };
    clockify-cli = {
      url = "github:lucassabreu/nur-packages";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    grok-bot = {
      url = "github:aijorgenson/grokbot-nixos";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    rtm = {
      url = "github:brcha/rtm";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    zen-browser = {
      url = "github:youwen5/zen-browser-flake";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # nixpkgs is not followed: upstream's binary cache only holds the build against its own lock
    proton-drive-linux = {
      url = "github:narrrl/proton-drive-linux/v4.0.0";
    };
    # Prebuilt nix-index database, for comma and command-not-found
    nix-index-database = {
      url = "github:nix-community/nix-index-database";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # Code::Stats zsh plugin, loaded through programs.zsh.plugins
    code-stats-zsh = {
      url = "gitlab:code-stats/code-stats-zsh";
      flake = false;
    };

    # Utility for nicer organisation of files
    flake-parts = {
      url = "github:hercules-ci/flake-parts";
      inputs.nixpkgs-lib.follows = "nixpkgs";
    };

    # Home manager (using unstable nixpkgs)
    home-manager = {
      url = "github:nix-community/home-manager/release-26.11";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # nix-darwin, for macOS systems
    nix-darwin = {
      url = "github:nix-darwin/nix-darwin/nix-darwin-26.11";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # NixOS-WSL, for NixOS under WSL
    nixos-wsl = {
      url = "github:nix-community/NixOS-WSL/release-26.11";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Secrets managment
    sops-nix = {
      url = "github:Mic92/sops-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # For devshell to format
    treefmt-nix = {
      url = "github:numtide/treefmt-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs = inputs@{ self, flake-parts, ... }: flake-parts.lib.mkFlake { inherit inputs; } (
    { withSystem, lib, config, ... }:
    let
      # Special arguments of every NixOS and home-manager configuration; modules read `flake`
      flakeArgs = { flake = { inherit self inputs config; }; };
      inherit (import ./lib/build-system.nix flakeArgs) buildSystem platformModules;
    in
    {

      systems = [ "x86_64-linux" ];

      _module.args = { inherit flakeArgs buildSystem platformModules; };

      imports = [
        inputs.treefmt-nix.flakeModule
        ./users
        ./os
        ./os/gui
        ./home
        ./tests
      ];

      perSystem = { inputs', self', pkgs, config, ... }: {
        # Treefmt config
        treefmt.config = {
          projectRootFile = "flake.nix";
          programs.nixpkgs-fmt.enable = true;
        };
        # Define devShell for easier development
        devShells.default = pkgs.mkShell {
          inputsFrom = [
            config.treefmt.build.devShell
          ];
          packages = with pkgs; [
            just
            sops
            ssh-to-age
          ];
        };
        # Helper apps
        apps = {
          flakeGitVars = {
            type = "app";
            meta.description = "Print the flake's git revision attributes";
            program = pkgs.writeShellScriptBin "flakeGitVars" ''
              echo "flake: ${inputs.self}"
              echo "lastModified: ${builtins.toString (inputs.self.lastModified or "empty")}"
              echo "rev: ${builtins.toString (inputs.self.rev or "empty")}"
              echo "dirtyRev: ${builtins.toString (inputs.self.dirtyRev or "empty")}"
              echo "shortRev: ${builtins.toString (inputs.self.shortRev or "empty")}"
              echo "dirtyShortRev: ${builtins.toString (inputs.self.dirtyShortRev or "empty")}"
            '';
          };
        };
      };

      flake.overlays.default = (final: prev: {
        # includes unstable packages as pkgs.unstable in the pkgs argument to modules
        unstable = import inputs.nixpkgs-unstable {
          system = prev.stdenv.hostPlatform.system;
          config = prev.config;
        };
        # claude-desktop does not build for every system; a missing one fails only where it is used
        claude-desktop = inputs.claude-desktop.packages.${prev.stdenv.hostPlatform.system} or { };
        rtm = inputs.rtm.packages.${prev.stdenv.hostPlatform.system};
        # The unstable build of cursor-cli crashes in the dynamic loader before its bundled Node
        # starts; patched by this nixpkgs' toolchain, the same release runs. Drop this once the
        # unstable package works again.
        cursor-cli = prev.cursor-cli.overrideAttrs {
          inherit (final.unstable.cursor-cli) src version;
        };
        jackett = prev.jackett.overrideAttrs (_oldAttrs: {
          doCheck = false;
        });
        # nixpkgs pins a wrong hash for the patch it applies to qtutilities 6.24.0. The override sits
        # in qt6Packages because kdePackages takes qtutilities and the packages built on it from
        # there. Drop this once the locked nixpkgs contains nixpkgs commit 9b42fd72d
        # ("kdePackages.qtutilities: fix patch hash"); from then on it changes nothing.
        qt6Packages = prev.qt6Packages.overrideScope (_: qtPrev: {
          qtutilities = qtPrev.qtutilities.overrideAttrs (old: final.lib.optionalAttrs (old ? patches) {
            patches = map
              (patch:
                if (patch.outputHash or null) == "sha256-w4fD73eiDZMy2iZtDykAAdI0GT4/9PptCxbiQPX5ZP4="
                then patch.overrideAttrs { outputHash = "sha256-Sk1ecwlQ69jtEO1rU3oUD9qK2YQ/rPCKzpUg7iROrsk="; }
                else patch)
              old.patches;
          });
        });
        # Qt 6.12.1 strips the password from URLs in network error messages, which the connector test
        # of syncthingtray 2.1.7 still expects. syncthingtray 2.1.10 contains the fix, so the patch
        # is applied to older versions only. Drop this once the locked nixpkgs ships 2.1.10 or later;
        # from then on it changes nothing.
        syncthingtray = prev.syncthingtray.overrideAttrs (old: final.lib.optionalAttrs (final.lib.versionOlder old.version "2.1.10") {
          patches = (old.patches or [ ]) ++ [
            (final.fetchpatch {
              url = "https://github.com/Martchus/syncthingtray/commit/2f650614eb200c196fda939785416ed6c38301a0.patch";
              hash = "sha256-AmnojjdLSRlCjXV2BXXHCYYxpLl4dvqQaFFysO04kXg=";
            })
          ];
        });
        # The VMware modules are installed unsigned, and the kernel modules tree needs each
        # module's certificate. Drop this once nixpkgs signs them.
        kernelPackagesExtensions = prev.kernelPackagesExtensions ++ [
          (_: kernelPrev: {
            vmware = kernelPrev.vmware.overrideAttrs (old: {
              # After fixup, because stripping removes an appended signature
              postFixup = (old.postFixup or "") + ''
                for module in "$out"/lib/modules/*/misc/*.ko; do
                  ${final.lib.getExe final.buildPackages.kmodigest} "$module"
                done
              '';
            });
          })
        ];
        zen-browser = inputs.zen-browser.packages.${prev.stdenv.hostPlatform.system}.default
          or (throw "zen-browser is not available on ${prev.stdenv.hostPlatform.system}");
        grok-bot = inputs.grok-bot.packages.${prev.stdenv.hostPlatform.system}.default
          or (throw "grok-bot is not available on ${prev.stdenv.hostPlatform.system}");
        proton-cal = final.callPackage ./packages/proton-cal.nix { };
        dnswalk = final.callPackage ./packages/dnswalk.nix { };
        smartdns-ui = final.callPackage ./packages/smartdns-ui.nix { };
        smartdns-webui = final.callPackage ./packages/smartdns-webui.nix { };
        # nixpkgs has CADCraft 0.6.2 and upstream is far ahead. Drop this and packages/cadcraft.nix
        # once nixpkgs carries the version packaged there or a newer one.
        cadcraft = final.callPackage ./packages/cadcraft.nix { };
        clockify-cli = inputs.clockify-cli.packages.${prev.stdenv.hostPlatform.system}.clockify-cli;
        proton-drive-linux = inputs.proton-drive-linux.packages.${prev.stdenv.hostPlatform.system}.default
          or (throw "proton-drive-linux is not available on ${prev.stdenv.hostPlatform.system}");
      });

      flake.nixosConfigurations =
        {
          wuwei = buildSystem "wuwei";
        };

    }
  );
}
