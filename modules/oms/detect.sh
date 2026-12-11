#!/usr/bin/env bash
# modules/oms/detect.sh — what is running and installed on this system.
# Requires: Bash >= 4.4, OM shared layer, modules/oms/components/registry.sh.
#
# Detection is read-only. The running session comes from XDG_CURRENT_DESKTOP
# (entries separated by ':'); each environment declares the session names it
# answers to and the package that means "installed".
#
# Public API:
#   oms::detect::session              raw session name(s), or nothing
#   oms::detect::is_running <id>
#   oms::detect::is_installed <id>
#   oms::detect::running_environment  id of the running environment, if known

[[ -n "${__OMS_DETECT_LOADED:-}" ]] && return 0
__OMS_DETECT_LOADED=1

oms::detect::session() {
    printf '%s' "${XDG_CURRENT_DESKTOP:-}"
}

oms::detect::is_running() {
    local id="$1" name current
    local -a sessions=() names=()

    IFS=: read -r -a sessions <<<"$(oms::detect::session)"
    IFS=', ' read -r -a names <<<"$(oms::registry::get "$id" session)"
    for current in "${sessions[@]}"; do
        for name in "${names[@]}"; do
            [[ -n "$name" && "${current,,}" == "${name,,}" ]] && return 0
        done
    done
    return 1
}

oms::detect::is_installed() {
    local package
    package="$(oms::registry::get "$1" detect_package)"
    [[ -n "$package" ]] && om::pkg::is_installed "$package"
}

oms::detect::running_environment() {
    local id
    for id in "${OMS_COMPONENT_IDS[@]}"; do
        [[ "$(oms::registry::get "$id" type)" == "environment" ]] || continue
        if oms::detect::is_running "$id"; then
            printf '%s' "$id"
            return 0
        fi
    done
    return 1
}
