#!/usr/bin/env bash
# core/lib/errors.sh — exit-code contract and error reporting helpers.
# Requires: Bash >= 4.4, core/lib/logging.sh.
#
# Exit codes are part of the Core <-> module contract (docs/architecture.md):
#   0   OK             finished normally / user went back
#   1   ERROR          unexpected failure
#   2   USAGE          invalid arguments or selection
#   3   INCOMPATIBLE   environment or dependency not supported
#   130 CANCELLED      interrupted by the user (Ctrl+C)

[[ -n "${__OM_LIB_ERRORS_LOADED:-}" ]] && return 0
__OM_LIB_ERRORS_LOADED=1

readonly OM_EXIT_OK=0
readonly OM_EXIT_ERROR=1
readonly OM_EXIT_USAGE=2
readonly OM_EXIT_INCOMPATIBLE=3
readonly OM_EXIT_CANCELLED=130

# Human-readable meaning of an exit code.
om::error::describe() {
    case "${1:-}" in
        "$OM_EXIT_OK")           printf 'completed' ;;
        "$OM_EXIT_ERROR")        printf 'failed with an error' ;;
        "$OM_EXIT_USAGE")        printf 'received invalid input' ;;
        "$OM_EXIT_INCOMPATIBLE") printf 'is not compatible with this environment' ;;
        "$OM_EXIT_CANCELLED")    printf 'was cancelled' ;;
        *)                       printf 'exited with unexpected code %s' "${1:-?}" ;;
    esac
}

# om::error::print <message...> — report an error on stderr and in the log.
om::error::print() {
    local message="$*"
    om::log::error "$message"
    printf '%s%s: error:%s %s\n' "${OM_C_ERROR:-}" "$(om::log::tag)" "${OM_C_RESET:-}" "$message" >&2
}

# om::error::die <exit_code> <message...> — report and terminate the process.
om::error::die() {
    local code="${1:-$OM_EXIT_ERROR}"
    shift || true
    om::error::print "$@"
    exit "$code"
}

# ERR trap handler: records unchecked failures for diagnostics (debug level).
om::error::on_err() {
    local rc="$1" line="$2" source_file="$3" command="$4"
    om::log::debug "unchecked failure (exit ${rc}) at ${source_file}:${line}: ${command}"
}

# Installs the diagnostic ERR trap. Requires `set -E` to reach functions.
om::error::install_trap() {
    # shellcheck disable=SC2154 # BASH_COMMAND is set by Bash at trap time.
    trap 'om::error::on_err "$?" "${LINENO}" "${BASH_SOURCE[0]:-?}" "${BASH_COMMAND}"' ERR
}
