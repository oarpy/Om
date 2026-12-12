#!/usr/bin/env bash
# tests/test_helper.bash — shared setup for OM's bats suites.
#
# Every test gets an isolated HOME, XDG directories and system config dir, so
# no test reads or writes the real user configuration. Nothing here touches
# the host system outside BATS_TEST_TMPDIR.

bats_require_minimum_version 1.5.0

OM_TEST_ROOT="$(cd -- "$(dirname -- "${BATS_TEST_FILENAME}")/../.." && pwd -P)"
OM_FIXTURES="${OM_TEST_ROOT}/tests/fixtures"

# Isolated environment; call from setup().
om_test_env() {
    export HOME="${BATS_TEST_TMPDIR}/home"
    export XDG_CONFIG_HOME="${HOME}/.config"
    export XDG_DATA_HOME="${HOME}/.local/share"
    export OM_SYSTEM_CONFIG_DIR="${BATS_TEST_TMPDIR}/etc/om"
    export OM_OS_RELEASE="${OM_FIXTURES}/os-release"
    export OM_LIVE_ISO_MARKER="${BATS_TEST_TMPDIR}/no-archiso"
    export OM_COLOR="never"
    export OM_UI_PLAIN=1
    # OMI data sources (small, deterministic fixtures).
    export OMI_KEYMAPS_DIR="${OM_FIXTURES}/omi/keymaps"
    export OMI_LOCALES_FILE="${OM_FIXTURES}/omi/SUPPORTED"
    export OMI_ZONE_TAB="${OM_FIXTURES}/omi/zone1970.tab"
    # OMI disks: a fake lsblk and a fake /dev/disk tree (see fixtures/omi).
    export OMI_DEV_ROOT="${OM_FIXTURES}/omi/devroot"
    export OM_SYS_CPUINFO="${OM_FIXTURES}/omi/cpuinfo"
    export OMI_LDSO="${OM_FIXTURES}/omi/bin/fake-ldso"
    export OMI_LIVE_PACMAN_CONF="${OM_FIXTURES}/omi/pacman.conf"
    export OMI_KBD_MODEL_MAP="${OM_FIXTURES}/omi/kbd-model-map"
    # AI agents: an empty catalog unless a test provides one, so the agents
    # installed on the host never change a test's result.
    export OMS_AI_TARGETS_DIR="${OM_FIXTURES}/oms/ai-targets"
    # Fake pacman and sudo for every test: no test can reach the real ones.
    export PATH="${OM_FIXTURES}/omi/bin:${OM_FIXTURES}/core/bin:${PATH}"
    export OM_TEST_INSTALLED="" OM_TEST_REPO="*"
    unset OM_TEST_PACMAN_LOG
    unset OM_LOG_LEVEL OM_LOG_FILE OM_MODULE_PATHS NO_COLOR \
        OM_LIB_DIR OM_LAUNCHED_BY OM_MODULE_ID OM_LOG_CONSOLE \
        OM_RELEASE_URL OM_INSTALL_ROOT OM_SYS_EUID SOURCE_DATE_EPOCH
    mkdir -p "$HOME" "$XDG_CONFIG_HOME" "$XDG_DATA_HOME"
}

# Loads OM Core into the test shell without starting it.
om_load_core() {
    export OM_ROOT="$OM_TEST_ROOT"
    # shellcheck source=core/main.sh
    source "${OM_ROOT}/core/main.sh"
    OM_VERSION="$(cat "${OM_ROOT}/VERSION")"
}

# Loads core, configuration and environment, scanning only the fixtures.
om_load_core_with_fixtures() {
    export OM_MODULE_PATHS="${OM_FIXTURES}/modules"
    om_load_core
    om::config::load
    om::ui::init never
    om::env::detect
}

# om_release_project <dir> — a maintainer's checkout to build releases from:
# a copy of this source tree as its own git repository, with a throwaway
# release key. The real tree and the project's real key are never used.
#   OM_TEST_PROJECT   the copy (<dir>/project)
#   OM_TEST_KEY       the private key, outside the copy
om_release_project() {
    local base="$1" file

    export OM_TEST_PROJECT="${base}/project" OM_TEST_KEY="${base}/release.key"
    export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.invalid
    export GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.invalid
    mkdir -p "${OM_TEST_PROJECT}/shared/keys"
    while IFS= read -r -d '' file; do
        [[ -e "${OM_TEST_ROOT}/${file}" || -L "${OM_TEST_ROOT}/${file}" ]] && printf '%s\0' "$file"
    done < <(git -C "$OM_TEST_ROOT" ls-files -z --cached --others --exclude-standard) \
        | tar -C "$OM_TEST_ROOT" --null --files-from - --create --file - \
        | tar -C "$OM_TEST_PROJECT" --extract --file -
    openssl genpkey -algorithm ed25519 -out "$OM_TEST_KEY" 2>/dev/null
    openssl pkey -in "$OM_TEST_KEY" -pubout -out "${OM_TEST_PROJECT}/shared/keys/release.pub"
    git -C "$OM_TEST_PROJECT" init --quiet
    git -C "$OM_TEST_PROJECT" add --all
    git -C "$OM_TEST_PROJECT" commit --quiet -m "source tree"
}

