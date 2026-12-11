# OMS — OmShell

OMS configures and manages the desktop of an **already installed**,
pacman-based system. It is an independent module: it needs only OM's shared
layer (`core/lib` + `core/tui`), never OMI, and it does not assume the system
was installed with OMI.

> **Status: phase 4.1 (stock environments).** Umbriel, Niri and Hyprland can
> be installed with the programs their default configuration expects. OMS
> writes **no configuration** for them yet and there is **no visual identity**
> yet: both need decisions that are still open; see
> [Open decisions](#open-decisions).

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
├── config/                  files deployed under ~/.config/
└── notes.txt                what to know after applying (shown by OMS)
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
| `requires` | other components applied together with this one, comma-separated |

Components are discovered in `modules/oms/environments/` and
`modules/oms/packages/` (shared package sets). Invalid ones are skipped and
listed by `status`.

**Requirements.** A component is inspected and applied together with the
components it requires: package lists and files are merged, requirements
first, without duplicates. A component whose requirement is unknown or
unavailable becomes unavailable itself and shows why.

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
3. shows the component's notes as next steps

If a **required** package is not in your sync databases (the system needs an
update, or the mirror lags behind the official repositories), OMS says which
one and installs nothing. Optional packages in that situation are skipped
and reported.

A file that already exists and differs is first copied to
`~/.local/share/om/oms/backups/<timestamp>/<original path>`.

Applying twice does nothing the second time. If the package installation
fails or is cancelled, no file is written.

### Environments

Each environment installs its compositor plus the programs its **packaged
default configuration** runs, so the stock session works: a terminal, a
launcher and the media keys. The package names come from each project's
default configuration and from the Arch package pages.

| Environment | Required | Optional |
|---|---|---|
| Umbriel | `umbriel`, `kitty`, `noctalia` | `upower`, `power-profiles-daemon` |
| Niri | `niri`, `alacritty`, `fuzzel`, `waybar`, `swaylock`, `xdg-desktop-portal-gtk`, `xdg-desktop-portal-gnome` | `mako`, `swaybg`, `xwayland-satellite`, `noctalia` |
| Hyprland | `hyprland`, `xdg-desktop-portal-hyprland`, `kitty`, `hyprlauncher` | `dolphin`, `hyprshutdown`, `waybar`, `hyprpaper`, `noctalia` |

All three require **Desktop base**: PipeWire (`pipewire`, `pipewire-pulse`,
`pipewire-alsa`, `wireplumber`), `playerctl`, `brightnessctl`, `polkit`,
Noto fonts and `xdg-user-dirs`.

| Environment | Session name | Start from a TTY |
|---|---|---|
| Umbriel | `Umbriel` | `start-umbriel` |
| Niri | `niri` | `niri-session` |
| Hyprland | `Hyprland` | `start-hyprland` |

Notes per environment:

- **Umbriel** ([noctalia-dev/umbriel](https://github.com/noctalia-dev/umbriel),
  in `[extra]` since 1.0.0). Its default key bindings use the Noctalia shell
  for the launcher and the volume, media and brightness keys, but Umbriel
  does not start Noctalia by itself. The notes explain the one line to add.
- **Niri** starts `waybar` at login by default.
- **Hyprland** starts no bar by default.

OMS installs no display manager.

**Manage with OMS** stores the chosen environment in the settings. Nothing
uses it yet.

## Open decisions

The rest of phase 4 needs decisions that this project has not made:

1. **Desktop shell and visual identity.** Not chosen yet.
   [Noctalia](https://docs.noctalia.dev/noctalia/v5.7.0/) is packaged in
   `[extra]`, documents Umbriel, Niri and Hyprland, and is what Umbriel's
   defaults expect.
2. **Compositor configuration.** OMS can deploy configuration files, but the
   project has not defined what they should contain, and each file must be
   validated with its compositor (`umbriel config validate`, `niri validate`,
   Hyprland's config check), which needs the compositors installed.
3. **Themes, wallpapers, fonts, icons and applications** are not specified.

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
- No display manager is installed or configured.
- On a system managed by another tool (for example Omarchy), deploying
  configuration could replace that tool's files. Backups are kept, but OMS
  does not warn about it yet. No environment ships configuration today.
