# AGENTS.md

NixOS and home-manager configuration (a flake). This file and the subpart files list only conventions and constraints; the code shows the rest.

## Subparts

- [`home/AGENTS.md`](home/AGENTS.md) — home-manager layer
- [`home/development/AGENTS.md`](home/development/AGENTS.md) — development tools and Neovim
- [`home/apps/AGENTS.md`](home/apps/AGENTS.md) — GUI applications, Hyprland and Quickshell
- [`home/tools/AGENTS.md`](home/tools/AGENTS.md) — CLI tools and the shell
- [`os/AGENTS.md`](os/AGENTS.md) — system layer (NixOS and nix-darwin)
- [`os/gui/AGENTS.md`](os/gui/AGENTS.md) — NixOS GUI modules
- [`os/servers/AGENTS.md`](os/servers/AGENTS.md) — NixOS service modules
- [`doc/hyprland.md`](doc/hyprland.md) — user documentation: the Hyprland keybindings. Update it whenever a bind changes

## Layers and switches

- `os/` holds modules shared by NixOS and nix-darwin; a platform-only module goes in `os/linux/`, `os/wsl/` or `os/darwin/` (`gui/`, `hardware/`, `servers/` and `virtualisation/` are NixOS-only).
- `os/wsl/` imports the parts of `os/linux/` that work under WSL; a new `os/linux/` module is added there only if it does.
- `os/` and `home/` hold no machine values (paths, interface names, build limits, which switches are on): those go in `machines/<host>/`, set through the standard option.
- Settings a machine may want different are `lib.mkDefault` in the shared module; the machine overrides only what differs.
- Configurations are built with `buildSystem` (`lib/build-system.nix`) from `my.platform`: `osManaged` and `os` pick the builder (NixOS, NixOS-WSL, nix-darwin or a standalone home), it adds the platform's shared modules (`homeManaged` adds `nixosModules.home` or `darwinModules.home`) and passes `flakeArgs`; platform defaults key on `my.platform.os`, never on separate bundles.
- A host is built with `buildSystem "<host>"`, which reads its `my.platform` from `machines/<host>/platform.nix` before evaluating the machine and sets `networking.hostName` to `<host>`; the machine's modules set neither.
- Every optional module is behind a `my.*` switch, off by default; the machine turns it on in `machines/<host>/default.nix`.
- A group child defaults to its group switch (`lib/group.nix`); `my.virtualisation.virtualbox` is the exception and stays off unless set.
- Add a `my.*` option only for a switch or for a value with no standard option.
- An upstream package that nixpkgs lacks comes from upstream's own flake as an input when it ships one, otherwise from `packages/<name>.nix`; either way it enters `pkgs` through `flake.overlays.default`, and modules list it like any other package.
- A `packages/<name>.nix` that a configuration uses is listed in `scripts/update-packages`; one that follows an untagged upstream is versioned `0-unstable-<commit date>` and listed with `--version=branch`.
- `packages/smartdns-ui.nix` builds from `pkgs.smartdns.src` and is not listed there; when `just update` fails in its build because `plugin/smartdns-ui/Cargo.toml` changed, update the inputs by hand on a branch and regenerate `packages/smartdns-ui-Cargo.lock` (`cargo generate-lockfile`) in the same commit.
- A temporary override in `flake.overlays.default` is keyed on what it replaces (a version, a hash), so that it changes nothing once nixpkgs carries the fix; `just update` commits only `flake.lock` and `packages`, so an override that fails on the new nixpkgs blocks the update.
- Shared switches are declared in `options/default.nix` and must be added to the list `os/home.nix` forwards to home-manager; NixOS-only switches are declared next to their module in `os/`.
- A service module configures only its own service; shared concerns (firewalld zones, nameservers) live in their own `os/` module, and a service only plugs itself in.
- `home/apps/` holds GUI applications only; a package that always builds a GUI goes there even when it also ships CLI tools. `home/development/` and `home/tools/` hold CLI tools only.
- Settings that only make sense with a GUI (default browser, MIME handlers) are gated on the switch of the app that provides the GUI.
- The WSL home gets no GUI applications.
- Secrets go through sops, never into Nix files: system secrets in `secrets/hosts/<host>.yaml` and home-manager secrets in `secrets/users/<user>.yaml`, each its layer's `defaultSopsFile`; only a secret shared between hosts sets `sopsFile` (`secrets/services/<service>.yaml`), and `scripts/neutral-toplevel.nix` must then neutralise that path as well.
- Every secrets file has its own rule in `.sops.yaml` (the admin key plus the keys of its readers: host keys from `ssh-to-age`, or a machine's own user key for a user file); no catch-all rule.
- `system.stateVersion` and `home.stateVersion` are set per configuration (`machines/<host>/`, or the configuration's own modules), never in `os/`, `home/` or `buildSystem`.
- Bump a machine's stateVersions with its NixOS and home-manager release upgrade, never on their own.
- Before a bump, read both release notes, force the new values with `extendModules` and `nix-diff` the system; migrate, pin in `machines/<host>/` or accept each difference, and list them in the pull request.
- The test configurations (`tests/`) hold no state: they use the newest stateVersions and are bumped when the nixpkgs and home-manager inputs move to a new release.
- A new `fileSystems` entry needs its dataset and its mountpoint directory created by hand before the switch.

## Commands

- `just fmt` formats (inside `nix develop`, which provides `treefmt`); `just check` runs the flake checks (formatting, evaluation tests, Darwin and WSL homes, script checks); `just build` builds without activating.
- The dev shell is not active in a worktree: run its tools as `nix develop -c <command>` there, for example `nix develop -c sops <file>` and `nix develop -c just fmt`.
- `just vmtest` (needs KVM) runs every VM test in the `vmTests` set of `tests/default.nix`; run it after changing something one of them covers.
- `just update [inputs...]` updates inputs through its own pull request and must start on a clean `main`; with no inputs named it also bumps the packages listed in `scripts/update-packages`.

## Testing

- Flakes see tracked files only: `git add` new files before `just check`, `just build` or `just neutral`.
- Evaluation tests go in `tests/default.nix`, with test hosts from `tests/lib.nix`; read option values instead of forcing `toplevel`, to keep `just check` fast.
- A refactor that should not change the system: `just neutral wuwei HEAD` and `just neutral` must print the same path.
- Order-only differences: show them with `nix-diff --skip-already-compared` (for home packages, compare sorted `find . -printf '%P -> %l\n'` listings of `home.path` at both revisions) and name them in the commit body.

## Git and CI

- `main` takes squash-merged pull requests only; the checks `flake-check` and `platform-macos` must pass.
- The required checks match job names in `.github/workflows/check.yml`: renaming or removing those jobs means updating the "protect main" ruleset.
- Skip a required job with an `if:` on the job, never with workflow `paths` filters: a workflow that does not start never reports its check.
- A file matching the Linux-only pattern in `check.yml` keeps its configuration behind a switch the Darwin platform defaults leave off, or behind `pkgs.stdenv.hostPlatform.isLinux`; otherwise take it out of the pattern.
- If the flake starts reading a file the `changes` job treats as unread, narrow that rule.
- `gh pr checks` exits 0 when a check was cancelled, so `scripts/update-flake` takes the CI result from the job data through `scripts/ci-verdict.jq`, never from that exit status.
- Input updates are committed as `build: update flake inputs`, package bumps as `build: update packages`, both together as `build: update flake inputs and packages`.
