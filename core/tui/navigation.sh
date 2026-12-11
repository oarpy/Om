#!/usr/bin/env bash
# core/tui/navigation.sh — keyboard input and the generic selection menu.
# Requires: Bash >= 4.4, core/tui/components.sh.
#
# Public API:
#   om::nav::read_key <var>   normalized key: up down enter back quit digit:N eof other
#   om::nav::read_text_key <var>  keys for text entry (letters are characters)
#   om::nav::menu <result_var> <title> <subtitle> <labels> <enabled> <hints>
#       Shows a menu (interactive or plain). On selection stores the 0-based
#       index in result_var and returns 0; returns 1 when the user quits/backs
#       out or input ends.

[[ -n "${__OM_TUI_NAVIGATION_LOADED:-}" ]] && return 0
__OM_TUI_NAVIGATION_LOADED=1

readonly OM_NAV_FOOTER="Up/Down or j/k: move   Enter: select   1-9: jump   q/Esc: back"

om::nav::read_key() {
    # Locals are prefixed so the nameref never shadows the caller's variable.
    local -n __rk_out="$1"
    local __rk_key="" __rk_rest=""

    if ! IFS= read -rsn1 __rk_key; then
        om::ui::mark_input_closed
        __rk_out="eof"
        return 1
    fi

    case "$__rk_key" in
        $'\e')
            IFS= read -rsn2 -t 0.05 __rk_rest || true
            case "$__rk_rest" in
                "[A" | "OA") __rk_out="up" ;;
                "[B" | "OB") __rk_out="down" ;;
                "") __rk_out="back" ;;
                *) __rk_out="other" ;;
            esac
            ;;
        "" | $'\n' | $'\r') __rk_out="enter" ;;
        k | K) __rk_out="up" ;;
        j | J) __rk_out="down" ;;
        q | Q) __rk_out="quit" ;;
        [1-9]) __rk_out="digit:${__rk_key}" ;;
        *) __rk_out="other" ;;
    esac
    return 0
}

# om::nav::read_text_key <var> — keys for text entry and filtering:
#   up down pgup pgdown enter back backspace char:<c> other eof
# Letters are returned as characters (no j/k/q shortcuts here).
om::nav::read_text_key() {
    local -n __rt_out="$1"
    local __rt_key="" __rt_rest="" __rt_tail=""

    if ! IFS= read -rsn1 __rt_key; then
        om::ui::mark_input_closed
        __rt_out="eof"
        return 1
    fi

    case "$__rt_key" in
        $'\e')
            IFS= read -rsn2 -t 0.05 __rt_rest || true
            case "$__rt_rest" in
                "[A" | "OA") __rt_out="up" ;;
                "[B" | "OB") __rt_out="down" ;;
                "[5" | "[6")
                    IFS= read -rsn1 -t 0.05 __rt_tail || true # trailing '~'
                    if [[ "$__rt_rest" == "[5" ]]; then
                        __rt_out="pgup"
                    else
                        __rt_out="pgdown"
                    fi
                    ;;
                "") __rt_out="back" ;;
                *) __rt_out="other" ;;
            esac
            ;;
        "" | $'\n' | $'\r') __rt_out="enter" ;;
        $'\x7f' | $'\b') __rt_out="backspace" ;;
        [[:print:]]) __rt_out="char:${__rt_key}" ;;
        *) __rt_out="other" ;;
    esac
    return 0
}

# om::nav::step <enabled_array> <current> <direction:+1|-1> — next enabled index.
om::nav::step() {
    local -n __st_enabled="$1"
    local current="$2" direction="$3"
    local -i count=${#__st_enabled[@]} i next

    for (( i = 1; i <= count; i++ )); do
        next=$(( (current + direction * i + count * 2) % count ))
        if [[ "${__st_enabled[next]}" == "1" ]]; then
            printf '%d' "$next"
            return 0
        fi
    done
    printf '%d' "$current"
}

om::nav::menu() {
    local __nm_result="$1"
    local title="$2" subtitle="$3" labels_ref="$4" enabled_ref="$5" hints_ref="$6"
    local -n __nm_labels="$labels_ref"
    local -n __nm_enabled="$enabled_ref"
    local -i count=${#__nm_labels[@]}

    (( count > 0 )) || return 1

    if om::ui::is_interactive; then
        om::nav::_menu_interactive "$__nm_result" "$title" "$subtitle" \
            "$labels_ref" "$enabled_ref" "$hints_ref"
    else
        om::nav::_menu_plain "$__nm_result" "$title" "$subtitle" \
            "$labels_ref" "$enabled_ref" "$hints_ref"
    fi
}

om::nav::_menu_interactive() {
    local __mi_result="$1"
    local title="$2" subtitle="$3" labels_ref="$4" enabled_ref="$5" hints_ref="$6"
    local -n __mi_enabled="$enabled_ref"
    local -i count=${#__mi_enabled[@]} selected=-1 i n
    local key frame

    for (( i = 0; i < count; i++ )); do
        if [[ "${__mi_enabled[i]}" == "1" ]]; then
            selected=$i
            break
        fi
    done

    while true; do
        frame="$(om::ui::menu_frame "$title" "$subtitle" "$labels_ref" \
            "$enabled_ref" "$hints_ref" "$selected" "$OM_NAV_FOOTER")"
        om::ui::clear
        printf '%s' "$frame"

        om::nav::read_key key || return 1
        case "$key" in
            up)
                (( selected >= 0 )) && selected="$(om::nav::step "$enabled_ref" "$selected" -1)"
                ;;
            down)
                (( selected >= 0 )) && selected="$(om::nav::step "$enabled_ref" "$selected" 1)"
                ;;
            enter)
                if (( selected >= 0 )); then
                    printf -v "$__mi_result" '%d' "$selected"
                    return 0
                fi
                ;;
            digit:*)
                n=$(( ${key#digit:} - 1 ))
                if (( n < count )) && [[ "${__mi_enabled[n]}" == "1" ]]; then
                    printf -v "$__mi_result" '%d' "$n"
                    return 0
                fi
                ;;
            back | quit | eof)
                return 1
                ;;
            *) ;;
        esac
    done
}

om::nav::_menu_plain() {
    local __mp_result="$1"
    local title="$2" subtitle="$3" labels_ref="$4" enabled_ref="$5" hints_ref="$6"
    local -n __mpl_enabled="$enabled_ref"
    local -n __mpl_hints="$hints_ref"
    local -i count=${#__mpl_enabled[@]} index
    local answer

    om::ui::menu_plain "$title" "$subtitle" "$labels_ref" "$enabled_ref" "$hints_ref"

    while true; do
        printf 'Choice [1-%d, q to go back]: ' "$count"
        if ! om::ui::read_line answer; then
            printf '\n'
            return 1
        fi
        answer="$(om::kv::trim "$answer")"

        case "$answer" in
            q | Q | quit | exit | back) return 1 ;;
        esac

        if om::validate::positive_int "$answer" && (( answer <= count )); then
            index=$(( answer - 1 ))
            if [[ "${__mpl_enabled[index]}" == "1" ]]; then
                printf -v "$__mp_result" '%d' "$index"
                return 0
            fi
            printf '%sOption %d is not available: %s%s\n' "$OM_C_WARN" "$answer" \
                "${__mpl_hints[index]:-unknown reason}" "$OM_C_RESET"
        else
            printf '%sInvalid selection: %s. Enter a number between 1 and %d.%s\n' \
                "$OM_C_WARN" "${answer:-<empty>}" "$count" "$OM_C_RESET"
        fi
    done
}
