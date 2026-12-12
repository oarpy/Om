# OMI — OmInstaller

OMI installs a supported Linux distribution through a guided TUI. It is an
independent module: it needs only OM's shared layer (`core/lib` +
`core/tui`) and never OMS.

> **Status: phase 2 complete (in simulation).** The wizard builds an
> installation plan and **Install** runs the installation engine for Arch
> Linux and CachyOS, with the Minimal, Desktop (KDE Plasma) and Tiling (Sway)
> profiles. Simulation is fully covered by tests. Real installations were
> validated in virtual machines (see [Validation](#validation)) but **not on
> real hardware yet**, so they also require `--experimental-install`. Omarchy is not installable from OMI; see
> [Omarchy](#omarchy).

## Usage

```bash
om                                   # main menu -> OmInstaller
om run omi [options]
modules/omi/main.sh [options]
```

| Option | Effect |
|---|---|
| `--dry-run` | force simulation mode |
| `--plan FILE` | load a saved plan and go straight to the summary |
| `--export-plan FILE` | run the wizard, save the plan to `FILE` and exit |
| `--experimental-install` | allow real installations (required until they are validated on real hardware) |

## Modes

OMI changes the system only when **all** of these hold:

- it runs as root
- it runs from the Arch Linux live ISO (`/run/archiso` exists)
- `--dry-run` was not given

Otherwise it runs in **simulation mode**. A screen at startup explains why,
every screen shows `SIMULATION - nothing will be changed`, and every
system-changing command goes through `om::exec::run` in dry-run mode.

## Wizard

| # | Step | Source of choices | Notes |
|---|---|---|---|
| 1 | Distribution | `distros/*/distro.conf` | Arch Linux and CachyOS; Omarchy is listed but not offered ([why](#omarchy)) |
| 2 | Keyboard layout | `*.map.gz` under `/usr/share/kbd/keymaps` | loaded in the live console right away (installation mode only) |
| 3 | Language | UTF-8 entries of `/usr/share/i18n/SUPPORTED` | |
| 4 | Time zone | `/usr/share/zoneinfo/zone1970.tab` + `UTC` | filterable list |
| 5 | Host name | typed | RFC 1123, lowercase |
| 6 | User account | typed | joins `wheel`; root stays locked |
| 7 | Environment | `environments/*/environment.conf` | skipped when the distro defines its own |
| 8 | Boot loader | the distro's `bootloaders` | UEFI only; skipped when there is only one |
| 9 | Disk | `lsblk` + `/dev/disk/by-id` | the whole disk will be erased; see [Disks](#disks) |
| 10 | Home disk | the same disk list, without the system disk | optional: `/home` on a second disk, which is also erased; skipped when the computer has only one disk; see [Disks](#disks) |
| 11 | Partition sizes | `disks/layout.sh` | "Use all the space" (default) or choose the size of the root partition and, with a home disk, of `/home`; see [Partition sizes](#partition-sizes) |
| 12 | Storage | the distro's `filesystems` | ext4 or btrfs; optional LUKS2 encryption with a passphrase of 8+ characters |

Navigation:

- `Esc` (interactive) or `q` (plain lists and menus) goes back one step.
- Backing out of the first step asks whether to leave.
- When input ends (stdin closed), OMI leaves with exit code `130`.

The **summary** lists every value. Selecting a value re-opens its step. From
the summary you can also save the plan to a file (default
`~/.local/share/om/omi/plan.conf`) and start **Install**; see
[Installation](#installation).

## Disks

OMI lists every disk reported by `lsblk` (partitions, optical drives and
loop devices excluded) with its model, size, transport and current contents.

**Identity.** A disk is stored in the plan by a **stable link**, never by
kernel name or position. OMI looks for one in this order:

1. a `/dev/disk/by-id` link with a hardware prefix (`ata-`, `nvme-`, `scsi-`,
   `usb-`, `virtio-`, `mmc-`)
2. any other by-id link (`wwn-`, `nvme-eui.`…)
3. `/dev/disk/by-path`

Partition links are never used.

**A disk is never offered when** it:

- is a compressed RAM device (`zram`) or is read-only
- is smaller than 20 GiB (`OMI_MIN_DISK_BYTES`)
- has no stable identifier

**A disk is "in use" when** it:

- has a mounted file system or active swap anywhere in its tree, including
  partitions and LUKS, LVM or RAID volumes
- has an open `crypt`, `lvm` or `raid` volume
- contains an `iso9660` file system (the installation medium)

In installation mode, "in use" disks are disabled and show the reason. In
**simulation mode** they can be chosen, marked `[in use: simulation only]`, so
the whole flow can be explored on a running system. A plan that names such a
disk is rejected as soon as it is loaded in installation mode.

**Layout.** The system disk is erased completely:

| Partition | Size | Content | Mount |
|---|---|---|---|
| 1 | 1 GiB | EFI system partition, FAT32 | `/boot` |
| 2 | rest of the disk | ext4 or btrfs, optionally inside LUKS2 | `/` |

Btrfs root uses the subvolumes `@` (`/`), `@home`, `@log` (`/var/log`),
`@pkg` (`/var/cache/pacman/pkg`) and `@snapshots` (`/.snapshots`).
Partitions are addressed as `<stable id>-partN`.

**`/home` on its own disk.** With the optional *Home disk* step (plan field
`home_disk`), `/home` goes to a second disk, for example the system on an
NVMe drive and `/home` on a hard disk. That disk is erased completely and
gets one partition:

| Partition | Size | Content | Mount |
|---|---|---|---|
| 1 | the whole disk | the plan's file system (ext4 or btrfs), optionally inside LUKS2 | `/home` |

- The file system and the encryption choice apply to both disks. A btrfs
  root then has no `@home` subvolume; `/home` is a plain btrfs file system
  mounted with `noatime,compress=zstd`.
- An encrypted `/home` is formatted with the same passphrase. OMI also
  creates a random key file, `/etc/cryptsetup-keys.d/home.key` (mode 0400,
  on the encrypted root), adds it as a second key and writes
  `/etc/crypttab`, so the system unlocks `/home` at boot without a second
  prompt. The passphrase keeps working as a fallback.
- The home disk must be a different disk from the system disk and pass the
  same checks (stable ID, 20 GiB or more, not in use).
- Only whole-disk layouts exist. Reusing an existing partition, or keeping
  the data of a previous `/home`, is not supported: the disk is always
  erased.

### Partition sizes

By default the root partition takes everything the system disk has left after
the 1 GiB ESP, and `/home` (when it has a disk) takes the whole disk. The
*Partition sizes* step makes them smaller; the plan fields are `root_size`
and `home_size`, **whole GiB**, empty meaning "all the space".

- Limits: root from 10 GiB (`OMI_MIN_ROOT_GIB`) up to what the disk holds
  next to the ESP; `/home` from 1 GiB (`OMI_MIN_HOME_GIB`) up to the disk
  minus the partition table overhead. The step shows both limits and Enter
  takes the largest.
- The space that is not used stays **unallocated**. OMI does not create
  other partitions in it, and the confirmation says how much is left.
- The size applies to the partition itself; a LUKS2 container, or btrfs
  subvolumes, live inside it.
- Choosing another disk drops the size chosen for the previous one.
- The plan validation checks the sizes against the disks again when
  installing, so a plan made for a bigger disk is refused with the limit.
- Sizes are the only layout option: there is no partition editor, no swap
  partition and no way to create partitions beyond these.

**Confirmation.** Before erasing, `omi::confirm::erase` shows the model,
device, stable ID, serial, current contents and the layout. The user must
type `ERASE <kernel name>` (for example `ERASE nvme0n1`); anything else,
including empty input, cancels. It probes the disks again first, so a disk
that became unusable in the meantime is refused. When `/home` has its own
disk, that disk gets a second, separate confirmation (`ERASE sdb`): typing
the first one never covers it.

## Installation

**Install** passes these gates in order; any of them stops it:

1. Missing secrets are asked. Plans loaded from a file have none.
2. The plan is validated again, disks included, in the current mode.
3. In installation mode, `--experimental-install` must have been given.
4. The typed erase confirmation.

The engine then runs 14 steps. Every command that changes the system goes
through `om::exec::run`.

| # | Step | What it does |
|---|---|---|
| 1 | preflight | checks root, live ISO, UEFI, network and required commands; enables NTP |
| 2 | partition | `wipefs`, `sgdisk --zap-all`, GPT with ESP (`ef00`) and root (`8300`, or `8309` when encrypted), of the chosen size or the rest of the disk; the same for the home disk when there is one (a single partition) |
| 3 | encrypt | `cryptsetup luksFormat` (LUKS2) and `open` as `omi-root` (and `omi-home`); the passphrase is passed through stdin, byte for byte |
| 4 | format | FAT32 for the ESP, ext4 or btrfs for root (and for `/home`) |
| 5 | mount | btrfs subvolumes with `noatime,compress=zstd`; ESP at `/boot`; the home disk at `/home` |
| 6 | repositories | distribution hook (Arch uses the live ISO's mirrors) |
| 7 | packages | `pacstrap -K`, see below |
| 8 | fstab | `genfstab -U` |
| 9 | system | time zone, clock, locale, console keymap, host name, hosts; `sd-encrypt` hooks when encrypted; `mkinitcpio -P`; key file and `/etc/crypttab` for an encrypted home disk; enables NetworkManager and `fstrim.timer` |
| 10 | users | user in `wheel` with the hashed password (`chpasswd -e`), root locked, `/etc/sudoers.d/10-wheel` checked with `visudo` |
| 11 | bootloader | removes the firmware entries of the erased partitions; systemd-boot (`bootctl install` plus a loader entry) or GRUB (`grub-install`, `grub-mkconfig`); firmware entry with `efibootmgr`, see [Boot entries](#boot-entries) |
| 12 | environment | the profile's files, the [keyboard layout](#keyboard-layout) of graphical sessions, the profile's services |
| 13 | post_install | distribution hook |
| 14 | finalize | copies the transcript to `/var/log/omi/install.log`, unmounts, closes LUKS (`/home` first) |

### After the installation

Launched by OM (`om`, or `om run omi`), OMI does not unmount the new system at
the end of a real installation. It keeps it mounted, describes it in the
handoff file OM gave it (`OM_HANDOFF_FILE`) and returns to OM, which can offer
to set up another module inside it, then asks `omi --release FILE` to unmount
it and asks about the restart. See
[Handoff](architecture.md#handoff). OMI itself knows nothing about the other
module. Standalone (`modules/omi/main.sh`) and in simulation, OMI unmounts and
asks about the restart itself, as before.

### Boot entries

The firmware entry is named after the distribution and points at the new
ESP (partition 1). Both boot loaders install their files from the chroot
without touching the firmware, and OMI creates the entry with `efibootmgr`
from the live system:

- inside a chroot, `bootctl` cannot see udev, and the entry it writes names
  no partition (an all-zero GUID)
- `grub-install` does not register itself when an entry with the same label
  and path already exists, even one for another disk or for an erased
  partition

Before the disk is erased, OMI records its partition GUIDs; the firmware
entries that pointed at them are removed before the new one is created.
Entries of other disks are never touched.

### Keyboard layout

Graphical sessions do not read the console keymap. OMI translates it to an
XKB layout with systemd's `kbd-model-map`, the table `localectl set-keymap`
uses, and writes `/etc/X11/xorg.conf.d/00-keyboard.conf` in the format
`systemd-localed` uses (Xorg, Plasma and its login manager read it). Sway
does not, so profiles with `keyboard=sway` also get
`/etc/sway/config.d/10-omi-keyboard.conf`. A keymap the table does not know
leaves graphical sessions on their default layout, with a warning.

**Kernel command line:**

- Not encrypted: `root=UUID=<uuid> rw`.
- Encrypted: `rd.luks.name=<luks-uuid>=omi-root root=/dev/mapper/omi-root rw`.
- Btrfs also adds `rootflags=subvol=@`.

**Packages** come from data files:

- `distros/<id>/packages/base.list`
- extras in `distros/<id>/packages/extras.conf`:
  - `dosfstools`
  - the file system tools
  - `grub` + `efibootmgr` for GRUB
  - `intel-ucode` or `amd-ucode`, depending on the CPU
- `environments/<id>/packages.list`

**Transcript.** Each run writes `~/.local/share/om/omi/install-<timestamp>.log`
(mode 600). It holds step output, OMI's log lines, command output and, in
simulation, every `[dry-run]` command together with the content of every
file the installation would write. Secrets never appear: they travel on stdin,
which is never logged.

**Failures.** The engine stops at the first failing step and unmounts the
target. It also closes the LUKS volume and reports the step and the
transcript. The disks may be partially written.

## Distributions

| | Arch Linux | CachyOS |
|---|---|---|
| Repositories | the live ISO's | CachyOS optimized repositories for the CPU level, above `[core]` |
| Kernel | `linux` | `linux-cachyos` |
| Default file system | ext4 | btrfs |
| pacstrap keyring | fresh (`pacstrap -K`) | copied from the live system (holds the CachyOS key) |
| Extra packages | none | `cachyos-keyring`, the mirror lists, `cachyos-settings` |

**CachyOS repositories.** OMI follows the **manual** method of the CachyOS
wiki ([Optimized repositories](https://wiki.cachyos.org/features/optimized_repos/),
"Adding Our Repositories to an Existing Arch Linux Install"). It never runs
the `cachyos-repo.sh` script, because OM does not execute unverified remote
scripts.

1. In the live system it imports and locally signs the key
   `F3B607488DB35A47` from `keyserver.ubuntu.com`.
2. It temporarily adds `[cachyos]` with
   `Server = https://mirror.cachyos.org/repo/$arch/$repo`.
3. It installs `cachyos-keyring` and the mirror lists from that repository;
   pacman verifies them with the imported key.
4. It replaces the temporary block with the sections for the CPU level,
   placed right before `[core]`:

   | CPU level | Sections |
   |---|---|
   | x86-64-v4 | `[cachyos-v4]`, `[cachyos-core-v4]`, `[cachyos-extra-v4]`, `[cachyos]` |
   | x86-64-v3 | `[cachyos-v3]`, `[cachyos-core-v3]`, `[cachyos-extra-v3]`, `[cachyos]` |
   | older | `[cachyos]` |

   The level is read from `/lib/ld-linux-x86-64.so.2 --help`. v4 also requires
   the `avx512f` CPU flag, because the CachyOS wiki warns that some Intel CPUs
   report v4 without being able to run AVX-512. The `znver4` repositories are
   not used yet (Zen 4/5 get v4).
5. It sets pacman's `Architecture` option to the level's architectures
   (`x86_64 x86_64_v3`, or `x86_64 x86_64_v3 x86_64_v4` for v4; the v4
   repositories also carry v3 packages). Arch's pacman, the one on the live
   ISO, refuses `x86_64_v3`/`x86_64_v4` packages otherwise; the wiki's manual
   method gets around it by installing CachyOS's own pacman first.
6. After `pacstrap`, the same sections and architectures are written to the
   new system's `/etc/pacman.conf` and its keyring is populated.

Blocks are written between `# BEGIN/END OMI repositories` markers, so
running the step again replaces them instead of duplicating them.

## Validation

On 2026-12-11 real installations ran in QEMU virtual machines (UEFI firmware,
virtio disk, KVM) booted from the official Arch Linux ISO (2026.12.01),
with OM installed by `curl -fsSL https://www.oarpy.com/om | bash`. Each
installed system was booted, unlocked and logged into:

| Distribution | Profile | Storage | Boot loader | Keymap |
|---|---|---|---|---|
| Arch Linux | Minimal | ext4, encrypted | systemd-boot | us |
| CachyOS | Minimal | btrfs | GRUB | us |
| Arch Linux | Desktop (Plasma) | btrfs, encrypted | GRUB | es |
| CachyOS | Tiling (Sway) | btrfs, encrypted | systemd-boot | us |

The runs found four problems, fixed in OMI 0.7.2: CachyOS packages refused by
pacman (`Architecture`), no keyboard layout in graphical sessions, GRUB not
registered when an entry with its name already existed, and systemd-boot
registered without a partition.

## Omarchy

Omarchy is listed in the distribution step but **cannot be chosen**.

The phase 2 design planned to install a base Arch system and then run
Omarchy's official installer, pinned to a verified version. That matched
Omarchy 3. **Omarchy 4** changed its distribution model:

- The only documented installation method is its own ISO: "Omarchy is
  installed using an ISO" ([Getting Started](https://omarchy.org/manual/getting-started/)).
  On Apple Silicon there is a separate macOS installer.
- The 4.x manual has no method to install on top of an existing Arch system.
  The `curl … | bash` installer of Omarchy 3 is gone.
- Omarchy 4 is a pacman package (`omarchy`) from its own repository, with
  `omarchy-keyring`. Its ISO also lays down configuration under
  `/etc/omarchy` and runs a first-boot owner setup.

Re-creating that by hand (adding the repository and installing the
packages) would invent an installation method Omarchy does not support, so
OMI does not do it. The menu points to the official ISO instead.

Options for the future:

- **Unattended Omarchy ISO.** The ISO "can also install completely on its
  own… when it's handed its configuration on a second drive"
  ([Unattended Installs](https://omarchy.org/manual/unattended-installs/)).
  OMI could export its plan in that format.
- **Official support.** Add an adapter if Omarchy documents installing on
  top of Arch again.

## Known limitations

- Real installations were validated in virtual machines only, not on real hardware; `--experimental-install` is required.
- UEFI only; BIOS/MBR is not supported.
- The whole disk is erased; there is no manual partitioning or dual boot.
- No swap partition or swap file (zram can be added later).
- No proprietary NVIDIA drivers.
- CachyOS `znver4` repositories are not used; Zen 4/5 use v4.

## Environment profiles

Profiles install **stock** packages from the official repositories, with no
theming. Customization belongs to OMS.

| Profile | Packages | Login | Services |
|---|---|---|---|
| Minimal | none | console | none |
| Desktop (KDE Plasma) | `plasma-meta`, `konsole`, `dolphin`, PipeWire, Noto fonts, `xdg-user-dirs` | Plasma Login Manager (pulled in by `plasma-meta`) | `plasmalogin.service` |
| Tiling (Sway) | `sway`, `swaybg`, `swayidle`, `swaylock`, `foot`, `wmenu`, `xdg-desktop-portal-wlr`, `polkit`, `greetd`, `greetd-tuigreet`, PipeWire, Noto fonts, `xdg-user-dirs` | greetd + tuigreet, starting `sway` | `greetd.service` |

A profile is a directory `environments/<id>/` with:

- `environment.conf`: `id`, `name`, `description`, `order`, `available`, and
  optionally `unavailable_reason`, `services` and `keyboard` (`sway`: also
  write the keyboard layout for Sway)
- `packages.list`
- an optional `files/` tree, copied into the new system with mode 0644 (for
  example, Tiling ships `files/etc/greetd/config.toml`)

Files in `files/` must never contain secrets.

Graphics drivers beyond what the packages pull in (Mesa) are not installed.
Proprietary NVIDIA drivers are not handled yet.

`make check-packages` (`scripts/check-packages.sh`) verifies, on an Arch-based
system, that every package OMI installs exists in `core`, `extra` or
`multilib`.

## Plan file

```ini
# OMI installation plan. Contains no passwords.
plan_version=1
distro=archlinux
keymap=us
locale=en_US.UTF-8
timezone=UTC
hostname=om
username=alice
environment=minimal
bootloader=systemd-boot
disk=/dev/disk/by-id/ata-Samsung_SSD_870_EVO_500GB_S1234
filesystem=btrfs
encrypt=true
```

- The plan is written atomically with mode `600`. It is parsed with
  `om::kv::parse` and never sourced.
- Loading a plan rejects unknown keys and any other `plan_version`, and
  validates every field.
- **No passwords are ever written.** The user's password is hashed as soon as
  it is entered (SHA-512 crypt, `openssl passwd -6`, fed through stdin), kept
  in memory only, and never logged.
- The **LUKS passphrase** is needed in clear text when the disk is formatted,
  so it is kept in memory only and never logged or written.
- A plan loaded with `--plan` therefore shows "password not set" and, if
  encrypted, "passphrase not set".

## Layout

```text
modules/omi/
├── module.conf, main.sh     entry point: CLI, modes, flow
├── config.sh                defaults and data sources
├── catalog.sh               distributions and environment profiles
├── plan/                    model.sh, validate.sh, sources.sh, secrets.sh
├── disks/                   probe.sh (detection, eligibility), layout.sh
├── tui/                     wizard.sh, summary.sh, confirm-erase.sh, install.sh, steps/<step>.sh
├── installation/            engine.sh, helpers.sh and the step files
├── distros/<id>/            distro.conf, distro.sh (hooks), packages/
└── environments/<id>/       environment.conf, packages.list, files/
```

A wizard step is a function `omi::step::<name>` that returns `0` (next),
`1` (back) or `3` (nothing to ask; keep going in the same direction).

### Test hooks

| Variable | Default |
|---|---|
| `OMI_KEYMAPS_DIR` | `/usr/share/kbd/keymaps` |
| `OMI_LOCALES_FILE` | `/usr/share/i18n/SUPPORTED` |
| `OMI_ZONE_TAB` | `/usr/share/zoneinfo/zone1970.tab` |
| `OMI_DEV_ROOT` | empty (prefix for `/dev/disk/by-*`) |
| `OMI_MIN_DISK_BYTES` | `21474836480` (20 GiB) |
| `OMI_TARGET` | `/mnt` |
| `OMI_LDSO` | `/lib/ld-linux-x86-64.so.2` (CPU level for CachyOS) |
| `OMI_LIVE_PACMAN_CONF` | `/etc/pacman.conf` |

The tests put a fake `lsblk` first in `PATH` (`tests/fixtures/omi/bin`) and
use a fake `/dev/disk` tree (`tests/fixtures/omi/devroot`).

The shared hooks of `core/lib/system.sh` (`OM_LIVE_ISO_MARKER`,
`OM_SYS_EUID`, …) also apply.
