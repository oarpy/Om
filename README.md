# OM — Operating System Modular Ecosystem

OM is a modular ecosystem for installing, configuring and managing Arch
Linux-based systems. It coordinates two independent modules:

- **OMI (OmInstaller)** — operating system installation.
- **OMS (OmShell)** — desktop environment and system customization.

> **Status: Phase 5 — AI infrastructure; phase 4 still open.**
>
> - **OM Core** is complete.
> - **OMI** has a wizard, an installation plan and an installation engine for
>   Arch Linux and CachyOS (Minimal, KDE Plasma or Sway), tested in
>   simulation. Real installations are experimental (not yet validated in a
>   VM) and require `--experimental-install`; see [docs/omi.md](docs/omi.md).
> - **OMS** has its foundation (detection, settings, components, package
>   management, configuration deployment), installs Umbriel, Niri or
>   Hyprland with the programs their default configuration expects, and
>   ships OM's own desktop shell, **Oms** (AGPL-3.0, in
>   `modules/oms/shell/`), whose backend builds and passes its tests. None
>   of it has run on a real system yet; see [docs/oms.md](docs/oms.md).
> - **AI** (inside OMS): infrastructure to install skills, agents and
>   orchestrators into Claude Code and OpenCode, and Engram pinned and
>   verified. The catalog only has examples; see [docs/ai.md](docs/ai.md).

## Requirements

- Bash 4.4 or newer
- GNU coreutils (`readlink -f`, `stty`)

OMI also needs `openssl`; OMS needs `pacman`, and `go` to build the Oms shell. For development you also need `shellcheck` and `bats`
(`sudo pacman -S shellcheck bats`).

## Usage

Run these from the source tree:

```bash
./om                  # interactive main menu
./om list             # discovered modules and their status
./om run omi          # launch a module directly
./om --help
```

Each module also runs on its own:

```bash
modules/omi/main.sh
modules/oms/main.sh status
```

## Configuration

Optional files, applied in order (later wins):

1. `/etc/om/om.conf`
2. `~/.config/om/om.conf`
3. Environment variables `OM_LOG_LEVEL`, `OM_LOG_FILE`, `OM_MODULE_PATHS` and `OM_COLOR`

For example:

```ini
log_level=debug
color=never
```

See [`config/defaults.conf`](config/defaults.conf) for every key.
Logs are written to `~/.local/share/om/logs/om.log`.

## Development

```bash
make lint    # bash -n + shellcheck
make test    # bats suites (core, omi, oms, integration)
make check   # both
```

## Layout

```text
om                    main executable
core/                 OM Core (main, config, environment, registry, dispatcher)
core/lib/             shared libraries (logging, errors, validation, kvfile)
core/tui/             shared TUI components and the main menu
modules/omi, oms/     independent modules (module.conf + main.sh)
config/defaults.conf  default configuration
tests/                bats suites and fixtures
scripts/              lint and test runners
docs/                 documentation
```

Read [docs/architecture.md](docs/architecture.md) for the design, the module
manifest and the Core ↔ module contract, [docs/omi.md](docs/omi.md) for the
installer, [docs/oms.md](docs/oms.md) for OmShell and
[docs/ai.md](docs/ai.md) for the AI subsystem.
