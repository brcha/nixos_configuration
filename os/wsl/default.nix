{
  imports = [
    # The parts of the NixOS-only modules that work under WSL
    ../linux/base.nix
    ../linux/nix.nix
    ../linux/system.nix
    ./system.nix
    ./users.nix
  ];
}
