#!/usr/bin/env bash
# core/tui/main-menu.sh — OM's main menu, built from the module registry.
# Requires: Bash >= 4.4, core/lib/shared.sh, core/registry.sh, core/dispatcher.sh.
#
# The menu has no knowledge of specific modules: every registered module is
# listed (incompatible ones are shown disabled with their reason), followed by
# the Core actions "Update OM" and "Exit".
#
# Public API:
#   om::menu::run   loop until the user exits; always returns OM_EXIT_OK

[[ -n "${__OM_TUI_MAIN_MENU_LOADED:-}" ]] && return 0
__OM_TUI_MAIN_MENU_LOADED=1

readonly OM_MENU_TITLE="OM ECOSYSTEM"
readonly OM_MENU_SUBTITLE="Select an option"

# Reports how a module run ended, when there is something worth saying.
om::menu::report_exit() {
    local id="$1" rc="$2"
    local name
    name="$(om::registry::get "$id" name)"

    case "$rc" in
        "$OM_EXIT_OK" | "$OM_EXIT_CANCELLED") return 0 ;;
        "$OM_EXIT_INCOMPATIBLE")
            om::ui::message "${name}" "${name} $(om::error::describe "$rc")."
            ;;
        *)
            om::ui::error "${name} stopped" \
                "${name} $(om::error::describe "$rc") (exit code ${rc})." \
                "" \
                "OM is still running. Details were written to the log:" \
                "$(om::log::file)"
            ;;
    esac
}

om::menu::update_om() {
    om::log::info "update requested (not available yet)"
    om::ui::message "Update OM" \
        "Updating OM is not available yet." \
        "It will be provided by the release and update system (roadmap phase 6)." \
        "" \
        "Installed version: ${OM_VERSION}"
}

om::menu::run() {
    local id choice rc
    local -a ids=() labels=() enabled=() hints=()
    local -i action_update action_exit

    while true; do
        mapfile -t ids < <(om::registry::ids)
        labels=()
        enabled=()
        hints=()
        for id in "${ids[@]}"; do
            labels+=("$(om::registry::get "$id" name)")
            if [[ "$(om::registry::get "$id" status)" == "available" ]]; then
                enabled+=(1)
                hints+=("$(om::registry::get "$id" description)")
            else
                enabled+=(0)
                hints+=("$(om::registry::get "$id" reason)")
            fi
        done

        action_update=${#labels[@]}
        labels+=("Update OM")
        enabled+=(1)
        hints+=("Check for a newer version of OM")

        action_exit=${#labels[@]}
        labels+=("Exit")
        enabled+=(1)
        hints+=("Leave OM")

        om::ui::screen_enter
        if ! om::nav::menu choice "$OM_MENU_TITLE" "$OM_MENU_SUBTITLE" labels enabled hints; then
            break
        fi

        if (( choice == action_exit )); then
            break
        elif (( choice == action_update )); then
            om::menu::update_om
            continue
        fi

        id="${ids[choice]}"
        om::ui::screen_leave
        om::dispatcher::run "$id"
        rc=$?
        om::ui::screen_enter
        om::menu::report_exit "$id" "$rc"
    done

    om::ui::screen_leave
    om::log::info "main menu closed"
    return "$OM_EXIT_OK"
}
