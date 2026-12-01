# Home-only systems for platforms this repository has no host for yet: Darwin and WSL
{ buildSystem }:

{
  darwin = buildSystem {
    platform = { os = "darwin"; osManaged = false; };
    system = "aarch64-darwin";
    modules = [{
      # Paths of a nix-darwin host
      home.sessionPath = [
        "/etc/profiles/per-user/$USER/bin"
        "/nix/var/nix/profiles/system/sw/bin"
        "/usr/local/bin"
      ];
    }];
  };
  wsl = buildSystem {
    platform = { os = "wsl"; osManaged = false; };
    system = "x86_64-linux";
    modules = [ ];
  };
}
