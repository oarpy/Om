#!/usr/bin/env bash
# core/tui/select.sh — scrollable list with type-to-filter, for long lists
# (time zones, keymaps, locales...).
# Requires: Bash >= 4.4, core/tui/components.sh, core/tui/navigation.sh.
#
# Public API:
#   om::ui::select <result_var> <title> <subtitle> <items_array_name> [current]
#       Stores the chosen ITEM (not its index) and returns 0; returns 1 when
#       cancelled or input ends. Filtering is a case-insensitive substring
#       match. With [current], the cursor starts on it (interactive) and an
#       empty answer keeps it (plain).
#
# Interactive: type to filter, Up/Down/PgUp/PgDn to move, Enter to choose,
#   Backspace to edit the filter, Esc to clear the filter (or cancel).
# Plain: shows up to OM_UI_PLAIN_LIST_MAX matches (default 20); answer with a
#   number to choose, text to filter, an empty line to clear the filter (or,
#   with no filter, keep [current]), q to cancel.

[[ -n "${__OM_TUI_SELECT_LOADED:-}" ]] && return 0
__OM_TUI_SELECT_LOADED=1

readonly OM_SELECT_FOOTER="Type to filter   Up/Down/PgUp/PgDn: move   Enter: select   Esc: clear/back"

# om::ui::_select_filter <items> <matches_out> <filter>
om::ui::_select_filter() {
    local -n __sl_items="$1"
    local -n __sl_out="$2"
    local filter="${3,,}" i

    __sl_out=()
    for i in "${!__sl_items[@]}"; do
        if [[ -z "$filter" || "${__sl_items[i],,}" == *"$filter"* ]]; then
            __sl_out+=("$i")
        fi
    done
}

om::ui::select() {
    local __se_result="$1" __se_title="$2" __se_subtitle="$3" __se_items_ref="$4"
    local __se_current="${5:-}"
    local -n __se_items="$4"

    (( ${#__se_items[@]} > 0 )) || return 1

    if om::ui::is_interactive; then
        om::ui::_select_interactive "$__se_result" "$__se_title" "$__se_subtitle" "$__se_items_ref" "$__se_current"
    else
        om::ui::_select_plain "$__se_result" "$__se_title" "$__se_subtitle" "$__se_items_ref" "$__se_current"
    fi
}

om::ui::_select_interactive() {
    local __si_result="$1" title="$2" subtitle="$3" items_ref="$4" current="${5:-}"
    local -n __si_items="$4"
    local filter="" key frame rows cols
    local -a matches=()
    local -i cursor=0 offset=0 visible total k

    om::ui::_select_filter "$items_ref" matches "$filter"
    if [[ -n "$current" ]]; then
        for k in "${!matches[@]}"; do
            if [[ "${__si_items[matches[k]]}" == "$current" ]]; then
                cursor=$k
                break
            fi
        done
    fi
    while true; do
        om::ui::size rows cols
        : "$cols"
        visible=$(( rows - 12 ))
        (( visible < 3 )) && visible=3
        total=${#matches[@]}

        (( cursor >= total )) && cursor=$(( total - 1 ))
        (( cursor < 0 )) && cursor=0
        (( cursor < offset )) && offset=$cursor
        (( cursor >= offset + visible )) && offset=$(( cursor - visible + 1 ))

        frame="$(om::ui::select_frame "$title" "$subtitle" "$filter" "$items_ref" matches \
            "$cursor" "$offset" "$visible" "$OM_SELECT_FOOTER")"
        om::ui::clear
        printf '%s' "$frame"

        om::nav::read_text_key key || return 1
        case "$key" in
            up) (( cursor > 0 )) && cursor=$(( cursor - 1 )) ;;
            down) (( cursor < total - 1 )) && cursor=$(( cursor + 1 )) ;;
            pgup) cursor=$(( cursor - visible )) ;;
            pgdown)
                cursor=$(( cursor + visible ))
                (( cursor > total - 1 )) && cursor=$(( total - 1 ))
                ;;
            enter)
                if (( total > 0 )); then
                    printf -v "$__si_result" '%s' "${__si_items[matches[cursor]]}"
                    return 0
                fi
                ;;
            back)
                [[ -n "$filter" ]] || return 1
                filter=""
                om::ui::_select_filter "$items_ref" matches "$filter"
                cursor=0
                ;;
            backspace)
                filter="${filter%?}"
                om::ui::_select_filter "$items_ref" matches "$filter"
                cursor=0
                ;;
            char:*)
                filter+="${key#char:}"
                om::ui::_select_filter "$items_ref" matches "$filter"
                cursor=0
                ;;
            *) ;;
        esac
    done
}

om::ui::_select_plain() {
    local __sp_result="$1" title="$2" subtitle="$3" items_ref="$4" current="${5:-}"
    local -n __sp_items="$4"
    local -i max="${OM_UI_PLAIN_LIST_MAX:-20}" shown k
    local filter="" answer
    local -a matches=()

    while true; do
        om::ui::_select_filter "$items_ref" matches "$filter"
        shown=${#matches[@]}
        (( shown > max )) && shown=$max

        printf '\n%s== %s ==%s\n' "$OM_C_TITLE" "$title" "$OM_C_RESET"
        [[ -n "$subtitle" ]] && printf '%s\n' "$subtitle"
        [[ -n "$filter" ]] && printf 'Filter: %s\n' "$filter"
        printf '\n'
        if (( ${#matches[@]} == 0 )); then
            printf '%sNo matches for "%s".%s\n' "$OM_C_WARN" "$filter" "$OM_C_RESET"
        fi
        for (( k = 0; k < shown; k++ )); do
            printf '  %d) %s\n' "$(( k + 1 ))" "${__sp_items[matches[k]]}"
        done
        if (( ${#matches[@]} > shown )); then
            printf '  ... %d more; type text to narrow the list\n' "$(( ${#matches[@]} - shown ))"
        fi

        if [[ -z "$filter" && -n "$current" ]]; then
            printf 'Number to select, text to filter, empty to keep %s, q to go back: ' "$current"
        else
            printf 'Number to select, text to filter, empty to clear, q to go back: '
        fi
        if ! om::ui::read_line answer; then
            printf '\n'
            return 1
        fi
        answer="$(om::kv::trim "$answer")"

        if [[ "$answer" == "q" || "$answer" == "Q" ]]; then
            return 1
        elif [[ -z "$answer" && -z "$filter" && -n "$current" ]]; then
            printf -v "$__sp_result" '%s' "$current"
            return 0
        elif om::validate::positive_int "$answer" && (( answer <= shown )); then
            printf -v "$__sp_result" '%s' "${__sp_items[matches[answer - 1]]}"
            return 0
        elif om::validate::positive_int "$answer"; then
            printf '%sInvalid selection: %s.%s\n' "$OM_C_WARN" "$answer" "$OM_C_RESET"
        else
            filter="$answer"
        fi
    done
}
