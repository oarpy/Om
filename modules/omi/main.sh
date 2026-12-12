#!/usr/bin/env bash
# modules/omi/main.sh — OmInstaller (OMI) entry point.
# Requires: Bash >= 4.4, OM's shared layer (core/lib/shared.sh, OM >= 0.5.1),
#           openssl (password hashing).
#
# Runs launched by OM (which provides OM_LIB_DIR) or standalone:
#   modules/omi/main.sh [--dry-run] [--plan FILE] [--export-plan FILE]
# Exit codes follow the OM module contract (core/lib/errors.sh).
# OMI does not depend on any other module.
#
# Phase 2.4: the wizard builds a plan; Install runs the installation engine.
# In simulation every step runs and prints its commands. Real installations
# additionally require --experimental-install until the engine has been
# validated on a real machine or VM.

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
if ! declare -F om::exec::run om::ui::select om::ui::input_closed om::pkg::read_list >/dev/null; then
    printf 'omi: error: the OM shared library is too old (OM 0.5.1 or newer is required)\n' >&2
    exit 3
fi

# OMI's own components (never used by other modules).
# shellcheck source=modules/omi/config.sh
source "${OMI_DIR}/config.sh"
# shellcheck source=modules/omi/catalog.sh
source "${OMI_DIR}/catalog.sh"
# shellcheck source=modules/omi/plan/sources.sh
source "${OMI_DIR}/plan/sources.sh"
# shellcheck source=modules/omi/plan/secrets.sh
source "${OMI_DIR}/plan/secrets.sh"
# shellcheck source=modules/omi/plan/model.sh
source "${OMI_DIR}/plan/model.sh"
# shellcheck source=modules/omi/plan/validate.sh
source "${OMI_DIR}/plan/validate.sh"
# shellcheck source=modules/omi/disks/probe.sh
source "${OMI_DIR}/disks/probe.sh"
# shellcheck source=modules/omi/disks/layout.sh
source "${OMI_DIR}/disks/layout.sh"
# shellcheck source=modules/omi/tui/wizard.sh
source "${OMI_DIR}/tui/wizard.sh"
# shellcheck source=modules/omi/tui/summary.sh
source "${OMI_DIR}/tui/summary.sh"
# shellcheck source=modules/omi/tui/confirm-erase.sh
source "${OMI_DIR}/tui/confirm-erase.sh"
# shellcheck source=modules/omi/tui/install.sh
source "${OMI_DIR}/tui/install.sh"
for __omi_file in helpers engine preflight storage base system bootloader keyboard handoff finish; do
    # shellcheck source=/dev/null
    source "${OMI_DIR}/installation/${__omi_file}.sh"
