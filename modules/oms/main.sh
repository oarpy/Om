#!/usr/bin/env bash
# modules/oms/main.sh — OmShell (OMS) entry point.
# Requires: Bash >= 4.4, OM's shared layer (core/lib/shared.sh, OM >= 0.8.0),
#           pacman.
#
# Runs launched by OM (which provides OM_LIB_DIR) or standalone:
#   modules/oms/main.sh [--dry-run] [status]
# Exit codes follow the OM module contract (core/lib/errors.sh).
# OMS does not depend on any other module and works on any compatible,
# already installed system.
#
# Phase 3 (OMS Core): system detection, user settings, the component
# registry, package management and configuration deployment. The desktop
# environments themselves (their full package sets, configuration and visual
# identity) are defined in phase 4.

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
if ! declare -F om::pkg::read_list om::fs::deploy om::kv::write om::ui::input_closed om::fetch::download om::validate::tree_path om::fs::managed_block >/dev/null; then
    printf 'oms: error: the OM shared library is too old (OM 0.8.0 or newer is required)\n' >&2
    exit 3
fi

# OMS's own components (never used by other modules).
# shellcheck source=modules/oms/config.sh
source "${OMS_DIR}/config.sh"
# shellcheck source=modules/oms/settings.sh
source "${OMS_DIR}/settings.sh"
# shellcheck source=modules/oms/components/registry.sh
source "${OMS_DIR}/components/registry.sh"
# shellcheck source=modules/oms/components/sources.sh
source "${OMS_DIR}/components/sources.sh"
# shellcheck source=modules/oms/setup/system-files.sh
source "${OMS_DIR}/setup/system-files.sh"
# shellcheck source=modules/oms/setup/aur.sh
source "${OMS_DIR}/setup/aur.sh"
# shellcheck source=modules/oms/setup/services.sh
source "${OMS_DIR}/setup/services.sh"
# shellcheck source=modules/oms/setup/categories.sh
source "${OMS_DIR}/setup/categories.sh"
# shellcheck source=modules/oms/setup/selection.sh
source "${OMS_DIR}/setup/selection.sh"
# shellcheck source=modules/oms/setup/engine.sh
source "${OMS_DIR}/setup/engine.sh"
# shellcheck source=modules/oms/setup/cli.sh
source "${OMS_DIR}/setup/cli.sh"
# shellcheck source=modules/oms/components/session.sh
source "${OMS_DIR}/components/session.sh"
# shellcheck source=modules/oms/components/manager.sh
source "${OMS_DIR}/components/manager.sh"
# shellcheck source=modules/oms/detect.sh
source "${OMS_DIR}/detect.sh"
# shellcheck source=modules/oms/ai/targets.sh
source "${OMS_DIR}/ai/targets.sh"
# shellcheck source=modules/oms/ai/assets.sh
source "${OMS_DIR}/ai/assets.sh"
# shellcheck source=modules/oms/ai/engram.sh
source "${OMS_DIR}/ai/engram.sh"
# shellcheck source=modules/oms/tui/status.sh
source "${OMS_DIR}/tui/status.sh"
# shellcheck source=modules/oms/tui/components.sh
source "${OMS_DIR}/tui/components.sh"
# shellcheck source=modules/oms/tui/ai.sh
source "${OMS_DIR}/tui/ai.sh"
# shellcheck source=modules/oms/tui/setup.sh
source "${OMS_DIR}/tui/setup.sh"
# shellcheck source=modules/oms/tui/menu.sh
source "${OMS_DIR}/tui/menu.sh"

OMS_NAME=""
OMS_VERSION=""

oms::usage() {
    cat <<EOF
Usage: $(basename -- "$0") [options] [command]

${OMS_NAME} ${OMS_VERSION} — desktop environment and system customization.

Commands:
  (none)       open the interactive menu
  status       print the system overview and the state of every component
  setup        choose programs by category and install them all at once
               (a wizard; 'setup --help' lists the options for scripts)

Options:
  --dry-run    simulate: show what would be done without changing anything
  -h, --help   show this help
  -V, --version
               show the version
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
    local warning

    om::log::set_level "${OM_LOG_LEVEL:-info}" || true
    om::log::init "${OM_LOG_FILE:-$(om::log::default_file)}" || true
    om::ui::init "${OM_COLOR:-auto}"

    trap 'om::ui::restore' EXIT
    trap 'om::ui::restore; exit "$OM_EXIT_CANCELLED"' INT
    trap 'om::ui::restore; exit 143' TERM

    if [[ -z "$(om::pkg::backend)" ]]; then
        om::error::print "no supported package manager found (pacman is required)"
        return "$OM_EXIT_INCOMPATIBLE"
    fi

    oms::settings::load || true
    for warning in "${OMS_SETTINGS_WARNINGS[@]}"; do
        om::log::warn "settings: ${warning}"
    done
    oms::registry::load
    oms::setup::load_categories
    oms::ai::targets::load
    return 0
}

oms::cmd_status() {
    local id state
    local -a lines=()

    oms::status::lines lines
    printf '%s\n' "${lines[@]}"
    printf '\n%-12s %-12s %-10s %s\n' "COMPONENT" "TYPE" "AVAILABLE" "STATE"
    for id in "${OMS_COMPONENT_IDS[@]}"; do
        if [[ "$(oms::registry::get "$id" available)" == "true" ]] && oms::component::inspect "$id"; then
            state="$(oms::tui::state_text)"
            (( ${#OMS_INSPECT_UNAVAILABLE[@]} == 0 )) \
                || state+=" (not in your repositories: ${OMS_INSPECT_UNAVAILABLE[*]})"
            printf '%-12s %-12s %-10s %s\n' "$id" "$(oms::registry::get "$id" type)" "yes" "$state"
        else
            printf '%-12s %-12s %-10s %s\n' "$id" "$(oms::registry::get "$id" type)" "no" \
                "$(oms::registry::get "$id" unavailable_reason)"
        fi
    done
    if (( ${#OMS_COMPONENT_ERRORS[@]} > 0 )); then
        printf '\nInvalid components:\n'
        printf '  %s\n' "${OMS_COMPONENT_ERRORS[@]}"
    fi
    return "$OM_EXIT_OK"
}

oms::main() {
    local command="menu" rc

    om::log::set_tag "oms"
    oms::load_manifest

    while (( $# > 0 )); do
        case "$1" in
            -h | --help)
                oms::usage
                return "$OM_EXIT_OK"
                ;;
            -V | --version)
                printf '%s %s\n' "oms" "$OMS_VERSION"
                return "$OM_EXIT_OK"
                ;;
            --dry-run)
                om::exec::set_dry_run true
                shift
                ;;
            status)
                command="status"
                shift
                ;;
            setup)
                command="setup"
                shift
                break
                ;;
            *)
                om::error::print "unknown argument: '$1'"
                oms::usage >&2
                return "$OM_EXIT_USAGE"
                ;;
        esac
    done

    oms::init || { rc=$?; return "$rc"; }
    om::log::info "${OMS_NAME} ${OMS_VERSION} started (launched by: ${OM_LAUNCHED_BY:-standalone})"

    if [[ "$command" == "status" ]]; then
        oms::cmd_status
        return $?
    fi
    if [[ "$command" == "setup" ]]; then
        oms::cli::setup "$@"
        return $?
    fi

    oms::menu::run
    om::log::info "${OMS_NAME} finished"
    return "$OM_EXIT_OK"
}

oms::main "$@"
exit $?
