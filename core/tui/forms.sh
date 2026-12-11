#!/usr/bin/env bash
# core/tui/forms.sh — text and password entry.
# Requires: Bash >= 4.4, core/tui/components.sh, core/tui/navigation.sh.
#
# Validators are names of functions taking the value as $1 and returning 0
# when it is valid (e.g. om::validate::semver). Empty values are never valid.
# Result variables must not start with "__" (internal locals use that prefix).
#
# Public API:
#   om::ui::input <result_var> <title> <prompt> [default] [validator] [invalid_message]
#   om::ui::password <result_var> <title> <prompt> [validator] [invalid_message]
#       Both return 0 with the value stored, 1 when cancelled or input ends,
#       2 when the validator does not exist. Passwords are asked twice and are
#       never logged or echoed.

[[ -n "${__OM_TUI_FORMS_LOADED:-}" ]] && return 0
__OM_TUI_FORMS_LOADED=1

readonly OM_FORMS_FOOTER="Enter: accept   Backspace: delete   Esc: cancel"

om::ui::_is_valid() {
    local value="$1" validator="$2" allow_empty="${3:-0}"
    if [[ -z "$value" ]]; then
        [[ "$allow_empty" == "1" ]]
        return
    fi
    [[ -z "$validator" ]] || "$validator" "$value"
}

# om::ui::read_value <result_var> <title> <prompt_lines_array> <default>
#                    <validator> <invalid_message> <hidden:0|1> [allow_empty:0|1]
#   The last prompt line is the question; earlier lines are context.
#   allow_empty=1 accepts an empty answer (validators are not applied to it).
om::ui::read_value() {
    local __rv_result="$1" __rv_title="$2"
    local -n __rv_prompt="$3"
    local __rv_default="$4" __rv_validator="$5" __rv_invalid="${6:-Invalid value}" __rv_hidden="${7:-0}" __rv_allow_empty="${8:-0}"
    local __rv_value="$__rv_default" __rv_error="" __rv_key="" __rv_frame __rv_shown __rv_line
    local -i __rv_last=$(( ${#__rv_prompt[@]} - 1 )) __rv_i
    local -a __rv_lines=()

    if [[ -n "$__rv_validator" ]] && ! declare -F -- "$__rv_validator" >/dev/null; then
        om::log::error "ui: unknown validator '${__rv_validator}'"
        return 2
    fi
    (( __rv_hidden )) && __rv_value=""

    if om::ui::is_interactive; then
        while true; do
            __rv_shown="$__rv_value"
            if (( __rv_hidden )); then
                __rv_shown="$(om::ui::repeat '*' "${#__rv_value}")"
            fi
            __rv_lines=("${__rv_prompt[@]}" "" "> ${__rv_shown}_")
            [[ -n "$__rv_error" ]] && __rv_lines+=("" "! ${__rv_error}")
            __rv_frame="$(om::ui::dialog_frame info "$__rv_title" "$OM_FORMS_FOOTER" "${__rv_lines[@]}")"
            om::ui::clear
            printf '%s' "$__rv_frame"

            om::nav::read_text_key __rv_key || return 1
            case "$__rv_key" in
                enter)
                    if om::ui::_is_valid "$__rv_value" "$__rv_validator" "$__rv_allow_empty"; then
                        printf -v "$__rv_result" '%s' "$__rv_value"
                        return 0
                    fi
                    __rv_error="$__rv_invalid"
                    ;;
                back) return 1 ;;
                backspace)
                    __rv_value="${__rv_value%?}"
                    __rv_error=""
                    ;;
                char:*)
                    __rv_value+="${__rv_key#char:}"
                    __rv_error=""
                    ;;
                *) ;;
            esac
        done
    fi

    printf '\n%s[%s]%s\n' "$OM_C_TITLE" "$__rv_title" "$OM_C_RESET"
    for (( __rv_i = 0; __rv_i < __rv_last; __rv_i++ )); do
        printf '  %s\n' "${__rv_prompt[__rv_i]}"
    done
    while true; do
        if [[ -n "$__rv_default" && "$__rv_hidden" != "1" ]]; then
            printf '%s [%s]: ' "${__rv_prompt[__rv_last]}" "$__rv_default"
        else
            printf '%s: ' "${__rv_prompt[__rv_last]}"
        fi

        if [[ "$__rv_hidden" == "1" && -t 0 ]]; then
            IFS= read -rs __rv_line || { printf '\n'; return 1; }
            printf '\n'
        else
            IFS= read -r __rv_line || { printf '\n'; return 1; }
        fi
        __rv_line="${__rv_line%$'\r'}"
        [[ -z "$__rv_line" ]] && __rv_line="$__rv_default"

        if om::ui::_is_valid "$__rv_line" "$__rv_validator" "$__rv_allow_empty"; then
            printf -v "$__rv_result" '%s' "$__rv_line"
            return 0
        fi
        printf '%s%s%s\n' "$OM_C_WARN" "$__rv_invalid" "$OM_C_RESET"
    done
}

om::ui::input() {
    local __ui_result="$1" __ui_title="$2"
    local -a __ui_prompt=("$3")
    om::ui::read_value "$__ui_result" "$__ui_title" __ui_prompt "${4:-}" "${5:-}" "${6:-}" 0
}

om::ui::password() {
    local __pw_result="$1" __pw_title="$2" __pw_validator="${4:-}" __pw_invalid="${5:-}"
    local __pw_first="" __pw_second="" __pw_rc
    local -a __pw_prompt=("$3") __pw_repeat=("Repeat the password")

    while true; do
        om::ui::read_value __pw_first "$__pw_title" __pw_prompt "" \
            "$__pw_validator" "$__pw_invalid" 1
        __pw_rc=$?
        (( __pw_rc == 0 )) || return "$__pw_rc"

        om::ui::read_value __pw_second "$__pw_title" __pw_repeat "" "" "" 1 || return 1

        if [[ "$__pw_first" == "$__pw_second" ]]; then
            printf -v "$__pw_result" '%s' "$__pw_first"
            return 0
        fi
        om::ui::error "$__pw_title" "The passwords do not match. Please try again."
    done
}
