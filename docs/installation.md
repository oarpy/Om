# Installing, updating and removing OM

> **Status:** these commands are tested against a staging directory and a
> local stand-in for the network. OM has no published release yet, so the
> one-line installer below does not work until the project publishes one
> (see [development.md](development.md)).

## Requirements

- An Arch Linux-based system. OM Core starts anywhere Bash 4.4 runs, but
  its modules need Arch's tools.
- `bash` 4.4 or newer, `curl`, `openssl`, GNU `tar`, `gzip` and `sha256sum`.
  All of them are part of a normal Arch installation.
- `sudo`, or a root shell, to write to `/opt`, `/usr/bin` and `/etc`.

## Install

```bash
curl -fsSL https://install.oarpy.com/om | bash
```

The installer:

1. Checks the system and the commands it needs.
2. Downloads the release manifest and verifies its signature with OM's
   release key, which the installer carries.
3. Downloads the release and verifies its SHA-256 against the manifest.
4. Unpacks it in a temporary directory and runs `om install` from there.
5. Starts OM, when run from a terminal.

If any check fails, nothing is installed.

To install without starting OM afterwards:

```bash
curl -fsSL https://install.oarpy.com/om | bash -s -- --no-launch
```

### From a copy of the sources

```bash
./om install --dry-run
```

```bash
./om install
```

The first command only prints what the second one does. `make install` is
the same as `./om install`.

## What is installed

| Path | Content |
|---|---|
| `/opt/om/releases/<version>/` | the files of one release |
| `/opt/om/current` | link to the release in use |
| `/opt/om/previous` | link to the release that was in use before |
| `/usr/bin/om` | link to the executable of the release in use |
| `/etc/om/` | system-wide configuration (`om.conf`); created empty |

Your own settings stay in `~/.config/om/` and your data and logs in
`~/.local/share/om/`. Installing, updating and uninstalling never write to
or remove those two directories, and never overwrite `/etc/om/om.conf`.

If `/usr/bin/om` already exists and was not created by OM, the installation
stops without changing anything.

## Update

```bash
om update --check
```

```bash
om update
```

`--check` only says whether a newer release exists. `om update` shows the
installed and the available version and asks before installing; `--yes`
skips the question. The main menu's **Update OM** does the same and then
restarts OM in the new version.

An update is installed only if its manifest is signed by the release key
your copy of OM carries, its archive matches the manifest, and its version
is newer than the installed one. Otherwise the installed version is left
as it is.

OM looks for releases at the `release_url` setting
(`https://install.oarpy.com/om`, the address of the installer). You can
point it at a mirror in
`/etc/om/om.conf` or `~/.config/om/om.conf`; the signature is still
required, so a mirror cannot serve anything the maintainers did not sign.

A copy of OM started from a source tree is not updated by `om update`:
update it the way you got it.

## Return to the previous version

```bash
om rollback
```

An update keeps the release it replaced. `om rollback` makes that one
active again; running it a second time returns to the newer one. Only one
earlier release is kept.

## Uninstall

```bash
om uninstall
```

This removes `/opt/om` and `/usr/bin/om` after asking. It keeps:

- `/etc/om/`, unless you add `--purge`, which also removes `/var/lib/om/`
- your settings and data in `~/.config/om/` and `~/.local/share/om/`
- everything OM installed or configured on the system: packages, desktop
  components and AI assets are not rolled back

`om uninstall --dry-run` prints the commands without running them. Files in
`/opt/om` that OM did not put there are left in place.

## Options

| Command | Option | Effect |
|---|---|---|
| `om install` | `--dry-run` | print the commands, change nothing |
| `om update` | `--check` | only report whether a newer release exists |
| | `--yes` | do not ask for confirmation |
| `om rollback` | `--yes` | do not ask for confirmation |
| `om uninstall` | `--purge` | also remove `/etc/om` and `/var/lib/om` |
| | `--yes` | do not ask for confirmation |
| | `--dry-run` | print the commands, change nothing |

`OM_INSTALL_ROOT=<directory>` makes every command work below that
directory instead of `/` and without `sudo`. It exists for packaging and
tests.
