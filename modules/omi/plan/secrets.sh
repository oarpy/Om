#!/usr/bin/env bash
# modules/omi/plan/secrets.sh — in-memory secrets that never reach a file.
# Requires: Bash >= 4.4, OM shared layer.
#
# Passwords are hashed (SHA-512 crypt, `openssl passwd -6`) as soon as they
# are entered; the plain text is never stored, logged or written to the plan.
#
# Public API:
#   omi::secrets::hash_password <password> <result_var>   0 on success
#   omi::secrets::set <key> <value> / get <key> / has <key> / clear

[[ -n "${__OMI_SECRETS_LOADED:-}" ]] && return 0
__OMI_SECRETS_LOADED=1

declare -gA OMI_SECRETS=()

omi::secrets::hash_password() {
    local __hp_hash
    if ! om::validate::command_exists openssl; then
        om::log::error "secrets: openssl is required to hash passwords"
        return 1
    fi
    # printf is a builtin: the password never appears in a process list.
    __hp_hash="$(printf '%s' "$1" | openssl passwd -6 -stdin 2>/dev/null)" || return 1
    # shellcheck disable=SC2016 # literal SHA-512 crypt prefix
    [[ "$__hp_hash" == '$6$'* ]] || return 1
    printf -v "$2" '%s' "$__hp_hash"
}

omi::secrets::set() {
    OMI_SECRETS["$1"]="$2"
}

omi::secrets::get() {
    printf '%s' "${OMI_SECRETS[${1:-}]:-}"
}

omi::secrets::has() {
    [[ -n "${OMI_SECRETS[${1:-}]:-}" ]]
}

omi::secrets::clear() {
    OMI_SECRETS=()
}