done
for __omi_file in "${OMI_DIR}"/distros/*/distro.sh; do
    # shellcheck source=/dev/null
    [[ -f "$__omi_file" ]] && source "$__omi_file"
done
unset __omi_file
for __omi_step in "${OMI_WIZARD_STEPS[@]}"; do
    # shellcheck source=/dev/null
    source "${OMI_DIR}/tui/steps/${__omi_step}.sh"
done
unset __omi_step

OMI_NAME=""
OMI_VERSION=""

omi::usage() {
    cat <<EOF
Usage: $(basename -- "$0") [options]

${OMI_NAME} ${OMI_VERSION} — guided operating system installation.

Options:
  --dry-run            simulate: never change the system
  --plan FILE          start from a saved plan instead of the wizard
  --export-plan FILE   run the wizard, save the plan to FILE and exit
  --experimental-install
                       allow REAL installations (the engine is not validated yet)
  --release FILE       unmount the system an earlier run left to OM, using the
                       handoff file OM Core kept (used by OM; not interactive)
  -h, --help           show this help
  -V, --version        show the version

OMI only changes the system when it runs as root from the Arch Linux live
ISO and --dry-run is not given. Otherwise it runs in simulation mode.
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

# Collects why OMI must simulate; prints nothing when it may change the system.
omi::simulation_reasons() {
    local -n __sr_out="$1"
    local force_dry_run="$2"

    __sr_out=()
    [[ "$force_dry_run" == "1" ]] && __sr_out+=("--dry-run was requested")
    om::sys::is_live_iso || __sr_out+=("not running from the Arch Linux live ISO")
    om::sys::is_root || __sr_out+=("not running as root")
    return 0
}

omi::show_mode() {
    local -n __sm_reasons="$1"
    local reason
    local -a lines=()

    if (( ${#__sm_reasons[@]} == 0 )); then
        om::log::info "mode: installation (system changes enabled)"
        return 0
    fi

    lines=("OMI is running in simulation mode: it will not change this system." "")
    for reason in "${__sm_reasons[@]}"; do
        lines+=("- ${reason}")
        om::log::info "mode: simulation (${reason})"
    done
    om::ui::message "Simulation mode" "${lines[@]}"
}

omi::load_data() {
    local line

    omi::catalog::load "$OMI_DIR"
    if ! omi::catalog::default_distro >/dev/null; then
        om::ui::error "OmInstaller" "No installable distribution is available." "${OMI_CATALOG_ERRORS[@]}"
        return "$OM_EXIT_ERROR"
    fi

    if ! omi::sources::load; then
        for line in "${OMI_SOURCES_ERRORS[@]}"; do
            om::log::error "sources: ${line}"
        done
        om::ui::error "OmInstaller" "This system lacks data OMI needs:" "${OMI_SOURCES_ERRORS[@]}"
        return "$OM_EXIT_INCOMPATIBLE"
    fi
    return 0
}

omi::start_from_plan() {
    local file="$1"
    local -a errors=()

    if omi::plan::load "$file" errors; then
        om::log::info "plan loaded from ${file}"
        return 0
    fi
    om::ui::error "Invalid plan" "The plan ${file} cannot be used:" "${errors[@]}"
    om::log::error "invalid plan ${file}: ${errors[*]}"
    return "$OM_EXIT_USAGE"
}

omi::main() {
    local force_dry_run=0 plan_file="" export_file="" release_file="" rc
    local -a reasons=()

    om::log::set_tag "omi"
    omi::load_manifest

    while (( $# > 0 )); do
        case "$1" in
            -h | --help)
                omi::usage
                return "$OM_EXIT_OK"
                ;;
            -V | --version)
                printf '%s %s\n' "omi" "$OMI_VERSION"
                return "$OM_EXIT_OK"
                ;;
            --dry-run)
                force_dry_run=1
                shift
                ;;
            --experimental-install)
                OMI_EXPERIMENTAL_INSTALL=1
                shift
                ;;
            --release)
                if (( $# < 2 )) || [[ -z "$2" ]]; then
                    om::error::print "--release requires a file argument"
                    return "$OM_EXIT_USAGE"
                fi
                release_file="$2"
                shift 2
                ;;
            --plan | --export-plan)
                if (( $# < 2 )) || [[ -z "$2" ]]; then
                    om::error::print "$1 requires a file argument"
                    return "$OM_EXIT_USAGE"
                fi
                if [[ "$1" == "--plan" ]]; then
                    plan_file="$2"
                else
                    export_file="$2"
                fi
                shift 2
                ;;
            *)
                om::error::print "unknown argument: '$1'"
                omi::usage >&2
                return "$OM_EXIT_USAGE"
                ;;
        esac
    done

    if [[ -n "$export_file" ]] && ! omi::summary::valid_plan_path "$export_file"; then
        om::error::print "--export-plan needs an absolute file path"
        return "$OM_EXIT_USAGE"
    fi

    omi::init
    om::log::info "${OMI_NAME} ${OMI_VERSION} started (launched by: ${OM_LAUNCHED_BY:-standalone})"

    if [[ -n "$release_file" ]]; then
        (( force_dry_run )) && om::exec::set_dry_run true
        omi::handoff::release "$release_file"
        return $?
    fi

    omi::simulation_reasons reasons "$force_dry_run"
    if (( ${#reasons[@]} > 0 )); then
        om::exec::set_dry_run true
    fi

    om::ui::screen_enter
    omi::load_data || { rc=$?; om::ui::screen_leave; return "$rc"; }
    omi::show_mode reasons

    if [[ -n "$plan_file" ]]; then
        omi::start_from_plan "$plan_file" || { rc=$?; om::ui::screen_leave; return "$rc"; }
    else
        omi::plan::reset
        if ! omi::wizard::run; then
            om::ui::screen_leave
            om::log::info "wizard cancelled"
            return "$OM_EXIT_CANCELLED"
        fi
    fi

    if [[ -n "$export_file" ]]; then
        om::ui::screen_leave
        if ! omi::plan::save "$export_file"; then
            om::error::print "could not save the plan to ${export_file}"
            return "$OM_EXIT_ERROR"
        fi
        printf 'Plan saved to %s\n' "$export_file"
        return "$OM_EXIT_OK"
    fi

    omi::summary::run
    om::ui::screen_leave
    om::log::info "${OMI_NAME} finished"
    return "$OM_EXIT_OK"
}

omi::main "$@"
exit $?
