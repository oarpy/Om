#!/usr/bin/env bash
# core/lib/exec.sh — the single gateway for commands that CHANGE the system.
# Requires: Bash >= 4.4, core/lib/logging.sh, core/lib/validation.sh.
#
# Every mutating command (partitioning, package installation, writing system
# files...) must go through om::exec::run so that it is:
#   - logged, with secrets masked
#   - skipped in dry-run mode (printed as "[dry-run] <command>" instead)
#   - executed without a shell (no eval, arguments passed verbatim)
# Read-only probes (lsblk, findmnt...) are called directly: they must also run
# in dry-run mode so the simulation sees the real system.
#
# Public API:
#   om::exec::set_dry_run <true|false>
#   om::exec::is_dry_run
#   om::exec::run [options] -- <command> [args...]
#       --mask <text>       hide this text in logs/output (repeatable)
#       --stdin-var <name>  feed the variable's value on stdin, byte for byte
#                           (no newline is added; never logged)
#       --passthrough       let the command use the terminal instead of the log
#     Returns the command's exit code (0 in dry-run), or 2 on invalid usage.

[[ -n "${__OM_LIB_EXEC_LOADED:-}" ]] && return 0
__OM_LIB_EXEC_LOADED=1

__om_exec_dry_run=0

om::exec::set_dry_run() {
    case "${1:-}" in
        true | 1) __om_exec_dry_run=1 ;;
        false | 0) __om_exec_dry_run=0 ;;
        *) return 1 ;;
    esac
}

om::exec::is_dry_run() {
    [[ "$__om_exec_dry_run" == "1" ]]
}

# om::exec::format <masks_array_name> <command> [args...] — loggable command line.
om::exec::format() {
    local -n __ef_masks="$1"
    shift
    local line="" arg secret quoted

    for arg in "$@"; do
        printf -v quoted '%q' "$arg"
        line+="${line:+ }${quoted}"
    done
    for secret in "${__ef_masks[@]}"; do
        [[ -n "$secret" ]] || continue
        printf -v quoted '%q' "$secret"
        line="${line//"$quoted"/***}"
        line="${line//"$secret"/***}"
    done
    printf '%s' "$line"
}

om::exec::run() {
    local -a __ex_masks=()
    local __ex_stdin_var="" __ex_passthrough=0 __ex_display __ex_log __ex_rc

    while (( $# > 0 )); do
        case "$1" in
            --mask)
                (( $# >= 2 )) || { om::log::error "exec: --mask needs a value"; return 2; }
                __ex_masks+=("$2")
                shift 2
                ;;
            --stdin-var)
                if (( $# < 2 )) || ! om::validate::conf_key "$2"; then
                    om::log::error "exec: --stdin-var needs a variable name"
                    return 2
                fi
                __ex_stdin_var="$2"
                shift 2
                ;;
            --passthrough)
                __ex_passthrough=1
                shift
                ;;
            --)
                shift
                break
                ;;
            *)
                om::log::error "exec: unknown option '$1' (missing '--'?)"
                return 2
                ;;
        esac
    done

    if (( $# == 0 )); then
        om::log::error "exec: no command given"
        return 2
    fi

    __ex_display="$(om::exec::format __ex_masks "$@")"
    [[ -n "$__ex_stdin_var" ]] && __ex_display+=" <<< [stdin redacted]"

    if om::exec::is_dry_run; then
        om::log::info "dry-run: ${__ex_display}"
        printf '[dry-run] %s\n' "$__ex_display"
        return 0
    fi

    om::log::info "exec: ${__ex_display}"
    __ex_log="$(om::log::file)"
    [[ -n "$__ex_log" ]] || __ex_log="/dev/null"

    if [[ -n "$__ex_stdin_var" ]]; then
        if (( __ex_passthrough )); then
            "$@" < <(printf '%s' "${!__ex_stdin_var}")
        else
            "$@" < <(printf '%s' "${!__ex_stdin_var}") >>"$__ex_log" 2>&1
        fi
    elif (( __ex_passthrough )); then
        "$@"
    else
        "$@" >>"$__ex_log" 2>&1
    fi
    __ex_rc=$?

    if (( __ex_rc != 0 )); then
        om::log::error "exec failed (exit ${__ex_rc}): ${__ex_display}"
    fi
    return "$__ex_rc"
}
