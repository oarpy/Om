#!/usr/bin/env bash
# modules/oms/settings.sh — OMS user settings (configuration manager).
# Requires: Bash >= 4.4, OM shared layer, modules/oms/config.sh.
#
# Settings live in ~/.config/om/oms.conf as key=value, parsed safely and
# written atomically. Only known keys are kept:
#   environment   id of the environment the user chose to manage with OMS
#   ai_targets    AI agents OMS sets up: empty = every detected one, "none",
#                 or a comma-separated list of target ids
#   session_autostart
#                 true (default) | false: start the session of the environment
#                 you applied when you log in on tty1 (components/session.sh)
#   terminal      id of the terminal chosen in the setup wizard; oms-terminal
#                 opens it
#
# Public API:
#   oms::settings::load             returns 1 only when the file is unreadable
#   oms::settings::get <key>
#   oms::settings::set <key> <value>   validates; returns 1 when rejected
#   oms::settings::save
#   OMS_SETTINGS_WARNINGS

[[ -n "${__OMS_SETTINGS_LOADED:-}" ]] && return 0
__OMS_SETTINGS_LOADED=1

declare -gA OMS_SETTINGS=()
declare -ga OMS_SETTINGS_WARNINGS=()
oms::settings::_valid() {
    case "$1" in
        environment) [[ -z "$2" ]] || om::validate::module_id "$2" ;;
        ai_targets) [[ -z "$2" || "$2" =~ ^[a-z][a-z0-9-]*(,[a-z][a-z0-9-]*)*$ ]] ;;
        session_autostart) [[ "$2" == "true" || "$2" == "false" ]] ;;
        terminal) [[ -z "$2" || "$2" =~ ^[a-z][a-z0-9-]*$ ]] ;;
        *) return 1 ;;
    esac
}

oms::settings::get() {
    printf '%s' "${OMS_SETTINGS[${1:-}]:-}"
}

oms::settings::set() {
    if ! oms::settings::_valid "$1" "$2"; then
        return 1
    fi
    OMS_SETTINGS["$1"]="$2"
}

oms::settings::load() {
    local file key error=""
    local -A entries=()

    OMS_SETTINGS=()
    OMS_SETTINGS_WARNINGS=()
    file="$(oms::config::settings_file)"
    [[ -e "$file" ]] || return 0

    if ! om::kv::parse "$file" entries error; then
        OMS_SETTINGS_WARNINGS+=("${file}: ${error}; settings ignored")
        return 1
    fi
    for key in "${!entries[@]}"; do
        if ! oms::settings::set "$key" "${entries[$key]}"; then
            OMS_SETTINGS_WARNINGS+=("${file}: '${key}' ignored (unknown key or invalid value)")
        fi
    done
    return 0
}

oms::settings::save() {
    local file
    file="$(oms::config::settings_file)"
    if ! om::kv::write "$file" OMS_SETTINGS "OMS settings. Managed by OmShell; edit with care."; then
        om::log::error "settings: cannot write ${file}"
        return 1
    fi
    om::log::info "settings saved to ${file}"
}
