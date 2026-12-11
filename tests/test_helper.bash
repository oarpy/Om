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
    unset OM_LOG_LEVEL OM_LOG_FILE OM_MODULE_PATHS NO_COLOR \
        OM_LIB_DIR OM_LAUNCHED_BY OM_MODULE_ID OM_LOG_CONSOLE
    mkdir -p "$HOME" "$XDG_CONFIG_HOME" "$XDG_DATA_HOME"
}

# Loads OM Core into the test shell without starting it.
om_load_core() {
    export OM_ROOT="$OM_TEST_ROOT"
    # shellcheck source=core/main.sh
    source "${OM_ROOT}/core/main.sh"
    OM_VERSION="0.1.0"
}

# Loads core, configuration and environment, scanning only the fixtures.
om_load_core_with_fixtures() {
    export OM_MODULE_PATHS="${OM_FIXTURES}/modules"
    om_load_core
    om::config::load
    om::ui::init never
    om::env::detect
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
