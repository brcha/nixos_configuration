{ config, pkgs, lib, ... }:
let
  # Only the base list (adware and malware), no extensions. The awk program skips the loopback
  # header, which would block `local` and `localhost`. `-.` matches the listed name alone, as a
  # hosts file does. Plain `address` lines: the generated smartdns.conf sorts its keys, so a
  # `domain-set` would be defined after its rule.
  rules = pkgs.runCommand "smartdns-adblock.conf" { } ''
    awk '$1 == "0.0.0.0" && $2 != "0.0.0.0" && $2 ~ /^[a-z0-9._-]+$/ { print "address /-." $2 "/#" }' \
      ${pkgs.stevenblack-blocklist.ads}/hosts > $out
    # An upstream format change must not produce an empty list
    if [ "$(wc -l < $out)" -lt 10000 ]; then
      echo "smartdns-adblock: fewer than 10000 rules" >&2
      exit 1
    fi
  '';
in
{
  options.my.servers.smartdns-adblock.enable = lib.mkEnableOption "ad blocking in SmartDNS";

  # A machine allows a name and its subdomains with
  # services.smartdns.settings.address = [ "/<name>/-" ] ("/-.<name>/-" for the name alone)
  config = lib.mkIf config.my.servers.smartdns-adblock.enable {
    services.smartdns.settings.conf-file = "${rules}";
  };
}
