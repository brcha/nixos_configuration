{ config, pkgs, lib, ... }:
let
  # The plugin's default port; left unset, the plugin listens on every interface
  address = "127.0.0.1:6080";
in
{
  options.my.servers.smartdns-ui.enable = lib.mkEnableOption "the SmartDNS web dashboard";

  config = lib.mkIf config.my.servers.smartdns-ui.enable {
    services.smartdns.settings = {
      plugin = "${pkgs.smartdns-ui}/lib/libsmartdns_ui.so";
      "smartdns-ui.www-root" = "${pkgs.smartdns-webui}";
      "smartdns-ui.ip" = "http://${address}";
      # The login password. SmartDNS does not start when this file is missing.
      conf-file = config.sops.templates."smartdns-ui.conf".path;
    };

    # Without a password the login is admin/password
    sops.secrets.smartdns-ui-password = { };
    sops.templates."smartdns-ui.conf" = {
      content = ''
        smartdns-ui.password ${config.sops.placeholder.smartdns-ui-password}
      '';
      restartUnits = [ "smartdns.service" ];
    };

    services.nginx = {
      enable = true;
      virtualHosts."smartdns.home".locations."/" = {
        proxyPass = "http://${address}";
        # The log view streams over a websocket
        proxyWebsockets = true;
      };
    };

    networking.hosts."127.0.0.1" = [ "smartdns.home" ];
  };
}
