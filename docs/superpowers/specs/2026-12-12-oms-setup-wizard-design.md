# OMS setup wizard — design

Status: approved by the user, with two changes (SDDM is the default login
manager and gets the Oms look; everything ships in one pull request).
Reviewed once by an independent reader; the answers are in "Calls made
while reviewing". Marked **(call)** wherever the builder, not the user,
decided.

## Intent

Today OMS installs one component at a time: open a component, read its
details, apply, go back, open the next. The wanted experience is the one of
**Calamares** and of **Dank Material Shell's `dankinstall`** (now published by
Dux Labs, duxlabs.dev): a guided, full-screen TUI where the user *chooses* what
the system should have, in pages by category, sees a summary, and installs
**everything in one go**.

The categories include: desktop (compositor), shell, login manager (display
manager), terminal, browser, file manager, fonts, AI agents, and a few common
tools.

Alongside it, the Oms shell gets keybindings that follow Dank Material Shell's:
`Super+Enter` opens the terminal, `Super+Q` closes the window, `Super+Space`
the launcher, and so on.

Why: OM is meant to take a freshly installed system to a working desktop
with as few decisions and steps as possible. OMI already does this for the
operating system; OMS should do it for everything above it, and OMI can then
offer it at the end of the installation (it already can: see "Handoff").

## Decisions already taken by the user

- The model is Calamares/dankinstall: **select programs, install them all at
  once.** Not one by one.
- It must be a **TUI**, not a sequence of prompts.
- **AUR packages are accepted.** This reverses the earlier rule "OMS does not
  build AUR packages" (see Risks).
- The installation runs **`--noconfirm`**: no per-package questions.
- **SDDM is the default login manager**, themed with the Oms look.
- **Everything is built and delivered in one pull request**, not eight.
- Keybindings: copy Dank Material Shell's. The user has no DMS installed, so
  the source is its public documentation (see "Keybindings").

## Goals

1. A wizard in OMS: one page per category, a summary page, an installation
   page with progress, a finish page. Keyboard only. Back and next on every
   page.
2. One transaction: the packages of everything selected are installed together
   (one `pacman` call for the repositories, one for the AUR), then files,
   services and connections. One `sudo` password at most.
3. A non-interactive mode for scripts and for CI, like `dankinstall`'s flags.
4. AUR support, `--noconfirm`, with every AUR item clearly marked everywhere
   the user decides.
5. A catalog that is **data**: adding a browser or a font is adding a
   directory with a package list, not editing wizard code.
6. Dank-style default keybindings in the Oms shell and in the starter
   configuration OMS leaves for each compositor.
7. Everything keeps working through the existing safety rules: idempotent,
   backups before replacing files, `--dry-run`, tests with doubles.

## Non-goals

- Partitioning or anything about OMI.
- A graphical (non-terminal) interface.
- Uninstalling or downgrading what the wizard installed.
- Pinning AUR packages to commits or reviewing PKGBUILDs (see Risks).
- Migrating existing users' `~/.config/oms/binds.json`: the new defaults apply
  to configurations created from now on.
- Distributions other than Arch-based ones with `pacman`.
- Making Umbriel work with the Oms shell (it does not, and stays that way).

## Anti-goals

Failures even if it "works":

- a wizard that installs something the user did not see on the summary page;
- AUR code installed without the summary having said how many AUR packages
  there are and which;
- a login manager that replaces the one the user already uses without saying so;
- a re-run that duplicates blocks, files or services;
- the existing one-component-at-a-time flow disappearing (it stays, as the
  advanced mode);
- TUI components copied into OMS instead of shared in `core/tui`.

## Constraints

- Bash >= 4.4; every script passes `bash -n` and ShellCheck.
- **Module independence** (project rules, section 4): OMS depends only on OM's shared
  layer, never on OMI. Shared TUI belongs in `core/tui`, shared system
  functions in `core/lib`.
- All commands that change the system go through `om::exec::run` (dry-run,
  logging, masking). Interactive or long output uses `--passthrough`; the
  handoff bug fixed in PR #3 came from forgetting it.
- Tests must not touch the host: `pacman`, `sudo`, the AUR helper and
  `systemctl` are doubles.
- Nothing here can be validated on a real system from the development
  environment. The pull requests say so.
