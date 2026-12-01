# The user's home-manager setup inside a system, given home-manager's module for that
# platform; buildSystem adds it when my.platform.homeManaged is set
hmModule:
{ config, flake, ... }:

let
  me = flake.config.people.me;
in
{
  imports = [
    hmModule
  ];
  home-manager = {
    useGlobalPkgs = true;
    useUserPackages = true;
    extraSpecialArgs = { inherit flake; };
    verbose = true;
    users.${me} = {
      imports = [
        flake.self.homeModules.common
      ];
      # The machine sets the shared switches once; the user gets the same values
      my = {
        inherit (config.my) platform hyprland kde tools dev apps;
        hardware.razer = config.my.hardware.razer;
      };
    };
  };
}
