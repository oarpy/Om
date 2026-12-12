#!/usr/bin/env bash
# modules/oms/tui/menu.sh — OmShell main menu.
# Requires: Bash >= 4.4, OM shared layer, OMS tui/status.sh, tui/components.sh.
#
# Public API:
#   oms::menu::run   loops until the user leaves; returns 0

[[ -n "${__OMS_TUI_MENU_LOADED:-}" ]] && return 0
__OMS_TUI_MENU_LOADED=1

# labels/enabled/hints are passed by name to om::nav::menu (namerefs).
# shellcheck disable=SC2034
oms::menu::run() {
    local choice back_label="Exit" back_hint="Leave OmShell"
    local -a actions=() labels=() enabled=() hints=() components=()

    if [[ "${OM_LAUNCHED_BY:-}" == "om" ]]; then
        back_label="Back to OM"
        back_hint="Return to the OM main menu"
    fi

    while true; do
        actions=(setup status environments)
        labels=("Install" "System status" "Environments")
        enabled=(1 1 1)
        hints=("Choose programs by category and install them all at once"
            "What is running and installed on this system" "Desktop environments OMS can manage")

        oms::registry::ids component components
        if (( ${#components[@]} > 0 )); then
            actions+=(components)
            labels+=("Components")
            enabled+=(1)
            hints+=("Other things OMS can manage")
        fi
        actions+=(ai)
        labels+=("AI")
        enabled+=(1)
        hints+=("AI agents, Engram, skills, agents and orchestrators")

        actions+=(back)
        labels+=("$back_label")
        enabled+=(1)
        hints+=("$back_hint")

        om::ui::screen_enter
        om::nav::menu choice "OMSHELL" "$(oms::status::subtitle)" labels enabled hints || break
        case "${actions[choice]}" in
            setup) oms::tui::setup ;;
            status) oms::status::show ;;
            environments) oms::tui::browse environment "ENVIRONMENTS" ;;
            components) oms::tui::browse component "COMPONENTS" ;;
            ai) oms::tui::ai ;;
            *) break ;;
        esac
        om::ui::input_closed && break
    done
    om::ui::screen_leave
    return 0
}
