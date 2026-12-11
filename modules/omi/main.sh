#!/usr/bin/env bash
# modules/omi/main.sh — OmInstaller (OMI) entry point. Phase 1 placeholder.
# Requires: Bash >= 4.4 and OM's shared layer (core/lib/shared.sh).
#
# Runs launched by OM (which provides OM_LIB_DIR) or standalone:
#   modules/omi/main.sh [--help | --version]
# Exit codes follow the OM module contract (core/lib/errors.sh).
# OMI does not depend on any other module.

set -Euo pipefail

OMI_DIR="$(cd -- "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")" && pwd -P)" || exit 1
readonly OMI_DIR
readonly OMI_LIB_DIR="${OM_LIB_DIR:-${OMI_DIR}/../../core/lib}"

if [[ ! -r "${OMI_LIB_DIR}/shared.sh" ]]; then
    printf 'omi: error: OM shared library not found (looked in %s)\n' "$OMI_LIB_DIR" >&2
    exit 3
fi
# shellcheck source=core/lib/shared.sh
source "${OMI_LIB_DIR}/shared.sh" || exit 3

OMI_NAME=""
OMI_VERSION=""

omi::usage() {
    cat <<EOF
Usage: $(basename -- "$0") [--help | --version]

${OMI_NAME} ${OMI_VERSION} — guided operating system installation.
Phase 1 placeholder: it shows its menu and performs no system changes.
EOF
}

omi::load_manifest() {
    local -A manifest=()
    local error=""

    if ! om::kv::parse "${OMI_DIR}/module.conf" manifest error; then
        om::error::die "$OM_EXIT_ERROR" "cannot read module.conf: ${error}"
    fi
    OMI_NAME="${manifest[name]:-OmInstaller}"
    OMI_VERSION="${manifest[version]:-0.0.0}"
}

omi::init() {
    om::log::set_level "${OM_LOG_LEVEL:-info}" || true
    om::log::init "${OM_LOG_FILE:-$(om::log::default_file)}" || true
    om::ui::init "${OM_COLOR:-auto}"

    trap 'om::ui::restore' EXIT
    trap 'om::ui::restore; exit "$OM_EXIT_CANCELLED"' INT
    trap 'om::ui::restore; exit 143' TERM
}

omi::about() {
    om::ui::message "About ${OMI_NAME}" \
        "${OMI_NAME} will guide the installation of a supported Linux distribution (Arch Linux, CachyOS, Omarchy)." \
        "" \
        "This is the phase 1 placeholder: it validates the module architecture and makes no changes to the system."
}

# labels/enabled/hints are passed by name to om::nav::menu (namerefs).
# shellcheck disable=SC2034
omi::menu() {
    local choice back_label="Exit" back_hint="Leave ${OMI_NAME}"
    local -a labels enabled hints

    if [[ "${OM_LAUNCHED_BY:-}" == "om" ]]; then
        back_label="Back to OM"
        back_hint="Return to the OM main menu"
    fi

    labels=("About ${OMI_NAME}" "$back_label")
    enabled=(1 1)
    hints=("What this module will do" "$back_hint")

    while true; do
        om::ui::screen_enter
        if ! om::nav::menu choice "${OMI_NAME^^}" \
            "Placeholder module - v${OMI_VERSION}" labels enabled hints; then
            break
        fi
        case "$choice" in
            0) omi::about ;;
            *) break ;;
        esac
    done
    om::ui::screen_leave
}

omi::main() {
    om::log::set_tag "omi"
    omi::load_manifest

    case "${1:-}" in
        "") ;;
        -h | --help)
            omi::usage
            return "$OM_EXIT_OK"
            ;;
        -V | --version)
            printf '%s %s\n' "omi" "$OMI_VERSION"
            return "$OM_EXIT_OK"
            ;;
        *)
            om::error::print "unknown argument: '$1'"
            omi::usage >&2
            return "$OM_EXIT_USAGE"
            ;;
    esac

    omi::init
    om::log::info "${OMI_NAME} ${OMI_VERSION} started (launched by: ${OM_LAUNCHED_BY:-standalone})"
    omi::menu
    om::log::info "${OMI_NAME} finished"
    return "$OM_EXIT_OK"
}

omi::main "$@"
exit $?
