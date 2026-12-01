{ flake, pkgs, ... }:
let
  me = flake.config.people.me;
in
{
  # NixOS-WSL makes the default user a passwordless member of wheel
  wsl.defaultUser = me;

  users = {
    defaultUserShell = pkgs.zsh;
    users.${me}.description = flake.config.people.users.${me}.name;
  };
}
