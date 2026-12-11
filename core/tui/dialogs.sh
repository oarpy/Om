#!/usr/bin/env bash
# core/tui/dialogs.sh — informational and error dialogs.
# Requires: Bash >= 4.4, core/tui/components.sh, core/tui/navigation.sh.
#
# Public API:
#   om::ui::message <title> <line...>   informational dialog
#   om::ui::error   <title> <line...>   error dialog
# In interactive mode the dialog waits for a key; in plain mode it prints and
# returns immediately so scripted input is never consumed by accident.

[[ -n "${__OM_TUI_DIALOGS_LOADED:-}" ]] && return 0
__OM_TUI_DIALOGS_LOADED=1

om::ui::_dialog() {
    local kind="$1" title="$2"
    shift 2
    local frame line style=""
    # shellcheck disable=SC2034 # any key closes the dialog; its value is unused
    local key

    if om::ui::is_interactive; then
        frame="$(om::ui::dialog_frame "$kind" "$title" "Press any key to continue" "$@")"
        om::ui::clear
        printf '%s' "$frame"
        om::nav::read_key key || true
        return 0
    fi

    [[ "$kind" == "error" ]] && style="$OM_C_ERROR"
    printf '\n%s[%s]%s\n' "${style:-$OM_C_TITLE}" "$title" "$OM_C_RESET"
    for line in "$@"; do
        printf '  %s\n' "$line"
    done
}

om::ui::message() {
    om::ui::_dialog info "$@"
}

om::ui::error() {
    om::ui::_dialog error "$@"
}
