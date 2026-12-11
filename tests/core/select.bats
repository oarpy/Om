#!/usr/bin/env bats
# core/tui/select.sh (filterable list) and core/tui/progress.sh.
# Snippets run in a child Bash, so single quotes are intended.
# shellcheck disable=SC2016

load ../test_helper

ZONES='zones=(Europe/Madrid America/Argentina/Buenos_Aires America/New_York Asia/Tokyo UTC)'

setup() {
    om_test_env
}

select_zone() {
    om_shared "${ZONES}; om::ui::select z 'Time zone' 'Pick one' zones && printf '\nRESULT=%s\n' \"\$z\""
}

@test "select (plain): choose by number" {
    run select_zone <<<'4'
    [ "$status" -eq 0 ]
    [[ "$output" == *"RESULT=Asia/Tokyo"* ]]
}

@test "select (plain): filter is case-insensitive, then choose" {
    run select_zone <<<$'AMERICA\n2'
    [ "$status" -eq 0 ]
    [[ "$output" == *"Filter: AMERICA"* ]]
    [[ "$output" == *"RESULT=America/New_York"* ]]
}

@test "select (plain): no matches, invalid number, then q cancels" {
    run select_zone <<<$'mars\n9\nq'
    [ "$status" -eq 1 ]
    [[ "$output" == *'No matches for "mars".'* ]]
    [[ "$output" == *"Invalid selection: 9."* ]]
}

@test "select (plain): long lists are truncated with a hint" {
    OM_UI_PLAIN_LIST_MAX=2 run select_zone <<<'q'
    [[ "$output" == *"... 3 more; type text to narrow the list"* ]]
}

@test "select (interactive): type to filter, arrows to move, Enter to choose" {
    OM_TEST_INTERACTIVE=1 run select_zone < <(printf 'america\e[B\r')
    [ "$status" -eq 0 ]
    [[ "$output" == *"Filter: america_"* ]]
    [[ "$output" == *"RESULT=America/New_York"* ]]
}

@test "select (interactive): backspace edits the filter; Esc clears, then cancels" {
    OM_TEST_INTERACTIVE=1 run select_zone < <(printf 'utcx\x7f\r')
    [[ "$output" == *"RESULT=UTC"* ]]

    OM_TEST_INTERACTIVE=1 run select_zone < <(printf 'xyz\e')
    [ "$status" -eq 1 ]
    [[ "$output" == *"No matches"* ]]
}

@test "select: an empty list is cancelled immediately" {
    run om_shared 'empty=(); om::ui::select z "T" "S" empty' </dev/null
    [ "$status" -eq 1 ]
}

@test "progress: plain prints one line per step" {
    run om_shared 'om::ui::progress "Installing" 3 12 "Installing packages"'
    [ "$status" -eq 0 ]
    [ "$output" = "[3/12] Installing packages" ]
}

@test "progress: interactive draws a bar with the step count" {
    OM_TEST_INTERACTIVE=1 run om_shared 'om::ui::progress "Installing" 6 12 "Installing packages"'
    [ "$status" -eq 0 ]
    [[ "$output" == *"█"*"░"*" 6/12"* ]]
    [[ "$output" == *"Installing packages"* ]]
}

@test "select: [current] is kept on empty answer (plain) and preselected (interactive)" {
    run om_shared "${ZONES}; om::ui::select z T S zones Asia/Tokyo && printf '\nRESULT=%s\n' \"\$z\"" <<<''
    [[ "$output" == *"empty to keep Asia/Tokyo"* ]]
    [[ "$output" == *"RESULT=Asia/Tokyo"* ]]

    OM_TEST_INTERACTIVE=1 run om_shared "${ZONES}; om::ui::select z T S zones Asia/Tokyo && printf '\nRESULT=%s\n' \"\$z\"" < <(printf '\r')
    [[ "$output" == *"RESULT=Asia/Tokyo"* ]]
}
