#!/usr/bin/env bash
# core/config.sh — layered global configuration for OM Core.
# Requires: Bash >= 4.4, core/lib/shared.sh.
#
# Layers (later wins):
#   1. ${OM_ROOT}/config/defaults.conf            (required, ships with OM)
#   2. ${OM_SYSTEM_CONFIG_DIR:-/etc/om}/om.conf   (optional, system-wide)
#   3. ${XDG_CONFIG_HOME:-~/.config}/om/om.conf   (optional, per user)
#   4. Environment: OM_LOG_LEVEL, OM_LOG_FILE, OM_MODULE_PATHS, OM_COLOR,
#      OM_RELEASE_URL
#
# Files are parsed with om::kv::parse (never sourced). Only known keys are
# accepted; unknown keys or invalid values are ignored and reported as
# warnings, which the caller logs once logging is ready.
#
# Values may reference ${HOME}, ${OM_ROOT}, ${XDG_CONFIG_HOME} and
# ${XDG_DATA_HOME}, or start with `~/`. Nothing else is expanded.
#
# Public API:
#   om::config::load            returns 1 if the defaults are missing or invalid
#   om::config::get <key>
#   OM_CONFIG_WARNINGS          array of non-fatal problems found while loading

[[ -n "${__OM_CORE_CONFIG_LOADED:-}" ]] && return 0
__OM_CORE_CONFIG_LOADED=1

declare -gA OM_CONFIG=()
declare -ga OM_CONFIG_WARNINGS=()
declare -gra OM_CONFIG_KEYS=(log_level log_file module_paths color release_url)

om::config::is_known_key() {
    local key="$1" known
    for known in "${OM_CONFIG_KEYS[@]}"; do
        [[ "$key" == "$known" ]] && return 0
    done
    return 1
}

om::config::validate() {
    local key="$1" value="$2"
    case "$key" in
        log_level) om::validate::log_level "$value" ;;
        color) om::validate::color_mode "$value" ;;
        log_file) [[ -n "$value" && "$value" == /* ]] ;;
        module_paths) [[ -n "$value" ]] ;;
        release_url) om::fetch::valid_url "$value" && [[ "$value" != */ ]] ;;
        *) return 1 ;;
    esac
}

# Expands the small, fixed set of supported placeholders.
om::config::expand() {
    local value="$1"
    local data_home="${XDG_DATA_HOME:-${HOME}/.local/share}"
    local config_home="${XDG_CONFIG_HOME:-${HOME}/.config}"

    # shellcheck disable=SC2088 # literal "~/" prefix, expanded below
    if [[ "$value" == "~/"* ]]; then
        value="${HOME}/${value#"~/"}"
    fi
    value="${value//\$\{HOME\}/$HOME}"
    value="${value//\$\{OM_ROOT\}/${OM_ROOT:-}}"
    value="${value//\$\{XDG_DATA_HOME\}/$data_home}"
    value="${value//\$\{XDG_CONFIG_HOME\}/$config_home}"
    printf '%s' "$value"
}

# om::config::set <key> <raw_value> <origin> — validate and store one entry.
om::config::set() {
    local key="$1" value origin="$3"

    if ! om::config::is_known_key "$key"; then
        OM_CONFIG_WARNINGS+=("${origin}: unknown key '${key}' ignored")
        return 1
    fi

    value="$(om::config::expand "$2")"
    if ! om::config::validate "$key" "$value"; then
        OM_CONFIG_WARNINGS+=("${origin}: invalid value for '${key}' ignored")
        return 1
    fi

    OM_CONFIG["$key"]="$value"
}

# om::config::apply_file <file> — merge one optional configuration layer.
om::config::apply_file() {
    local file="$1" key error=""
    local -A entries=()

    if ! om::kv::parse "$file" entries error; then
        OM_CONFIG_WARNINGS+=("${file}: ${error}; file ignored")
        return 1
    fi
    for key in "${!entries[@]}"; do
        om::config::set "$key" "${entries[$key]}" "$file" || true
    done
    return 0
}

om::config::load() {
    local defaults="${OM_ROOT}/config/defaults.conf"
    local system_file="${OM_SYSTEM_CONFIG_DIR:-/etc/om}/om.conf"
    local user_file="${XDG_CONFIG_HOME:-${HOME}/.config}/om/om.conf"
    local key

    OM_CONFIG=()
    OM_CONFIG_WARNINGS=()

    if [[ ! -r "$defaults" ]] || ! om::config::apply_file "$defaults"; then
        OM_CONFIG_WARNINGS+=("default configuration missing or invalid: ${defaults}")
        return 1
    fi
    for key in "${OM_CONFIG_KEYS[@]}"; do
        if [[ -z "${OM_CONFIG[$key]:-}" ]]; then
            OM_CONFIG_WARNINGS+=("default configuration does not define '${key}'")
            return 1
        fi
    done

    local file
    for file in "$system_file" "$user_file"; do
        if [[ -e "$file" ]]; then
            om::config::apply_file "$file" || true
        fi
    done

    local -A env_overrides=(
        [log_level]="${OM_LOG_LEVEL:-}"
        [log_file]="${OM_LOG_FILE:-}"
        [module_paths]="${OM_MODULE_PATHS:-}"
        [color]="${OM_COLOR:-}"
        [release_url]="${OM_RELEASE_URL:-}"
    )
    for key in "${!env_overrides[@]}"; do
        if [[ -n "${env_overrides[$key]}" ]]; then
            om::config::set "$key" "${env_overrides[$key]}" "environment" || true
        fi
    done

    return 0
}

om::config::get() {
    printf '%s' "${OM_CONFIG[${1:-}]:-}"
}
