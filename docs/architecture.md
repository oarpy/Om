# OM Core architecture

This document describes the architecture of **OM Core**: the application,
the shared layer the modules use, and how OM installs and updates itself.
`CLAUDE.md` holds the long-term vision and the target architecture.

## Layers

```text
om (executable)
 └── core/main.sh ─────────── initialization, CLI, main loop
      ├── core/config.sh ──── layered configuration
      ├── core/environment.sh  host detection (distro, live ISO, root)
      ├── core/registry.sh ── module discovery + metadata
      ├── core/dispatcher.sh  launches modules as child processes
      ├── core/handoff.sh ─── a module hands an installed system to OM for optional extra setup
      ├── core/release/ ───── OM's own life cycle: install, update, rollback, uninstall
      └── core/tui/main-menu.sh  main menu built from the registry

Shared layer (core/lib/shared.sh), used by Core and by every module:
 ├── core/lib/logging.sh     leveled file logging
 ├── core/lib/errors.sh      exit-code contract, error reporting
 ├── core/lib/validation.sh  pure validation predicates
 ├── core/lib/kvfile.sh      safe key=value parser (never sources files)
 ├── core/lib/system.sh      read-only host detection (os-release, root, live ISO, UEFI, CPU, route)
 ├── core/lib/exec.sh        gateway for system-changing commands (dry-run, masking)
 ├── core/lib/packages.sh    package manager abstraction (pacman; the AUR helper is detected)
 ├── core/lib/filesystem.sh  idempotent file deployment with backups
 ├── core/lib/fetch.sh       verified downloads (SHA-256, Ed25519 signatures) and pinned git checkouts
 └── core/tui/{colors,components,navigation,forms,dialogs,select,choice,progress}.sh

modules/omi  ──┐
modules/oms  ──┴── depend only on the shared layer, never on each other
```

Dependency rules:

- Core internals (`config`, `environment`, `registry`, `dispatcher`, `main`,
  `main-menu`, `release/`) are private to OM Core. Modules must not use them.
- Modules depend only on the **shared layer** (`core/lib` + `core/tui`), loaded
  through `core/lib/shared.sh`.
- OMI and OMS never reference each other. `tests/integration/independence.bats`
  enforces both rules.
- `bootstrap/install.sh` stands alone: it is piped into Bash before OM is on
  the machine, so it sources nothing and knows nothing about the modules.

## Startup sequence

1. `om` checks Bash ≥ 4.4, resolves `OM_ROOT` through symlinks and sources
   `core/main.sh`.
2. `om::main` parses the command. `help` and `version` stop here.
3. `om::main::init` does the following:
   - reads `VERSION`
   - loads the configuration
   - initializes the TUI (colors, interactive or plain mode)
   - opens the log
   - detects the environment
   - discovers the modules
4. The command runs: the main menu, `list`, `run <id>`, or one of OM's own
   commands (`install`, `update`, `rollback`, `uninstall`).

## Configuration

Configuration layers are applied in order, and later layers win:

| Layer | Location |
|---|---|
| Defaults (required) | `${OM_ROOT}/config/defaults.conf` |
| System | `/etc/om/om.conf` (`OM_SYSTEM_CONFIG_DIR` overrides the directory) |
| User | `${XDG_CONFIG_HOME:-~/.config}/om/om.conf` |
| Environment | `OM_LOG_LEVEL`, `OM_LOG_FILE`, `OM_MODULE_PATHS`, `OM_COLOR`, `OM_RELEASE_URL` |

| Key | Values | Default |
|---|---|---|
| `log_level` | `debug`, `info`, `warn`, `error` | `info` |
| `log_file` | absolute path | `${XDG_DATA_HOME}/om/logs/om.log` |
| `module_paths` | colon-separated directories | `${OM_ROOT}/modules:${XDG_DATA_HOME}/om/modules` |
| `color` | `auto`, `always`, `never` | `auto` |
| `release_url` | https URL without a trailing slash | `https://www.oarpy.com/om` |

Files are parsed by `om::kv::parse`. They are never sourced or evaluated.
Unknown keys and invalid values are ignored and logged as warnings. A
malformed file is ignored as a whole. Only `${HOME}`, `${OM_ROOT}`,
`${XDG_CONFIG_HOME}`, `${XDG_DATA_HOME}` and a leading `~/` are expanded.

