# OMS setup wizard Implementation Plan

> **For agentic workers:** execute task by task with superpowers:executing-plans. Steps use checkboxes.

**Goal:** A Calamares-style TUI installer in OMS: choose programs by category, install them all at once (AUR accepted, `--noconfirm`), SDDM as the default login manager with the Oms look, a non-interactive mode, and Dank-style keybindings.

**Architecture:** The wizard builds a *selection*; the engine registers a virtual component that `requires` every selected item and applies it with the existing component machinery (one closure, one pacman call), extended with an AUR stage, system files, services and post-apply. The catalog is data (components with `category`).

**Tech Stack:** Bash >= 4.4, bats, ShellCheck; QML (SDDM theme); pacman, paru/yay, systemd.

**Spec:** `docs/superpowers/specs/2026-12-12-oms-setup-wizard-design.md`

## Global Constraints

- OMS never depends on OMI; shared TUI goes in `core/tui`, shared system code in `core/lib`.
- Every system change goes through `om::exec::run`; long or interactive output uses `--passthrough`.
- Installs run `--noconfirm`; AUR items are never preselected and are named on the summary; AUR builds run as the normal user, never root.
- Tests use doubles for pacman, sudo, the AUR helper and systemctl; nothing touches the host.
- Keybindings: only what DMS documents plus the user's examples; no key combination bound twice.
- No commit, branch or PR text mentions the assistant. Author is the repository owner identity already configured.

## Review Focus

1. Nothing selected: Install is refused with a message, no sudo, no log noise.
2. A selection that is already fully installed: the summary says there is nothing to do and the engine changes nothing.
3. Ctrl+C or end of input mid-wizard: terminal restored, nothing half-installed by the wizard itself.
4. A package that fails mid-transaction: the failing stage is named, the log path shown, a re-run is idempotent.
5. Running as root with AUR items selected: refused before anything is installed.

---

### Task 1: Shared choice component
**Files:** Create `core/tui/choice.sh`, `tests/core/choice.bats`; Modify `core/lib/shared.sh` (source it), `docs/architecture.md`.
**Interfaces:** Produces `om::ui::choose <result_array> <title> <subtitle> <mode:single|multi> <ids_array> <labels_array> <hints_array> <selected_array> <locked_array> [page]` -> 0 next / 1 back; result holds chosen ids.
- [ ] Tests (plain mode): numbers toggle in multi, select in single; empty line = next; `q` = back; locked rows cannot be toggled; EOF = back; interactive keys (Space, arrows, Enter, Esc) via `OM_TEST_INTERACTIVE`.
- [ ] Implement; shellcheck; commit.

### Task 2: Handoff runs the wizard
**Files:** Modify `core/registry.sh` (`target_setup_args`), `core/handoff.sh`, `modules/oms/module.conf`, `tests/core/handoff.bats`.
**Interfaces:** `om::registry::get <id> target_setup_args`; `_setup` appends it to `om run <id>`.
- [ ] Tests: field validated (`^[a-z][a-z0-9-]*$`, no spaces), appended in the chroot command; absent = old command.
- [ ] Implement; commit.

### Task 3: Catalog schema and engine extensions
**Files:** Modify `modules/oms/components/registry.sh` (fields `category`, `needs_any`, `conflicts`), `components/manager.sh` (AUR list, services list, system files, `OMS_NOCONFIRM`), `core/lib/packages.sh` (`om::pkg::install` honours `OM_PKG_NOCONFIRM`), `tests/oms/components.bats`; Create `modules/oms/setup/categories.sh`, `modules/oms/setup/categories.conf`, `modules/oms/setup/system-files.sh`, `tests/oms/catalog.bats`.
**Interfaces:** `oms::setup::categories <array>`, `oms::setup::category_get <id> <field>`, `oms::setup::items <category> <array>`; inspect fills `OMS_INSPECT_AUR`, `OMS_INSPECT_AUR_MISSING`, `OMS_INSPECT_SERVICES`, `OMS_INSPECT_SYSTEM_FILES`.
- [ ] Tests: schema validation (bad category, unknown ids in conflicts/needs_any); aur.list/services.list merge without duplicates; system files path safety (`system/` maps to `/`, no `..`, modes 0755 only under `usr/local/bin`); `--noconfirm` reaches pacman.
- [ ] Implement; commit.

