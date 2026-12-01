{ flake, ... }:
let
  me = flake.config.people.me;
in
{
  # home-manager takes the home directory from here
  users.users.${me}.home = "/Users/${me}";
}