# om_release_build <version> <output_dir> — commits <version> in the test
# project and builds it, signed with the test key.
om_release_build() {
    printf '%s\n' "$1" >"${OM_TEST_PROJECT}/VERSION"
    printf '\n## [%s]\n' "$1" >>"${OM_TEST_PROJECT}/CHANGELOG.md"
    git -C "$OM_TEST_PROJECT" commit --quiet --all -m "release $1"
    "${OM_TEST_PROJECT}/scripts/build.sh" --key "$OM_TEST_KEY" --output "$2"
}

# Prints a module's version from its manifest.
om_module_version() {
    sed -n 's/^version=//p' "${OM_TEST_ROOT}/modules/$1/module.conf"
}

om_user_config() {
    mkdir -p "${XDG_CONFIG_HOME}/om"
    printf '%s\n' "$@" >"${XDG_CONFIG_HOME}/om/om.conf"
}

om_system_config() {
    mkdir -p "$OM_SYSTEM_CONFIG_DIR"
    printf '%s\n' "$@" >"${OM_SYSTEM_CONFIG_DIR}/om.conf"
}

# om_shared <snippet> — runs a snippet in a child Bash with the shared layer
# loaded in strict mode (as `om` and modules run). stdin is passed through.
# OM_TEST_INTERACTIVE=1 forces the interactive TUI code paths (keys are read
# from stdin; no terminal is needed).
# The prelude is code for the child shell, so it is single-quoted on purpose.
# shellcheck disable=SC2016
om_shared() {
    local prelude='set -Euo pipefail; source "$OM_ROOT/core/lib/shared.sh"; om::ui::init never'
    prelude+='; if [[ "${OM_TEST_INTERACTIVE:-0}" == "1" ]]; then OM_UI_INTERACTIVE=1; fi'
    env LANG=C.UTF-8 COLUMNS=80 LINES=24 OM_ROOT="$OM_TEST_ROOT" "$BASH" -c "${prelude}; $1"
}

# Loads OMI's internal libraries (not its entry point) into the test shell.
om_load_omi() {
    om_load_core
    om::ui::init never
    OMI_DIR="${OM_TEST_ROOT}/modules/omi"
    local file
    for file in config.sh catalog.sh plan/sources.sh plan/secrets.sh plan/model.sh plan/validate.sh \
        disks/probe.sh disks/layout.sh tui/wizard.sh tui/confirm-erase.sh tui/install.sh \
        installation/helpers.sh installation/engine.sh installation/preflight.sh \
        installation/storage.sh installation/base.sh installation/system.sh \
        installation/bootloader.sh installation/keyboard.sh installation/handoff.sh installation/finish.sh distros/archlinux/distro.sh \
        distros/cachyos/distro.sh; do
        # shellcheck source=/dev/null
        source "${OMI_DIR}/${file}"
    done
    omi::catalog::load "$OMI_DIR"
    omi::sources::load
}

# Loads OMS's internal libraries (not its entry point) into the test shell,
# scanning the fixture components.
om_load_oms() {
    om_load_core
    om::ui::init never
    OMS_DIR="${OM_TEST_ROOT}/modules/oms"
    export OMS_COMPONENT_PATHS="${OM_FIXTURES}/oms/components"
    local file
    for file in config.sh settings.sh components/registry.sh components/sources.sh setup/system-files.sh setup/aur.sh setup/services.sh components/session.sh components/manager.sh setup/categories.sh setup/selection.sh setup/engine.sh setup/cli.sh detect.sh \
        ai/targets.sh ai/assets.sh ai/engram.sh tui/status.sh tui/components.sh tui/ai.sh tui/menu.sh; do
        # shellcheck source=/dev/null
        source "${OMS_DIR}/${file}"
    done
    oms::settings::load
    oms::registry::load
    oms::ai::targets::load
}
