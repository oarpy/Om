#!/usr/bin/env bash
# core/tui/choice.sh — pick one or several items from a list: a page of a
# wizard (Calamares-style), with check boxes or radio buttons.
# Requires: Bash >= 4.4, core/tui/components.sh, core/tui/navigation.sh.
#
# Public API:
#   om::ui::choose <result_array> <title> <subtitle> <mode> <ids> <labels> <hints> <selected> <locked>
#       <mode>      single (radio: at most one) or multi (check boxes)
#       <ids>, <labels>, <hints>   names of parallel arrays, one entry per row
#       <selected>  name of an array of ids that start chosen
#       <locked>    name of an array of ids that stay chosen and cannot be
#                   toggled (for example what is already installed)
#       <result_array>  receives the ids that are chosen when the user goes on
#   Returns 0 to go NEXT, 1 to go BACK (or when input ends).
#
# The caller owns the flow between pages. Interactive keys: Up/Down or j/k and
# PgUp/PgDn move; Space toggles (in single mode it chooses, and again unchooses);
# Enter or Right goes next; Esc, Left or q goes back. Plain mode (no terminal):
# numbered rows; numbers (separated by spaces or commas) toggle, an empty line
# goes next, q goes back.

[[ -n "${__OM_TUI_CHOICE_LOADED:-}" ]] && return 0
__OM_TUI_CHOICE_LOADED=1

readonly OM_CHOICE_FOOTER="Up/Down: move   Space: choose   Enter/Right: next   Esc/Left: back"

# Keys: up down pgup pgdown space enter right back eof other
om::ui::_choice_key() {
    local -n __ck_out="$1"
    local __ck_key="" __ck_rest="" __ck_tail=""

    if ! IFS= read -rsn1 __ck_key; then
        om::ui::mark_input_closed
        __ck_out="eof"
        return 1
    fi
    case "$__ck_key" in
        $'\e')
            IFS= read -rsn2 -t 0.05 __ck_rest || true
            case "$__ck_rest" in
                "[A" | "OA") __ck_out="up" ;;
                "[B" | "OB") __ck_out="down" ;;
                "[C" | "OC") __ck_out="right" ;;
                "[D" | "OD") __ck_out="back" ;;
                "[5" | "[6")
                    IFS= read -rsn1 -t 0.05 __ck_tail || true # trailing '~'
                    [[ "$__ck_rest" == "[5" ]] && __ck_out="pgup" || __ck_out="pgdown"
                    ;;
                "") __ck_out="back" ;;
                *) __ck_out="other" ;;
            esac
            ;;
        "" | $'\n' | $'\r') __ck_out="enter" ;;
        " ") __ck_out="space" ;;
        k | K) __ck_out="up" ;;
        j | J) __ck_out="down" ;;
        q | Q) __ck_out="back" ;;
        *) __ck_out="other" ;;
    esac
    return 0
}

# om::ui::_choice_toggle <mode> <index> — flips one row in __ch_chosen.
# Uses the caller's __ch_chosen, __ch_ids and __ch_locked_set (see om::ui::choose).
om::ui::_choice_toggle() {
    local mode="$1" index="$2" id other

    id="${__ch_ids[index]}"
    [[ -z "${__ch_locked_set[$id]:-}" ]] || return 0
    if [[ -n "${__ch_chosen[$id]:-}" ]]; then
        unset "__ch_chosen[$id]"
        return 0
    fi
    if [[ "$mode" == "single" ]]; then
        for other in "${!__ch_chosen[@]}"; do
            [[ -n "${__ch_locked_set[$other]:-}" ]] || unset "__ch_chosen[$other]"
        done
    fi
    __ch_chosen["$id"]=1
}