- The Oms shell (`modules/oms/shell`, `omctl`) is AGPL-3.0 code: its
  `LICENSE`/`NOTICE` stay, and changes to its defaults stay small and in
  data.

## Approaches considered

**A. A wizard inside OMS, on top of the existing component model (chosen).**
Categories and catalog items are described in data; the wizard builds a
selection and the existing machinery (closure, inspect, apply) installs it,
extended to batch. *Trade-off:* the component manager must learn to apply
many components as one transaction, which it does not do today.

**B. A new, separate module for the wizard.** Clean on paper, but it would
duplicate the component model, the settings and the package logic, and the
OMI handoff would need to know about a second module. Rejected.

**C. Replace the current menu with the wizard and delete the per-component
flow.** Simplest code, but it removes the way to add or change one thing later
and the way to see a component's details. Rejected: the old flow stays as
"Manage".

## Design

### 1. The shared TUI component: `core/tui/choice.sh`

One new shared component, used by the wizard and available to every module:

`om::ui::choose <result_var> <title> <subtitle> <mode> <ids> <labels> <hints> <selected> [page_label]`

- `mode` is `single` (radio: one choice) or `multi` (checkboxes).
- Interactive: Up/Down (or j/k) move; **Space** toggles (multi) or selects
  (single); Enter or Right goes **next**; Esc, Left or `q` goes **back**.
  The row under the cursor shows its description in a fixed pane; rows show
  state (`[x]`, `(o)`), a `[AUR]` mark and `installed` when it already is.
  The header shows the page position (`4/9`) and the footer the keys.
- Plain mode (no terminal, used by tests and pipes): numbered rows; typing
  numbers toggles, an empty line goes next, `q` goes back.
- Returns 0 (next) with the selection in `result_var`, or 1 (back). The
  caller (the wizard) owns the page flow, as OMI's wizard does today.
- It follows `docs/architecture.md`'s TUI rules: no direct terminal control
  outside `core/tui/components.sh`, colors from `colors.sh`.

### 2. The catalog

Data only, discovered the way components already are.

- **Categories** are declared once in `modules/oms/catalog/categories.conf`:
  `id`, `title`, `description`, `order`, `mode` (`single`|`multi`),
  and default selection. No category is mandatory: the wizard is "install a
  selection", not "set up a desktop" **(call)**.
- **Items** are components. They gain the field `category=<id>`, and
  directories under `modules/oms/apps/<id>/` hold the new ones (terminals,
  browsers, file managers, fonts, login managers, tools, AI CLIs). The
  existing environments (`hyprland`, `niri`, `umbriel`), `oms-shell` and the
  AI assets get a `category` too.
- A component's files:
  - `packages/required.list`, `packages/optional.list` (existing)
  - `packages/aur.list` (new): AUR packages; each is installed only through
    the AUR path below
  - `services.list` (new): systemd units to enable (login managers)
  - `notes.txt` (existing)
  - `conflicts=` in `component.conf` (new): ids that cannot be selected together
    (two login managers)
- The wizard never lists a component without `category`. The advanced flow
  lists everything as before.

Proposed first catalog (every package name is checked against the
repositories and the AUR by the extended `scripts/check-packages.sh` before
it ships; those that do not exist are removed, not guessed):

| Category | Mode | Items |
|---|---|---|
| Desktop | single | Hyprland, Niri, Umbriel |
| Shell | multi | Oms shell (default on for Hyprland and Niri) |
| Login manager | single, default **SDDM** | SDDM, greetd + tuigreet, ly, none |
| Terminal | single, default Kitty | Kitty, Alacritty, Ghostty, Foot |
| Browser | multi | Firefox, Chromium, plus AUR: Zen, Brave |
| File manager | multi | Thunar, Nautilus, Dolphin, Yazi |
| Fonts | multi | JetBrains Mono Nerd, Fira Code Nerd, Noto (extra), plus emoji |
| AI agents | multi | OpenCode, plus AUR: Claude Code; Engram; the OM skills and agents |
| Tools | multi | git, neovim, btop, fastfetch, mpv |

This is a proposal to be edited as data; it is not part of the contract.

### 2b. The login manager: SDDM with the Oms look

