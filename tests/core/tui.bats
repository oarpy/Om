#!/usr/bin/env bats
# Shared TUI components. The interactive frames are rendered directly (no TTY
# needed) under `set -u`, as they run inside `om` and the modules.

# Snippets are executed by a child Bash, so single quotes are intended.
# shellcheck disable=SC2016

load ../test_helper

setup() {
    om_test_env
}

render() {
    run om_shared "$1"
}

@test "tui: menu frame draws a box with the selected item and its hint" {
    render 'labels=(One Two Exit); enabled=(1 0 1); hints=("first" "why not" "leave")
            om::ui::menu_frame "TITLE" "Pick one" labels enabled hints 0 "keys"'
    [ "$status" -eq 0 ]
    [[ "$output" == *"TITLE"* ]]
    [[ "$output" == *"┌"*"┐"* ]]
    [[ "$output" == *"▸ One"* ]]
    [[ "$output" == *"Two (unavailable)"* ]]
    [[ "$output" == *"first"* ]]
    [[ "$output" == *"keys"* ]]
}

@test "tui: dialog frame wraps long lines inside the box" {
    render 'om::ui::dialog_frame error "Oops" "Press a key" \
            "a long line of words that certainly needs to be wrapped across more than one row of the dialog box" ""'
    [ "$status" -eq 0 ]
    [[ "$output" == *"Oops"* ]]
    [[ "$output" == *"Press a key"* ]]
    [ "$(grep -c '│' <<<"$output")" -ge 4 ]
}

@test "tui: falls back to ASCII glyphs outside UTF-8 locales" {
    run env LANG=C LC_ALL=C COLUMNS=80 "$BASH" -c '
        set -Euo pipefail
        source "$1/core/lib/shared.sh"
        om::ui::init never
        labels=(One); enabled=(1); hints=("")
        om::ui::menu_frame "T" "S" labels enabled hints 0 "k"
    ' _ "$OM_TEST_ROOT"
    [ "$status" -eq 0 ]
    [[ "$output" == *"+--"* ]]
    [[ "$output" == *"> One"* ]]
}

@test "tui: wrap splits text by words within the width" {
    render 'om::ui::wrap 10 "aaa bbb ccc ddd" out; printf "%s\n" "${out[@]}"'
    [ "$status" -eq 0 ]
    [ "${lines[0]}" = "aaa bbb" ]
    [ "${lines[1]}" = "ccc ddd" ]
}

@test "tui: wrap splits words longer than the width" {
    render 'om::ui::wrap 8 "path: /a/very/long/path end" out; printf "%s\n" "${out[@]}"'
    [ "$status" -eq 0 ]
    [ "${lines[0]}" = "path:" ]
    [ "${lines[1]}" = "/a/very/" ]
    [ "${lines[2]}" = "long/pat" ]
    [ "${lines[3]}" = "h end" ]
}
