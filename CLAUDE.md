# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

A NixOS flake-based personal dotfiles repo managing both system (NixOS) and user (Home Manager) configuration.
Currently one host (`earth`) and one user (`travis@earth`); the layout is multi-host and multi-user capable.
Home Manager is standalone (separate rebuild from NixOS).
The flake's working tree is `/etc/nixos` (recorded in `meta.flake`); `nh` auto-detects it.

## Key commands

Common tasks are wrapped in the [Justfile](./Justfile) at repo root.
Run `just --list` for the full list.

```sh
just update [input ...]     # nix flake update, optionally limited to specific inputs
just update-package <name>  # bump a custom package's source pin via its passthru.updateScript
just upgrade                # nh os switch && nh home switch
just clean                  # nh clean all --keep-since 7d --keep 5 --optimise
just format                 # nix fmt . (treefmt: alejandra, fish_indent, rumdl-format)
just check                  # nix flake check (runs the pre-commit hooks as a derivation)
just lint                   # deadnix + statix + rumdl directly, faster than check
just evaluate               # nix repl with the flake's inputs + outputs bound at top level
just install                # one-time per clone: install the pre-commit git hook
just sops-edit              # edit encrypted secrets
just sops-rekey             # re-encrypt secrets after recipient changes in .sops.yaml
```

The git recipes (`amend`, `fixup`, `rebase <count>`, `push`) are in the global justfile (`modules/features/programs/just/Justfile`) and run from any repo, including this one, as `gust <recipe>`.
They wrap an autosquash-centric history flow; `gust push` force-pushes with `--force-with-lease --force-if-includes`.

## Inspecting & verifying a change

Iterating on a module without a full `just upgrade`.
NixOS and Home Manager are separate flake outputs, so target whichever you touched (`nixosConfigurations.earth`, `homeConfigurations."travis@earth"`):

- **Eval one value** (fastest feedback; add `--json` / `--apply` to project or pretty-print):
    - NixOS: `nix eval .#nixosConfigurations.earth.config.services.restic.backups.b2.exclude`
    - Home Manager: `nix eval '.#homeConfigurations."travis@earth".config.home.homeDirectory'`
- **Build without switching**:
    - NixOS: `nh os build` (or `nix build .#nixosConfigurations.earth.config.system.build.toplevel`)
    - Home Manager: `nh home build` (or `nix build '.#homeConfigurations."travis@earth".activationPackage'`)
- **Full lint/format/eval gate**: `just check`.

Stage new files (`git add`) before evaluating; `nix eval`, `nix build`, and `just check` cannot see them until staged.
The flake is a dirty local git tree, so Nix reads the _working-tree_ contents of **tracked** files only.

## Architecture

### Dendritic pattern (flake-parts + import-tree)

