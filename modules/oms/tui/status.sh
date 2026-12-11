#!/usr/bin/env bash
# modules/oms/tui/status.sh — system overview shown by OMS.
# Requires: Bash >= 4.4, OM shared layer, OMS settings/detect/registry files.
#
# Public API:
#   oms::status::lines <array_var>   the overview as text lines
#   oms::status::subtitle            mode banner for menus
#   oms::status::show                the overview as a dialog

[[ -n "${__OMS_TUI_STATUS_LOADED:-}" ]] && return 0
__OMS_TUI_STATUS_LOADED=1

oms::status::subtitle() {
    if om::exec::is_dry_run; then
        printf 'SIMULATION - nothing will be changed'
    else
        printf 'Select an option'
    fi
}

oms::status::lines() {
    local -n __sl_out="$1"
    local -A release=()
    local id running="" installed="" selected helper session
    local -a environments=()

    __sl_out=()
    om::sys::read_os_release release || release=()
    __sl_out+=("Distribution:        ${release[PRETTY_NAME]:-${release[NAME]:-unknown}}")

    helper="$(om::pkg::aur_helper)"
    __sl_out+=("Package manager:     $(om::pkg::backend || true)${helper:+ (AUR helper ${helper} detected, not used)}")

    session="$(oms::detect::session)"
    __sl_out+=("Session:             ${session:-none detected}${XDG_SESSION_TYPE:+ (${XDG_SESSION_TYPE})}")

    oms::registry::ids environment environments
    for id in "${environments[@]}"; do
        if oms::detect::is_running "$id"; then
            running="$(oms::registry::get "$id" name)"
        fi
        if oms::detect::is_installed "$id"; then
            installed+="${installed:+, }$(oms::registry::get "$id" name)"
        fi
    done
    __sl_out+=("Running environment: ${running:-not one OMS knows}")
    __sl_out+=("Installed:           ${installed:-none of the OMS environments}")

    selected="$(oms::settings::get environment)"
    if [[ -n "$selected" ]] && oms::registry::has "$selected"; then
        __sl_out+=("Managed by OMS:      $(oms::registry::get "$selected" name)")
    elif [[ -n "$selected" ]]; then
        __sl_out+=("Managed by OMS:      ${selected} (unknown environment)")
    else
        __sl_out+=("Managed by OMS:      none selected yet")
    fi

    local -a __sl_ai=()
    oms::ai::status_lines __sl_ai
    __sl_out+=("${__sl_ai[@]}")

    if om::sys::is_root; then
        __sl_out+=("" "Running as root: configuration would be written to root's home.")
    fi
    return 0
}

oms::status::show() {
    local -a lines=()
    oms::status::lines lines
    om::ui::message "System status" "${lines[@]}"
}
