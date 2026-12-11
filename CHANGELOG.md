# Changelog

All notable changes to OM are documented here. Versions follow
[Semantic Versioning](https://semver.org).

## [Unreleased]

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
