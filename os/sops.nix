# Shared by NixOS and nix-darwin; os/default.nix imports the platform's sops-nix module,
# and each secret is declared where it is used
{ flake, pkgs, lib, config, ... }:
let
  inherit (flake) inputs;
  inherit (inputs) self;
in
{
  sops = {
    defaultSopsFile = lib.mkDefault (self + "/secrets/hosts/${config.networking.hostName}.yaml");
    age = {
      keyFile = "/nix/secret/keys.txt";
      generateKey = false;
    };
  };
}
