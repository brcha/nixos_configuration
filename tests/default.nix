# Evaluation tests, run by `nix flake check` (`just check`). Only the bare host
# and the everything-on case evaluate a whole system; every other case reads
# option values, which is fast.
{ lib, config, flakeArgs, buildSystem, platformModules, ... }:

let
  me = config.people.me;
  hosts = import ./lib.nix { inherit buildSystem; };
  inherit (hosts) bare withHome bareWith withHomeWith;

  # Messages of the assertions that fail
  failing = config: map (a: a.message) (lib.filter (a: !a.assertion) config.assertions);
  guiMessages = config: lib.filter (lib.hasSuffix "requires my.gui.enable") (failing config);

  tests = {
    testBareHostEvaluates = {
      expr = lib.hasSuffix ".drv" bare.config.system.build.toplevel.drvPath;
      expected = true;
    };

    # Names the switches that are on, so a failure says which one
    testSwitchesAreOffByDefault = {
      expr = lib.attrNames (lib.filterAttrs (_: on: on) (with bare.config.my; {
        "gui.enable" = gui.enable;
        "gui.fonts" = gui.fonts;
        "gui.sshAgent" = gui.sshAgent;
        "kde.enable" = kde.enable;
        "hyprland.enable" = hyprland.enable;
        "hardware.sound.enable" = hardware.sound.enable;
        "hardware.printing.enable" = hardware.printing.enable;
        "hardware.razer.enable" = hardware.razer.enable;
        "virtualisation.docker" = virtualisation.docker;
        "virtualisation.virtualbox" = virtualisation.virtualbox;
        "dev.cpp" = dev.cpp;
        "apps.firefox" = apps.firefox;
      } // lib.mapAttrs' (name: s: lib.nameValuePair "servers.${name}.enable" s.enable) servers));
      expected = [ ];
    };

    # Modules no host uses must keep evaluating; one evaluation with everything on
    testEverythingEvaluates = {
      expr = lib.hasSuffix ".drv"
        (withHomeWith [{
          my = {
            servers = lib.mapAttrs (_: _: { enable = true; }) bare.config.my.servers;
            gui.enable = true;
            kde.enable = true;
            hyprland.enable = true;
            hardware = {
              sound.enable = true;
              printing.enable = true;
              razer.enable = true;
            };
            virtualisation = {
              enable = true;
              virtualbox = true;
            };
            dev.enable = true;
            apps.enable = true;
          };
        }]).system.build.toplevel.drvPath;
      expected = true;
    };

    # System defaults apply everywhere, ZFS maintenance only with ZFS, and a machine can override
    testSystemDefaults = {
      expr = [
        bare.config.zramSwap.memoryPercent
        bare.config.services.zfs.autoScrub.enable
        (bareWith [{ zramSwap.memoryPercent = 50; }]).zramSwap.memoryPercent
        bare.config.time.timeZone
        (bareWith [{ time.timeZone = "UTC"; }]).time.timeZone
      ];
      expected = [ 25 false 50 "Europe/Belgrade" "UTC" ];
    };

    testGroupTurnsOnItsChildren = {
      expr = with (bareWith [{ my.dev.enable = true; my.dev.haskell = false; }]).my.dev; [ cpp rust haskell ];
      expected = [ true true false ];
    };

    testChildWorksWithTheGroupOff = {
      expr = with (bareWith [{ my.apps.gaming = true; }]).my.apps; [ enable gaming firefox ];
      expected = [ false true false ];
    };

    # SmartDNS answers every name; only the tailnet goes to MagicDNS
    testTailscaleDns = {
      expr = with (bareWith [{ my.servers.tailscale.enable = true; }]); [
        networking.nameservers
        services.resolved.settings.Resolve.Domains
        services.resolved.dnsDelegates.tailnet.Delegate
        (lib.elem "--accept-dns=false" services.tailscale.extraSetFlags)
        services.smartdns.settings.nameserver
      ];
      expected = [
        [ "127.0.0.1" ]
        [ "~." ]
        { DNS = "100.100.100.100"; Domains = "polecat-grue.ts.net"; }
        true
        [ "/polecat-grue.ts.net/tailnet" ]
      ];
    };

    # SmartDNS loads the dashboard itself; it listens on loopback and is published as smartdns.home
    testSmartdnsUi = {
      expr = with (bareWith [{ my.servers.smartdns-ui.enable = true; }]); [
        (map (lib.hasSuffix "/lib/libsmartdns_ui.so") services.smartdns.settings.plugin)
        services.smartdns.settings."smartdns-ui.ip"
        services.smartdns.settings.conf-file
        services.nginx.virtualHosts."smartdns.home".locations."/".proxyPass
        (lib.elem "smartdns.home" networking.hosts."127.0.0.1")
      ];
      expected = [
        [ true ]
        [ "http://127.0.0.1:6080" ]
        [ "/run/secrets/rendered/smartdns-ui.conf" ]
        "http://127.0.0.1:6080"
        true
      ];
    };

    # The block list and the dashboard's password file are both included
    testSmartdnsAdblock = {
      expr =
        let
          files = (bareWith [{
            my.servers.smartdns-adblock.enable = true;
            my.servers.smartdns-ui.enable = true;
          }]).services.smartdns.settings.conf-file;
        in
        [
          (lib.length files)
          (lib.any (lib.hasSuffix "-smartdns-adblock.conf") files)
          (lib.elem "/run/secrets/rendered/smartdns-ui.conf" files)
        ];
      expected = [ 2 true true ];
    };

    testGuiGroup = {
      expr = with (bareWith [{ my.gui.enable = true; }]).my.gui; [ flatpak fonts sshAgent torrents ];
      expected = [ true true true true ];
    };

    # gcr 3, not gcr_4, ships the passphrase prompter gcr-ssh-agent uses
    testGuiSshAgent =
      let
        on = bareWith [{ my.gui.enable = true; }];
        off = bareWith [{ my.gui.enable = true; my.gui.sshAgent = false; }];
        hasGcr3 = config: lib.any (p: (p.pname or "") == "gcr" && lib.versionOlder p.version "4") config.services.dbus.packages;
      in
      {
        expr = [ on.services.gnome.gcr-ssh-agent.enable (hasGcr3 on) off.services.gnome.gcr-ssh-agent.enable ];
        expected = [ true true false ];
      };

    testVirtualisationGroupLeavesVirtualboxOff =
      let config = bareWith [{ my.virtualisation.enable = true; }];
      in {
        expr = [
          config.virtualisation.docker.enable
          config.virtualisation.vmware.host.enable
          config.virtualisation.virtualbox.host.enable
        ];
        expected = [ true true false ];
      };

    # Quickshell serves notifications in the Hyprland session only: no daemon may
    # sit in the profile, where its D-Bus activation file could take the
    # notification bus in Plasma
    testHyprlandNotificationsStayOutOfPlasma =
      let
        home = (withHomeWith [{ my.hyprland.enable = true; my.gui.enable = true; }]).home-manager.users.${me};
        installed = name: lib.any (p: (p.pname or "") == name) home.home.packages;
      in
      {
        expr = [ (installed "SwayNotificationCenter") (installed "mako") home.systemd.user.services.quickshell.Install.WantedBy ];
        expected = [ false false [ "wayland-session@hyprland.desktop.target" ] ];
      };

    # The wallpaper units must start only in the Hyprland session
    testHyprlandWallpaperStaysOutOfPlasma =
      let
        home = (withHomeWith [{ my.hyprland.enable = true; my.gui.enable = true; }]).home-manager.users.${me};
        wantedBy = unit: unit.Install.WantedBy;
      in
      {
        expr = map wantedBy [ home.systemd.user.services.hyprpaper home.systemd.user.services.bing-wallpaper home.systemd.user.timers.bing-wallpaper ];
        expected = lib.replicate 3 [ "wayland-session@hyprland.desktop.target" ];
      };

    # The weather units must start only in the Hyprland session
    testHyprlandWeatherStaysOutOfPlasma =
      let
        home = (withHomeWith [{ my.hyprland.enable = true; my.gui.enable = true; }]).home-manager.users.${me};
      in
      {
        expr = map (unit: unit.Install.WantedBy) [ home.systemd.user.services.weather home.systemd.user.timers.weather ];
        expected = lib.replicate 2 [ "wayland-session@hyprland.desktop.target" ];
      };

    # The on-screen indicator must start only in the Hyprland session
    testHyprlandOsdStaysOutOfPlasma = {
      expr = (withHomeWith [{ my.hyprland.enable = true; my.gui.enable = true; }]).home-manager.users.${me}.systemd.user.services.swayosd.Install.WantedBy;
      expected = [ "wayland-session@hyprland.desktop.target" ];
    };

    # The launcher server must start only in the Hyprland session
    testHyprlandLauncherStaysOutOfPlasma = {
      expr = (withHomeWith [{ my.hyprland.enable = true; my.gui.enable = true; }]).home-manager.users.${me}.systemd.user.services.vicinae.Install.WantedBy;
      expected = [ "wayland-session@hyprland.desktop.target" ];
    };

    testSwitchesReachHomeManager =
      let
        config = withHomeWith [{ my.dev.cpp = true; my.hyprland.enable = true; my.gui.enable = true; }];
        home = config.home-manager.users.${me}.my;
      in
      {
        expr = [ home.dev.cpp home.dev.rust home.hyprland.enable home.kde.enable home.platform ];
        expected = [ true false true false { os = "linux"; osManaged = true; homeManaged = true; } ];
      };

    # buildSystem adds the user's home-manager setup only with homeManaged
    testHomeManagedAddsHomeManager = {
      expr = [ (bare.options ? home-manager) (withHome.options ? home-manager) ];
      expected = [ false true ];
    };

    testPlatformDefaults = {
      expr = with platformHomes; [
        (with darwin.config.my; [ dev.enable apps.enable tools.tex ])
        (with wsl.config.my; [ dev.enable apps.enable tools.hardware ])
      ];
      expected = [ [ true true false ] [ true false false ] ];
    };

    # The nix-darwin system gets the Darwin defaults and the user's home under /Users
    testDarwinSystem =
      let
        config = platformSystems.darwin.config;
        home = config.home-manager.users.${me};
      in
      {
        expr = [ config.my.platform.os config.programs.zsh.enableAutosuggestions home.home.homeDirectory home.my.apps.enable home.my.tools.tex ];
        expected = [ "darwin" true "/Users/${me}" true false ];
      };

    # The NixOS-WSL system gets the WSL defaults and none of the bare-metal NixOS modules
    testWslSystem =
      let
        config = platformSystems.wsl.config;
        home = config.home-manager.users.${me};
      in
      {
        expr = [ config.my.platform.os config.wsl.defaultUser home.my.apps.enable home.my.tools.hardware config.services.smartdns.enable config.zramSwap.enable ];
        expected = [ "wsl" me false false false false ];
      };

    # The system decrypts with the SSH host key only; its file follows the host name,
    # the home file the user name
    testSops = {
      expr = [
        bare.config.sops.age.keyFile
        bare.config.sops.age.sshKeyPaths
        (lib.hasSuffix "/secrets/users/${me}.yaml" withHome.config.home-manager.users.${me}.sops.defaultSopsFile)
        (lib.hasSuffix "/secrets/hosts/wuwei.yaml" config.flake.nixosConfigurations.wuwei.config.sops.defaultSopsFile)
      ];
      expected = [ null [ "/etc/ssh/ssh_host_ed25519_key" ] true true ];
    };

    # The tracker credentials and their variables exist only behind their switch
    testTrackers =
      let
        present = config:
          let home = config.home-manager.users.${me}; in
          map (name: home.home.sessionVariables ? ${name}) [ "JIRA_SITE" "JIRA_EMAIL" "JIRA_API_TOKEN" "YOUTRACK_URL" "YOUTRACK_TOKEN" ]
          ++ map (name: home.sops.secrets ? ${name}) [ "jira-site" "jira-email" "jira-api-token" "youtrack-url" "youtrack-token" ];
      in
      {
        expr = [ (present (withHomeWith [{ my.dev.trackers = true; }])) (present withHome.config) ];
        expected = [ (lib.replicate 10 true) (lib.replicate 10 false) ];
      };

    # The cloud storage switch enables the Proton Drive unit and trusts its cache
    testProtonDrive =
      let
        config = withHomeWith [{ my.apps.cloud-storage = true; }];
        cached = c: lib.elem "https://proton-drive-linux.cachix.org" c.nix.settings.substituters;
      in
      {
        expr = [
          (config.home-manager.users.${me}.xdg.configFile ? "systemd/user/graphical-session.target.wants/proton-drive.service")
          (cached config)
          (cached bare.config)
        ];
        expected = [ true true false ];
      };

    # The NixOS Razer switch reaches home-manager and starts the colour unit at login
    testRazerColoursUnit = {
      expr = (withHomeWith [{ my.hardware.razer.enable = true; }]).home-manager.users.${me}.systemd.user.services.blackwidow-colours.Install.WantedBy;
      expected = [ "default.target" ];
    };

    # The Razer switch sets the OpenRazer group again when a Razer driver binds
    testRazerGroupOnBind =
      let
        hasRule = config: lib.all (s: lib.hasInfix s config.services.udev.extraRules) [ ''ACTION=="bind"'' ''DRIVER=="razerkbd|'' ];
      in
      {
        expr = [ (hasRule (bareWith [{ my.hardware.razer.enable = true; }])) (hasRule bare.config) ];
        expected = [ true false ];
      };

    # Hardware tools are on by default and reach home-manager; WSL turns them off
    testHardwareToolsSwitch =
      let
        hasSmartctl = config: lib.any (p: (p.pname or "") == "smartmontools")
          config.home-manager.users.${me}.home.packages;
      in
      {
        expr = [
          (hasSmartctl (withHomeWith [ ]))
          (hasSmartctl (withHomeWith [{ my.tools.hardware = false; }]))
        ];
        expected = [ true false ];
      };

    # TeX is on by default and the NixOS switch reaches home-manager
    testTexSwitch =
      let
        hasRubber = config: lib.any (p: (p.pname or "") == "rubber")
          config.home-manager.users.${me}.home.packages;
      in
      {
        expr = [
          (hasRubber (withHomeWith [ ]))
          (hasRubber (withHomeWith [{ my.tools.tex = false; }]))
        ];
        expected = [ true false ];
      };

    testDesktopsRequireGui = {
      expr = guiMessages (bareWith [{ my.hyprland.enable = true; my.kde.enable = true; }]);
      expected = [ "my.hyprland.enable requires my.gui.enable" "my.kde.enable requires my.gui.enable" ];
    };

    testDesktopsWithGuiPass = {
      expr = guiMessages (bareWith [{ my.hyprland.enable = true; my.kde.enable = true; my.gui.enable = true; }]);
      expected = [ ];
    };

    # KWallet's ksecretd is the only Secret Service provider, in both desktops
    testOneSecretService =
      let config = bareWith [{ my.hyprland.enable = true; my.kde.enable = true; my.gui.enable = true; }];
      in {
        expr = [
          config.services.gnome.gnome-keyring.enable
          config.security.pam.services.login.enableGnomeKeyring
          config.services.gnome.gcr-ssh-agent.enable
          config.xdg.portal.config.hyprland."org.freedesktop.impl.portal.Secret"
        ];
        expected = [ false false true "kwallet" ];
      };
  };

  failures = lib.runTests tests;

  platforms = import ./platforms.nix { inherit buildSystem; };
  platformHomes = platforms.homes;
  platformSystems = platforms.systems;
in
{
  perSystem = { pkgs, ... }:
    let
      # Evaluation only: the text forces each home's activation package to evaluate
      platformChecks = lib.mapAttrs
        (name: home: pkgs.writeText "${name}-evaluates"
          (builtins.unsafeDiscardStringContext home.activationPackage.drvPath))
        platformHomes
      // {
        darwin-system = pkgs.writeText "darwin-system-evaluates"
          (builtins.unsafeDiscardStringContext platformSystems.darwin.config.system.build.toplevel.drvPath);
        wsl-system = pkgs.writeText "wsl-system-evaluates"
          (builtins.unsafeDiscardStringContext platformSystems.wsl.config.system.build.toplevel.drvPath);
      };
      vmArgs = { inherit pkgs me flakeArgs platformModules; };
      vmTests = {
        ssh-firewall = import ./vm-ssh-firewall.nix vmArgs;
        smartdns-adblock = import ./vm-smartdns-adblock.nix vmArgs;
      };
    in
    {
      # Slow (builds VMs), so not under checks; `just vmtest` builds `all`
      legacyPackages.vmTests = vmTests // { all = pkgs.linkFarm "vm-tests" vmTests; };
      # Activation packages of the Darwin and WSL homes; CI builds the WSL one
      legacyPackages.platformHomes = lib.mapAttrs (_: home: home.activationPackage) platformHomes;
      # The nix-darwin and NixOS-WSL systems; CI builds the nix-darwin one on a macOS runner
      legacyPackages.platformSystems = lib.mapAttrs (_: system: system.config.system.build.toplevel) platformSystems;
      # A quick local check of the homes and the systems, run with `just platformcheck`
      legacyPackages.platformChecks = platformChecks;

      # The Darwin configurations can only be evaluated here (CI builds the system on a
      # macOS runner); the WSL home is built for real, the NixOS-WSL system evaluated
      checks.darwin-home = platformChecks.darwin;
      checks.darwin-system = platformChecks.darwin-system;
      checks.wsl-home = platformHomes.wsl.activationPackage;
      checks.wsl-system = platformChecks.wsl-system;

      # The bar's weather filter on a saved wttr.in response, by day and by night
      checks.weather = pkgs.runCommand "weather" { nativeBuildInputs = [ pkgs.jq ]; } ''
        run() { jq -c --arg now "$1" --arg city Test -f ${../home/apps/weather.jq} ${./fixtures/wttr-j1.json}; }
        run 12:00 | jq -e '(.bar.text == "󰖕 6°") and (.days | length == 3) and (.days[1].glyph == "󰖗") and (.days[0].rain == 27)'
        run 23:00 | jq -e '.bar.text == "󰼱 6°"'
        touch $out
      '';

      # The update script's verdict on saved CI job data
      checks.ci-verdict = pkgs.runCommand "ci-verdict" { nativeBuildInputs = [ pkgs.jq ]; } ''
        expect() {
          jq --arg case "$1" '.[$case]' ${./fixtures/ci-jobs.json} | jq -r -f ${../scripts/ci-verdict.jq} > actual
          printf "$2" | diff - actual
        }
        expect never-started 'rerun\t162405355353\tplatform-macos\n'
        expect failed 'fail\tplatform-macos\n'
        expect timed-out 'fail\tplatform-macos\n'
        expect mixed 'fail\tflake-check\n'
        expect cancelled-while-queued 'fail\tflake-check\nfail\tplatform-macos\n'
        expect pending 'pending\n'
        expect passed '''
        touch $out
      '';

      # Every palette template still renders with the packaged matugen
      checks.palette =
        let
          templates = lib.attrNames (builtins.readDir ../home/apps/matugen);
          config = (pkgs.formats.toml { }).generate "matugen.toml" {
            config = { };
            templates = lib.listToAttrs (map
              (name: lib.nameValuePair (lib.replaceStrings [ "." ] [ "-" ] name) {
                input_path = "${../home/apps/matugen}/${name}";
                output_path = "out/${name}";
              })
              templates);
          };
        in
        pkgs.runCommand "palette" { nativeBuildInputs = [ pkgs.matugen pkgs.jq ]; } ''
          # matugen resolves a relative output path against the configuration's directory
          cp ${config} config.toml
          matugen color hex '#82b42b' -c config.toml -m dark -t scheme-tonal-spot
          jq -e 'length == 8 and all(.[]; test("^#[0-9a-f]{6}$"))' out/quickshell.json
          for name in ${toString templates}; do
            # `! cmd` would not stop the script under set -e
            [ -s "out/$name" ]
            if grep -F '{{' "out/$name"; then exit 1; fi
          done
          touch $out
        '';

      # The keyboard colour script against a fake sysfs: overrides, no keyboard, bad input
      checks.blackwidow-colours = pkgs.runCommand "blackwidow-colours"
        { nativeBuildInputs = [ (pkgs.callPackage ../home/tools/blackwidow-colours.nix { }) pkgs.xxd ]; } ''
        dev=sysfs/0003:1532:0241.0001
        mkdir -p $dev empty
        touch $dev/matrix_custom_frame $dev/matrix_effect_custom
        BLACKWIDOW_SYSFS=sysfs blackwidow-colours fKeys=FF0000
        [ "$(cat $dev/matrix_effect_custom)" = 1 ]
        # Only the last row is left, with 22 colours
        [ "$(stat -c %s $dev/matrix_custom_frame)" = 69 ]
        [ "$(head -c 3 $dev/matrix_custom_frame | xxd -p)" = 050015 ]
        # The first fKeys position in the last row is the third colour
        [ "$(head -c 12 $dev/matrix_custom_frame | tail -c 3 | xxd -p)" = ff0000 ]
        BLACKWIDOW_SYSFS=empty blackwidow-colours
        # `! cmd` would not stop the script under set -e
        if BLACKWIDOW_SYSFS=empty blackwidow-colours bogus=FF0000; then exit 1; fi
        if BLACKWIDOW_SYSFS=empty blackwidow-colours fKeys=red; then exit 1; fi
        touch $out
      '';

      # The package bump script against a stub nix: one bump, one failed bump that is restored
      checks.update-packages = pkgs.runCommand "update-packages" { } ''
        mkdir -p bin tree/scripts tree/packages
        cp ${../scripts/update-packages} tree/scripts/update-packages
        printf 'version = "1";\n# fixture\n' > tree/packages/proton-cal.nix
        cp tree/packages/proton-cal.nix tree/packages/dnswalk.nix
        cp tree/packages/proton-cal.nix tree/packages/cadcraft.nix
        cp tree/packages/proton-cal.nix tree/packages/smartdns-webui.nix
        cp tree/packages/dnswalk.nix dnswalk.orig
        cat > bin/nix <<'EOF'
        #!${pkgs.runtimeShell}
        attr=''${!#}
        name=''${attr%.version}
        name=''${name##*.}
        case $1 in
          # nix eval --raw .#<set>.<name>.version
          eval) sed -n 's/^version = "\(.*\)";/\1/p' packages/$name.nix | tr -d '\n' ;;
          # nix run ... nix-update -- --flake <args> <set>.<name>
          run)
            sed -i 's/^version = ".*";/version = "2";/' packages/$name.nix
            [ "$name" != dnswalk ]
            ;;
        esac
        EOF
        chmod +x bin/nix
        export PATH=$PWD/bin:$PATH

        # Exit status 0 although dnswalk failed; set -e in the build script ends it otherwise
        bash tree/scripts/update-packages > out 2> /dev/null
        grep -qxF 'proton-cal: 1 → 2' out
        grep -qxF 'dnswalk: 1 (bump failed)' out
        cmp tree/packages/dnswalk.nix dnswalk.orig
        grep -qF 'version = "2";' tree/packages/proton-cal.nix

        # The stub now writes the version the file already has
        bash tree/scripts/update-packages > out 2> /dev/null
        grep -qxF 'proton-cal: 2 (unchanged)' out
        touch $out
      '';

      # The version list filter on lines of a real closure comparison, colour escapes included
      checks.version-changes = pkgs.runCommand "version-changes" { } ''
        printf '%b\n' \
          'akonadi: 26.04.3 → 26.08.3, \033[31;1m270.0 KiB\033[0m' \
          'breeze: 6.6.6, 6.6.6-qt5 → 6.8.4, 6.8.4-qt5, \033[32;1m-925.3 KiB\033[0m' \
          'OVMF: 202602 → 202611' \
          'fuse: 2.9.9, 3.17.4 → ∅, \033[32;1m-356.1 KiB\033[0m' \
          'aws-lc: ∅ → 5.14.0, \033[31;1m3.2 MiB\033[0m' \
          'X11: \033[31;1m15.5 MiB\033[0m' \
          'SDL2_image: \033[32;1m-78.7 KiB\033[0m' \
          'chfn.pam: ε → ∅' \
          'appimage-run: ε → 0, 0-fhsenv, 0-fhsenv-profile' \
          'nixos-system-wuwei-brcha: ∅ → 89651c3-26.11.20261203.dd3cfca, \033[31;1m25.0 KiB\033[0m' \
          'nixos-system-wuwei-brcha-f1b1fb3: 26.11.20261203.dd3cfca → ∅, \033[32;1m-25.0 KiB\033[0m' \
          > in
        printf '%s\n' \
          'akonadi: 26.04.3 → 26.08.3' \
          'breeze: 6.6.6, 6.6.6-qt5 → 6.8.4, 6.8.4-qt5' \
          'OVMF: 202602 → 202611' \
          'fuse: 2.9.9, 3.17.4 → ∅' \
          'aws-lc: ∅ → 5.14.0' \
          > expected
        bash ${../scripts/version-changes} < in > out
        diff expected out

        bash ${../scripts/version-changes} < /dev/null > out
        [ ! -s out ]
        touch $out
      '';

      checks.eval =
        if failures == [ ] then
          pkgs.runCommand "eval-tests" { } "touch $out"
        else
          throw "evaluation tests failed:\n${builtins.toJSON failures}";
    };
}
