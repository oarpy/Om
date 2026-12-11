# OMI — OmInstaller

OMI installs a supported Linux distribution through a guided TUI. It is an
independent module: it needs only OM's shared layer (`core/lib` +
`core/tui`) and never OMS.

> **Status: phase 2.2.** The wizard builds, validates and saves an
> installation plan. Disk setup (2.3) and the installation engine (2.4) are
> not implemented yet, so **OMI does not install anything yet**.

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

Navigation:

- `Esc` (interactive) or `q` (plain lists and menus) goes back one step.
- Backing out of the first step asks whether to leave.
- When input ends (stdin closed), OMI leaves with exit code `130`.

The **summary** lists every value. Selecting a value re-opens its step. From
the summary you can also save the plan to a file (default
`~/.local/share/om/omi/plan.conf`). **Install** stays disabled until phase 2.4.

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
```

- The plan is written atomically with mode `600`. It is parsed with
  `om::kv::parse` and never sourced.
- Loading a plan rejects unknown keys and any other `plan_version`, and
  validates every field.
- **No passwords are ever written.** The user's password is hashed as soon as
  it is entered (SHA-512 crypt, `openssl passwd -6`, fed through stdin), kept
  in memory only, and never logged. A plan loaded with `--plan` therefore
  shows "password not set".

## Layout

```text
modules/omi/
├── module.conf, main.sh     entry point: CLI, modes, flow
├── config.sh                defaults and data sources
├── catalog.sh               distributions and environment profiles
├── plan/                    model.sh, validate.sh, sources.sh, secrets.sh
├── tui/                     wizard.sh, summary.sh, steps/<step>.sh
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

The shared hooks of `core/lib/system.sh` (`OM_LIVE_ISO_MARKER`,
`OM_SYS_EUID`, …) also apply.
