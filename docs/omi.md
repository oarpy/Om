# OMI — OmInstaller

OMI installs a supported Linux distribution through a guided TUI. It is an
independent module: it needs only OM's shared layer (`core/lib` +
`core/tui`) and never OMS.

> **Status: phase 2.3.** The wizard builds, validates and saves an
> installation plan, including the target disk and the storage layout. The
> installation engine (2.4) is not implemented yet, so **OMI does not install
> or erase anything yet**.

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
| 1 | Distribution | `distros/*/distro.conf` | CachyOS and Omarchy are listed but unavailable until 2.6/2.7 |
| 2 | Keyboard layout | `*.map.gz` under `/usr/share/kbd/keymaps` | loaded in the live console right away (installation mode only) |
| 3 | Language | UTF-8 entries of `/usr/share/i18n/SUPPORTED` | |
| 4 | Time zone | `/usr/share/zoneinfo/zone1970.tab` + `UTC` | filterable list |
| 5 | Host name | typed | RFC 1123, lowercase |
| 6 | User account | typed | joins `wheel`; root stays locked |
| 7 | Environment | `environments/*/environment.conf` | skipped when the distro defines its own |
| 8 | Boot loader | the distro's `bootloaders` | UEFI only; skipped when there is only one |
| 9 | Disk | `lsblk` + `/dev/disk/by-id` | the whole disk will be erased; see [Disks](#disks) |
| 10 | Storage | the distro's `filesystems` | ext4 or btrfs; optional LUKS2 encryption with a passphrase of 8+ characters |

Navigation:

- `Esc` (interactive) or `q` (plain lists and menus) goes back one step.
- Backing out of the first step asks whether to leave.
- When input ends (stdin closed), OMI leaves with exit code `130`.

The **summary** lists every value. Selecting a value re-opens its step. From
the summary you can also save the plan to a file (default
`~/.local/share/om/omi/plan.conf`). **Install** stays disabled until phase 2.4.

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

**Layout.** Phase 2 erases the whole disk:

| Partition | Size | Content | Mount |
|---|---|---|---|
| 1 | 1 GiB | EFI system partition, FAT32 | `/boot` |
| 2 | rest of the disk | ext4 or btrfs, optionally inside LUKS2 | `/` |

Btrfs root uses the subvolumes `@` (`/`), `@home`, `@log` (`/var/log`),
`@pkg` (`/var/cache/pacman/pkg`) and `@snapshots` (`/.snapshots`).
Partitions are addressed as `<stable id>-partN`.

**Confirmation.** Before erasing, `omi::confirm::erase` shows the model,
device, stable ID, serial, current contents and the layout. The user must
type `ERASE <kernel name>` (for example `ERASE nvme0n1`); anything else,
including empty input, cancels. It probes the disks again first, so a disk
that became unusable in the meantime is refused. The **Install** action that
uses it arrives with the engine in phase 2.4.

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
├── tui/                     wizard.sh, summary.sh, confirm-erase.sh, steps/<step>.sh
├── distros/<id>/distro.conf
└── environments/<id>/environment.conf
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

The tests put a fake `lsblk` first in `PATH` (`tests/fixtures/omi/bin`) and
use a fake `/dev/disk` tree (`tests/fixtures/omi/devroot`).

The shared hooks of `core/lib/system.sh` (`OM_LIVE_ISO_MARKER`,
`OM_SYS_EUID`, …) also apply.
