# OMS — OmShell

OMS configures and manages the desktop of an **already installed**,
pacman-based system. It is an independent module: it needs only OM's shared
layer (`core/lib` + `core/tui`), never OMI, and it does not assume the system
was installed with OMI.

> **Status: phase 4.3 (environments and the Oms shell), with a setup wizard.** Umbriel, Niri
> and Hyprland can be installed with the programs their default
> configuration expects, and OM has its own desktop shell, **Oms**, built
> from the sources in this repository. **Nothing here has been installed on a real system
> yet**: the flows are covered by tests with doubles and by dry runs. After
> applying an environment or the Oms shell, OMS connects them and starts the
> session at login by itself; see [After applying](#after-applying).

## Setup wizard

`om run oms` opens with **Install**: a Calamares-style TUI where you choose
what the system should have and install it all at once, instead of applying
components one by one. The old flow stays, as the other entries of the menu
(status, environments, components, AI).

```bash
om run oms                         # menu -> Install
om run oms setup                   # the wizard directly
om run oms setup --list            # categories and items
om run oms setup --desktop hyprland --terminal kitty --browser firefox,zen-browser --yes
om run oms setup --dry-run --desktop niri --yes     # show the commands only
```

**Pages:** Welcome -> Desktop -> Shell -> Login manager -> Terminal -> Browser
-> File manager -> Fonts -> AI agents -> Tools -> Summary -> Install -> Finish.
Check boxes (`[x]`) choose several, radio buttons (`(o)`) one; Space chooses,
Enter or Right goes on, Esc or Left goes back. Items that are already installed
are chosen and locked (uninstalling is not part of the wizard).

**The summary is the only question.** It lists your choices, how many packages
come from the repositories, **every AUR package by name**, the services that
will be enabled and the files that will be replaced, and says the installation
runs with `--noconfirm`.

**Installation** is one transaction: one `pacman` call for the repositories,
one call to the AUR helper, then downloads and builds, files, system files,
services and connections. The `sudo` password is asked once, up front, and kept
alive until the end. It stops at the first failing stage, names it and shows
the log; run it again and it only does what is missing.

**Command line.** One flag per category (`--desktop`, `--shell`, `--login`,
`--terminal`, `--browser`, `--files`, `--fonts`, `--ai`, `--tools`) with an id
list or `none`; `--yes` skips the confirmation; `--selection FILE` and
`--export-selection FILE` load and save a selection; `--list` shows what exists.
With flags only what you name is chosen (no defaults), plus what is installed.
Exit codes: 0 done, 1 an installation stage failed, 2 usage (unknown item,
conflict, a rule not met), 130 input ended.

### The catalog

Data only: a category is `setup/categories/<id>.conf` (`title`, `description`,
`order`, `mode=single|multi`, `default=`) and an item is a component with
`category=<id>`. The apps live in `apps/<id>/`. An item can have:

| File or field | Meaning |
|---|---|
| `packages/required.list` | packages from the repositories |
| `packages/aur.list` | AUR packages (see below) |
| `services.list` | systemd units to **enable** (not start) |
| `login_manager=<unit>` | this item is THE login manager; the one enabled now is disabled first, not removed |
| `system/<path>` | files installed at `/<path>` with `sudo install` (backed up when replaced; mode 0755 only under `usr/local/bin`) |
| `conflicts=a,b` | cannot be chosen together with these |
| `needs_any=a,b` | at least one must be installed or chosen (the Oms shell needs Hyprland or Niri; the AI skills need Claude Code or OpenCode) |
| `requires=` | other components installed together (existing) |

`scripts/check-packages.sh --online` checks every package name against
archlinux.org and, for `aur.list`, against the AUR.

### AUR packages

AUR packages are built from recipes (PKGBUILDs) that nobody at OM reviewed, and
the wizard installs them with `--noconfirm`: **that is a decision you take when
you choose them**, not something OMS does by itself. What OMS does about it:

- they are marked `[AUR]` on the pages, never preselected, and named one by one
  on the summary
- they are built **as your normal user, never as root**: as root, a selection
  with AUR items is refused before anything is installed
- the helper is `paru` or `yay`, whichever is installed; when there is none,
  `paru-bin` is built from the AUR first (the summary says so)
- everything is logged

### Login manager

SDDM is the default of the Login manager page, with the **Oms theme**
(`apps/sddm/system/usr/share/sddm/themes/oms`): one of the shell's four
wallpapers (`oms-mono` by default) under an ink veil, the brand palette of
`shared/assets/brand` (lima, ink, bone and the brand gradient as the only accent),
the Om symbol, a clock, the user, password and session selectors and the power
buttons. To change the wallpaper, edit `background=` in
`/usr/share/sddm/themes/oms/theme.conf`.

- "none" (empty) means *leave the login as it is*; it never removes one.
- When a login manager is in charge (chosen, or already enabled), the session is
  **not** started from tty1, and the block that an earlier run wrote in
  `~/.bash_profile` is removed.
- Only SDDM is shipped. greetd and ly are not, because their service setup is not
  verified.
- **The theme has not been run in a real SDDM**; it is checked for syntax with
  `qmllint` and by tests that its files and colors are consistent.

### Keybindings

The Oms shell's defaults follow Dank Material Shell's where its documentation
states them (https://duxlabs.dev/docs/dms/compositors); nothing else was invented.
Applies to configurations created from now on (`~/.config/oms/binds.json` is not
migrated).

| Key | Action | Before |
|---|---|---|
| `Super+Enter` | open the terminal (`oms-terminal`) | none |
| `Super+Q`, `Alt+F4` | close the window | `Super+C` |
| `Super+Space` | launcher | `Super` alone |
| `Super+V` | clipboard | same |
| `Super+Alt+L` | lock the screen | `Super+L` |
| `Super+Comma` | settings | wallpapers |
| `Super+Y` | wallpapers | none |
| `Super+Tab` | overview | same |
| `Super+W` | toggle floating | `Super+Space` (taken by the launcher) |

Not mapped, because the Oms shell has no such action: DMS's media dashboard,
process list and notifications toggle. `oms-terminal` runs the terminal chosen in
the wizard (`terminal=` in `~/.config/om/oms.conf`) and only ever runs terminals
of the catalog. A test asserts that no key combination is bound twice.

### Inside OMI's installation

When OMI is launched by OM, OM offers the wizard at the end of the installation:
it runs interactively inside the new system, as the new user, with a temporary
passwordless `sudo` rule that is removed afterwards (see
[architecture.md](architecture.md#handoff)).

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

The AI subsystem (AI agents, Engram, skills, agents and orchestrators) has
its own document: [ai.md](ai.md).

OMS runs as your normal user. Packages are installed with
`sudo pacman -S --needed`, which asks for your password itself; OMS never
sees it.

## What OMS detects

Detection is read-only.

| Item | Source |
|---|---|
| Distribution | `/etc/os-release` |
| Package manager | `pacman`; an AUR helper (`paru`, `yay`) is reported and used only for AUR items you choose in the setup wizard |
| Session | `XDG_CURRENT_DESKTOP` and `XDG_SESSION_TYPE` |
| Running environment | the session name, matched against each environment's `session` names |
| Installed environments | each environment's `detect_package` |

AUR packages are built only for items you choose in the [setup wizard](#setup-wizard),
see [AUR](#aur-packages).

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
├── git/<name>.conf          a git repository pinned to a commit
├── downloads/<name>.conf    a file or archive pinned by SHA-256
├── builds/<name>.conf       a program built from sources in this module
├── trees/<name>.conf        a directory of this module installed elsewhere
└── notes.txt                what to know after applying (shown by OMS)
```

`component.conf` fields:

| Field | Meaning |
|---|---|
| `id`, `name`, `description` | required; `id` must equal the directory name |
| `type` | `environment`, `component`, `tool`, or the AI kinds `skill`, `agent`, `orchestrator` |
| `order` | position in the lists |
| `available` | `true` or `false`, with `unavailable_reason` when false |
| `session` | (environments) `XDG_CURRENT_DESKTOP` names, comma-separated |
| `detect_package` | (environments) the package that means "installed" |
| `requires` | other components applied together with this one, comma-separated |

Components are discovered in `modules/oms/environments/`,
`modules/oms/packages/` (shared package sets), `modules/oms/appearance/` and
the AI directories under `modules/oms/ai/`.

**File destinations.** `config/` goes to `~/.config/`. Other subsystems
register "file providers" that map a component's files to other absolute
destinations; the AI subsystem uses one to reach each agent's directories. Invalid ones are skipped and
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
| Up to date | every required package is installed, every pinned source is in place and every file is identical |
| Partially applied | some packages or files are in place |
| Not applied | none are |

Optional packages never change the state.

### Applying

**Apply** shows what will happen, asks whether to add the optional packages
(default no), and asks for confirmation (default no). Then it:

1. installs only the missing packages (`pacman --needed`)
2. fetches and verifies the pinned sources that are not in place
3. deploys only the files that differ, with mode 0644
4. shows the component's notes as next steps

If a **required** package is not in your sync databases (the system needs an
update, or the mirror lags behind the official repositories), OMS says which
one and installs nothing. Optional packages in that situation are skipped
and reported.

A file that already exists and differs is first copied to
`~/.local/share/om/oms/backups/<timestamp>/<original path>`.

Applying twice does nothing the second time. If the package installation
fails or is cancelled, no file is written.

### Pinned sources

Software without a package in the official repositories can be declared as
a pinned source. OMS never runs a remote installer and never follows
"latest".

| Kind | Manifest | Pinned by | In place when |
|---|---|---|---|
| git | `git/<name>.conf`: `url`, `commit`, `root`, `dest` | full commit id | the checkout's `HEAD` is that commit |
| file | `downloads/<name>.conf` with `type=file`: `url`, `sha256`, `root`, `dest`, `mode` | SHA-256 | the installed file has that SHA-256 |
| archive | `downloads/<name>.conf` with `type=archive`: `url`, `sha256`, `root`, `dest`, `members` | SHA-256 | `<dest>/.om-source` holds that SHA-256 |
| archive-file | same, with `type=archive-file`: the first file matching `members` is installed **as** `dest` with `mode` (a binary inside a tarball) | SHA-256 of the archive | a record in `~/.local/share/om/oms/state/` holds the archive's SHA-256 and the installed file's SHA-256, and the file on disk still has it |

| go build | `builds/<name>.conf` with `type=go`: `source`, `package`, `root`, `dest`, `mode` | a checksum of the whole source tree | a record holds that checksum and the built file's SHA-256, and the file on disk still has it |

`trees/<name>.conf` (`source`, `root`, `dest`, `exclude`) is not a download:
it installs a directory of the OMS module file by file, like `config/`.
Long file lists are summarized on screen.

- `url` and `sha256` can be given per machine (`uname -m`):
  `url_x86_64`, `sha256_x86_64`, `url_aarch64`, …
- `members` are glob patterns of the files to install from the archive,
  flattened into `dest`. Archives are unpacked with `bsdtar`.
- Roots: `bin` is `/usr/local/bin` (written with `sudo install` when it is
  not writable), `fonts` is `~/.local/share/fonts`, `src` is `~/.local/src`.
- Only https URLs are accepted. A download whose checksum differs is
  deleted and nothing is installed.
- A manifest that is unsafe or has no download for this machine **blocks**
  the component, and the reason is shown.

### Oms shell

The **Oms shell** is OM's own desktop shell: bar, launcher, notifications,
wallpapers and themes, built on Quickshell, for **Hyprland and Niri**. Its
sources live in this repository, in `modules/oms/shell/`. It drives the
compositor through **omctl**, whose sources are in `modules/oms/omctl/`.

Both are free software under the **GNU AGPL v3** and are modified versions
of existing programs. Each directory has a `LICENSE` and a `NOTICE` file
that state it. **The license requires those two files to be kept.**

The `oms-shell` component installs everything from this repository:

| Piece | Source | How |
|---|---|---|
| 55 packages | official repositories | pacman |
| Shell files → `~/.local/src/oms` | `modules/oms/shell/` (without the backend sources) | copied file by file, with backups |
| `oms` → `/usr/local/bin` | `modules/oms/shell/backend` | built with `go build`; Go fetches the third-party modules and verifies them against `go.sum` |
| `omctl` → `/usr/local/bin` | `modules/oms/omctl` | built with `go build`, like `oms` |
| Phosphor Icons and League Gothic → `~/.local/share/fonts/om/` | their upstream archives | pinned SHA-256 |

Six extra languages for text recognition are optional packages. No prebuilt
binary is downloaded.

**Versions.** The Oms shell and omctl are both at **1.0.0**
(`modules/oms/shell/version` and `modules/oms/omctl/VERSION`). The build
stamps them, so `oms version` and `omctl version` report them.

**The four themes.** The shell derives its colours from the wallpaper, so
each theme is one of the four wallpapers in `assets/wallpapers_example`:
`oms-red`, `oms-mono`, `oms-retro-dark` and `oms-retro-light`. They are
original images with the Om logo, generated by `scripts/shell-wallpapers.sh`.
The only preset is `Oms Default` and the only fixed colour set is Gruvbox.

What OMS deliberately does **not** do, and the notes tell the user:

- Change services, or add the user to the `input` group that `omctl` may
  need.

Things to know:

- **Compiled and tested, never started.** Both programs build, `go vet` is
  clean and their Go tests pass; QML and JSON syntax were checked
  (`make shell-check`). Neither has been run on a desktop.
- **It does not support Umbriel.** On Umbriel the shell is still Noctalia.
- The shell does not update itself and contacts no update server; it is
  updated through OM.
- Mods declare the shell versions they support against Oms's own version.
- Starting the shell stops other notification daemons and starts EasyEffects.

Maintenance scripts:

- `scripts/shell-wallpapers.sh`
- `scripts/shell-check.sh` (`make shell-check`): builds, vets and tests both
  programs, and checks QML and JSON syntax. Go runs with a scrubbed
  environment, because some of their tests act on the real desktop when
  they can reach it.

### Environments

Each environment installs its compositor plus the programs its **packaged
default configuration** runs, so the stock session works: a terminal, a
launcher and the media keys. The package names come from each project's
default configuration and from the Arch package pages.

| Environment | Required | Optional |
|---|---|---|
| Umbriel | `umbriel`, `kitty`, `noctalia` | `upower`, `power-profiles-daemon` |
| Niri | `niri`, `alacritty`, `fuzzel`, `waybar`, `swaylock`, `xdg-desktop-portal-gtk`, `xdg-desktop-portal-gnome` | `mako`, `swaybg`, `xwayland-satellite` |
| Hyprland | `hyprland`, `xdg-desktop-portal-hyprland`, `kitty`, `hyprlauncher` | `dolphin`, `hyprshutdown`, `waybar`, `hyprpaper` |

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

OMS installs no display manager. See [After applying](#after-applying) for
how a session starts without one.

### After applying

After an environment or the Oms shell is applied successfully, OMS does two
things by itself (`components/session.sh`). Neither can make the apply fail:
the packages and files are already in place, and any problem is reported with
the command to run by hand.

1. **It connects the Oms shell to the compositors.** For every compositor the
   shell supports (`compositors=` in the `oms-shell` component: Hyprland and
   Niri) that is installed, OMS runs `oms install <compositor>`, which adds
   one line to that compositor's configuration. It works in either order,
   because it is checked after each apply and only once `oms` is built. The
   line points to a file the shell writes only after it first runs, so OMS
   also leaves a **starter file** in `~/.local/share/oms/` (`hyprland.conf`,
   `hyprland.lua` or `niri.kdl`, from `appearance/oms-shell/starter/`) that
   starts `oms` and gives a terminal (`Super+Enter` through `oms-terminal`), closes
   windows (`Super+Q`) and, in Niri, a way out (`Mod+Shift+E`). It is created only when absent and the shell
   replaces it.
2. **It starts the session at login.** A block between `# BEGIN OMS session`
   and `# END OMS session` in `~/.bash_profile` runs the environment's
   `session_command` (`start-hyprland`, `niri-session`, `start-umbriel`) when
   you log in on **tty1**, outside a graphical session. It is `exec`, so
   leaving the session returns to the login prompt, and the password is still
   asked: there is no automatic login. Applying another environment replaces
   the block. The rest of the file is never touched, and the previous file is
   backed up like every replaced file.

Set `session_autostart=false` in the [settings](#settings) to skip the second
step. To undo it later, delete the block.

OMS only writes `~/.bash_profile`, so it assumes bash is the login shell.

**Manage with OMS** stores the chosen environment in the settings. Nothing
uses it yet.

## Open points

- **Nothing has run on a real system.** Applying an environment or the Oms
  shell needs a first real run to confirm it.
- **Umbriel has no OM shell.** The Oms shell does not support it.
- **The Oms shell has never been started.** Its backend builds and passes
  its tests, but nothing was checked on a running desktop.
- **The automatic connection and session start have not run on a real
  desktop.** They are covered by tests with a double for `oms`. In
  particular, the starter files use the syntax of the compositors' own
  configurations and of the generators in `modules/oms/omctl`, but were not
  loaded by a real Hyprland or Niri.
- **Compositor configuration.** OMS can deploy configuration files, but
  their content is not defined, and each file must be validated with its
  compositor, which needs the compositors installed.
- **Icons and applications** are not specified.
- **License.** `modules/oms/shell/` and `modules/oms/omctl/` are AGPL-3.0. The rest of the OM
  repository has no license file yet.

## Settings

`~/.config/om/oms.conf` is a `key=value` file, parsed safely and written
atomically with mode 600. Unknown keys and invalid values are ignored with a
warning in the log.

| Key | Value |
|---|---|
| `environment` | id of the environment OMS manages |
| `ai_targets` | AI agents OMS sets up: empty (all installed), `none`, or a comma list |
| `session_autostart` | `true` (default) or `false`: start the applied environment when you log in on tty1 |

## Layout

```text
modules/oms/
├── module.conf, main.sh    entry point: CLI and flow
├── config.sh               paths
├── settings.sh             user settings
├── detect.sh               running and installed environments
├── components/             registry.sh (discovery), sources.sh (pinned sources),
│                           manager.sh (inspect, apply), session.sh (connect, start at login)
├── ai/                     the AI subsystem (see ai.md)
├── tui/                    menu.sh, status.sh, components.sh, ai.sh
├── environments/<id>/      Umbriel, Niri, Hyprland
├── packages/<id>/          shared package sets (desktop-base)
├── appearance/<id>/        visual identity (oms-shell)
├── shell/                  the Oms shell sources (AGPL-3.0, see NOTICE)
└── omctl/                  the compositor IPC tool (AGPL-3.0, see NOTICE)
```

Package queries, installation, file deployment and `key=value` files come
from the shared layer: `om::pkg::*`, `om::fs::*` and `om::kv::*`.

### Test hooks

| Variable | Default |
|---|---|
| `OMS_COMPONENT_PATHS` | the `environments`, `packages` and `appearance` directories (colon-separated) |
| `OMS_BIN_DIR` | `/usr/local/bin` (the `bin` root) |
| `OMS_MACHINE` | `uname -m` |

The tests put fake `pacman`, `sudo` and `curl` commands first in `PATH`
(`tests/fixtures/core/bin`), so no test can reach the real ones or the
network. `git` is real, redirected to a local repository.

## Known limitations

- pacman only.
- No removal: OMS does not uninstall packages or delete deployed files.
- Backups are kept but there is no restore screen yet (`om::fs::restore`
  exists in the shared layer).
- No display manager is installed or configured.
- On a system managed by another tool (for example Omarchy), deploying
  configuration could replace that tool's files. Backups are kept, but OMS
  does not warn about it yet. No environment ships configuration today.