The flake uses the [Dendritic Pattern](https://github.com/mightyiam/dendritic): `flake-parts` for top-level module composition and `import-tree` for automatic file discovery.
Every `.nix` file under `modules/` is a flake-parts module.
Paths containing `/_` are excluded from auto-import.
Effectively a vertical slice architecture: each feature manages its full cross-class implementation in one place.

```nix
# flake.nix
outputs = inputs:
  inputs.flake-parts.lib.mkFlake {inherit inputs;}
  (inputs.import-tree ./modules);
```

### Terminology

#### Configuration

The evaluated result of combining modules.
Three levels exist:

1. The flake-parts configuration (top-level)
2. A NixOS configuration (e.g., `nixosConfigurations.earth`)
3. A Home Manager configuration (e.g., `homeConfigurations."travis@earth"`)

#### Class

The target system for a module.
The `<class>` in `flake.modules.<class>.<aspect>` (e.g., `nixos`, `homeManager`).

#### Module

Overloaded term.
A flake-parts module is the outer layer, receiving `{inputs, config, lib, ...}`.
A NixOS or HM module is the inner layer: the value inside `flake.modules.<class>.<aspect>`, receiving `{config, pkgs, lib, ...}`.
Every flake-parts module contains one or more NixOS/HM modules.

#### Feature

A logical capability like "Firefox" or "Niri."
A feature is what a file (or directory) implements.
It wraps a single aspect, which can span one or more classes.

#### Aspect

The concrete thing a feature configures (a package, a program, a service), registered under each class the feature targets.
If Firefox needs both NixOS and HM config, that single aspect covers the `nixos` and `homeManager` classes.

#### Collector

A pattern where multiple files contribute to the same `flake.modules.<class>.<aspect>` and their contents merge via `deferredModule` semantics.

#### Base

The shared baseline config every host/user imports (`flake.modules.<class>.base`).
Built from multiple files via the Collector pattern.

#### Profile

A grouping of features composed into a single importable unit (e.g., "desktop" bundling Niri, Noctalia, GTK, etc.).
Unlike a feature, a profile doesn't define config itself, it just imports features.
Namespaced under `flake.profiles.<class>.<name>`, separate from features at `flake.modules.<class>.<aspect>`.

### Module structure

```text
modules/
  features/
    desktops/       # Compositor (niri) and desktop shell (noctalia), cross-cutting
    flake/          # Flake infrastructure (flake-parts, builders, formatter, git-hooks, profiles, systems)
    hardware/       # Hardware drivers and tuning (bluetooth, nvidia, xpadneo, ...)
    packages/       # Wiring modules for custom packages (see packages/ at repo root)
    programs/       # Desktop applications and CLI tools, some cross-cutting; languages/ holds per-language settings (go, node, python, rust)
    services/       # Background services (pipewire, openssh, tailscale, btrbk, restic, ...)
    shared/         # Base config every host/user imports (boot, locale, nix settings, sops, persistence, ...)
    system/         # System-level features (disko, preservation, secure-boot)
  profiles/         # Feature groupings (cli, desktop, development, gaming, media, productivity, shell)
  systems/          # Host definitions (e.g., systems/earth/)
  users/            # User definitions (e.g., users/travis@earth/)
```

### Module pattern

Feature modules register themselves with `flake.modules.<class>.<aspect>` where `<class>` is `nixos` or `homeManager`:

```nix
# Simple module (no function args needed)
{
  flake.modules.homeManager.btop = {
    programs.btop = {
      enable = true;
      settings.vim_keys = true;
    };
  };
}

# Cross-cutting module (both classes in one file)
{
  flake.modules.homeManager.firefox = {pkgs, ...}: {
    programs.firefox = { ... };
  };

  flake.modules.nixos.firefox = {pkgs, ...}: {
    environment.systemPackages = [pkgs.firefox];
  };
}
```

Features are selected by adding them to a host/user's import list (no `mkEnableOption`/`mkIf` boilerplate).
In cross-cutting modules, classes are ordered alphabetically (homeManager before nixos).

**Shared modules** (`features/shared/`) contribute to `flake.modules.<class>.base` using the Collector pattern; every host/user imports `base`.
Some shared files are cross-cutting (e.g., `meta.nix` and `nixpkgs.nix` contribute to both classes).

**Multi-file modules** (e.g., `features/desktops/niri/`, `features/desktops/noctalia/`): Multiple files contribute to the same `flake.modules.<class>.<aspect>` and merge via `deferredModule` semantics.
The NixOS module of an HM-named feature goes in `nixos.nix` within the directory; option declarations get a dedicated `options.nix`.

**`let` bindings are file-local.**
A `let` in one file of a multi-file module isn't visible in its siblings.
To share a computed value across them, set `_module.args.<name> = ...` inside the deferred module and each contributing file receives it as a regular argument; the arg name is configuration-global, so two features both naming `scripts` would collide.
Nothing currently needs cross-file sharing.

**Auto-discovery via `_scripts.nix`.**
The Niri feature turns its sibling `scripts/` directory into one package via a colocated helper, `modules/features/desktops/niri/_scripts.nix`; the `/_` prefix keeps import-tree from evaluating it as a flake-parts module, so it stays a plain `{pkgs}:` function.
It wraps every regular file under `scripts/` with `pkgs.writeShellScriptBin` and joins them into one `pkgs.symlinkJoin` derivation, imported in `niri.nix`'s `let` as `scripts` and referenced as `${scripts}/bin/<name>`.
It hardcodes `./scripts` precisely because it's colocated: a path default in a shared `flake.lib` helper would resolve relative to the helper's own file, not the caller's.
Drop a new file in `scripts/`, reference its bin path; no further Nix wiring needed.

**Colocated assets** ship next to their feature module: `programs/mpv/` holds the module plus its subtitle fonts, and `desktops/noctalia/palettes/monochrome.json` is the palette `settings.nix` hands to `programs.noctalia.customPalettes`.

**Noctalia settings are sparse** (`desktops/noctalia/settings.nix`): the declaration carries only deltas from upstream defaults and lands in `~/.config/noctalia/config.toml`, which the Home Manager module validates at build time.
GUI changes are written to a separate overrides file, `~/.local/state/noctalia/settings.toml`; `noctalia config export merged` prints the merged result.

**Firefox policies come from Home Manager only** (`programs/firefox.nix`): the NixOS half installs the package through `environment.systemPackages` and leaves the `programs.firefox` module off.
That module always writes `/etc/firefox/policies/policies.json`, and Firefox on Linux reads that file in place of the `distribution/policies.json` inside the Home Manager wrapper, never both.
The system-wide copy runs without policies; the Home Manager copy is first on `PATH`, and the desktop entries start `firefox` by name.
`about:policies` lists the active set.

**keyd bindings follow the focused window** (`services/keyd.nix`): the Home Manager half runs `keyd-application-mapper` as a user service, which applies the bindings of `~/.config/keyd/app.conf` while a matching window has focus and resets them when another one gets it.
The one rule gives Steam games (`steam-app-*`) a plain Space, because the `lettermod` overload sends Space on release only, never held.
The mapper reads the focused window from Niri over `wlr-foreign-toplevel-management` and matches lowercased class names with every other character replaced by `-`; `keyd-application-mapper -v` prints them.
It passes each change to the daemon with `keyd bind`, which needs write access to `/var/run/keyd.socket`; keyd gives the socket to the `keyd` group, so the NixOS half creates that group and adds the main user.
Once the group exists, keyd calls `setgid` at startup and exits when the call fails, so the unit also gets `CAP_SETGID`, which the nixpkgs module leaves out ([NixOS/nixpkgs#290161](https://github.com/NixOS/nixpkgs/issues/290161)).
Members can bind a key to `command(...)`, which the daemon runs as root, and keyd's man page says to treat the group like `wheel`.
The main user gains nothing by it: `wheel` is a Nix trusted user here (`shared/settings.nix`), which Nix documents as equivalent to root access.
The mapper runs under the user's systemd manager and ignores a failed `keyd bind`, so a change of membership needs a reboot, and `journalctl --user --unit keyd-application-mapper` shows whether the socket opened.
It reloads `app.conf` only when the file's modification time changes, which a store path's never does, so a new rule needs `systemctl --user restart keyd-application-mapper`.
Bindings change on window events only, so a keyd restart while a game has focus leaves the game with the overload until focus moves away and back.

**Vein's shortcuts exist only in Path of Exile 2** (`programs/vein.nix`): [Vein](https://github.com/luxus/vein) registers a global hotkey on Hyprland only, and its `/dev/input` fallback sees no key here because keyd grabs the keyboard.
The feature adds a section to keyd's `app.conf` that turns Ctrl+D, Ctrl+Alt+D, Ctrl+Alt+S and Ctrl+Space into F15 to F18 while the game's window (`steam-app-2694490`) has focus, and binds those keys in Niri to `vein trigger` commands; the Ctrl+Alt rules need the empty `control+alt` layer of the keyd feature, because `keyd bind` rejects a rule for a layer the daemon's configuration lacks.
The binds are `programs.niri.settings` values, so a configuration that imports the feature needs the niri feature as well.
The trigger fails without a running Vein, which is started by hand from the launcher.
Vein's settings (`~/.config/vein`) and its trade site session (`~/.local/state/vein/credentials.json`) are persisted and in the restic backup.

**`openrgb` leaves the SDK server out of boot** (`services/openrgb.nix`): the feature installs the GUI, its udev rules and the I2C kernel modules, and `systemctl start openrgb` starts the server by hand.
OpenRGB probes all hardware on every run, and two instances that probe at the same moment can both segfault.
The `disable-rgb` oneshot (`hardware/disable-rgb.nix`) is such an instance at boot, after resume, and on every switch (a switch starts `multi-user.target` again), and a crash there fails the switch.
A switch restarts a running server whenever the `openrgb` package changes, in the same batch as the oneshot.
The oneshot covers the GPU only: its LEDs reset at boot and on resume, while the DIMMs and the motherboard keep the state saved to them from Windows.

**Proxyman's root CA is trusted through two declarations** (`programs/proxyman.nix`, `systems/earth/default.nix`).
Proxyman generates the CA on first launch (`~/.config/Proxyman/certificate/certs/ca.pem`), and the nixpkgs package makes its setup dialog say "Installed & Trusted" whatever the system trusts.
The host definition adds a copy of the host's certificate (`systems/earth/proxyman.pem`) to `security.pki.certificateFiles`, because the file cannot be read through pure evaluation.

**Modules with custom options** (`gtk.nix`, `jetbrains/`, `niri/options.nix`): Declare options under the `internal` namespace to avoid collisions with upstream (e.g., `options.internal.programs.gtk.bookmarks`).
Values are set in user/host definitions.

**Modules importing flake inputs** (e.g., `system/secure-boot.nix`, `programs/vicinae.nix`): The outer function receives flake-parts args (`{inputs, ...}:`), and the inner deferred module captures `inputs` via closure:

```nix
{inputs, ...}: {
  flake.modules.nixos.secure-boot = {lib, pkgs, ...}: {
    imports = [inputs.lanzaboote.nixosModules.lanzaboote];
    # ...
  };
}
```

### Profiles

Profiles group related features into a single importable unit.
They use a custom `flake.profiles` option (declared in `features/flake/profiles.nix`) namespaced as `flake.profiles.<class>.<name>`, keeping them separate from features at `flake.modules.<class>.<aspect>`.
Current profiles: `cli`, `desktop`, `development`, `gaming`, `media`, `productivity`, `shell`.
Cross-cutting profiles define both classes:

```nix
# modules/profiles/gaming.nix
{inputs, ...}: {
  flake.profiles.homeManager.gaming = {
    imports = with inputs.self.modules.homeManager; [
      discord minecraft osu pcsx2
    ];
  };

  flake.profiles.nixos.gaming = {
    imports = with inputs.self.modules.nixos; [
      bottles heroic lutris steam xpadneo
    ];
  };
}
```

### Host and user conventions

Hosts and users select profiles and features via import lists, then fill in `meta.*` and `internal.*` values:

```nix
# modules/systems/earth/default.nix
{inputs, ...}: {
  flake.modules.nixos.earth = {pkgs, ...}: {
    imports =
      (with inputs.self.profiles.nixos; [desktop development gaming media shell])
      ++ (with inputs.self.modules.nixos; [base bluetooth disko nvidia restic ...]);

    meta.user = {
      description = "Travis Kinney";
      username = "travis";
      shell = pkgs.fish;
    };
  };

  flake.nixosConfigurations = inputs.self.lib.mkNixos "earth" "x86_64-linux";
}
```

The user definition (`modules/users/travis@earth/default.nix`) follows the same shape with `mkHome`, plus HM-side `meta.user` (name, email, signingKey) and `internal.*` values (niri outputs, GTK bookmarks, JetBrains IDE toggles).
The host directory (`modules/systems/earth/`) holds `default.nix` (feature imports, `meta.user`), `disko.nix` (disk layout, a collector contributing to `flake.modules.nixos.<host>`), and `facter.json` (hardware report).

### Flake infrastructure

The flake-level plumbing is in `modules/features/flake/`:

- `flake-parts.nix`: Enables the `flake.modules` option and imports Home Manager's flake-parts module, which declares the `homeConfigurations` output (flake-parts only declares `nixosConfigurations`)
- `builders.nix`: `flake.lib.mkNixos` and `flake.lib.mkHome`; `mkNixos` sets `networking.hostName` and `nixpkgs.hostPlatform` (as `mkDefault`) from its arguments
- `formatter.nix`: The treefmt-nix multiplexer behind `nix fmt`: alejandra (Nix), fish_indent (fish), rumdl-format (Markdown)
- `git-hooks.nix`: perSystem pre-commit hooks wired into `nix flake check`, plus the default devShell whose `shellHook` installs the git hook (see [Pre-commit hooks](#pre-commit-hooks))
- `profiles.nix`: Declares the `flake.profiles` option (`attrsOf (attrsOf deferredModule)`)
- `systems.nix`: Supported architectures (currently `x86_64-linux`)

### Metadata

`meta.*` options are defined in `modules/features/shared/meta.nix` (cross-cutting) and set in host/user definitions:

- `config.meta.flake` (both classes): Absolute path to the working tree of this flake; defaults to `/etc/nixos`.
  Used by modules that need a non-store path (e.g., `mkOutOfStoreSymlink` for live-editable configs, `programs.nh.flake`).
  Override per-host if the flake is checked out elsewhere.
- NixOS: `config.meta.user.{description, shell, username}`.
  `shell` defaults to `pkgs.zsh` and is consumed by `features/shared/user.nix` to set `users.defaultUserShell`; earth currently sets `pkgs.fish`.
- Home Manager: `config.meta.user.{name, email, signingKey, username}`.
  `signingKey` is optional (`nullOr`, default `null`): an SSH public key that enables commit signing when set.

### Secrets

Managed with sops-nix.
Secrets are split into files by who may decrypt them:

- `secrets/secrets.enc.yaml`: secrets shared by every host and user, encrypted to all of their keys.
- `secrets/<host>.enc.yaml`: one host's secrets, encrypted to that host and `travis`.

Only the shared file exists so far.
`.sops.yaml` has one creation rule, matching only the shared file, so sops refuses to encrypt a new host file until it gets its own rule.
The NixOS side decrypts both with the host key, unattended at activation.
`features/shared/user.nix` declares `USER_PASSWORD_HASH` (in the shared file) as the password of the main user and root in the NixOS base, and turns `users.mutableUsers` off so the hash is authoritative on every host.
`passwd` and `chsh` are gone as a result; a password change is a new hash in the secrets file.
Home Manager imports sops-nix too but declares no secrets, so its sops-nix unit only exists once one is added.
Cross-cutting setup is in `modules/features/shared/secrets.nix`, where each class imports the upstream sops-nix module and sets `defaultSopsFile` to the shared file.
Every recipient is a post-quantum age key (`age1pq1...`, ML-KEM-768 with X25519), generated with `age-keygen -pq` from age 1.3 or later.
NixOS sets `sops.age.keyFile` to the host key `/var/lib/sops-nix/age.key` (under `/persist` on hosts with [persistence](#persistence), where activation runs in the initrd before persisted paths are mounted).
`sops.age.generateKey` creates the host key at activation when the file is missing; from age 1.4, `age-keygen` generates a post-quantum key by default.
A generated key decrypts nothing until its public key is a recipient in `.sops.yaml` and the files are rekeyed, and a host that cannot decrypt has no login password, so a new host gets its key and its recipient entry before installation.
Home Manager has no option for an age key read by a command (Mic92/sops-nix#792), so it sets `sops.environment.SOPS_AGE_KEY_CMD` to `config.meta.user.ageKeyCommand`, an `op read` of the key held in 1Password, so the user key never exists on disk.
The same command is exported as `SOPS_AGE_KEY_CMD` for the `sops` CLI.
sops-nix's "No key source configured" assertion does not count that variable, and fails the evaluation once Home Manager declares its first secret.
sops-nix imports a host's OpenSSH Ed25519 and RSA host keys by default (`age.sshKeyPaths`, `gnupg.sshKeyPaths`), the first as a Curve25519 age key and the second into a throwaway gpg keyring under `/run/secrets.d`.
Both lists are empty here: the `openssh` feature limits `services.openssh.hostKeys` to the post-quantum `mldsa44-ed25519` key (ML-DSA-44 with Ed25519), so a client whose `ssh -Q key` lacks that type cannot connect.
The Home Manager unit's PATH is forced to `/run/wrappers/bin`: sops-nix otherwise sets it to its age plugins (empty here), and `op` must be the setgid wrapper for the desktop app integration.
Every run of that unit needs a 1Password authorization prompt, and `op` fails instantly while the app is not running (the case at login, before niri has spawned it) or has been locked after an earlier unlock, so the unit retries every minute; against the freshly launched app the prompt goes through and the password unlocks the vault as well.
`features/shared/config.nix` renders `GITHUB_ACCESS_TOKEN` into an `access-tokens` template that `/etc/nix/nix.conf` pulls in with `!include`.
Flake inputs are fetched by the calling user's nix rather than the daemon, so the template is readable by `wheel`; nix silently skips it for anyone else.
Unlike `include`, `!include` tolerates a missing file (the build-time config check, or a boot where decryption failed), where `include` would make every nix command fail; an unreadable file is skipped by both.
The `.sops.yaml` lists the age public keys as recipients.
Modules reference secrets via `config.sops.secrets.<name>` or template them with `sops.templates`.
Edit with `just sops-edit`; after changing recipients in `.sops.yaml`, run `just sops-rekey`.
`sops-rekey` keeps the file's data key, so after removing a recipient also run `sops rotate --in-place` on the file and replace the secret values.

### Disk layout

The `disko` feature (`modules/features/system/disko.nix`) imports the upstream disko NixOS module; hosts opt in by importing the feature.
Per-host layout is declared in `modules/systems/<host>/disko.nix`, a flake-parts collector contributing to `flake.modules.nixos.<host>`.
The disko module generates `fileSystems` and `boot.initrd.luks.devices` from that declaration.
The earth layout describes existing partitions (it was adopted onto a running system).
Partitions set explicit `label = "..."` matching on-disk GPT partlabels, and LUKS `name = "luks-<uuid>"` preserves the device mapper path used by the current initrd.

**Caution**: Never run the destructive `disko` CLI; the module-only path is what's wired up.

### Persistence

Hosts that import the `preservation` feature (`modules/features/system/preservation/`) start every boot with an empty root and an empty home, and keep only declared paths.
Kept state is stored in the `@persist` subvolume, mounted at `/persist`; [Preservation](https://github.com/nix-community/preservation) bind-mounts or links each declared path from there.

Features declare their own state through `internal.persistence.{root,home}.{directories,files}`, an option both classes get from `features/shared/persistence.nix`:

```nix
internal.persistence = {
  home.directories = [
    ".config/1Password"
    {
      directory = ".config/op";
      mode = "0700";
    }
  ];
};
```

An entry is a path, or an attribute set with `directory` or `file` plus Preservation's own fields (`mode`, `how`, `user`, `group`).
Root paths are absolute and outside `/home`; home paths are relative to the main user's home.
The entry goes in the feature that creates the state, on the Home Manager side where the feature has one; a NixOS-only feature such as Steam declares its home paths from NixOS.
Paths that belong to no feature go in the user definition.
A path that is not declared is gone after the next boot.

`preservation/default.nix` is the only file that names the backend.
It merges the NixOS entries with those of `homeConfigurations."<user>@<host>"`, so evaluating NixOS also evaluates that Home Manager configuration.
Modes stay as they are on disk unless an entry sets one, and four early entries are mounted in the initrd (`/var/lib/nixos`, `/var/lib/pcrlock.d`, `/var/lib/systemd`, `/etc/machine-id`).
Home Manager's links into the store are wiped with home, so `home-manager-activate` activates the current generation at boot, before logins open; a failure prints a warning in every login shell.
Other features test for the backend with `config.preservation.enable or false` (`btrbk.nix`, `restic.nix`, `shared/secrets.nix`).

`preservation/archive.nix` does the wipe.
`archive-roots` runs in the initrd before the root is mounted: it creates `roots/<UTC timestamp>/` at the top level of the BTRFS filesystem and swaps the root and home subvolumes (`@` and `@home` on earth) with new empty ones.
`prune-archived-roots` runs in the booted system and deletes archives older than 30 days, always keeping the newest five.
To recover a forgotten path, mount the top level (`sudo mount -o subvolid=5 <device> /mnt`), copy the path from `/mnt/roots/<timestamp>/@` or `@home` into `/persist`, and declare it.

A host with a separate home subvolume sets `fileSystems."/home".neededForBoot = true` in its `disko.nix`, because activation runs in the initrd and creates the user's home there.

**Caution**: A new entry for a path that already holds data needs that data copied into `/persist` first, and goes in with `nh os boot` and a reboot.
`nh os switch` starts the new mount units immediately and mounts the empty `/persist` folder over the live path.

### Backups

Two complementary features cover recovery:

- **`services/btrbk.nix`**: Hourly read-only BTRFS snapshots into `/.snapshots/`, of `/persist` on hosts with persistence and of `/home` on the others.
  Provides instant local rollback for accidental deletions: `cp /.snapshots/persist.<timestamp>/home/<user>/path .` (or `/.snapshots/home.<timestamp>/path` without persistence).
  Same disk as the source, so it's a recovery convenience, not a backup against drive failure.
- **`services/restic.nix`**: Daily encrypted backup to Backblaze B2 via the S3-compatible API, of `/persist` on hosts with persistence and of the main user's home on the others.
  On a host with persistence that includes system state under `/persist` (network connections, pairings, Secure Boot keys), but not the host's SSH key or its SOPS age key.
  The repository path is `<bucket>/<username>@<hostname>` so future hosts can share a bucket.
  Credentials (`RESTIC_PASSWORD`, `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`) are SOPS secrets.

The NixOS restic module generates a `restic-b2` wrapper with the repository and credentials preset; run it with `sudo` for manual repository operations.
`just restic-excluded` audits what the exclude rules skip, largest directories first.

The two keystones for recovery are `RESTIC_PASSWORD` and the host's SOPS age key (`/var/lib/sops-nix/age.key`, or `/persist/var/lib/sops-nix/age.key` on hosts with persistence, which restic excludes).
Both must be escrowed off-machine; neither is in the flake.
Either alone suffices: the password decrypts the repository directly, and the age key recovers the password from the pushed encrypted secrets.
Losing both renders the backup unrecoverable.

### Pre-commit hooks

Two enforcement surfaces for the lint/format stack:

1. **`nix flake check`**: Runs the hooks as a derivation against the full source tree.
   Always works, no install step.
2. **Local git pre-commit hook**: Runs on `git commit` against staged files only.
   Requires a one-time install per clone: entering `nix develop` (or `just install`) triggers the devShell's `shellHook`, which writes `.git/hooks/pre-commit` and links `.pre-commit-config.yaml` (a store symlink) at the repo root.
   Both are host-local artifacts; `.pre-commit-config.yaml` is gitignored.

Enabled hooks (`modules/features/flake/git-hooks.nix`): deadnix, rumdl, shellcheck, statix, and treefmt.
The treefmt hook reuses the `nix fmt` wrapper, so formatting checks (alejandra, fish_indent, rumdl-format) match `just format` exactly.
The devShell also provides `just` and the treefmt wrapper.

Per-linter config files at the repo root:

- `statix.toml`: Statix rule overrides (e.g., disabling `repeated_keys`), referenced from the hook module via `${inputs.self}/statix.toml`.
- `.rumdl.toml`: Markdown rules; notably MD013 reflows prose to one sentence per line and MD063 enforces sentence-case headings.

### Hardware detection

Per-host hardware detection is declared via nixos-facter in `modules/systems/<host>/facter.json`; the `hardware.facter` NixOS module (upstream in nixpkgs) consumes the report and derives kernel modules for disk/USB/network/graphics, CPU microcode, redistributable firmware, `hostPlatform`, `kvm-{amd,intel}`, and per-interface DHCP.
`features/shared/facter.nix` wires `reportPath` from the flake root plus `config.networking.hostName`, and disables facter's per-interface DHCP when NetworkManager is enabled.
Generate with `sudo nix run nixpkgs#nixos-facter -- -o facter.json` and regenerate when hardware changes.
Replaces the manually-maintained `hardware-configuration.nix`.

### Session start

No display manager.
`getty@tty1.service` shows a standard `login:` prompt.
After credentials, the login shell execs `niri-session -l`, but only when `$XDG_VTNR` is 1 and `$WAYLAND_DISPLAY` is empty, so other VTs and SSH sessions drop into a normal shell.
Both shells are wired in `modules/features/desktops/niri/settings.nix`: zsh via `programs.zsh.loginExtra`, fish via `programs.fish.loginShellInit`.
The `-l` argument bypasses niri-session's internal login-shell re-exec; without it the wrapper re-sources the login config and infinite-loops ([niri-wm/niri#1914](https://github.com/niri-wm/niri/issues/1914)).
The flag is undocumented but stable in practice; niri-session uses it as its own internal "already wrapped" marker.

### Custom packages

Custom derivations go under `packages/<name>/` (outside `modules/` so import-tree doesn't try to evaluate them as flake-parts modules); `raindrop` is the current example.
Each package is wired by a per-file module at `modules/features/packages/<name>.nix` that both exposes the package as a flake output and provides a feature module:

```nix
{inputs, ...}: {
  perSystem = {pkgs, ...}: {
    packages.<name> = pkgs.callPackage "${inputs.self}/packages/<name>" {};
  };

  flake.modules.homeManager.<name> = {pkgs, ...}: {
    home.packages = [
      inputs.self.packages.${pkgs.stdenv.hostPlatform.system}.<name>
    ];
  };
}
```

Path references use `${inputs.self}/<path>` rather than `../../../<path>`.
Features are consumed by adding `<name>` to the host/user import list like any other feature.

Packages should ship a `passthru.updateScript`, a bash script that regenerates a sibling `sources.json` (hashes, version, git refs).
Bump via `just update-package <name>`, which wraps `nix-update --flake --use-update-script <name>`.
Update scripts must anchor output paths to `$PWD` (nix-update sets cwd to the flake root) rather than `$BASH_SOURCE`, which resolves to the read-only nix store path when invoked via `updateScript`.
Source bumps are a separate, deliberate step; neither `nix flake update` nor `nh os/home switch` touch `passthru.updateScript`.

### Flake inputs

Key dependencies: `nixpkgs` (unstable), `flake-parts`, `import-tree`, `home-manager`, `disko` (declarative disk layout), `git-hooks` (pre-commit framework), `treefmt-nix` (formatter multiplexer), `lanzaboote` (Secure Boot), `sops-nix` (secrets), `wallpapers` (non-flake), `vicinae` (launcher), `niri` (epireyn/niri-flake), `noctalia` (desktop shell), `llm-agents` (numtide/llm-agents.nix, for Claude Desktop), `preservation` (persistence on an ephemeral root), `vein` (Path of Exile 2 price checker).

**Binary-cache-backed inputs deliberately skip `inputs.nixpkgs.follows = "nixpkgs"`** (`niri`, `vicinae`, `noctalia`, `llm-agents`, `vein`).
Following our nixpkgs would override their pinned revision, change derivation hashes, and miss their hosted binary caches (`niri-epireyn.cachix.org`, `vicinae.cachix.org`, `noctalia.cachix.org`, `cache.numtide.com`, `luxus.cachix.org`), forcing local source compiles on every bump.
The closure-size cost of an extra nixpkgs revision is the deliberate tradeoff.
`llm-agents` has a second reason: its flake evaluates all of its packages to filter them by platform, so a single package that needs a newer nixpkgs than ours would break `claude-desktop` as well.
The other inputs (`bedrock-on-linux`, `disko`, `git-hooks`, `home-manager`, `lanzaboote`, `sops-nix`, `treefmt-nix`) follow safely because they ship Nix modules, build infrastructure, or derivations built entirely from nixpkgs rather than precompiled binaries; the hash divergence has no real cost.

The URL of `vein` is a tarball of the `main` branch, because the repository uses SHA-256 commit ids, which Nix 2.35 cannot fetch as a `github:` or `git+https:` input ([NixOS/nix#9980](https://github.com/NixOS/nix/issues/9980)).
A tarball lock holds a content hash and no commit, so the locked source cannot be downloaded again once `main` has moved; the feature lists the input in `home.extraDependencies` to keep it through garbage collection, and `just update vein` clears a `narHash` mismatch.
An assertion in the feature fails once the default Nix of nixpkgs is 2.37, which locks `github:luxus/vein`.

## Other documentation

- `docs/workspace/` (gitignored): Personal scratch area for research notes, the TODO list (`todo.md`), per-topic review docs, and the cross-project issue tracker (`issue-tracker.md`).
  Treat it as the source of truth for open questions and pending work; check `issue-tracker.md` before filing upstream issues.
  Front doors: `firefox/migration.md` (migration in progress) and `neovim/migration.md` (Lua config in [travisty-/neovim](https://github.com/travisty-/neovim), cloned to `~/.config/nvim` via `just clone`).
