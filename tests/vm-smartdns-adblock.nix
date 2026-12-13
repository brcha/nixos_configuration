# VM test: the system resolver refuses ad and malware names and resolves the rest,
# including names that only the block list's extensions hold.
# Run with `just vmtest`.
{ pkgs, me, flakeArgs, platformModules }:

let
  # What the stand-in upstream answers for every name; the VM has no internet
  upstream = "192.0.2.1";
in
pkgs.testers.runNixOSTest {
  name = "smartdns-adblock";

  node.specialArgs = flakeArgs;
  node.pkgsReadOnly = false;

  nodes.server = { lib, pkgs, ... }: {
    imports = platformModules { os = "linux"; homeManaged = false; };

    # The test node has no secrets file of its own, and the file must exist
    sops.defaultSopsFile = ../secrets/hosts/wuwei.yaml;

    # The VM cannot decrypt the sops password
    users.users.${me} = {
      hashedPasswordFile = lib.mkForce null;
      password = "test";
    };

    my.servers.smartdns-adblock.enable = true;

    services.smartdns.settings = {
      server-tls = lib.mkForce [ ];
      server = "127.0.0.1:5300";
      speed-check-mode = lib.mkForce "none";
    };

    systemd.services.upstream = {
      wantedBy = [ "multi-user.target" ];
      serviceConfig.ExecStart = "${pkgs.dnsmasq}/bin/dnsmasq --keep-in-foreground --port=5300 "
        + "--listen-address=127.0.0.1 --bind-interfaces --no-resolv --no-hosts --address=/#/${upstream}";
    };

    environment.systemPackages = [ pkgs.dig ];
  };

  testScript = ''
    server.wait_for_unit("smartdns.service")
    server.wait_for_unit("upstream.service")
    server.wait_until_succeeds("dig +short nixos.org | grep -qx ${upstream}")

    # An ad name and a malware name
    for name in ["doubleclick.net", "1-bmo-client-login.com"]:
        answer = server.succeed(f"dig {name}")
        assert "status: NXDOMAIN" in answer, f"{name} is not blocked:\n{answer}"

    # Porn, fake news and social names from the extensions, and ordinary names
    for name in ["pornhub.com", "infowars.com", "facebook.com", "nixos.org", "wikipedia.org"]:
        answer = server.succeed(f"dig +short {name}").strip()
        assert answer == "${upstream}", f"{name} does not resolve: {answer!r}"
  '';
}
