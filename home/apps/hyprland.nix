{ pkgs, lib, config, ... }:

let
  # Plasma stays the default session, so nothing here may leak into it.
  enabled = pkgs.stdenv.hostPlatform.isLinux && config.my.hyprland.enable;

  # Plasma autostart apps that should not start in Hyprland; UWSM runs XDG autostart
  plasmaOnly = [
    "app-org.kde.yakuake@autostart.service"
    "app-Flameshot@autostart.service"
    "app-syncthingtray@autostart.service"
    "app-clockify@autostart.service"
    "app-org.telegram.desktop@autostart.service"
    "app-org.kde.kgpg@autostart.service"
    "app-org.fkoehler.KTailctl@autostart.service"
    "app-io.narl.proton\\x2ddrive\\x2dlinux\\x2dtray@autostart.service"
  ];

  # Flameshot has to use grim outside Plasma, but the setting lives in the
  # flameshot.ini that Plasma shares. A system-scope file found through
  # XDG_CONFIG_DIRS supplies it for Hyprland only.
  flameshot-hyprland = pkgs.writeShellScriptBin "flameshot-hyprland" ''
    export XDG_CONFIG_DIRS=${pkgs.writeTextDir "flameshot/flameshot.ini" ''
      [General]
      useGrimAdapter=true
    ''}:''${XDG_CONFIG_DIRS:-/etc/xdg}
    exec flameshot "$@"
  '';

  # Tray apps started before the bar's tray (the host) exists get no icon. kded6's
  # watcher comes up before the bar, so wait for the host, not only the watcher.
  wait-for-tray = pkgs.writeShellScript "wait-for-tray" ''
    for _ in $(seq 50); do
      [ "$(busctl --user get-property org.kde.StatusNotifierWatcher /StatusNotifierWatcher \
        org.kde.StatusNotifierWatcher IsStatusNotifierHostRegistered 2>/dev/null)" = "b true" ] && break
      sleep 0.2
    done
    exec "$@"
  '';

  # Drives are mounted on request only; the ignore rule hides the loop image
  # NixOS mounts /etc metadata from
  udiskie-config = pkgs.writeText "udiskie.json" (builtins.toJSON {
    program_options = {
      automount = false;
      tray = true;
      appindicator = true;
      file_manager = "uwsm app -- dolphin";
    };
    device_config = [
      { loop_file = "/nix/store/*"; ignore = true; }
    ];
  });

  # Clockify always shows its window at start and has no start-hidden option, but
  # closing the window only hides it to the tray; do that once the window appears
  clockify-hidden = pkgs.writeShellScript "clockify-hidden" ''
    PATH=${lib.makeBinPath [ pkgs.jq ]}:$PATH
    clockify --no-sandbox &
    for _ in $(seq 150); do
      addr=$(hyprctl clients -j | jq -r '.[] | select(.class | ascii_downcase == "clockify") | .address' | head -n 1)
      if [ -n "$addr" ]; then
        hyprctl dispatch "hl.dsp.window.close({ window = \"address:$addr\" })"
        break
      fi
      sleep 0.2
    done
    wait
  '';

  # wlogout leaves a button's key binding uninitialised when it has none, and
  # still compares it with every key press: zero it and never match zero
  wlogout = pkgs.wlogout.overrideAttrs (old: {
    postPatch = (old.postPatch or "") + ''
      substituteInPlace main.c \
        --replace-fail "buttons = malloc(sizeof(button) * default_size);" \
          "buttons = calloc(default_size, sizeof(button));" \
        --replace-fail "if (buttons[i].bind == event->keyval)" \
          "if (buttons[i].bind && buttons[i].bind == event->keyval)"
    '';
  });

  # Power menu on Super+M and the bar's power button. The layout flags exist
  # only on the command line
  power-menu = pkgs.writeShellScriptBin "power-menu" ''
    pidof wlogout >/dev/null || exec ${wlogout}/bin/wlogout --buttons-per-row 4 \
      --margin-top 400 --margin-bottom 400 --column-spacing 20
  '';

  # The portal can start before the compositor's environment is imported and
  # then launches apps without WAYLAND_DISPLAY; restart it with that environment
  restartPortal = "systemctl --user import-environment WAYLAND_DISPLAY DISPLAY"
    + " && systemctl --user restart xdg-desktop-portal.service";