## Module manifest

Every module is a directory with a `module.conf` that contains data only:

```ini
id=omi                    # required, ^[a-z][a-z0-9-]{0,31}$, must equal the directory name
name=OmInstaller          # required, display name
version=0.1.0             # required, MAJOR.MINOR.PATCH
description=...           # required, one line
entry=main.sh             # required, relative path inside the module directory
om_api=1                  # required, module contract version
min_om_version=0.1.0      # optional
requires_root=false       # optional, default false
requires_cmds=            # optional, comma/space separated commands
compatible_envs=any       # optional: any | archiso | <os-release ID or ID_LIKE>, comma separated
target_setup=false        # optional, default false: can set up a freshly installed system (see Handoff)
target_setup_args=        # optional: one word OM appends to `om run <id>` when it does that (OMS: setup)
```

Registry outcomes:

- **available**: the module is listed in the menu and can be launched.
- **incompatible**: the manifest is valid, but one of the following blocks the module:
  - a different `om_api`
  - OM is older than `min_om_version`
  - the module needs root
  - a required command is missing
  - the environment does not match `compatible_envs`

  The module is shown disabled, together with the reason.
- **invalid**: the manifest is broken (parse error, missing field, bad id,
  id/directory mismatch, duplicate id, missing or escaping entry). The module
  is excluded and reported by `om list`.

When several `module_paths` provide the same id, the first path wins.

## Module contract (API v1)

Modules always run as **child processes**: `bash <entry> [args]`. They are
never sourced, so a crashing module cannot terminate OM.

Environment provided by the dispatcher:

| Variable | Meaning |
|---|---|
| `OM_ROOT` | OM installation root |
| `OM_VERSION` | running OM version |
| `OM_API_VERSION` | module contract version (`1`) |
| `OM_LIB_DIR` | directory of `shared.sh` (`${OM_ROOT}/core/lib`) |
| `OM_LOG_FILE`, `OM_LOG_LEVEL` | shared log file and level |
| `OM_COLOR` | resolved color mode |
| `OM_MODULE_ID`, `OM_MODULE_DIR` | identity and location of the module |
| `OM_LAUNCHED_BY` | `om` when launched by OM; unset when standalone |
| `OM_HANDOFF_FILE` | where a module that leaves an installed system mounted describes it (see [Handoff](#handoff)); the file normally does not exist |

Exit codes (`core/lib/errors.sh`):

| Code | Meaning | What OM does |
|---|---|---|
| 0 | completed / user went back | returns to the menu |
| 1 | error | shows an error dialog, logs, returns to the menu |
| 2 | usage | shows an error dialog, returns to the menu |
| 3 | incompatible environment | shows an informational dialog |
| 130 | cancelled (Ctrl+C) | returns to the menu silently |

### Handoff

Some work belongs to two modules that must not know each other: OMI installs a
system, and OMS can then set up a desktop in it. Core coordinates this, so
neither module names the other. It is optional on both sides.

1. The dispatcher creates a private directory and gives the module
   `OM_HANDOFF_FILE` inside it.
2. A module that finishes an installation and **leaves the system mounted**
   writes that file (`key=value`, parsed with `om::kv::parse`, never sourced):

   ```ini
   handoff_version=1
   kind=target-system
   target=/mnt                  # where the system is mounted
   username=alice               # the account created in it
   volumes=omi-home,omi-root    # device-mapper volumes, in closing order
   ```

   It must also accept `--release FILE`: unmount the target and close the
   volumes. OMI does this; standalone, or in simulation, it unmounts by itself.
3. When the module exits, Core reads the file (`om::handoff::read` validates
   every field). If a module declares `target_setup=true` in its manifest and
   is available (OMS), Core asks whether to set it up in the new system.
4. If the user agrees, Core installs OM in the new system (`OM_INSTALL_ROOT=<target> om install`),
   writes `/etc/sudoers.d/99-om-setup` so the new user can run sudo without a
   password, and runs `arch-chroot <target> runuser -l <user> -c 'exec /usr/bin/om run <id>'`
   on the normal terminal. The sudoers file is removed afterwards, also when
   the module fails.
5. Core always ends by calling the first module again with `--release`, and
   then asks whether to restart.

Nothing from the file reaches a shell: the command is a fixed string, and the
target, user name and volume names are checked against strict patterns first.

### Running a module standalone

A module's entry point locates the shared layer in this order:

1. `$OM_LIB_DIR`
2. `<module>/../../core/lib`, which matches both the repository layout and `/opt/om`

If neither exists, the module exits with code `3` and a clear message. These
three invocations are equivalent:

```bash
om                       # then select the module
om run omi
modules/omi/main.sh
```

## Shared layer API

Modules may rely on these functions; they are part of module API v1.

| Area | Functions |
|---|---|
| Logging | `om::log::{init,set_level,set_tag,debug,info,warn,error}` |
| Errors | `OM_EXIT_*`, `om::error::{print,die,describe}` |
| Validation | `om::validate::{module_id,semver,bool,positive_int,relative_path,command_exists,version_ge,...}` |
| Data files | `om::kv::parse`, `om::kv::write`, `om::kv::trim` |
| Packages | `om::pkg::{backend,valid_name,is_installed,missing,available,install,aur_helper}` |
| Files | `om::fs::{same,deploy,restore}` |
| Remote content | `om::fetch::{download,git_checkout,git_head,sha256,valid_url,valid_sha256,valid_commit}` |
| Host detection | `om::sys::{read_os_release,is_root,is_live_iso,is_uefi,cpu_vendor,has_default_route}` |
| Commands | `om::exec::{run,set_dry_run,is_dry_run}` |
| TUI | `om::ui::{init,message,error,confirm,confirm_typed,input,password,select,progress}`, `om::nav::menu` |

### Running commands: `om::exec::run`

Every command that **changes** the system goes through `om::exec::run`:

```bash
om::exec::run -- sgdisk --zap-all "$disk"
om::exec::run --stdin-var hashes -- chpasswd -e      # stdin never logged
om::exec::run --mask "$secret" -- some-tool "$secret" # shown as *** in logs
om::exec::run --passthrough -- pacstrap -K /mnt base # output to the terminal
```

- The command runs directly, without a shell or `eval`, and its output goes
  to the log.
- With `om::exec::set_dry_run true` the command is only printed as
  `[dry-run] <command>` and logged. Nothing is executed.
- **Read-only probes** (`lsblk`, `findmnt`...) are called directly so that a
  dry run still reflects the real system.

### Remote content: `om::fetch`

OM never installs remote content it cannot verify. The caller always pins
what it fetches:

- `om::fetch::download <url> <sha256> <dest>` downloads over https only
  (redirects included) and deletes the file if its SHA-256 differs.
- `om::fetch::git_checkout <url> <commit> <dir>` clones or fetches and
  detaches at a full 40-character commit id, then checks `HEAD`. It refuses
  a directory that is not a checkout of that URL.
- `om::fetch::download_signed <url> <pubkey> <dest>` is for a small file
  whose content cannot be known in advance, such as "the newest release".
  It also downloads `<url>.sig` and deletes the file unless that is its
  Ed25519 signature by the given public key. Only an Ed25519 key in PEM is
  accepted as a key.

Branch names, tags and "latest" URLs are never accepted as pins.

### Destructive confirmations

`om::ui::confirm` defaults to **no**. For destructive operations use
`om::ui::confirm_typed <title> <expected> <lines...>`: the user must type the
exact text, a single attempt is allowed, and empty input cancels.

## TUI

The TUI is pure Bash (ANSI/`stty`) with no external dependencies, so it also
works on the Arch live ISO.

- **Interactive mode** is used when stdin and stdout are terminals. It runs in
  the alternate screen, hides the cursor, and offers arrows/`j`/`k`, `Enter`,
  `1-9` and `q`/`Esc`. The terminal is always restored through `EXIT`/`INT`/`TERM`
  traps.
- **Plain mode** is used for pipes, tests, or `OM_UI_PLAIN=1`. It shows a
  numbered menu, reads one line per choice, and treats end of input as "back".
- **End of input is sticky.** Once stdin is closed, `om::ui::input_closed`
  returns true. Flows that ask "are you sure?" after a cancel must check it,
  so they never loop on a closed stdin.
- Box-drawing glyphs fall back to ASCII on non-UTF-8 locales, and colors follow
  `NO_COLOR`.

Components available to every module:

- menus (`om::nav::menu`)
- dialogs (`om::ui::message`, `om::ui::error`, `om::ui::confirm`, `om::ui::confirm_typed`)
- text and password entry (`om::ui::input`, `om::ui::password`), which take an
  optional validator function
- filterable lists for long data sets (`om::ui::select`)
- progress (`om::ui::progress`)

Modules never re-implement them. In tests, the interactive code paths can be
driven by piping keys while forcing `OM_UI_INTERACTIVE=1`; see
`om_shared` in `tests/test_helper.bash`.

## Error handling

- Scripts run with `set -Euo pipefail`. `errexit` is intentionally not used in
  the interactive loops: failures are checked explicitly.
- An `ERR` trap logs unchecked failures at `debug` level, for diagnostics.
- While a module runs, OM keeps its `INT` handler but ignores the signal, so
  `Ctrl+C` stops only the module. OM then receives exit code `130`.

## Releases: installing and updating OM

`core/release/` is the part of Core that manages OM itself. It is split by
responsibility:

| File | Responsibility |
|---|---|
| `layout.sh` | where an installed OM lives and what is installed there |
| `manifest.sh` | the manifest of a published release; version comparison |
| `archive.sh` | packing, checking and unpacking a release archive |
| `install.sh` | installing a release, activating it, rollback, uninstall |
| `update.sh` | finding the newest published release and installing it |
| `commands.sh` | the command line and the menu's *Update OM* |
| `contents.list` | the top-level paths that make up a release |

### Installed layout

```text
/opt/om/releases/<version>/              one directory per installed release
/opt/om/current  -> releases/<version>   the release `om` runs
/opt/om/previous -> releases/<version>   the one before it, for rollback
/usr/bin/om      -> ../../opt/om/current/om
/etc/om/                                 system configuration; never overwritten
```

- A release is unpacked next to the others and becomes active by renaming
  one symbolic link, so `om` always resolves to a complete release.
- The release it replaces stays installed; older ones are removed.
- The state of an installation is read from this layout. There is no
  install database that could disagree with it.
- Only release directories are removed, one by one and by name. The
  directories that hold them are removed only when empty, so a file OM did
  not put there is never deleted.
- Commands that change the layout go through `om::exec::run`, with `sudo`
  unless OM runs as root. `OM_INSTALL_ROOT=<dir>` moves the whole layout
  below a staging directory, where no privileges are needed; packaging and
  the tests use it.

### What makes a release trusted

A published release is three files under `release_url`:

```text
release.conf         format, version, archive name, SHA-256 of the archive
release.conf.sig     Ed25519 signature of release.conf
om-<version>.tar.gz  the archive
```

1. The manifest is accepted only if `release.conf.sig` is its signature by
   the release key. The public half of that key ships inside OM
   (`shared/keys/release.pub`) and inside the published installer.
2. The archive is accepted only if it has the SHA-256 the manifest gives.
3. The archive is unpacked only if it holds nothing but regular files and
   directories below `om-<version>/`.
4. `om update` installs a release only if its version is newer than the
   installed one, so an old signed release cannot be replayed.

`release_url` can be changed by configuration; the key cannot. Pointing OM
at another server therefore cannot make it install something the
maintainers did not sign. A copy of OM without the key cannot update itself.

`docs/installation.md` describes these commands for users and
`docs/development.md` how a release is built and signed.

## Filesystem

| Path | Use |
|---|---|
| `${OM_ROOT}` | source tree, or `/opt/om/releases/<version>` when installed |
| `/usr/bin/om` | link to the active release's executable |
| `/etc/om/om.conf` | optional system configuration |
| `/var/lib/om/` | reserved for system state; nothing is stored there yet |
| `~/.config/om/om.conf` | optional user configuration |
| `~/.local/share/om/logs/om.log` | log file (created with umask 077) |
| `~/.local/share/om/modules/` | optional user-installed modules |
