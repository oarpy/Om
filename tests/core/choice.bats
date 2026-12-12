#!/usr/bin/env bats
# core/tui/choice.sh — the check box / radio page used by wizards.

load ../test_helper

setup() {
    om_test_env
}

# choose <mode> [selected ids] [locked ids] — runs om::ui::choose over three
# rows (a, b, c) and prints RESULT=<chosen ids> or NEXT/BACK.
choose() {
    local mode="$1" selected="${2:-}" locked="${3:-}"
    om_shared "ids=(a b c); labels=('Alpha' 'Beta' 'Gamma'); hints=('first' 'second' 'third')
        sel=(${selected}); lock=(${locked}); r=()
        if om::ui::choose r 'Page' '3/9' ${mode} ids labels hints sel lock; then
            printf 'NEXT RESULT=%s\n' \"\${r[*]}\"
        else
            printf 'BACK rc=%s\n' \"\$?\"
        fi"
}

@test "choose: plain multi - numbers toggle, an empty line goes next" {
    run choose multi <<<$'1 3\n\n'
    [ "$status" -eq 0 ]
    [[ "$output" == *"NEXT RESULT=a c"* ]]
    [[ "$output" == *"1) [ ] Alpha"* ]]
    [[ "$output" == *"1) [x] Alpha"* ]]
    [[ "$output" == *"- first"* ]]
}

@test "choose: plain multi - choosing a chosen row again unchooses it; commas work" {
    run choose multi <<<$'1,2,3\n2\n\n'
    [[ "$output" == *"NEXT RESULT=a c"* ]]
}

@test "choose: preselected rows start chosen" {
    run choose multi "b" <<<$'\n'
    [[ "$output" == *"NEXT RESULT=b"* ]]
    [[ "$output" == *"2) [x] Beta"* ]]
}

@test "choose: single mode keeps one choice and can be emptied" {
    run choose single <<<$'1\n2\n\n'
    [[ "$output" == *"NEXT RESULT=b"* ]]
    [[ "$output" == *"(o)"* ]]

    run choose single "a" <<<$'1\n\n'
    [[ "$output" == *"NEXT RESULT="* ]]
    [[ "$output" != *"NEXT RESULT=a"* ]]
}

@test "choose: locked rows stay chosen and cannot be toggled" {
    run choose multi "" "a" <<<$'1\n2\n\n'
    [[ "$output" == *"NEXT RESULT=a b"* ]]
    [[ "$output" == *"(locked)"* ]]
}

@test "choose: q goes back, and so does the end of input" {
    run choose multi <<<$'1\nq\n'
    [[ "$output" == *"BACK rc=1"* ]]
    run choose multi </dev/null
    [[ "$output" == *"BACK rc=1"* ]]
}

@test "choose: invalid answers are asked again" {
    run choose multi <<<$'9\nx\n0\n2\n\n'
    [[ "$output" == *"Invalid selection: 9"* ]]
    [[ "$output" == *"Invalid selection: x"* ]]
    [[ "$output" == *"NEXT RESULT=b"* ]]
}

@test "choose: an unknown mode is a usage error and an empty list goes back" {
    run om_shared "ids=(a); labels=(A); hints=(''); sel=(); lock=(); r=(); om::ui::choose r T S weird ids labels hints sel lock"
    [ "$status" -eq 2 ]
    run om_shared "ids=(); labels=(); hints=(); sel=(); lock=(); r=(); om::ui::choose r T S multi ids labels hints sel lock"
    [ "$status" -eq 1 ]
}

@test "choose: interactive - Space toggles, arrows move, Enter goes next" {
    OM_TEST_INTERACTIVE=1 run choose multi < <(printf ' \e[B\e[B \r')
    [[ "$output" == *"NEXT RESULT=a c"* ]]
}

@test "choose: interactive - j/k move, Right goes next, Space in single mode chooses" {
    OM_TEST_INTERACTIVE=1 run choose single < <(printf 'j \e[C')
    [[ "$output" == *"NEXT RESULT=b"* ]]
    OM_TEST_INTERACTIVE=1 run choose single < <(printf 'jk \r')
    [[ "$output" == *"NEXT RESULT=a"* ]]
}

@test "choose: interactive - locked rows ignore Space; Esc, Left and q go back" {
    OM_TEST_INTERACTIVE=1 run choose multi "" "a" < <(printf ' \r')
    [[ "$output" == *"NEXT RESULT=a"* ]]
    OM_TEST_INTERACTIVE=1 run choose multi < <(printf '\e')
    [[ "$output" == *"BACK rc=1"* ]]
    OM_TEST_INTERACTIVE=1 run choose multi < <(printf '\e[D')
    [[ "$output" == *"BACK rc=1"* ]]
    OM_TEST_INTERACTIVE=1 run choose multi < <(printf 'q')
    [[ "$output" == *"BACK rc=1"* ]]
}

@test "choose: interactive - the page shows the position, the hint of the row and the keys" {
    OM_TEST_INTERACTIVE=1 run choose multi < <(printf 'j\r')
    [[ "$output" == *"3/9"* ]]
    [[ "$output" == *"second"* ]]
    [[ "$output" == *"Space: choose"* ]]
}
