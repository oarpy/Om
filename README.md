# OM — Operating System Modular Ecosystem

OM is a modular ecosystem for installing, configuring and managing Arch
Linux-based systems. It coordinates two independent modules:

- **OMI (OmInstaller)** — operating system installation.
- **OMS (OmShell)** — desktop environment and system customization.

> **Status: Phase 6 — distribution and releases; phase 4 still open.**
>
> - **OM Core** is complete, and OM can install, update, roll back and
>   uninstall itself from signed releases. No release has been published
>   yet; see [docs/installation.md](docs/installation.md).
> - **OMI** has a wizard, an installation plan and an installation engine for
>   Arch Linux and CachyOS (Minimal, KDE Plasma or Sway), tested in
>   simulation. Real installations are experimental (not yet validated in a
>   VM) and require `--experimental-install`; see [docs/omi.md](docs/omi.md).
>   `/home` can go on a second disk, and when OMI is launched from OM, OM
>   offers OMS's setup wizard inside the new system before the first boot.
> - **OMS** has a setup wizard (choose programs by category, install them all at once; AUR accepted), its foundation (detection, settings, components, package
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

OMI also needs `openssl`; OMS needs `pacman`, and `go` to build the Oms
shell. Installing and updating OM need `curl`, `openssl`, GNU `tar` and
`gzip`. For development you also need `shellcheck` and `bats`
(`sudo pacman -S shellcheck bats`).

## Usage

Run these from the source tree:

```bash
./om                  # interactive main menu
./om list             # discovered modules and their status
./om run omi          # launch a module directly
./om --help
```

To put OM on the system, keep it up to date and remove it (details in
[docs/installation.md](docs/installation.md)):

```bash
./om install          # /opt/om and /usr/bin/om; --dry-run shows the commands
om update             # install the newest published release, after verifying it
om rollback           # return to the release that was installed before
om uninstall          # remove OM; your settings are kept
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
3. Environment variables `OM_LOG_LEVEL`, `OM_LOG_FILE`, `OM_MODULE_PATHS`,
   `OM_COLOR` and `OM_RELEASE_URL`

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
make build   # an unsigned release in dist/
```

[docs/development.md](docs/development.md) covers the tools, the rules the
tests enforce and how a release is built, signed and published.

## Layout

```text
om                    main executable
bootstrap/install.sh  the remote installer
core/                 OM Core (main, config, environment, registry, dispatcher)
core/release/         OM's own install, update, rollback and uninstall
core/lib/             shared libraries (logging, errors, validation, kvfile)
core/tui/             shared TUI components and the main menu
modules/omi, oms/     independent modules (module.conf + main.sh)
config/defaults.conf  default configuration
tests/                bats suites and fixtures
scripts/              lint, test and release build
docs/                 documentation
```

Read [docs/architecture.md](docs/architecture.md) for the design, the module
manifest and the Core ↔ module contract, [docs/omi.md](docs/omi.md) for the
installer, [docs/oms.md](docs/oms.md) for OmShell,
[docs/ai.md](docs/ai.md) for the AI subsystem and
[docs/installation.md](docs/installation.md) for installing and updating OM.
