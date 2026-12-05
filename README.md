This repository contains my configuration for NixOS and home manager. This is a complete rewrite of the previous config which mixed flakes and legacy code, and also had some leaked secrets (it's a private repo).

## Directory structure

- machines/ — contains root definitions of various machines (currently only one)
- users/ — contains definitions for users
- os/ — contains system modules for NixOS and nix-darwin (platform-only ones in os/linux/, os/wsl/ and os/darwin/)
- home/ — contains modules for the home-manager

## Building and switching

Every configuration is built by `buildSystem` (`lib/build-system.nix`) from its `my.platform`. A host lives in `machines/<host>/`, and `machines/<host>/platform.nix` says which kind of system it is.

### NixOS (`os = "linux"`)

Hosts are listed under `flake.nixosConfigurations` in `flake.nix` (`<host> = buildSystem "<host>";`). On the host, from this repository:

```
just build    # build without activating
just boot     # activate at the next boot
just switch   # activate now
```

## Changes from original configuration

- migrate secrets to [sops-nix](https://github.com/Mic92/sops-nix)
- strip down packages to bare minimum, since I use devshells for development anyway
- move all non-essential packages to home manager

## Creating host keys

```
# ssh-keygen -t ed25519 -N "" -f /persist/ssh/ssh_host_ed25519_key -C "host_yourhostname_2000-00-00"
# ssh-keygen -t ed25519 -N "" -f /persist/ssh/ssh_boot_ed25519_key -C "boot_yourhostname_2000-00-00"
```

## Secrets

Secrets are encrypted with [sops](https://github.com/getsops/sops). `.sops.yaml` has one rule per file, which lists its recipients:

- `secrets/hosts/<host>.yaml` — system secrets of one host, for the admin key and the host's key. The host decrypts it with its SSH host key (`services.openssh.hostKeys`).
- `secrets/users/<user>.yaml` — home-manager secrets of one user, for the admin key and the user key of every other machine that has the home. The home decrypts it with `~/.config/sops/age/keys.txt`, which on a machine where secrets are edited holds the admin key.

Run the commands below inside `nix develop`, which provides `sops` and `ssh-to-age`.

### New NixOS host

All of this comes before the first boot, which needs the host key to decrypt the user password.

1. Create the host key on the new host's disk, at the path in `services.openssh.hostKeys` (`/etc/ssh/ssh_host_ed25519_key` unless the machine sets another one).
2. Derive its age key: `ssh-to-age < ssh_host_ed25519_key.pub`
3. In `.sops.yaml`, add that key under `keys` and add a rule for `secrets/hosts/<host>.yaml` with it and the admin key.
4. On a machine with the admin key, run `sops secrets/hosts/<host>.yaml` and add the password hash (from `nix run nixpkgs#mkpasswd`) under the name that `hashedPasswordFile` has in `users/users.nix`.
5. `git add` the new file: flakes see tracked files only.

### New machine with the home

1. Create a user key; this prints its public key:
   ```
   mkdir -p ~/.config/sops/age
   nix shell nixpkgs#age -c age-keygen -o ~/.config/sops/age/keys.txt
   ```
2. In `.sops.yaml`, add the public key under `keys` and to the rule for `secrets/users/<user>.yaml`.
3. On a machine that can already decrypt that file: `sops updatekeys secrets/users/<user>.yaml`

### Editing

On a machine with the admin key: `sops secrets/users/<user>.yaml` or `sops secrets/hosts/<host>.yaml`.

## Thanks

- [Nikolas Lenz's config](https://git.eisfunke.com/config/nixos)
- [Sridhar Ratnakumar's config](https://github.com/srid/nixos-config)
