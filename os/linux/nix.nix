{ config, lib, ... }:

{
  # nix-darwin schedules the collection with its own weekly default
  nix.gc = {
    dates = "weekly";
    persistent = true;
  };

  # The cache serves the proton-drive-linux build
  nix.settings = lib.mkIf config.my.apps.cloud-storage {
    substituters = [ "https://proton-drive-linux.cachix.org" ];
    trusted-public-keys = [ "proton-drive-linux.cachix.org-1:w1+3pXVXyTlqkFGn3dWpUhlaJtyGhSm3X0mFwfa++AA=" ];
  };
}
