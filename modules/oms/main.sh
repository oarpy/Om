#!/usr/bin/env bash
# modules/oms/main.sh — OmShell (OMS) entry point. Phase 1 placeholder.
# Requires: Bash >= 4.4 and OM's shared layer (core/lib/shared.sh).
#
# Runs launched by OM (which provides OM_LIB_DIR) or standalone:
#   modules/oms/main.sh [--help | --version]
# Exit codes follow the OM module contract (core/lib/errors.sh).
# OMS does not depend on any other module.

set -Euo pipefail

OMS_DIR="$(cd -- "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")" && pwd -P)" || exit 1
readonly OMS_DIR
readonly OMS_LIB_DIR="${OM_LIB_DIR:-${OMS_DIR}/../../core/lib}"

if [[ ! -r "${OMS_LIB_DIR}/shared.sh" ]]; then
    printf 'oms: error: OM shared library not found (looked in %s)\n' "$OMS_LIB_DIR" >&2
    exit 3
fi
# shellcheck source=core/lib/shared.sh
source "${OMS_LIB_DIR}/shared.sh" || exit 3

OMS_NAME=""
OMS_VERSION=""

oms::usage() {
    cat <<EOF
Usage: $(basename -- "$0") [--help | --version]

${OMS_NAME} ${OMS_VERSION} — desktop environment and system customization.
Phase 1 placeholder: it shows its menu and performs no system changes.
EOF
}

oms::load_manifest() {
    local -A manifest=()
    local error=""

    if ! om::kv::parse "${OMS_DIR}/module.conf" manifest error; then
        om::error::die "$OM_EXIT_ERROR" "cannot read module.conf: ${error}"
    fi
    OMS_NAME="${manifest[name]:-OmShell}"
    OMS_VERSION="${manifest[version]:-0.0.0}"
}

oms::init() {
    om::log::set_level "${OM_LOG_LEVEL:-info}" || true
    om::log::init "${OM_LOG_FILE:-$(om::log::default_file)}" || true
    om::ui::init "${OM_COLOR:-auto}"

    trap 'om::ui::restore' EXIT
    trap 'om::ui::restore; exit "$OM_EXIT_CANCELLED"' INT
    trap 'om::ui::restore; exit 143' TERM
}

oms::about() {
    om::ui::message "About ${OMS_NAME}" \
        "${OMS_NAME} will install and manage desktop environments (Umbriel, Niri, Hyprland), appearance, packages and AI tooling on an existing system." \
        "" \
        "This is the phase 1 placeholder: it validates the module architecture and makes no changes to the system."
}

# labels/enabled/hints are passed by name to om::nav::menu (namerefs).
# shellcheck disable=SC2034
oms::menu() {
    local choice back_label="Exit" back_hint="Leave ${OMS_NAME}"
    local -a labels enabled hints

    if [[ "${OM_LAUNCHED_BY:-}" == "om" ]]; then
        back_label="Back to OM"
        back_hint="Return to the OM main menu"
    fi

    labels=("About ${OMS_NAME}" "$back_label")
    enabled=(1 1)
    hints=("What this module will do" "$back_hint")

    while true; do
        om::ui::screen_enter
        if ! om::nav::menu choice "${OMS_NAME^^}" \
            "Placeholder module - v${OMS_VERSION}" labels enabled hints; then
            break
        fi
        case "$choice" in
            0) oms::about ;;
            *) break ;;
        esac
    done
    om::ui::screen_leave
}

oms::main() {
    om::log::set_tag "oms"
    oms::load_manifest

    case "${1:-}" in
        "") ;;
        -h | --help)
            oms::usage
            return "$OM_EXIT_OK"
            ;;
        -V | --version)
            printf '%s %s\n' "oms" "$OMS_VERSION"
            return "$OM_EXIT_OK"
            ;;
        *)
            om::error::print "unknown argument: '$1'"
            oms::usage >&2
            return "$OM_EXIT_USAGE"
            ;;
    esac

    oms::init
    om::log::info "${OMS_NAME} ${OMS_VERSION} started (launched by: ${OM_LAUNCHED_BY:-standalone})"
    oms::menu
    om::log::info "${OMS_NAME} finished"
    return "$OM_EXIT_OK"
}

oms::main "$@"
exit $?
