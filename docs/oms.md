# OMS — OmShell

OMS configures and manages the desktop of an **already installed**,
pacman-based system. It is an independent module: it needs only OM's shared
layer (`core/lib` + `core/tui`), never OMI, and it does not assume the system
was installed with OMI.

> **Status: phase 3 (OMS Core).** The foundation works: system detection,
> user settings, the component registry, package management and
> configuration deployment. The environments are only **declared**: Hyprland
> and Niri install just their compositor, and Umbriel is not defined yet.
> Their full package sets, configuration and visual identity are phase 4.

## Usage

```bash
om                       # main menu -> OmShell
om run oms [options] [command]
modules/oms/main.sh [options] [command]
```

| | |
|---|---|
| `status` | print the system overview and the state of every component |
| `--dry-run` | simulate: show what would be done without changing anything |

OMS runs as your normal user. Packages are installed with
`sudo pacman -S --needed`, which asks for your password itself; OMS never
sees it.

## What OMS detects

Detection is read-only.

| Item | Source |
|---|---|
| Distribution | `/etc/os-release` |
| Package manager | `pacman`; an AUR helper (`paru`, `yay`) is reported but never used |
| Session | `XDG_CURRENT_DESKTOP` and `XDG_SESSION_TYPE` |
| Running environment | the session name, matched against each environment's `session` names |
| Installed environments | each environment's `detect_package` |

OMS does not build AUR packages: that would run unverified remote code.

## Components

A component is anything OMS can manage. Today that means desktop
environments; appearance and application sets come later. Each one is a
directory with data only:

```text
<id>/
├── component.conf           metadata
├── packages/required.list   packages the component needs
├── packages/optional.list   packages offered but not required
└── config/                  files deployed under ~/.config/
```

`component.conf` fields:

| Field | Meaning |
|---|---|
| `id`, `name`, `description` | required; `id` must equal the directory name |
| `type` | `environment` or `component` |
| `order` | position in the lists |
| `available` | `true` or `false`, with `unavailable_reason` when false |
| `session` | (environments) `XDG_CURRENT_DESKTOP` names, comma-separated |
| `detect_package` | (environments) the package that means "installed" |

Components are discovered in `modules/oms/environments/`. Invalid ones are
skipped and listed by `status`.

### State

The state is always computed from the system, never from a record that
could go stale:

| State | Meaning |
|---|---|
| Up to date | every required package is installed and every file is identical |
| Partially applied | some packages or files are in place |
| Not applied | none are |

Optional packages never change the state.

### Applying

**Apply** shows what will happen, asks whether to add the optional packages
(default no), and asks for confirmation (default no). Then it:

1. installs only the missing packages (`pacman --needed`)
2. deploys only the files that differ, with mode 0644

A file that already exists and differs is first copied to
`~/.local/share/om/oms/backups/<timestamp>/<original path>`.

Applying twice does nothing the second time. If the package installation
fails or is cancelled, no file is written.

### Environments

| Environment | State in phase 3 |
|---|---|
| Hyprland | available; requires `hyprland` and `xdg-desktop-portal-hyprland` |
| Niri | available; requires `niri` |
| Umbriel | listed, not available: its composition is not specified yet |

**Manage with OMS** stores the chosen environment in the settings. It
changes nothing else yet; phase 4 uses it.

## Settings

`~/.config/om/oms.conf` is a `key=value` file, parsed safely and written
atomically with mode 600. Unknown keys and invalid values are ignored with a
warning in the log.

| Key | Value |
|---|---|
| `environment` | id of the environment OMS manages |

## Layout

```text
modules/oms/
├── module.conf, main.sh    entry point: CLI and flow
├── config.sh               paths
├── settings.sh             user settings
├── detect.sh               running and installed environments
├── components/             registry.sh (discovery), manager.sh (inspect, apply)
├── tui/                    menu.sh, status.sh, components.sh
└── environments/<id>/      component.conf, packages/, config/
```

Package queries, installation, file deployment and `key=value` files come
from the shared layer: `om::pkg::*`, `om::fs::*` and `om::kv::*`.

### Test hooks

| Variable | Default |
|---|---|
| `OMS_COMPONENT_PATHS` | `modules/oms/environments` (colon-separated directories) |

The tests put fake `pacman` and `sudo` commands first in `PATH`
(`tests/fixtures/core/bin`), so no test can reach the real ones.

## Known limitations

- pacman only.
- No removal: OMS does not uninstall packages or delete deployed files.
- Backups are kept but there is no restore screen yet (`om::fs::restore`
  exists in the shared layer).
- On a system managed by another tool (for example Omarchy), deploying
  configuration in phase 4 could replace that tool's files. Backups are
  kept, but OMS does not warn about it yet.
