#!/usr/bin/env bash
# core/tui/components.sh — terminal state and reusable drawing primitives.
# Requires: Bash >= 4.4, core/lib/validation.sh, core/tui/colors.sh.
#
# Two presentation modes share the same components:
#   interactive  stdin and stdout are terminals: full-screen, keyboard driven
#   plain        anything else (pipes, tests, OM_UI_PLAIN=1): line based
#
# Public API:
#   om::ui::init [color_mode]        detect mode, colors and charset
#   om::ui::is_interactive
#   om::ui::read_line <var> [hidden]  one line of input; 1 at end of input
#   om::ui::input_closed             true once stdin reached end of input
#   om::ui::screen_enter / screen_leave / restore
#   om::ui::size <rows_var> <cols_var>
#   om::ui::menu_frame ...           full-screen menu (see navigation.sh)
#   om::ui::menu_plain ...           line-based menu
#   om::ui::dialog_frame ...         full-screen dialog (see dialogs.sh)
#   om::ui::select_frame ...         filterable list (see select.sh)
#   om::ui::progress_frame ...       progress bar (see progress.sh)
#   om::ui::wrap <width> <text> <array_var>

[[ -n "${__OM_TUI_COMPONENTS_LOADED:-}" ]] && return 0
__OM_TUI_COMPONENTS_LOADED=1

OM_UI_INTERACTIVE=0
OM_UI_SCREEN_ACTIVE=0
__om_ui_input_closed=0

# Box-drawing glyphs; replaced by ASCII when the locale is not UTF-8.
OM_G_TL="+" OM_G_TR="+" OM_G_BL="+" OM_G_BR="+" OM_G_H="-" OM_G_V="|"
OM_G_POINTER=">" OM_G_ELLIPSIS="~"

om::ui::init() {
    local mode="${1:-${OM_COLOR:-auto}}"
    local charset="${LC_ALL:-${LC_CTYPE:-${LANG:-}}}"

    om::validate::color_mode "$mode" || mode="auto"
    om::color::init "$mode"

    if [[ -t 0 && -t 1 && "${OM_UI_PLAIN:-0}" != "1" ]]; then
        OM_UI_INTERACTIVE=1
    else
        OM_UI_INTERACTIVE=0
    fi

    charset="${charset^^}"
    if [[ "$charset" == *UTF-8* || "$charset" == *UTF8* ]]; then
        OM_G_TL="┌" OM_G_TR="┐" OM_G_BL="└" OM_G_BR="┘" OM_G_H="─" OM_G_V="│"
        OM_G_POINTER="▸" OM_G_ELLIPSIS="…"
    fi
}

om::ui::is_interactive() {
    [[ "$OM_UI_INTERACTIVE" == "1" ]]
}

# End of input (stdin closed) is sticky: once reached, every later read fails.
# Flows that ask "are you sure?" after a cancel must check it to avoid loops.
om::ui::input_closed() {
    [[ "$__om_ui_input_closed" == "1" ]]
}

om::ui::mark_input_closed() {
    __om_ui_input_closed=1
}

# om::ui::read_line <var> [hidden:0|1]
#   Reads one line (a final line without newline is accepted). Returns 1 and
#   marks the input as closed when nothing more can be read.
om::ui::read_line() {
    local -n __rl_out="$1"
    local __rl_line="" __rl_rc=0

    if [[ "${2:-0}" == "1" && -t 0 ]]; then
        IFS= read -rs __rl_line || __rl_rc=$?
        printf '\n'
    else
        IFS= read -r __rl_line || __rl_rc=$?
    fi

    if (( __rl_rc != 0 )); then
        om::ui::mark_input_closed
        if [[ -z "$__rl_line" ]]; then
            __rl_out=""
            return 1
        fi
    fi
    __rl_out="${__rl_line%$'\r'}"
    return 0
}

# Alternate screen + hidden cursor. Safe to call repeatedly.
om::ui::screen_enter() {
    om::ui::is_interactive || return 0
    [[ "$OM_UI_SCREEN_ACTIVE" == "1" ]] && return 0
    printf '\e[?1049h\e[?25l'
    OM_UI_SCREEN_ACTIVE=1
}

