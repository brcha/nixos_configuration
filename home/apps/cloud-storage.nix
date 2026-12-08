{ pkgs, lib, config, available, ... }:

{
  config = lib.mkIf config.my.apps.cloud-storage {
    home.packages = available
      (with pkgs; [
        # Cloud sync clients; the CLI daemons belong here too, since they only make
        # sense on a desktop (not on WSL)
        dropbox
        megasync
        onedrive
        onedrivegui
        yandex-disk
      ])
    # The upstream flake builds for Linux only
    ++ lib.optionals pkgs.stdenv.hostPlatform.isLinux [ pkgs.proton-drive-linux ];

    # The unit the package ships, enabled for the graphical session
    xdg.configFile = lib.mkIf pkgs.stdenv.hostPlatform.isLinux (
      let unit = "${pkgs.proton-drive-linux}/lib/systemd/user/proton-drive.service";
      in {
        "systemd/user/proton-drive.service".source = unit;
        "systemd/user/graphical-session.target.wants/proton-drive.service".source = unit;
        # ~/ProtonDrive holds the synced folders, which the on-demand mount may not contain
        "systemd/user/proton-drive.service.d/mountpoint.conf".text = ''
          [Service]
          ExecStart=
          ExecStart=${pkgs.proton-drive-linux}/bin/pdfs daemon %t/proton-drive
        '';
      }
    );

    # Keeps ~/Yandex.Drive in sync; yandex-disk is Linux only
    systemd.user.services.yandex-disk = lib.mkIf pkgs.stdenv.hostPlatform.isLinux {
      Unit = {
        Description = "Yandex-disk service";
        After = [ "network.target" ];
      };
      Service = {
        ExecStart = "${pkgs.yandex-disk}/bin/yandex-disk start --no-daemon --config=%h/.config/yandex-disk/config.cfg --dir=%h/Yandex.Drive";
        ExecStop = "${pkgs.yandex-disk}/bin/yandex-disk stop";
      };
      Install.WantedBy = [ "default.target" ];
    };
  };
}
