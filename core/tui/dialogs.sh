#!/usr/bin/env bash
# core/tui/dialogs.sh — informational, error and confirmation dialogs.
# Requires: Bash >= 4.4, core/tui/components.sh, core/tui/navigation.sh,
#           core/tui/forms.sh.
#
# Public API:
#   om::ui::message <title> <line...>   informational dialog
#   om::ui::error   <title> <line...>   error dialog
#   om::ui::confirm <title> <line...>   yes/no question; 0 = yes. Default is NO.
#   om::ui::confirm_typed <title> <expected> <line...>
#       For destructive operations: returns 0 only if the user types exactly
#       <expected>. A single attempt; any mismatch cancels.
# In interactive mode message/error wait for a key; in plain mode they print
# and return immediately so scripted input is never consumed by accident.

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

om::ui::confirm() {
    local title="$1"
    shift
    local frame key answer line

    if om::ui::is_interactive; then
        frame="$(om::ui::dialog_frame info "$title" "y: yes   n / Enter / Esc: no" "$@")"
        om::ui::clear
        printf '%s' "$frame"
        while om::nav::read_text_key key; do
            case "$key" in
                char:y | char:Y) return 0 ;;
                char:n | char:N | enter | back) return 1 ;;
                *) ;;
            esac
        done
        return 1
    fi

    printf '\n%s[%s]%s\n' "$OM_C_TITLE" "$title" "$OM_C_RESET"
    for line in "$@"; do
        printf '  %s\n' "$line"
    done
    printf 'Continue? [y/N]: '
    if ! om::ui::read_line answer; then
        printf '\n'
        return 1
    fi
    answer="$(om::kv::trim "${answer,,}")"
    [[ "$answer" == "y" || "$answer" == "yes" ]]
}

om::ui::confirm_typed() {
    local __ct_title="$1" __ct_expected="$2"
    shift 2
    local __ct_value=""
    local -a __ct_prompt=("$@" "" "Type '${__ct_expected}' to confirm (Esc or empty input cancels)")

    if [[ -z "$__ct_expected" ]]; then
        om::log::error "ui: confirm_typed needs a non-empty expected text"
        return 2
    fi

    om::ui::read_value __ct_value "$__ct_title" __ct_prompt "" "" "" 0 1 || return 1
    if [[ "$__ct_value" == "$__ct_expected" ]]; then
        return 0
    fi
    om::ui::message "$__ct_title" "The text did not match. Nothing was changed."
    return 1
}
