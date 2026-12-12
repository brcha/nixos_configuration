{ pkgs, lib, config, ... }:

{
  # The SSH host key must survive the root rollback
  services.openssh.hostKeys = [
    {
      path = "/persist/ssh/ssh_host_ed25519_key";
      type = "ed25519";
    }
  ];

  # Extra config for empty root on every boot
  environment.etc = {
    "NetworkManager/system-connections" = {
      source = "/persist/etc/NetworkManager/system-connections/";
    };
    # A stable machine ID keeps the journal of earlier boots visible
    "machine-id" = {
      source = "/persist/etc/machine-id";
    };
  };
  systemd.tmpfiles.rules = [
    "L /var/lib/cups - - - - /persist/var/lib/cups"
    "L /var/lib/flatpak - - - - /persist/var/lib/flatpak"
    # The dashboard's query log, statistics and a password changed in it
    "d /persist/var/lib/smartdns 0750 root root -"
    "L /var/lib/smartdns - - - - /persist/var/lib/smartdns"
  ];

  # Snapshots and backups of the ZFS datasets
  services.znapzend = {
    enable = true;
    pure = true;
    autoCreation = true;
    features = {
      sendRaw = true;
      oracleMode = true;
    };
    zetup = {
      # Backup persistent datasets (/home, /var/lib, /root/secret)
      "zroot/persistent" = {
        # 6 hour intervals inside 1 day, …
        plan = "1d=>6h,1w=>3d,6m=>1m";
        recursive = true;
        timestampFormat = "znapzend_%Y-%m-%d-%H%M%S";
        destinations = {
          # from ssd to hdd
          ssd2hdd = {
            dataset = "ztank/backup";
            plan = "1d=>6h,1w=>3d,6m=>1m";
          };
        };
      };

      # No backup, just snapshot
      "ztank/brcha" = {
        plan = "1d=>6h,1w=>3d,6m=>1m";
        recursive = true;
        timestampFormat = "znapzend_%Y-%m-%d-%H%M%S";
      };

      # No backup, just snapshot
      "ztank/data" = {
        plan = "1d=>6h,1w=>3d,6m=>1m";
        recursive = true;
        timestampFormat = "znapzend_%Y-%m-%d-%H%M%S";
      };

      # No backup, just snapshot
      "zroot/cache" = {
        plan = "1d=>6h,1w=>3d,6m=>1m";
        recursive = true;
        timestampFormat = "znapzend_%Y-%m-%d-%H%M%S";
      };
    };
  };
}