# om::ui::_choice_frame <title> <subtitle> <mode> <cursor> <first> <visible>
om::ui::_choice_frame() {
    local title="$1" subtitle="$2" mode="$3" cursor="$4" first="$5" visible="$6"
    local rows cols width margin i label style mark hint="" last
    local -i longest=0

    om::ui::size rows cols
    for i in "${!__ch_ids[@]}"; do
        label="${__ch_labels[i]}"
        (( ${#label} > longest )) && longest=${#label}
    done
    width=$(( longest + 12 ))
    (( width < 44 )) && width=44
    (( width > cols - 2 )) && width=$(( cols - 2 ))
    margin=$(( (cols - width) / 2 ))
    (( margin < 0 )) && margin=0

    printf '\n\n'
    om::ui::centered "$cols" "$OM_C_TITLE" "$title"
    printf '\n'
    om::ui::box_edge top "$margin" "$width"
    om::ui::box_row "$margin" "$width" "" ""
    last=$(( first + visible ))
    (( last > ${#__ch_ids[@]} )) && last=${#__ch_ids[@]}
    for (( i = first; i < last; i++ )); do
        if [[ "$mode" == "single" ]]; then
            [[ -n "${__ch_chosen[${__ch_ids[i]}]:-}" ]] && mark="(o)" || mark="( )"
        else
            [[ -n "${__ch_chosen[${__ch_ids[i]}]:-}" ]] && mark="[x]" || mark="[ ]"
        fi
        label="${mark} ${__ch_labels[i]}"
        if [[ -n "${__ch_locked_set[${__ch_ids[i]}]:-}" ]]; then
            style="$OM_C_DIM"
        else
            style=""
        fi
        if (( i == cursor )); then
            style="$OM_C_SELECTED"
            label="${OM_G_POINTER} ${label}"
            hint="${__ch_hints[i]:-}"
        else
            label="  ${label}"
        fi
        om::ui::box_row "$margin" "$width" "$style" "$label"
    done
    om::ui::box_row "$margin" "$width" "" ""
    om::ui::box_edge bottom "$margin" "$width"
    printf '\n'
    om::ui::centered "$cols" "$OM_C_BOLD" "$subtitle"
    printf '\n'
    om::ui::centered "$cols" "$OM_C_MUTED" "$hint"
    printf '\n'
    om::ui::centered "$cols" "$OM_C_MUTED" "$OM_CHOICE_FOOTER"
}

om::ui::_choice_interactive() {
    local title="$1" subtitle="$2" mode="$3" rows cols key frame
    local -i cursor=0 first=0 visible count=${#__ch_ids[@]}

    while true; do
        om::ui::size rows cols
        visible=$(( rows - 14 ))
        (( visible < 3 )) && visible=3
        (( cursor < first )) && first=$cursor
        (( cursor >= first + visible )) && first=$(( cursor - visible + 1 ))

        frame="$(om::ui::_choice_frame "$title" "$subtitle" "$mode" "$cursor" "$first" "$visible")"
        om::ui::clear
        printf '%s' "$frame"
        om::ui::_choice_key key || return 1
        case "$key" in
            up) cursor=$(( (cursor + count - 1) % count )) ;;
            down) cursor=$(( (cursor + 1) % count )) ;;
            pgup) cursor=$(( cursor - visible < 0 ? 0 : cursor - visible )) ;;
            pgdown) cursor=$(( cursor + visible >= count ? count - 1 : cursor + visible )) ;;
            space) om::ui::_choice_toggle "$mode" "$cursor" ;;
            enter | right) return 0 ;;
            back) return 1 ;;
            *) ;;
        esac
    done
}

om::ui::_choice_plain() {
    local title="$1" subtitle="$2" mode="$3" answer token mark i
    local -i count=${#__ch_ids[@]}

    while true; do
        printf '\n%s== %s ==%s\n' "$OM_C_TITLE" "$title" "$OM_C_RESET"
        [[ -n "$subtitle" ]] && printf '%s\n' "$subtitle"
        printf '\n'
        for (( i = 0; i < count; i++ )); do
            if [[ "$mode" == "single" ]]; then
                [[ -n "${__ch_chosen[${__ch_ids[i]}]:-}" ]] && mark="(o)" || mark="( )"
            else
                [[ -n "${__ch_chosen[${__ch_ids[i]}]:-}" ]] && mark="[x]" || mark="[ ]"
            fi
            printf '  %d) %s %s' "$(( i + 1 ))" "$mark" "${__ch_labels[i]}"
            [[ -n "${__ch_locked_set[${__ch_ids[i]}]:-}" ]] && printf ' (locked)'
            [[ -n "${__ch_hints[i]:-}" ]] && printf ' %s- %s%s' "$OM_C_MUTED" "${__ch_hints[i]}" "$OM_C_RESET"
            printf '\n'
        done
        printf 'Numbers to choose, Enter for next, q to go back: '
        if ! om::ui::read_line answer; then
            printf '\n'
            return 1
        fi
        answer="$(om::kv::trim "$answer")"
        case "$answer" in
            "") return 0 ;;
            q | Q | back) return 1 ;;
        esac
        answer="${answer//,/ }"
        local valid=1
        for token in $answer; do
            if ! om::validate::positive_int "$token" || (( token > count )); then
                printf '%sInvalid selection: %s. Enter numbers between 1 and %d.%s\n' "$OM_C_WARN" "$token" "$count" "$OM_C_RESET"
                valid=0
                break
            fi
        done
        (( valid )) || continue
        for token in $answer; do
            om::ui::_choice_toggle "$mode" "$(( token - 1 ))"
        done
    done
}

om::ui::choose() {
    local -n __ch_result="$1"
    local title="$2" subtitle="$3" mode="$4"
    local -n __ch_ids="$5"
    local -n __ch_labels="$6"
    local -n __ch_hints="$7"
    local -n __ch_selected_in="$8"
    local -n __ch_locked_in="$9"
    local -A __ch_chosen=() __ch_locked_set=()
    local id rc

    if [[ "$mode" != "single" && "$mode" != "multi" ]]; then
        om::log::error "choose: unknown mode '${mode}'"
        return 2
    fi
    (( ${#__ch_ids[@]} > 0 )) || return 1

    for id in "${__ch_selected_in[@]}"; do
        __ch_chosen["$id"]=1
    done
    for id in "${__ch_locked_in[@]}"; do
        __ch_chosen["$id"]=1
        __ch_locked_set["$id"]=1
    done

    if om::ui::is_interactive; then
        om::ui::_choice_interactive "$title" "$subtitle" "$mode"
    else
        om::ui::_choice_plain "$title" "$subtitle" "$mode"
    fi
    rc=$?
    (( rc == 0 )) || return "$rc"

    __ch_result=()
    for id in "${__ch_ids[@]}"; do
        [[ -z "${__ch_chosen[$id]:-}" ]] || __ch_result+=("$id")
    done
    return 0
}