in
{
  config = lib.mkIf enabled {
    wayland.windowManager.hyprland = {
      enable = true;

      # Hyprland itself and its portal come from the NixOS module (UWSM session)
      package = null;
      portalPackage = null;
      systemd.enable = false;

      # hyprlang is deprecated since Hyprland 0.55
      configType = "lua";

      extraConfig = ''
        -- Any monitor: highest refresh rate it offers, placed automatically
        hl.monitor({
            output   = "",
            mode     = "highrr",
            position = "auto",
            scale    = 1,
        })

        -- Run apps as UWSM-managed scopes
        local function run(cmd)
            return hl.dsp.exec_cmd("uwsm app -- " .. cmd)
        end

        local mainMod = "SUPER"

        hl.config({
            general = {
                gaps_in     = 5,
                gaps_out    = 10,
                border_size = 2,
                layout      = "dwindle",
            },

            decoration = {
                rounding = 8,
            },

            dwindle = {
                preserve_split = true,
            },

            misc = {
                disable_hyprland_logo   = true,
                force_default_wallpaper = 0,
                -- Apps started with the session open their windows where you are
                initial_workspace_tracking = 0,
                -- Opening a link in a running app (browser, mail) switches to its workspace
                focus_on_activate = true,
            },

            -- Mirrors the Plasma keyboard setup (kxkbrc); Super+Space toggles the layout (bound below);
            -- the lock screen's layout label (hyprland-shell.nix) lists the same layouts
            input = {
                kb_layout     = "us,rs",
                kb_variant    = ",yz",
                kb_model      = "pc104",
                kb_options    = "eurosign:e,compose:caps,lv3:ralt_switch",
                follow_mouse  = 1,
                accel_profile = "flat",
                sensitivity   = 0,
                numlock_by_default = true,
            },
        })

        -- Programs
        hl.bind(mainMod .. " + Return", run("ghostty"))
        hl.bind(mainMod .. " + D",      hl.dsp.exec_cmd("vicinae toggle")) -- its server launches apps through UWSM
        hl.bind(mainMod .. " + E",      run("dolphin"))
        hl.bind(mainMod .. " + R",      run("rtmapp")) -- todo list (Rusty Todo.txt Manager)
        hl.bind(mainMod .. " + S",      run("flatpak run com.simplenote.Simplenote")) -- single instance: focuses a running window

        -- Keyboard layout (us / rs). A Hyprland bind swallows the key press; the
        -- xkb option grp:win_space_toggle let terminal apps see Super+Space as a space
        hl.bind(mainMod .. " + space", hl.dsp.exec_cmd("hyprctl switchxkblayout all next"), { locked = true })

        -- Windows
        hl.bind(mainMod .. " + Q", hl.dsp.window.close())
        hl.bind(mainMod .. " + V", hl.dsp.window.float({ action = "toggle" }))
        hl.bind(mainMod .. " + T", hl.dsp.layout("togglesplit"))
        hl.bind(mainMod .. " + M", hl.dsp.exec_cmd("power-menu"))

        -- Focus with arrows (Super+L is the lock screen)
        for key, dir in pairs({ left = "left", right = "right", up = "up", down = "down" }) do
            hl.bind(mainMod .. " + " .. key, hl.dsp.focus({ direction = dir }))
        end

        -- Workspaces: Super+[0-9] to switch, Super+Shift+[0-9] to move the window
        for i = 1, 10 do
            local key = i % 10
            hl.bind(mainMod .. " + " .. key,         hl.dsp.focus({ workspace = i }))
            hl.bind(mainMod .. " + SHIFT + " .. key, hl.dsp.window.move({ workspace = i }))
        end
        hl.bind(mainMod .. " + mouse_down", hl.dsp.focus({ workspace = "e+1" }))
        hl.bind(mainMod .. " + mouse_up",   hl.dsp.focus({ workspace = "e-1" }))

        -- Move/resize with the mouse
        hl.bind(mainMod .. " + mouse:272", hl.dsp.window.drag(),   { mouse = true })
        hl.bind(mainMod .. " + mouse:273", hl.dsp.window.resize(), { mouse = true })

        -- Volume and media keys; SwayOSD does the action and shows it (volume capped at 100 %)
        hl.bind("XF86AudioRaiseVolume", hl.dsp.exec_cmd("swayosd-client --output-volume raise"),           { locked = true, repeating = true })
        hl.bind("XF86AudioLowerVolume", hl.dsp.exec_cmd("swayosd-client --output-volume lower"),           { locked = true, repeating = true })
        hl.bind("XF86AudioMute",        hl.dsp.exec_cmd("swayosd-client --output-volume mute-toggle"),     { locked = true })
        hl.bind("XF86AudioMicMute",     hl.dsp.exec_cmd("swayosd-client --input-volume mute-toggle"),      { locked = true })
        hl.bind("XF86AudioNext",        hl.dsp.exec_cmd("swayosd-client --playerctl next"),                { locked = true })
        hl.bind("XF86AudioPrev",        hl.dsp.exec_cmd("swayosd-client --playerctl prev"),                { locked = true })
        hl.bind("XF86AudioPlay",        hl.dsp.exec_cmd("swayosd-client --playerctl play-pause"),          { locked = true })
        hl.bind("XF86AudioPause",       hl.dsp.exec_cmd("swayosd-client --playerctl play-pause"),          { locked = true })

        -- Num Lock state: on release, because the LED changes on press;
        -- non-consuming, so the key still toggles Num Lock; ignoring mods,
        -- because the key flips its own modifier (Mod2) between press and release
        hl.bind("Num_Lock", hl.dsp.exec_cmd("swayosd-client --num-lock"), { locked = true, release = true, non_consuming = true, ignore_mods = true })

        -- Ignore maximize requests from apps
        hl.window_rule({
            name  = "suppress-maximize-events",
            match = { class = ".*" },

            suppress_event = "maximize",
        })

        -- Electron menus carry a transparent margin that blur turns into a smear;
        -- add the class of any other app that shows it
        for _, class in ipairs({ "[Ss]implenote" }) do
            hl.window_rule({
                name  = "no-blur-" .. class,
                match = { class = class },

                no_blur = true,
            })
        end

        -- Picture-in-Picture (Firefox, Zen, Chromium): a floating window, so it stays
        -- above the tiled ones (tiled, it would take half of the workspace). Floating
        -- windows open centred, and it gets the focus so that play and pause work. No
        -- size is set: the browser opens it at the size it remembers, and
        -- Super+right-drag resizes it.
        hl.window_rule({
            name  = "picture-in-picture",
            match = { title = "^Picture-in-Picture$" },

            float             = true,
            keep_aspect_ratio = true,
        })

        -- Zoom opens helper windows when sharing (share toolbar, video window,
        -- annotation layer, short-lived popups). Tiled, they steal the layout and
        -- the focus and leave the meeting unusable: float them, and keep the pure
        -- overlays from taking focus when they appear.
        hl.window_rule({
            name  = "zoom-helpers-float",
            match = {
                class = "zoom",
                title = "^(as_toolbar|as_preview|annotate_toolbar|zoom_linux_float_video_window|zoom|Leave meeting panel)$",
            },

            float = true,
        })

        hl.window_rule({
            name  = "zoom-overlays-no-focus",
            match = {
                class = "zoom",
                title = "^(annotate_toolbar|zoom_linux_float_video_window|zoom)$",
            },

            no_initial_focus = true,
        })

        -- Modal dialogs (print, ...) would otherwise open in the top-left corner;
        -- menus are floating windows too, so floating alone is too broad
        hl.window_rule({
            name  = "center-modal",
            match = { modal = true },

            center = true,
        })

        hl.bind(mainMod .. " + F", hl.dsp.window.fullscreen({ action = "toggle" }))
        for key, dir in pairs({ left = "left", right = "right", up = "up", down = "down" }) do
            hl.bind(mainMod .. " + SHIFT + " .. key, hl.dsp.window.move({ direction = dir }))
        end

        hl.on("hyprland.start", function()
            hl.exec_cmd("${restartPortal}")
            -- Plasma opens the wallet at login; elsewhere nothing connects PAM to KWallet
            hl.exec_cmd("uwsm app -- ${pkgs.kdePackages.kwallet-pam}/libexec/pam_kwallet_init")
            -- Tray apps (Plasma starts them through autostart or has a plasmoid)
            hl.exec_cmd("uwsm app -- ${wait-for-tray} kdeconnect-indicator")
            hl.exec_cmd("uwsm app -- ${wait-for-tray} flameshot-hyprland")
            hl.exec_cmd("uwsm app -- ${wait-for-tray} syncthingtray")
            hl.exec_cmd("uwsm app -- ${wait-for-tray} ${clockify-hidden}")
            hl.exec_cmd("uwsm app -- ${wait-for-tray} Telegram -autostart")
            hl.exec_cmd("uwsm app -- ${wait-for-tray} kgpg")
            hl.exec_cmd("uwsm app -- ${wait-for-tray} ktailctl")
            hl.exec_cmd("uwsm app -- ${wait-for-tray} pdfs-tray")
            -- Not Home Manager's services.udiskie: its unit would also start in Plasma
            hl.exec_cmd("uwsm app -- ${wait-for-tray} ${pkgs.udiskie}/bin/udiskie --config=${udiskie-config}")
            -- No autostart entry exists for these two (the XDG autostart does not cover them)
            hl.exec_cmd("uwsm app -- ${wait-for-tray} megasync")
            hl.exec_cmd("uwsm app -- ${wait-for-tray} onedrivegui")
        end)
      '';
    };

    xdg.configFile = {
      # Sourced by UWSM for Hyprland sessions only. KDE apps get the Plasma style and
      # the Plasma application menu (Dolphin's "Open with", default apps). QtKeychain
      # (KMail, Akonadi) picks KWallet over the secret service only in a KDE session.
      "uwsm/env-hyprland".text = ''
        export QT_QPA_PLATFORMTHEME=kde
        export XDG_MENU_PREFIX=plasma-
        export KDE_FULL_SESSION=true
        export KDE_SESSION_VERSION=6
      '';
    } // lib.listToAttrs (map
      (unit: {
        name = "systemd/user/${unit}.d/plasma-only.conf";
        value.text = ''
          [Unit]
          ConditionEnvironment=XDG_CURRENT_DESKTOP=KDE
        '';
      })
      plasmaOnly);

    programs.ghostty = {
      enable = true;
      settings = {
        font-family = "FiraCode Nerd Font";
        scrollbar = "never";
        working-directory = "home";
        # Install Ghostty's terminfo on SSH hosts that lack it; fall back to xterm-256color where that fails
        shell-integration-features = "ssh-terminfo,ssh-env";
      };
    };

    programs.fuzzel = {
      enable = true;
      settings.main.launch-prefix = "uwsm app --";
    };

    programs.vicinae = {
      enable = true;
      package = pkgs.unstable.vicinae; # 26.05 has 0.23
      systemd = {
        enable = true;
        inherit (config.wayland.systemd) target;
      };
      settings = {
        tray.enabled = false;
        # Same theme whatever the system appearance
        theme = {
          dark.name = "sweet-mars";
          light.name = "sweet-mars";
        };
        # Vicinae detects UWSM itself; set it so launching does not depend on that
        providers.applications.preferences.launchPrefix = "uwsm app --";
        # Pasting needs /dev/uinput, which the user cannot open; Vicinae copies instead
        input_server.enabled = false;
      };
      # Colours of the Plasma scheme in use (Sweet-Mars), like fuzzel's
      themes.sweet-mars = {
        meta = {
          name = "Sweet Mars";
          description = "Colours of the Sweet-Mars Plasma scheme";
          variant = "dark";
          inherits = "vicinae-dark";
        };
        colors = {
          core = {
            background = "#1c2124";
            secondary_background = "#161a1c";
            foreground = "#d3dae3";
            border = "#353945";
            accent = "#f67e7d";
            accent_foreground = "#161a1c";
          };
          text.muted = "#7c818c";
          list.item.selection = {
            background = "#353945";
            secondary_background = "#353945";
          };
        };
      };
    };

    # Lock is first, so a stray Enter on the focused button only locks. Reboot and
    # Shut down have no key: they need a click, or the arrows and Enter.
    # Escape or a click outside the buttons closes it.
    programs.wlogout = {
      enable = true;
      package = wlogout;
      layout = [
        { label = "lock"; action = "loginctl lock-session"; text = "Lock (l)"; keybind = "l"; }
        { label = "logout"; action = "uwsm stop"; text = "Log out (e)"; keybind = "e"; }
        { label = "reboot"; action = "systemctl reboot"; text = "Reboot"; }
        { label = "shutdown"; action = "systemctl poweroff"; text = "Shut down"; }
      ];
      # Colours of the Plasma scheme in use (Sweet-Mars)
      style = ''
        * {
          background-image: none;
          box-shadow: none;
        }

        window {
          background-color: rgba(22, 26, 28, 0.85);
        }

        button {
          font-family: "M+2 Nerd Font", sans-serif;
          font-size: 18px;
          color: #d3dae3;
          background-color: #1c2124;
          border: 1px solid #353945;
          border-radius: 8px;
          background-repeat: no-repeat;
          background-position: center;
          background-size: 25%;
        }

        button:focus,
        button:hover {
          color: #f67e7d;
          background-color: #353945;
          border-color: #f67e7d;
          outline-style: none;
        }

        ${lib.concatMapStrings (name: ''
          #${name} {
            background-image: image(url("${wlogout}/share/wlogout/icons/${name}.png"));
          }
        '') [ "lock" "logout" "reboot" "shutdown" ]}
      '';
    };

    home.packages = with pkgs; [
      flameshot-hyprland
      grim
      playerctl
      power-menu
    ];
  };
}
