#!/usr/bin/env bash
# core/main.sh — OM Core application: initialization, CLI and main loop.
# Requires: Bash >= 4.4. Sourced by the `om` executable after OM_ROOT is set.
#
# Public API:
#   om::main [args...]   run OM; returns the process exit code

[[ -n "${__OM_CORE_MAIN_LOADED:-}" ]] && return 0
__OM_CORE_MAIN_LOADED=1

if [[ -z "${OM_ROOT:-}" || ! -d "${OM_ROOT}/core" ]]; then
    printf 'om: OM_ROOT is not set to a valid OM installation\n' >&2
    return 1
fi

# shellcheck source=core/lib/shared.sh
source "${OM_ROOT}/core/lib/shared.sh" || return 1
# shellcheck source=core/config.sh
source "${OM_ROOT}/core/config.sh" || return 1
# shellcheck source=core/environment.sh
source "${OM_ROOT}/core/environment.sh" || return 1
# shellcheck source=core/registry.sh
source "${OM_ROOT}/core/registry.sh" || return 1
# shellcheck source=core/handoff.sh
source "${OM_ROOT}/core/handoff.sh" || return 1
# shellcheck source=core/dispatcher.sh
source "${OM_ROOT}/core/dispatcher.sh" || return 1
# shellcheck source=core/release/layout.sh
source "${OM_ROOT}/core/release/layout.sh" || return 1
# shellcheck source=core/release/manifest.sh
source "${OM_ROOT}/core/release/manifest.sh" || return 1
# shellcheck source=core/release/archive.sh
source "${OM_ROOT}/core/release/archive.sh" || return 1
# shellcheck source=core/release/install.sh
source "${OM_ROOT}/core/release/install.sh" || return 1
# shellcheck source=core/release/update.sh
source "${OM_ROOT}/core/release/update.sh" || return 1
# shellcheck source=core/release/commands.sh
source "${OM_ROOT}/core/release/commands.sh" || return 1
# shellcheck source=core/tui/main-menu.sh
source "${OM_ROOT}/core/tui/main-menu.sh" || return 1

# Version of the Core <-> module contract (manifest fields, environment
# variables and exit codes). Bump only on incompatible changes.
readonly OM_API_VERSION=1
OM_VERSION=""

om::main::usage() {
    cat <<'EOF'
Usage: om [command]

Commands:
  (none)            open the interactive main menu
  list              list discovered modules and their status
  run <id> [args]   launch a module directly
  help              show this help
  version           show the OM version

OM itself:
  install           install this copy of OM on the system (/opt/om, /usr/bin/om)
      --dry-run     show what would be done
  update            install the newest published release
      --check       only say whether there is one
      --yes         do not ask for confirmation
  rollback          return to the release that was installed before
      --yes         do not ask for confirmation
  uninstall         remove OM from the system; your settings are kept
      --purge       also remove /etc/om and /var/lib/om
      --yes         do not ask for confirmation
      --dry-run     show what would be done

Options:
  -h, --help        same as `help`
  -V, --version     same as `version`

Environment:
  OM_LOG_LEVEL      debug | info | warn | error
  OM_LOG_FILE       log file path
  OM_MODULE_PATHS   colon-separated module directories
  OM_COLOR          auto | always | never (NO_COLOR is honored)
  OM_UI_PLAIN=1     force the line-based interface
  OM_RELEASE_URL    where releases are published (https)
  OM_INSTALL_ROOT   install below this directory instead of /
EOF
}

om::main::load_version() {
    local file="${OM_ROOT}/VERSION" version=""

    if [[ -r "$file" ]]; then
        IFS= read -r version <"$file" || true
    fi
    if ! om::validate::semver "$version"; then
        om::error::print "invalid or missing VERSION file: ${file}"
        return 1
    fi
    OM_VERSION="$version"
}

om::main::on_signal() {
    local code="$1"
    # While a module runs it receives the signal itself; OM stays alive and
    # gets the module's exit code instead.
    om::dispatcher::busy && return 0
    om::ui::restore
    om::log::info "interrupted (exit ${code})"
    exit "$code"
}

om::main::install_traps() {
    trap 'om::ui::restore' EXIT
    trap 'om::main::on_signal 130' INT
    trap 'om::main::on_signal 143' TERM
}

om::main::init() {
    local warning log_file

    om::main::load_version || return 1

    if ! om::config::load; then
        for warning in "${OM_CONFIG_WARNINGS[@]}"; do
            om::error::print "$warning"
        done
        return 1
    fi

    om::ui::init "$(om::config::get color)"
    om::log::set_level "$(om::config::get log_level)" || true
    log_file="$(om::config::get log_file)"
    if ! om::log::init "$log_file"; then
        printf 'om: warning: cannot write log file %s; logging disabled\n' "$log_file" >&2
    fi
    om::log::info "OM ${OM_VERSION} starting (root: ${OM_ROOT})"
    for warning in "${OM_CONFIG_WARNINGS[@]}"; do
        om::log::warn "config: ${warning}"
    done

    om::env::detect
    om::registry::discover
}

om::main::cmd_list() {
    local id status detail entry

    printf '%-12s %-16s %-9s %-13s %s\n' "ID" "NAME" "VERSION" "STATUS" "DETAILS"
    for id in "${OM_REGISTRY_IDS[@]}"; do
        status="$(om::registry::get "$id" status)"
        if [[ "$status" == "available" ]]; then
            detail="$(om::registry::get "$id" description)"
        else
            detail="$(om::registry::get "$id" reason)"
        fi
        printf '%-12s %-16s %-9s %-13s %s\n' "$id" "$(om::registry::get "$id" name)" \
            "$(om::registry::get "$id" version)" "$status" "$detail"
    done
    if (( ${#OM_REGISTRY_IDS[@]} == 0 )); then
        printf '(no modules found in: %s)\n' "$(om::config::get module_paths)"
    fi
    if (( ${#OM_REGISTRY_INVALID[@]} > 0 )); then
        printf '\nInvalid module manifests:\n'
        for entry in "${OM_REGISTRY_INVALID[@]}"; do
            printf '  %s\n' "$entry"
        done
    fi
    return "$OM_EXIT_OK"
}

om::main() {
    local command="${1:-menu}"
    (( $# > 0 )) && shift

    case "$command" in
        -h | --help | help)
            om::main::usage
            return "$OM_EXIT_OK"
            ;;
        -V | --version | version)
            om::main::load_version || return "$OM_EXIT_ERROR"
            printf 'om %s\n' "$OM_VERSION"
            return "$OM_EXIT_OK"
            ;;
        menu | list)
            if (( $# > 0 )); then
                om::error::print "'${command}' takes no arguments"
                return "$OM_EXIT_USAGE"
            fi
            ;;
        run)
            if (( $# == 0 )); then
                om::error::print "'run' requires a module id (see: om list)"
                return "$OM_EXIT_USAGE"
            fi
            ;;
        install | update | rollback | uninstall) ;;
        *)
            om::error::print "unknown command: '${command}'"
            om::main::usage >&2
            return "$OM_EXIT_USAGE"
            ;;
    esac

    om::error::install_trap
    om::main::install_traps
    om::main::init || return "$OM_EXIT_ERROR"

    case "$command" in
        menu) om::menu::run ;;
        list) om::main::cmd_list ;;
        run) om::dispatcher::run "$@" ;;
        *) om::release::command "$command" "$@" ;;
    esac
}
