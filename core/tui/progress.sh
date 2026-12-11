#!/usr/bin/env bash
# core/tui/progress.sh — progress reporting for multi-step operations.
# Requires: Bash >= 4.4, core/tui/components.sh.
#
# Public API:
#   om::ui::progress <title> <current> <total> <label>
#       Interactive: redraws a full-screen progress bar (does not wait).
#       Plain: prints one "[current/total] label" line.

[[ -n "${__OM_TUI_PROGRESS_LOADED:-}" ]] && return 0
__OM_TUI_PROGRESS_LOADED=1

om::ui::progress() {
    local title="$1" current="$2" total="$3" label="$4" frame

    if om::ui::is_interactive; then
        frame="$(om::ui::progress_frame "$title" "$current" "$total" "$label")"
        om::ui::clear
        printf '%s' "$frame"
        return 0
    fi
    printf '[%s/%s] %s\n' "$current" "$total" "$label"
}
