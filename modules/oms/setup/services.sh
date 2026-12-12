#!/usr/bin/env bash
# modules/oms/setup/services.sh — systemd units and the login manager.
# Requires: Bash >= 4.4, OM shared layer, modules/oms/config.sh.
#
# A component lists units in services.list; they are enabled, not started
# (the session that is running keeps running). A component can also be THE
# login manager (login_manager=<unit> in component.conf): the one that is
# enabled now is disabled first, not removed, so a later run can bring it back.
#
# "A login manager is in charge" when one was chosen in this run or one is
# already enabled (the display-manager.service link). OMS then does not start
# the session from tty1 (components/session.sh): the two would fight.
#
# Test hook: OMS_SYSTEM_ROOT, a prefix for the paths it reads.
#
# Public API:
#   oms::services::current_login_manager   prints the enabled unit, if any
#   oms::services::in_charge               0 when a login manager is in charge
#   oms::services::stage                   enables OMS_INSPECT_SERVICES and the
#                                          login manager; 1 on failure

[[ -n "${__OMS_SERVICES_LOADED:-}" ]] && return 0
__OMS_SERVICES_LOADED=1

declare -ga OMS_INSPECT_SERVICES=()
OMS_INSPECT_LOGIN_MANAGER=""

oms::services::valid_unit() {
    [[ "${1:-}" =~ ^[A-Za-z0-9][A-Za-z0-9@._-]*\.(service|socket|timer)$ ]]
}

oms::services::current_login_manager() {
    local link target

    link="${OMS_SYSTEM_ROOT:-}/etc/systemd/system/display-manager.service"
    [[ -L "$link" ]] || return 0
    target="$(readlink -- "$link")" || return 0
    basename -- "$target"
}

oms::services::in_charge() {
    [[ -n "$OMS_INSPECT_LOGIN_MANAGER" || -n "$(oms::services::current_login_manager)" ]]
}

oms::services::_systemctl() {
    local -a prefix=()

    om::sys::is_root || prefix=(sudo)
    om::exec::run --passthrough -- "${prefix[@]}" systemctl "$@"
}

oms::services::stage() {
    local unit current
    local -a units=("${OMS_INSPECT_SERVICES[@]}")

    if [[ -n "$OMS_INSPECT_LOGIN_MANAGER" ]]; then
        current="$(oms::services::current_login_manager)"
        if [[ -n "$current" && "$current" != "$OMS_INSPECT_LOGIN_MANAGER" ]]; then
            oms::services::_systemctl disable "$current" || {
                OMS_APPLY_LOG+=("Could not disable the current login manager (${current})")
                return 1
            }
            OMS_APPLY_LOG+=("Login manager ${current} disabled (not removed)")
        fi
        units+=("$OMS_INSPECT_LOGIN_MANAGER")
    fi

    for unit in "${units[@]}"; do
        if ! oms::services::valid_unit "$unit"; then
            om::log::error "services: refusing invalid unit '${unit}'"
            OMS_APPLY_LOG+=("Invalid service name: ${unit}")
            return 1
        fi
        if ! oms::services::_systemctl enable "$unit"; then
            OMS_APPLY_LOG+=("Could not enable ${unit}")
            return 1
        fi
        OMS_APPLY_LOG+=("Service enabled: ${unit}")
    done
}