om::ui::screen_leave() {
    [[ "$OM_UI_SCREEN_ACTIVE" == "1" ]] || return 0
    printf '\e[0m\e[?25h\e[?1049l'
    OM_UI_SCREEN_ACTIVE=0
}

# Restores the terminal no matter what; meant for EXIT/INT/TERM traps.
om::ui::restore() {
    om::ui::screen_leave
    if om::ui::is_interactive; then
        stty sane 2>/dev/null || true
    fi
}

om::ui::clear() {
    om::ui::is_interactive && printf '\e[H\e[2J'
    return 0
}

# om::ui::size <rows_var> <cols_var> — terminal size, 24x80 when unknown.
om::ui::size() {
    local -n __sz_rows="$1"
    local -n __sz_cols="$2"
    local r="" c=""

    read -r r c < <(stty size 2>/dev/null) || true
    [[ "$r" =~ ^[0-9]+$ && "$r" -gt 0 ]] || r="${LINES:-24}"
    [[ "$c" =~ ^[0-9]+$ && "$c" -gt 0 ]] || c="${COLUMNS:-80}"
    __sz_rows="$r"
    __sz_cols="$c"
}

# om::ui::repeat <string> <count>
om::ui::repeat() {
    local out=""
    (( ${2:-0} > 0 )) || return 0
    printf -v out '%*s' "$2" ''
    printf '%s' "${out// /$1}"
}