SDDM is the default of the *Login manager* page (preselected; the user can
pick another or none). Choosing it installs `sddm` and a theme named `oms`,
enables `sddm.service`, and writes `/etc/sddm.conf.d/10-oms.conf` with
`[Theme] Current=oms`. `sddm` depends on `xorg-server`, so its default
greeter needs nothing else on a Wayland-only system; Hyprland and Niri ship
their own `wayland-sessions` entries, which SDDM lists.

The theme is data in `modules/oms/apps/sddm/theme/` and is installed with
`sudo install` (it lives under `/usr/share/sddm/themes/oms`):

- **Look**, from the Oms shell and the brand kit (`shared/assets/brand`):
  background is one of the shell's four wallpapers (`oms-mono` by default,
  `oms-red`, `oms-retro-dark`, `oms-retro-light`; chosen in `theme.conf`);
  palette from the guide: lima `#9BEB46`, ink `#141414`, bone `#F4F1E8`,
  with the brand's green-to-light-lime gradient for the focus accent and no
  other colors, shadows or gradients (guide, section 6); the Om symbol
  (`om-symbol-white.svg`) above the form; fonts: Inter for text and Fredoka
  for the clock, falling back to Roboto and Noto Sans, which the Oms shell
  already installs.
- **Behaviour**: clock and date, user list or name field, password field,
  session selector (Hyprland, Niri, Umbriel...), power menu (suspend,
  reboot, shut down), keyboard layout indicator, visible error on a wrong
  password, and Enter to log in. QML for Qt 6, using only SDDM's own context
  objects.
- The theme is checked for syntax with `qmllint` when it exists and by tests
  that its files, `metadata.desktop`, `theme.conf` and images are present and
  consistent. **It has not been run in a real SDDM**; the pull request says so.
- Changing the wallpaper later is editing one line in
  `/etc/sddm.conf.d/10-oms.conf`'s theme section, documented in `docs/oms.md`.

### 3. The wizard

`om run oms` opens the main menu with a new first entry, **Install**, above the
existing ones (now grouped under **Manage**). `om run oms setup` opens the
wizard directly.

Pages: **Welcome** (what was detected: distribution, session, whether an AUR
helper exists, installed items) → one page per category in `order` → **Summary**
→ **Install** → **Finish**.

- Defaults: an installed environment is preselected; otherwise the page
  starts with nothing chosen and Next is allowed, so someone who only wants
  fonts and tools can finish **(call)**.
- Items that are **already installed** show `installed`, start selected and
  locked: unchecking has no effect because uninstalling is a non-goal, and
  they are not counted as work to do on the summary **(call)**.
- Selecting an item that `conflicts` with another one deselects the other and
  says so.
- A rule that spans categories uses `needs_any=<ids>` in `component.conf`: at
  least one of those ids must be installed or selected in the same run. The
  Oms shell has `needs_any=hyprland,niri`; choosing it with Umbriel only is
  **blocked** on that page with the reason, not merely warned **(call)**.
  The OM skills and agents have `needs_any=claude-code,opencode` and install
  into whichever of those exist after the run, using the existing
  `ai/targets` mechanism **(call)**.
- **Summary** lists every chosen item by category, the number of packages from
  the repositories and from the **AUR (named one by one)**, the services that
  will be enabled, the files that will be replaced (and that they are backed
  up), and the line `Installation runs with --noconfirm`. Confirmation is one
  explicit question; this is the only one.
- **Install** is a screen with the stages (packages, AUR packages, sources and
  builds, files, services, connections), the current one marked, and the last
  lines of the log in a pane. The full log goes to the usual log file.
- **Finish** shows what to do next (the notes of the chosen items) and, when
  launched by OM, returns to it.

### 4. The installation engine

`oms::setup::install <selection>` reuses the component machinery and installs
the whole selection as **one transaction**, in this order. It stops at the
first failing stage, says which, and can be run again.

1. Closure of all selected components (requirements first, no duplicates),
   merged package lists, files, sources, builds.
