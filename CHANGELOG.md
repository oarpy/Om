# Changelog

All notable changes to OM are documented here. Versions follow
[Semantic Versioning](https://semver.org).

## [Unreleased]

### Added — OMS 0.3.0, stock environments (phase 4.1)

- **Umbriel** is defined as an environment (the compositor by noctalia-dev,
  in `[extra]`), with `kitty` and the Noctalia shell that its default
  configuration expects.
- **Niri** and **Hyprland** get the programs their default configuration
  runs (terminal, launcher, bar, lock screen, portals), with suggested extras
  as optional packages.
- **Desktop base**: a shared component with audio, media-key helpers, polkit
  and fonts, required by the three environments.
- Components can require other components; they are inspected and applied
  together. Unknown or unavailable requirements disable the component.
- Required packages missing from the sync databases are detected before
  installing, with a clear message; optional ones are skipped.
- Per-component notes (`notes.txt`), shown in the details and after applying.
- `check-packages --online` asks archlinux.org about packages the local
  databases do not know; OMS package lists are now checked too.

## [0.5.1] — OMS Core (phase 3)

### Added

- OMS 0.2.0 replaces the placeholder with the OmShell foundation:
  - system overview: distribution, package manager, session, running and
    installed environments (`status` command and screen)
  - user settings in `~/.config/om/oms.conf`
  - component registry: data-only directories with metadata, required and
    optional package lists, and configuration files
  - inspect and apply: the state is computed from the system; apply installs
    only missing packages and deploys only differing files, with backups;
    it is idempotent and supports `--dry-run`
  - environments declared: Hyprland and Niri (compositor packages only) and
    Umbriel (not defined yet)
- Core: `om::pkg::read_list`, shared by OMI and OMS.
- `docs/oms.md`.

### Changed

- OMS requires pacman and an Arch-based system (`compatible_envs=arch`).
- OMI 0.7.1 reads package lists through the shared `om::pkg::read_list`.
- Tests always run with fake `pacman` and `sudo` first in `PATH`.

## [0.5.0] — Shared layer for OMS (phase 3.1)

### Added

- `core/lib/packages.sh`: pacman abstraction. `missing` uses a single
  `pacman -T` and honours "provides"; `install` runs
  `sudo pacman -S --needed` through `om::exec` (dry-run aware). AUR helpers
  are detected but never used.
- `core/lib/filesystem.sh`: `om::fs::deploy`, which is idempotent and backs
  up a file before replacing it, and `om::fs::restore`.
- `om::kv::write`: atomic, private (mode 600), sorted key=value files.
- Test doubles for `pacman` and `sudo`.

### Changed — OMI 0.7.0, Omarchy (phase 2.7)

- Omarchy stays listed but cannot be chosen. Omarchy 4 is installed only
  from its official ISO and documents no installation on top of Arch, so
  the planned "Arch base + official installer" approach (valid for Omarchy
  3) no longer applies. The reason and the options for the future are
  documented in `docs/omi.md`.

### Added — OMI 0.6.0, CachyOS (phase 2.6)

- CachyOS adapter. It follows the CachyOS wiki's manual repository method,
  without running their script: key `F3B607488DB35A47`, bootstrap
  `[cachyos]`, keyring and mirror lists, then the repositories for the CPU
  level (v4 requires AVX-512) above `[core]`, in both the live and the new
  system.
- `linux-cachyos` kernel, `cachyos-settings`, btrfs by default.
- Distribution metadata `kernel` (boot entries use `/vmlinuz-<kernel>`) and
  `pacstrap_keyring` (`fresh` = `pacstrap -K`; `host` copies the live
  keyring that holds the extra key).
- `omi::pacman::with_repos`: idempotent insertion of repository sections
  before `[core]`.
- `check-packages` reports packages from distribution repositories as
  UNCHECKED instead of failing.

### Added — OMI 0.5.0, environment profiles (phase 2.5)

- **Desktop (KDE Plasma)**: `plasma-meta` with Konsole and Dolphin,
  PipeWire, Noto fonts; login through Plasma Login Manager
  (`plasmalogin.service`), which `plasma-meta` 6.8 brings instead of SDDM.
- **Tiling (Sway)**: stock Sway with foot, wmenu, swaybg/swayidle/swaylock,
  the wlroots portal and polkit; login through greetd with tuigreet
  (`greetd.service`).
- Profiles can ship a `files/` tree that the installer copies into the new
  system (non-secret configuration such as `/etc/greetd/config.toml`).
- `scripts/check-packages.sh` (`make check-packages`) checks that every
  package OMI installs exists in the official repositories.

## [0.4.0] — OMI installation engine (phase 2.4)

### Added

- OMI 0.4.0 has an installation engine with 14 steps: preflight, partition,
  encrypt, format, mount, repositories, packages, fstab, system, users,
  boot loader, environment, distribution hook and finalize. Each step has
  progress, stops on failure and cleans up (unmount, close LUKS).
- **Install** in the summary asks for missing secrets, validates the plan
  again, requires the typed erase confirmation, then runs the engine.
- Simulation runs every step and writes a transcript with each command and
  the content of every file the installation would write.
- The Arch Linux adapter has hooks and package data (`base.list`,
  `extras.conf`), with microcode chosen by CPU vendor.
- Environment profiles have an availability flag; Desktop and Tiling are
  announced for phase 2.5.
- `--experimental-install` is required for real installations until the
  engine is validated on a real machine or VM.

### Changed

- Core: `om::exec::run --stdin-var` delivers the value byte for byte (no
  trailing newline), as LUKS key files require.
- Core: `om::ui::wrap` splits words longer than the width (long paths in
  dialogs).
- OMI requires OM 0.4.0.

### Added — OMI 0.3.0, disks (phase 2.3)

- Disk detection with `lsblk -P`, parsed without eval. Each disk is identified
  by a stable `/dev/disk/by-id` link (by-path fallback), never by kernel name.
- Eligibility rules: zram, read-only, small (< 20 GiB) and unidentifiable
  disks are never offered. Disks in use (anything mounted, open
  LUKS/LVM/RAID, the installation medium) are refused in installation mode
  and marked "simulation only" in simulation mode.
- Wizard steps **Disk** and **Storage** (ext4 or btrfs, optional LUKS2 with a
  passphrase of 8+ characters kept in memory only); the plan gains `disk`,
  `filesystem` and `encrypt`, validated against the disks present.
- Whole-disk layout description (1 GiB ESP at `/boot` + root, btrfs
  subvolumes) and `omi::confirm::erase`, a typed `ERASE <disk>` confirmation
  that re-checks the disk. It is wired to Install in phase 2.4.
- Test doubles: a fake `lsblk` and `/dev/disk` tree covering every rule.

## [0.3.0] — OMI wizard and plan (phase 2.2)

### Added

- OMI 0.2.0 has a wizard with eight steps (distribution, keyboard layout,
  language, time zone, host name, user account, environment, boot loader)
  and a summary where any step can be edited.
- The installation plan is a `key=value` file with validation, atomic
  private saving and `--plan` / `--export-plan`. It never contains passwords.
- The user password is hashed immediately (SHA-512 crypt) and kept in memory
  only.
- Simulation mode is used unless OMI runs as root on the live ISO; OMI shows
  why it is simulating.
- The distribution catalog lists Arch Linux (available), CachyOS and Omarchy
  (announced). Environment profiles: minimal, desktop (KDE Plasma) and tiling
  (Sway).
- Core: `om::ui::read_line` and `om::ui::input_closed` handle end of input
  consistently, so flows cannot loop on a closed stdin.
- Core: `om::ui::select` accepts a current value, which is preselected and
  kept on empty input.
- `docs/omi.md`.

### Changed

- OMI requires OM 0.3.0 and `openssl`.
- Tests read versions from `VERSION` and the module manifests instead of
  hard-coding them.

## [0.2.0] — Shared layer for OMI (phase 2.1)

### Added

- `core/lib/system.sh`: read-only host detection (os-release, root, live
  ISO, UEFI, CPU vendor, default route), shared with modules.
- `core/lib/exec.sh`: the single gateway for system-changing commands, with
  dry-run mode, secret masking and stdin delivery that is never logged.
- TUI components: text input with validators, password entry (asked twice,
  never echoed), yes/no confirmation (default no), typed confirmation for
  destructive operations, filterable scrolling list, and progress bar.
- Test helper `om_shared` that drives interactive TUI paths with piped keys.

### Changed

- `core/environment.sh` now delegates detection to `core/lib/system.sh` and
  also records `is_uefi` and `cpu_vendor`.

## [0.1.0] — Phase 1: OM Core

### Added

- `om` executable with the `list`, `run <id>`, `help` and `version` commands
  and an interactive main menu.
- Layered configuration (defaults, `/etc/om`, `~/.config/om`, environment),
  parsed safely without sourcing.
- Leveled file logging and an exit-code contract shared with modules.
- Module registry based on declarative `module.conf` manifests, with
  compatibility checks (API version, minimum OM version, root, required
  commands, environment).
- Dispatcher that runs modules as isolated child processes.
- Dependency-free Bash TUI with an interactive mode and a plain
  (pipe/test-friendly) mode.
- OMI and OMS placeholder modules that run on their own or from OM.
- bats test suites (core, omi, oms, integration) and lint/test scripts.