# om::ui::fit <text> <width> — truncate (with ellipsis) and right-pad to width.
om::ui::fit() {
    local text="$1" width="$2"
    if (( width <= 0 )); then
        return 0
    fi
    if (( ${#text} > width )); then
        text="${text:0:width-1}${OM_G_ELLIPSIS}"
    fi
    printf '%s' "$text"
    om::ui::repeat ' ' "$(( width - ${#text} ))"
}

# om::ui::centered <cols> <style> <text>
om::ui::centered() {
    local cols="$1" style="$2" text="$3"
    local pad=$(( (cols - ${#text}) / 2 ))
    (( pad < 0 )) && pad=0
    om::ui::repeat ' ' "$pad"
    printf '%s%s%s\n' "$style" "$text" "$OM_C_RESET"
}

# om::ui::box_edge <top|bottom> <margin> <width>
om::ui::box_edge() {
    local left="$OM_G_TL" right="$OM_G_TR"
    if [[ "$1" == "bottom" ]]; then
        left="$OM_G_BL"
        right="$OM_G_BR"
    fi
    om::ui::repeat ' ' "$2"
    printf '%s%s%s%s%s\n' "$OM_C_ACCENT" "$left" "$(om::ui::repeat "$OM_G_H" "$(( $3 - 2 ))")" "$right" "$OM_C_RESET"
}

# om::ui::box_row <margin> <width> <style> <text>
om::ui::box_row() {
    local margin="$1" width="$2" style="$3" text="$4"
    om::ui::repeat ' ' "$margin"
    printf '%s%s%s %s%s%s %s%s%s\n' \
        "$OM_C_ACCENT" "$OM_G_V" "$OM_C_RESET" \
        "$style" "$(om::ui::fit "$text" "$(( width - 4 ))")" "$OM_C_RESET" \
        "$OM_C_ACCENT" "$OM_G_V" "$OM_C_RESET"
}

# om::ui::wrap <width> <text> <array_var> — greedy word wrap into an array.
# Words longer than the width (paths, IDs) are split across lines.
om::ui::wrap() {
    local width="$1" text="$2"
    local -n __wr_out="$3"
    local word line=""
    local -a words=()

    __wr_out=()
    (( width > 0 )) || width=1
    read -r -a words <<<"$text"
    for word in "${words[@]}"; do
        while (( ${#word} > width )); do
            [[ -n "$line" ]] && __wr_out+=("$line")
            line=""
            __wr_out+=("${word:0:width}")
            word="${word:width}"
        done
        [[ -n "$word" ]] || continue
        if [[ -z "$line" ]]; then
            line="$word"
        elif (( ${#line} + 1 + ${#word} <= width )); then
            line+=" ${word}"
        else
            __wr_out+=("$line")
            line="$word"
        fi
    done
    [[ -n "$line" ]] && __wr_out+=("$line")
    return 0
}

# om::ui::menu_frame <title> <subtitle> <labels> <enabled> <hints> <selected> <footer>
#   labels/enabled/hints are names of indexed arrays (enabled: 1 or 0).
om::ui::menu_frame() {
    local title="$1" subtitle="$2"
    local -n __mf_labels="$3"
    local -n __mf_enabled="$4"
    local -n __mf_hints="$5"
    local selected="$6" footer="$7"
    local rows cols width margin i label style hint=""
    local -i longest=0

    om::ui::size rows cols

    for i in "${!__mf_labels[@]}"; do
        label="${__mf_labels[i]}"
        [[ "${__mf_enabled[i]}" == "1" ]] || label+=" (unavailable)"
        (( ${#label} > longest )) && longest=${#label}
    done

    width=$(( longest + 10 ))
    (( width < 34 )) && width=34
    (( width > cols - 2 )) && width=$(( cols - 2 ))
    margin=$(( (cols - width) / 2 ))
    (( margin < 0 )) && margin=0

    printf '\n\n'
    om::ui::centered "$cols" "$OM_C_TITLE" "$title"
    printf '\n'
    om::ui::box_edge top "$margin" "$width"
    om::ui::box_row "$margin" "$width" "" ""
    for i in "${!__mf_labels[@]}"; do
        label="${__mf_labels[i]}"
        if [[ "${__mf_enabled[i]}" != "1" ]]; then
            style="$OM_C_DIM"
            label="  ${label} (unavailable)"
        elif (( i == selected )); then
            style="$OM_C_SELECTED"
            label="${OM_G_POINTER} ${label}"
            hint="${__mf_hints[i]:-}"
        else
            style=""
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
    om::ui::centered "$cols" "$OM_C_MUTED" "$footer"
}

# om::ui::menu_plain <title> <subtitle> <labels> <enabled> <hints>
om::ui::menu_plain() {
    local title="$1" subtitle="$2"
    local -n __mp_labels="$3"
    local -n __mp_enabled="$4"
    local -n __mp_hints="$5"
    local i line hint

    printf '\n%s== %s ==%s\n\n' "$OM_C_TITLE" "$title" "$OM_C_RESET"
    for i in "${!__mp_labels[@]}"; do
        hint="${__mp_hints[i]:-}"
        line="$(printf '  %d) %s' "$(( i + 1 ))" "${__mp_labels[i]}")"
        if [[ "${__mp_enabled[i]}" != "1" ]]; then
            printf '%s%s [unavailable: %s]%s\n' "$OM_C_DIM" "$line" "${hint:-unknown reason}" "$OM_C_RESET"
        elif [[ -n "$hint" ]]; then
            printf '%s %s- %s%s\n' "$line" "$OM_C_MUTED" "$hint" "$OM_C_RESET"
        else
            printf '%s\n' "$line"
        fi
    done
    printf '\n%s\n' "$subtitle"
}

# om::ui::dialog_frame <kind> <title> <footer> <line...>
#   kind: info | error. Each line argument is word-wrapped inside the box.
om::ui::dialog_frame() {
    local kind="$1" title="$2" footer="$3"
    shift 3
    local rows cols width margin text wline style title_style
    local -a wrapped=()

    om::ui::size rows cols
    : "$rows" # only the width matters for dialogs
    width=$(( cols - 8 ))
    (( width > 64 )) && width=64
    (( width < 20 )) && width=20
    margin=$(( (cols - width) / 2 ))
    (( margin < 0 )) && margin=0

    title_style="$OM_C_TITLE"
    style=""
    if [[ "$kind" == "error" ]]; then
        title_style="$OM_C_ERROR"
    fi

    printf '\n\n'
    om::ui::centered "$cols" "$title_style" "$title"
    printf '\n'
    om::ui::box_edge top "$margin" "$width"
    om::ui::box_row "$margin" "$width" "" ""
    for text in "$@"; do
        om::ui::wrap "$(( width - 4 ))" "$text" wrapped
        if (( ${#wrapped[@]} == 0 )); then
            om::ui::box_row "$margin" "$width" "" ""
            continue
        fi
        for wline in "${wrapped[@]}"; do
            om::ui::box_row "$margin" "$width" "$style" "$wline"
        done
    done
    om::ui::box_row "$margin" "$width" "" ""
    om::ui::box_edge bottom "$margin" "$width"
    printf '\n'
    om::ui::centered "$cols" "$OM_C_MUTED" "$footer"
}

# om::ui::select_frame <title> <subtitle> <filter> <items> <matches> <cursor>
#                      <offset> <visible> <footer>
#   items: array of labels; matches: array of indexes into items.
om::ui::select_frame() {
    local title="$1" subtitle="$2" filter="$3"
    local -n __sf_items="$4"
    local -n __sf_matches="$5"
    local -i cursor="$6" offset="$7" visible="$8"
    local footer="$9"
    local rows cols width margin label style
    local -i k total=${#__sf_matches[@]}

    om::ui::size rows cols
    : "$rows" # the caller already sized the list window
    width=$(( cols - 8 ))
    (( width > 72 )) && width=72
    (( width < 24 )) && width=24
    margin=$(( (cols - width) / 2 ))
    (( margin < 0 )) && margin=0

    printf '\n'
    om::ui::centered "$cols" "$OM_C_TITLE" "$title"
    om::ui::centered "$cols" "$OM_C_MUTED" "$subtitle"
    om::ui::box_edge top "$margin" "$width"
    om::ui::box_row "$margin" "$width" "$OM_C_BOLD" "Filter: ${filter}_"
    om::ui::box_row "$margin" "$width" "" ""
    for (( k = offset; k < offset + visible; k++ )); do
        if (( k >= total )); then
            om::ui::box_row "$margin" "$width" "" ""
            continue
        fi
        label="${__sf_items[__sf_matches[k]]}"
        if (( k == cursor )); then
            style="$OM_C_SELECTED"
            label="${OM_G_POINTER} ${label}"
        else
            style=""
            label="  ${label}"
        fi
        om::ui::box_row "$margin" "$width" "$style" "$label"
    done
    om::ui::box_row "$margin" "$width" "" ""
    if (( total == 0 )); then
        om::ui::box_row "$margin" "$width" "$OM_C_WARN" "No matches"
    else
        om::ui::box_row "$margin" "$width" "$OM_C_MUTED" "$(( cursor + 1 )) of ${total} (${#__sf_items[@]} total)"
    fi
    om::ui::box_edge bottom "$margin" "$width"
    om::ui::centered "$cols" "$OM_C_MUTED" "$footer"
}

# om::ui::progress_frame <title> <current> <total> <label>
om::ui::progress_frame() {
    local title="$1" label="$4"
    local -i current="$2" total="$3" bar_width filled
    local rows cols width margin fill_char="#" empty_char="-" bar

    om::ui::size rows cols
    : "$rows"
    (( total > 0 )) || total=1
    (( current < 0 )) && current=0
    (( current > total )) && current=$total

    width=$(( cols - 8 ))
    (( width > 64 )) && width=64
    (( width < 24 )) && width=24
    margin=$(( (cols - width) / 2 ))
    (( margin < 0 )) && margin=0

    bar_width=$(( width - 16 ))
    filled=$(( current * bar_width / total ))
    if [[ "$OM_G_H" == "─" ]]; then
        fill_char="█"
        empty_char="░"
    fi
    bar="$(om::ui::repeat "$fill_char" "$filled")$(om::ui::repeat "$empty_char" "$(( bar_width - filled ))")"

    printf '\n\n'
    om::ui::centered "$cols" "$OM_C_TITLE" "$title"
    printf '\n'
    om::ui::box_edge top "$margin" "$width"
    om::ui::box_row "$margin" "$width" "" ""
    om::ui::box_row "$margin" "$width" "$OM_C_ACCENT" "${bar} ${current}/${total}"
    om::ui::box_row "$margin" "$width" "" ""
    om::ui::box_row "$margin" "$width" "" "$label"
    om::ui::box_row "$margin" "$width" "" ""
    om::ui::box_edge bottom "$margin" "$width"
}