2. Repository packages: one `pacman -S --needed --noconfirm`.
3. AUR packages, only if the selection has some: one call to the AUR helper
   with `--needed --noconfirm` (and, for `paru`, `--skipreview`). The helper is
   `paru` or `yay`, whichever is installed. **If neither is**, OMS builds
   `paru-bin` from the AUR as the user (`git`, `base-devel` first, from the
   repositories; `makepkg --noconfirm`), tells the user it is doing so on the
   summary page, and then uses it. Never as root. Privileges **(call)**:
   - `paru`, `yay` and `makepkg` refuse to run as root and call `sudo pacman`
     themselves. The engine asks for the `sudo` password once, up front
     (`sudo -v`), and keeps the timestamp alive in the background until the
     install ends (stopped by a trap, also on failure).
   - If OMS runs **as root** (outside the handoff) and the selection has AUR
     items, the wizard refuses that selection and says to run it as the
     normal user; it does not drop privileges on its own. Repository-only
     selections still work as root.
   - In the OMI handoff the wizard runs as the new user with the temporary
     passwordless `sudo` rule, so no password is asked, and the AUR build
     uses the network and disk of the installed system through
     `arch-chroot`.
4. Pinned sources and builds (existing mechanism).
5. Files, with backups (existing mechanism).
6. Services: `systemctl enable` for the units of the chosen items. If another
   login manager is already enabled, the summary says it will be replaced
   (disabled, not removed).
7. Post-apply (existing): connect the Oms shell to the compositors; start the
   session at login on tty1 **unless a login manager is in charge** (a login
   manager starts the session itself, and both would fight). A login manager
   is in charge when one was chosen **or one is already enabled**. The page
   "Login manager: none" means "leave the system's login as it is", not
   "remove the one I have" **(call)**. When a login manager becomes
   active, the old `OMS session` block in `~/.bash_profile` is removed, so a
   later run is consistent **(call)**.
8. The chosen terminal is stored in the settings (`terminal=<id>`), and a
   small program, `oms-terminal`, installed in `/usr/local/bin`, opens it.
   Keybindings call `oms-terminal`, so changing the terminal never means
   editing keybindings.

Everything honours `--dry-run`. Output of the long stages is shown on the
Install page and logged; `pacman` and the AUR helper use `--passthrough` or
the page's output pane, never silently into the log.

### 5. Non-interactive mode

`om run oms setup [--<category> <id[,id...]>]... [--yes] [--dry-run] [--list]`

