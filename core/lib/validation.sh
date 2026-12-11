#!/usr/bin/env bash
# core/lib/validation.sh — pure input validation predicates.
# Requires: Bash >= 4.4.
#
# Every function returns 0 when the value is valid and 1 otherwise. None of
# them print anything or have side effects.

[[ -n "${__OM_LIB_VALIDATION_LOADED:-}" ]] && return 0
__OM_LIB_VALIDATION_LOADED=1

# Module identifiers: lowercase, start with a letter, max 32 chars.
om::validate::module_id() {
    [[ "${1:-}" =~ ^[a-z][a-z0-9-]{0,31}$ ]]
}

# Strict MAJOR.MINOR.PATCH.
om::validate::semver() {
    [[ "${1:-}" =~ ^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$ ]]
}

om::validate::bool() {
    [[ "${1:-}" == "true" || "${1:-}" == "false" ]]
}

om::validate::positive_int() {
    [[ "${1:-}" =~ ^[1-9][0-9]*$ ]]
}

om::validate::log_level() {
    case "${1:-}" in
        debug | info | warn | error) return 0 ;;
        *) return 1 ;;
    esac
}

om::validate::color_mode() {
    case "${1:-}" in
        auto | always | never) return 0 ;;
        *) return 1 ;;
    esac
}

# Keys allowed in key=value files (also accepts os-release style keys).
om::validate::conf_key() {
    [[ "${1:-}" =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]]
}

# A path relative to its base directory that cannot escape it.
om::validate::relative_path() {
    local path="${1:-}"
    [[ -n "$path" && "$path" != /* ]] || return 1
    [[ "/${path}/" != *"/../"* ]] || return 1
    [[ "$path" =~ ^[A-Za-z0-9._/-]+$ ]]
}

# Like relative_path, but for existing file trees: any printable name is
# accepted (spaces included). Still relative, inside its base, one line,
# and without control characters.
om::validate::tree_path() {
    local path="${1:-}"
    [[ -n "$path" && "$path" != /* ]] || return 1
    [[ "/${path}/" != *"/../"* ]] || return 1
    [[ "$path" != *[[:cntrl:]]* ]]
}

om::validate::command_exists() {
    [[ -n "${1:-}" ]] && command -v -- "$1" >/dev/null 2>&1
}

# om::validate::version_ge <a> <b> — true when semver a >= b.
om::validate::version_ge() {
    local a="${1:-}" b="${2:-}"
    local -a va vb
    local i

    om::validate::semver "$a" && om::validate::semver "$b" || return 1

    IFS=. read -r -a va <<<"$a"
    IFS=. read -r -a vb <<<"$b"
    for i in 0 1 2; do
        if (( 10#${va[i]} > 10#${vb[i]} )); then
            return 0
        elif (( 10#${va[i]} < 10#${vb[i]} )); then
            return 1
        fi
    done
    return 0
}