### Task 4: Selection model
**Files:** Create `modules/oms/setup/selection.sh`, `tests/oms/selection.bats`.
**Interfaces:** `oms::selection::reset`, `::set <category> <ids...>`, `::get <category>`, `::validate <errors_array>` (conflicts, needs_any, locked installed, root+AUR), `::ids <array>`, `::save <file>` / `::load <file> <errors>`.
- [ ] Tests: conflicts auto-resolve on toggle; Oms shell needs hyprland|niri selected or installed (Umbriel only = blocked); installed items locked and selected; file round trip is safe (key=value, no sourcing); unknown ids rejected.
- [ ] Implement; commit.

### Task 5: Install engine
**Files:** Create `modules/oms/setup/engine.sh`, `setup/aur.sh`, `setup/services.sh`, `modules/oms/setup/selection/.gitkeep`, `tests/oms/engine.bats`; Modify `components/session.sh` (skip tty1 block when a login manager is in charge), `tests/fixtures/core/bin/` (paru, systemctl doubles).
**Interfaces:** `oms::setup::summary <lines_array>`, `oms::setup::install` (0/1, `OMS_SETUP_FAILED_STAGE`), `oms::aur::helper`, `oms::aur::bootstrap`, `oms::services::enable <units...>`.
- [ ] Tests: one pacman call for repo packages with `--noconfirm`; AUR helper called once with `--needed --noconfirm` (`--skipreview` for paru); bootstrap builds paru-bin when no helper (as user); root+AUR refused; sudo keep-alive started and stopped; services enabled, previous login manager disabled; tty1 block absent/removed when a login manager is in charge; terminal setting written; failing stage named; dry-run prints only.
- [ ] Implement; commit.

### Task 6: Wizard TUI, menu and command line
**Files:** Create `modules/oms/tui/setup.sh`, `modules/oms/setup/cli.sh`, `tests/oms/wizard.bats`; Modify `tui/menu.sh` (Install first, rest under Manage), `main.sh` (`setup` command and flags), `docs`.
**Interfaces:** `oms::tui::setup` (pages: welcome, one per category, summary, install, finish), `oms::cli::setup <args...>`.
- [ ] Tests (plain mode, scripted stdin): pages in order; Back returns; nothing selected refuses; summary names AUR packages and shows `--noconfirm`; declining installs nothing; `--list`; `--<category> id` flags; unknown id/conflict exit 2; `--yes` runs without prompts; `--selection` and `--export-selection`.
- [ ] Implement; commit.

### Task 7: Keybindings, terminal wrapper and starter files
**Files:** Modify `modules/oms/shell/config/Config.qml`, `appearance/oms-shell/starter/*`; Create `modules/oms/packages/oms-terminal/` (component + `system/usr/local/bin/oms-terminal`), `tests/oms/keybinds.bats`.
- [ ] Tests: extracted defaults contain the table of the spec; no key combination twice (shell binds, `custom`, starters); `oms-terminal` runs the configured terminal and rejects unknown values.
- [ ] Implement; commit.

### Task 8: Catalog, SDDM theme, package checks, docs
**Files:** Create `modules/oms/apps/*/` (items listed in the spec), `modules/oms/apps/sddm/{component.conf,packages,services.list,system/...}`; Modify `scripts/check-packages.sh` (new lists, AUR RPC), `docs/oms.md`, `docs/architecture.md`, `docs/ai.md`, `CHANGELOG.md`; Test `tests/oms/sddm.bats`, `tests/oms/catalog.bats`.
- [ ] Verify every package name against archlinux.org and the AUR RPC; drop failures.
- [ ] Tests: theme files complete and consistent (`metadata.desktop`, `theme.conf`, `Main.qml` references only existing files), `qmllint` when present; SDDM is the default of the login page; installing it enables `sddm.service` and writes `10-oms.conf`.
- [ ] Full suite as an unprivileged user; commit; push; open the pull request.
