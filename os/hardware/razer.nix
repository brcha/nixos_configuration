{ pkgs, flake, lib, config, ... }:

{
  # The switch is declared in options/, shared with home-manager
  config = lib.mkIf config.my.hardware.razer.enable {
    # Enable Razer
    hardware.openrazer = {
      enable = true;
      keyStatistics = true;
      syncEffectsEnabled = true;
      devicesOffOnScreensaver = true;
      users = [ flake.config.people.me ];
    };

    # OpenRazer sets the group only on add, which can run before the driver binds
    services.udev.extraRules = ''
      ACTION=="bind", SUBSYSTEM=="hid", DRIVER=="razerkbd|razermouse|razerkraken|razeraccessory", RUN+="${pkgs.coreutils}/bin/chgrp -R openrazer /sys%p"
    '';
  };
}