- Each category's id is a flag: `--desktop hyprland --terminal kitty
  --browser firefox,chromium --fonts jetbrains-mono-nerd`.
- `--list` prints categories and ids. Unknown ids and conflicts are usage
  errors (exit 2) before anything runs.
- Without `--yes` the summary is shown and confirmation is asked, as in the
  TUI. With `--yes` and no terminal there is no prompt at all.
- A saved selection can be loaded with `--selection FILE` and written with
  `--export-selection FILE` (key=value, parsed safely, like OMI's plan).

### 6. The handoff

OMI's end-of-installation offer keeps working, but runs `om run oms setup`
instead of the generic menu. The field `target_setup_args=setup` goes in
OMS's `module.conf` (next to `target_setup=true`), is read and validated by
`core/registry.sh` (words of letters, digits and hyphens only) and appended
by `om::handoff::_setup`. It is not part of the handoff file **(call)**. The
wizard runs **interactively** inside the chroot as the new user, with the
terminal and the temporary sudo rule, as today; there is no preseeded mode in
the handoff **(call)**.

### 7. Keybindings

The defaults live in `modules/oms/shell/config/Config.qml` (the shell's own
binds and the `custom` list) and in the three starter files in
`modules/oms/appearance/oms-shell/starter/`.

Sources: the public documentation of Dank Material Shell
(https://duxlabs.dev/docs/dms/compositors), which lists only some binds, and
the user's explicit examples. The documentation does not list a terminal or a
close-window bind; it mentions `Mod+Q` and `Alt+F4` closing windows in one
sentence. **Nothing is invented beyond these.** Binds not mentioned stay as
they are.

| Key | Action | Today |
|---|---|---|
| Super+Enter | open the terminal (`oms-terminal`) | none |
| Super+Q | close window | Super+C |
| Alt+F4 | close window | none |
| Super+Space | launcher | Super alone |
| Super+V | clipboard | same |
| Super+Alt+L | lock the screen | Super+L |
| Super+Comma | settings | wallpapers |
| Super+Y | wallpapers | none |
| Super+Tab | overview | same |
| Super+Shift+Slash | keyboard shortcuts cheatsheet, if the shell has one | none |
| volume, brightness, mute, media keys | as they are | same |

`Super+V` (clipboard) and `Super+Tab` (overview) were checked in
`Config.qml` and are unchanged. `Super+Shift+Slash` is added only if the shell
already has an action for it; otherwise it is left out **(call)**. Umbriel's
own bindings are out of scope **(call)**.

Moving the launcher to Super+Space frees Super; moving settings and
wallpapers keeps them reachable. The bind that today uses Super+Space
(toggle floating) and any other that the table displaces get a new free key,
chosen by the builder and listed in `docs/oms.md`. A test asserts that **no key
combination is bound twice** in the defaults. It extracts the key and
modifiers from `Config.qml` (the shell's binds and the `custom` list) and from
the starter files with plain text tools, rather than parsing QML or the
compositors' formats **(call)**. Where DMS binds an action the
Oms shell does not have (media dashboard, process list, notifications), it is
left out and listed as "not mapped" in the docs.

### 8. Documentation

`docs/oms.md` (the wizard, the catalog format, the flags, AUR, keybindings),
`docs/architecture.md` (the new shared component, the `target_setup_args`
field), `docs/ai.md` if the AI category changes it, `CHANGELOG.md`, and the
statement in `core/lib/packages.sh` that AUR helpers are only detected.

## Risks

- **AUR with `--noconfirm` runs code nobody reviewed.** A PKGBUILD can run
  anything as the user. This is the user's explicit decision and it
  reverses a project rule (10.7: never execute unverified remote
  scripts). Mitigations, all in scope: AUR items are never preselected;
  they are marked `[AUR]` in the lists and **named on the summary**; the
  helper bootstrap is announced; everything runs as the user, never as root;
  the log records every package. It is also written in `docs/oms.md`.
- **A login manager enabled by mistake can leave the machine without a
  graphical login.** The summary states it; the previous one is not removed,
  only disabled; a re-run can restore it.
- **A package name that does not exist or was renamed** breaks the whole
  transaction. Mitigation: `scripts/check-packages.sh --online` is extended to
  the new lists, and to AUR names through the AUR RPC
  (`aur.archlinux.org/rpc`). Both archlinux.org and the AUR RPC are reachable
  from the development environment, so the catalog is verified before it
  ships and an entry that fails is dropped, not shipped unverified **(call)**.
  The first failing stage is also reported with the log, so a rerun after
  fixing is cheap.
- **Nothing is validated on a real Arch system.** The tests use doubles for
  `pacman`, the AUR helper, `sudo` and `systemctl`.

## Order of work

One design and **one pull request**, built in these steps (each with its own
tests and commit, so the history reads in order):

1. `core/tui/choice.sh` and its tests.
2. Catalog schema (`categories.conf`, `category`, `aur.list`, `services.list`,
   `conflicts`), registry and tests.
3. The wizard (pages, summary, finish) over the batch engine for repository
   packages, files, sources and post-apply.
4. AUR support and the helper bootstrap.
5. Services and the login manager, and the `tty1` rule.
6. `om run oms setup` flags, `--list`, selection files, and the handoff change.
7. `oms-terminal`, the keybinding defaults and the starter files.
8. The first catalog (with the SDDM theme), the extended
   `check-packages.sh`, documentation.

## Left to the builder

File and function names; the exact look of the pages; plain-mode wording;
keys for the binds the table displaces; which items start preselected inside
each category; how the Install page lays out its log pane; how the batch engine
shares code with the existing single-component apply.

## Calls made while reviewing

An independent reader of this document asked seven questions. None needed the
user; these are the answers, all marked **(call)** above:

1. "Login manager: none" leaves the system's login alone; the tty1 start is
   skipped when a login manager is chosen or already enabled, and the old
   block is removed when one becomes active.
2. AUR builds run as the normal user; `sudo -v` once with a keep-alive; as
   root an AUR selection is refused; in the handoff the NOPASSWD rule applies.
3. No category is mandatory: the wizard installs a selection.
4. Cross-category rules use `needs_any=`; Oms shell with Umbriel only is
   blocked; OM skills and agents need an AI CLI installed or selected.
5. `target_setup_args` lives in OMS's `module.conf`; the handoff wizard is
   interactive; installed items are shown selected and locked.
6. Package names are verified against archlinux.org and the AUR RPC before
   shipping; failures are dropped.
7. Bind defaults are tested by extraction from `Config.qml` and the starter
   files; Umbriel is out of scope; `Super+Shift+Slash` only if an action
   exists.
