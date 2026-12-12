# Changelog

All notable changes to OM are documented here. Versions follow
[Semantic Versioning](https://semver.org).

## [Unreleased]

### Added

- **OMS setup wizard.** `om run oms` opens with **Install**: a Calamares-style TUI
  with a page per category (desktop, shell, login manager, terminal, browser,
  file manager, fonts, AI agents, tools), a summary and one installation of
  everything chosen: one `pacman` call, one AUR call, then files, system files,
  services and connections, with `--noconfirm` and one `sudo` password. It
  works from the command line too (`om run oms setup --<category> ids --yes`,
  `--list`, `--selection`, `--export-selection`, `--dry-run`). The previous
  one-component-at-a-time flow stays in the menu.
- **AUR packages are accepted**, only for items the user chooses, built as the
  normal user (never root), marked `[AUR]` and named on the summary. This
  reverses the earlier rule that OMS never builds AUR packages.
- **SDDM is the default login manager**, with a theme made of the Oms shell's
  wallpapers and the brand palette. Not run in a real SDDM yet.
- A catalog of apps (`modules/oms/apps/`): terminals, browsers, file managers,
  fonts, AI agents and tools, plus services, login managers and system files as
  catalog features; `scripts/check-packages.sh --online` also checks AUR names.
- **Keybindings like Dank Material Shell's** in the Oms shell: `Super+Enter`
  terminal, `Super+Q`/`Alt+F4` close, `Super+Space` launcher, `Super+Alt+L`
  lock, `Super+Comma` settings, `Super+Y` wallpapers. New `oms-terminal`.
- `om::ui::choose` (check boxes and radio buttons) in the shared TUI layer,
  `om::fs::remove_block`, `target_setup_args` in the module manifest.
- **Releases can be published from GitHub.** Pushing a `v<version>` tag runs
  `.github/workflows/release.yml` in a protected `release` environment: it
  checks the tag, runs the checks, builds and signs, and publishes with the
  new `scripts/publish.sh`, which verifies the signature, refuses a version
  that is not newer than the published one, uploads the archive first and
  reads the manifest and the installer back from the site. A new
  `.github/workflows/ci.yml` runs the checks and an unsigned build on every
  pull request. Setup: `docs/development.md`, "Publishing from GitHub".
- `scripts/build.sh` signs with a passphrase-protected key when the passphrase
  is in `OM_RELEASE_KEY_PASSPHRASE`.

### Fixed

- **The SDDM login screen stayed black.** The Oms theme declared its Qt version
  as `QTVersion=6`; SDDM reads `QtVersion` (case-sensitive), so it used the
  default, Qt 5, and started `sddm-greeter`, which does not run on Qt 6
  (`sddm-helper exited with 127`). The theme now says `QtVersion=6` and a test
  checks the exact spelling.

- **OMS stayed invisible after OMI offered to set it up.** In the handoff, the
  command that runs OMS inside the new system went through `om::exec::run`
  without `--passthrough`, so everything the interactive OMS drew was written
  to the log file and the user was left at an empty terminal. OMS and OM's own
  installation in the new system now get the terminal.

## [0.8.0] — Separate /home, partition sizes and OMS in the new system (OMI 0.8.0, OMS 0.8.0)

### Added

- **OMI: choose the size of the partitions.** A new wizard step (*Partition
  sizes*, plan fields `root_size` and `home_size`, whole GiB) makes the root
  and `/home` partitions smaller than the whole disk; the rest stays
  unallocated and the erase confirmation says how much. By default nothing
  changes: each partition takes all the space.
- **OMI: `/home` on its own disk.** A new optional wizard step (*Home disk*,
  plan field `home_disk`) puts `/home` on a second disk, for example the
  system on an NVMe drive and `/home` on a hard disk. That disk is erased and
  gets one partition with the plan's file system; with encryption it is a
  second LUKS2 volume that unlocks at boot through a key file kept on the
  encrypted root. Each erased disk needs its own typed confirmation. Plans
  without `home_disk` behave as before.
- **OM Core: a module can hand an installed system to OM** (`core/handoff.sh`).
  OMI now leaves the new system mounted when OM launched it, and OM offers to
  set up a module that declares `target_setup=true` (OMS) inside it, with
  `arch-chroot`, as the new user, with a temporary passwordless sudo rule that
  is always removed. OM is installed in the new system too. OMI and OMS still
  do not know each other. OM then releases the system (`omi --release FILE`)
  and asks about the restart.
- **OMS: no manual steps after applying a desktop.** Applying an environment or
  the Oms shell now connects the shell to the installed compositors
  (`oms install hyprland` / `niri`, with a starter file that launches `oms`
  until the shell writes its own) and starts the environment when you log in
  on tty1, through a managed block in `~/.bash_profile` (no automatic login;
  `session_autostart=false` turns it off). New shared helper
  `om::fs::managed_block`.

## [0.7.1] — First real installations (OMI 0.7.2)

OMI installed systems for real for the first time, in QEMU virtual machines
booted from the official Arch Linux ISO, with OM installed from
https://www.oarpy.com/om. The four combinations tried are listed in
`docs/omi.md` (Validation); the runs found these problems.

### Fixed

- **CachyOS could not be installed**: pacman on the live ISO refused the
  optimized `x86_64_v3`/`x86_64_v4` packages. OMI now sets pacman's
  `Architecture` option for the CPU level, in the live system and in the new
  system.
- **Graphical sessions ignored the chosen keyboard layout**, so the Plasma
  login rejected passwords typed on a non-US keyboard. OMI now writes the
  layout for Xorg and Plasma (`/etc/X11/xorg.conf.d/00-keyboard.conf`,
  translated with systemd's `kbd-model-map`) and, for the Tiling profile,
  for Sway.
- **A reinstalled GRUB system did not boot**: `grub-install` does not
  register itself when an entry with its name exists, even one for an erased
  partition or another disk.
- **systemd-boot was registered without a partition**: inside the chroot
  `bootctl` cannot see udev.
  Both boot loaders now install without touching the firmware, and OMI
  creates the entry with `efibootmgr` from the live system, named after the
  distribution. The firmware entries of the partitions OMI erased are
  removed first; entries of other disks are never touched.

### Changed

- The installer needs `efibootmgr` in the live system (the Arch ISO has it).
- Environment profiles can set `keyboard=sway`.

### Not done

- Real installations were not tried on real hardware, so they still need
  `--experimental-install`.

## [0.7.0] — Distribution and releases (phase 6)

### Added

- **Releases** (`scripts/build.sh`, `make build`): a reproducible archive
  `om-<version>.tar.gz` of the files in `core/release/contents.list`, a
  manifest `release.conf` with its SHA-256, and, with `--key`, the
  manifest's Ed25519 signature and the installer carrying the release key.
  A build is refused when `CHANGELOG.md` has no section for the version or
  the tree has uncommitted changes.
- **Remote installer** (`bootstrap/install.sh`, published as
  `https://www.oarpy.com/om`): checks the system, verifies the
  manifest's signature and the archive's checksum, and hands over to
  `om install`. A copy without the release key refuses to run.
- **`om install`**: installs the running tree as
  `/opt/om/releases/<version>`, with `/opt/om/current` and `/usr/bin/om`
  pointing to it. `--dry-run` shows the commands.
- **`om update`** and the menu's *Update OM*: install the newest published
  release after verifying it; `--check` only reports. The release it
  replaces stays installed.
- **`om rollback`**: returns to the release that was installed before.
- **`om uninstall`**: removes OM; `--purge` also removes `/etc/om` and
  `/var/lib/om`. User settings and data are never removed.
- Core: `core/release/` (layout, manifest, archive, install, update,
  commands); `om::fetch::valid_pubkey`, `verify_signature` and
  `download_signed`; the `release_url` setting (`OM_RELEASE_URL`);
  `OM_INSTALL_ROOT` to install below a staging directory.
- `docs/installation.md` and `docs/development.md`.

### Changed

- *Update OM* no longer says it is unavailable: from a source tree it
  explains that this copy was not installed from a release.

### Not done

- No release has been published yet. See `docs/development.md`.
- Nothing was installed on a real system or downloaded from the release
  URL; the tests use a staging root and a local stand-in for the network.

### Added — the Oms shell and omctl 1.0.0

- **Oms shell 1.0.0** (`modules/oms/shell/`): OM's own desktop shell for
  Hyprland and Niri, with the Om logo and four themes (red, mono, retro dark,
  retro light) as original wallpapers from `scripts/shell-wallpapers.sh`.
- **omctl 1.0.0** (`modules/oms/omctl/`): the compositor IPC tool the shell
  drives.
- Both are AGPL-3.0 and modified versions of existing programs; each
  directory keeps the `LICENSE` and `NOTICE` files the license requires.
- OMS 0.7.0: the `oms-shell` component installs the shell from this
  repository and builds `oms` and `omctl` from source. No prebuilt binary is
  downloaded.
  - `trees/*.conf`: a directory of the module installed file by file.
  - `builds/*.conf`: a Go program built from the module's sources, tracked
    by a checksum of its source tree, with an optional stamped version.
- `om-omakase`: a mini agent that changes the Oms desktop from a
  plain-language request, with an allowlist, a plan, a confirmation and undo.
- `scripts/shell-check.sh` (`make shell-check`): builds, vets and tests both
  programs and checks QML and JSON syntax. Go runs with a scrubbed
  environment so no test can reach the desktop session.
- The Om brand kit in `shared/assets/brand/`.
- Core: `om::validate::tree_path`.

### Changed

- The shell does not update itself and contacts no update server.
- Long file lists are summarized in the OMS screens.
- Niri and Hyprland point to the Oms shell for the OM desktop shell.

### Verified

- `oms` and `omctl` build with Go 1.27.4, `go vet` is clean and their Go
  tests pass. Neither has been started on a desktop.

## [0.6.1] — AI subsystem, infrastructure (phase 5)

### Added

- OMS 0.5.0: an **AI** menu and subsystem, independent of the desktop.
  - Targets: Claude Code and OpenCode, described by data; active when
    installed and not excluded (`ai_targets` setting).
  - Skills, agents and orchestrators as components (`type` skill, agent,
    orchestrator). Skills are installed once in the shared format; agent
    definitions per target; orchestrators can require what they coordinate.
  - **Engram 3.7.2** as a pinned, verified binary, with connection to each
    agent through `engram setup <agent>`, run only after confirmation.
  - One minimal example of each kind: `om-status`, `om-explorer`,
    `om-doctor`.
- Components can deploy files to any absolute destination through file
  providers; `config/` remains the built-in one.
- New pinned source type `archive-file`: one file from a verified archive
  installed as a binary.
- `status` reports AI agents and Engram.
- `docs/ai.md`.

### Changed

- OMS's main menu has a new **AI** entry.

## [0.6.0] — Verified sources (phase 4.2)

### Added

- Core: `core/lib/fetch.sh`. Downloads are https-only and verified by
  SHA-256; git checkouts are pinned to a full commit id.
- OMS 0.4.0: components can declare pinned sources (`git/*.conf`,
  `downloads/*.conf`): git repositories, files and archives, per machine,
  with destinations under `/usr/local/bin` (sudo when needed),
  `~/.local/share/fonts` or `~/.local/src`. Unsafe manifests or unsupported
  machines block the component with a reason.
- A first desktop shell component for OM's visual identity on Hyprland and
  Niri, installed from pinned and verified sources. It was later replaced by
  the Oms shell.
- The test suite runs with a fake `curl`: no test can reach the network.

### Changed

- `check-packages` covers every OMS package list.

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
