#!/usr/bin/env bash
# core/lib/logging.sh — leveled, file-based logging shared by OM Core and modules.
# Requires: Bash >= 4.4.
#
# Log lines go to a file only, so they never corrupt the TUI. Set
# OM_LOG_CONSOLE=1 to mirror them to stderr while debugging.
#
# Public API:
#   om::log::init <file>        open (create) the log file; returns 1 if unusable
#   om::log::set_level <level>  debug | info | warn | error
#   om::log::set_tag <tag>      component name written on each line (default: om)
#   om::log::default_file       print the default per-user log file path
#   om::log::file / level / tag print the current value
#   om::log::debug|info|warn|error <message...>

[[ -n "${__OM_LIB_LOGGING_LOADED:-}" ]] && return 0
__OM_LIB_LOGGING_LOADED=1

# Internal state. Environment variables (OM_LOG_FILE, OM_LOG_LEVEL) are not
# read implicitly: callers pass them to om::log::init / om::log::set_level.
__om_log_file=""
__om_log_level="info"
__om_log_tag="om"

# Prints the numeric weight of a level name; returns 1 for unknown levels.
om::log::level_value() {
    case "${1:-}" in
        debug) printf '10' ;;
        info)  printf '20' ;;
        warn)  printf '30' ;;
        error) printf '40' ;;
        *)     return 1 ;;
    esac
}

om::log::default_file() {
    printf '%s/om/logs/om.log' "${XDG_DATA_HOME:-${HOME}/.local/share}"
}

om::log::file()  { printf '%s' "$__om_log_file"; }
om::log::level() { printf '%s' "$__om_log_level"; }
om::log::tag()   { printf '%s' "$__om_log_tag"; }

om::log::set_level() {
    local level="${1:-}"
    if ! om::log::level_value "$level" >/dev/null; then
        return 1
    fi
    __om_log_level="$level"
}

om::log::set_tag() {
    __om_log_tag="${1:-om}"
}

# Creates the log directory and file (owner-only permissions). On failure,
# file logging is disabled and 1 is returned; callers decide how to react.
om::log::init() {
    local file="${1:-}"
    local dir

    if [[ -z "$file" ]]; then
        __om_log_file=""
        return 1
    fi

    dir="$(dirname -- "$file")"
    if ! (umask 077 && mkdir -p -- "$dir" && touch -- "$file") 2>/dev/null \
        || [[ ! -w "$file" ]]; then
        __om_log_file=""
        return 1
    fi

    __om_log_file="$file"
    return 0
}

# om::log::write <level> <message...>
om::log::write() {
    local level="$1"
    shift
    local message="$*"
    local wanted current timestamp line

    wanted="$(om::log::level_value "$level")" || return 0
    current="$(om::log::level_value "$__om_log_level")" || current=20
    (( wanted >= current )) || return 0

    # One event per line: neutralize embedded newlines and carriage returns.
    message="${message//$'\n'/ }"
    message="${message//$'\r'/ }"

    printf -v timestamp '%(%Y-%m-%dT%H:%M:%S%z)T' -1
    printf -v line '%s [%s] [%s] %s' "$timestamp" "${level^^}" "$__om_log_tag" "$message"

    if [[ -n "$__om_log_file" ]]; then
        printf '%s\n' "$line" >>"$__om_log_file" 2>/dev/null || true
    fi
    if [[ "${OM_LOG_CONSOLE:-0}" == "1" ]]; then
        printf '%s\n' "$line" >&2
    fi
    return 0
}

om::log::debug() { om::log::write debug "$@"; }
om::log::info()  { om::log::write info "$@"; }
om::log::warn()  { om::log::write warn "$@"; }
om::log::error() { om::log::write error "$@"; }
