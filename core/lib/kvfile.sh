#!/usr/bin/env bash
# core/lib/kvfile.sh — safe parser for `key=value` files.
# Requires: Bash >= 4.4, core/lib/validation.sh.
#
# Used for configuration files, module.conf manifests and /etc/os-release.
# Files are NEVER sourced or evaluated: values are stored as literal strings.
#
# Format:
#   - one `key=value` per line; whitespace around key and value is trimmed
#   - blank lines and lines starting with `#` are ignored
#   - a value wrapped in matching double or single quotes is unwrapped
#   - `#` inside a value is literal (no trailing comments)
#   - keys must match ^[A-Za-z_][A-Za-z0-9_]*$
#   - a repeated key keeps the last value

[[ -n "${__OM_LIB_KVFILE_LOADED:-}" ]] && return 0
__OM_LIB_KVFILE_LOADED=1

# Prints its argument without leading or trailing whitespace.
om::kv::trim() {
    local value="${1:-}"
    value="${value#"${value%%[![:space:]]*}"}"
    value="${value%"${value##*[![:space:]]}"}"
    printf '%s' "$value"
}

# om::kv::parse <file> <assoc_array_name> [error_var_name]
#   Fills the associative array with the file's entries. On failure returns 1
#   and, if given, stores a description in the error variable. Entries parsed
#   before an invalid line are kept; callers should discard them on failure.
om::kv::parse() {
    local __kv_file="${1:-}"
    local -n __kv_out="$2"
    local __kv_errvar="${3:-}"
    local __kv_line __kv_key __kv_value __kv_err=""
    local -i __kv_n=0

    if [[ ! -f "$__kv_file" || ! -r "$__kv_file" ]]; then
        __kv_err="cannot read file: ${__kv_file}"
    else
        while IFS= read -r __kv_line || [[ -n "$__kv_line" ]]; do
            __kv_n+=1
            __kv_line="$(om::kv::trim "${__kv_line%$'\r'}")"

            [[ -z "$__kv_line" || "$__kv_line" == \#* ]] && continue

            if [[ "$__kv_line" != *=* ]]; then
                __kv_err="line ${__kv_n}: expected key=value"
                break
            fi

            __kv_key="$(om::kv::trim "${__kv_line%%=*}")"
            __kv_value="$(om::kv::trim "${__kv_line#*=}")"

            if ! om::validate::conf_key "$__kv_key"; then
                __kv_err="line ${__kv_n}: invalid key '${__kv_key}'"
                break
            fi

            if (( ${#__kv_value} >= 2 )); then
                if [[ "$__kv_value" == \"*\" || "$__kv_value" == \'*\' ]]; then
                    __kv_value="${__kv_value:1:${#__kv_value}-2}"
                fi
            fi

            __kv_out["$__kv_key"]="$__kv_value"
        done <"$__kv_file"
    fi

    if [[ -n "$__kv_err" ]]; then
        if [[ -n "$__kv_errvar" ]]; then
            printf -v "$__kv_errvar" '%s' "$__kv_err"
        fi
        return 1
    fi
    return 0
}
