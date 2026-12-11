#!/usr/bin/env bats
# core/tui forms and confirmations, in plain and (forced) interactive mode.
# Snippets run in a child Bash, so single quotes are intended.
# shellcheck disable=SC2016

load ../test_helper

setup() {
    om_test_env
}

# --- input -----------------------------------------------------------------

@test "input (plain): returns typed text, or the default on empty input" {
    run om_shared 'om::ui::input v "User" "Username" "" && printf "\nRESULT=%s\n" "$v"' <<<'alice'
    [ "$status" -eq 0 ]
    [[ "$output" == *"RESULT=alice"* ]]

    run om_shared 'om::ui::input v "Host" "Hostname" "omarch" && printf "\nRESULT=%s\n" "$v"' <<<''
    [[ "$output" == *"Hostname [omarch]: "* ]]
    [[ "$output" == *"RESULT=omarch"* ]]
}

@test "input (plain): re-asks until the validator accepts the value" {
    run om_shared 'om::ui::input v "Version" "Version" "" om::validate::semver "Use X.Y.Z" && printf "\nRESULT=%s\n" "$v"' \
        <<<$'1.2\n\n1.2.3'
    [ "$status" -eq 0 ]
    [ "$(grep -c 'Use X.Y.Z' <<<"$output")" -eq 2 ]
    [[ "$output" == *"RESULT=1.2.3"* ]]
}

@test "input: cancelled by end of input; unknown validator is an error" {
    run om_shared 'om::ui::input v "T" "Value"' </dev/null
    [ "$status" -eq 1 ]

    run om_shared 'om::ui::input v "T" "Value" "" no::such::function' <<<'x'
    [ "$status" -eq 2 ]
}

@test "input (interactive): typing, backspace and Enter" {
    OM_TEST_INTERACTIVE=1 run om_shared 'om::ui::input v "User" "Username" && printf "\nRESULT=%s\n" "$v"' \
        < <(printf 'alicx\x7fe\r')
    [ "$status" -eq 0 ]
    [[ "$output" == *"> alice_"* ]]
    [[ "$output" == *"RESULT=alice"* ]]
}

@test "input (interactive): invalid value shows the message, Esc cancels" {
    OM_TEST_INTERACTIVE=1 run om_shared 'om::ui::input v "V" "Version" "" om::validate::semver "Use X.Y.Z"' \
        < <(printf '1\r\e')
    [ "$status" -eq 1 ]
    [[ "$output" == *"! Use X.Y.Z"* ]]
}

# --- password --------------------------------------------------------------

@test "password (plain): asks twice and retries on mismatch" {
    run om_shared 'om::ui::password p "Root" "Password" && printf "\nRESULT=%s\n" "$p"' \
        <<<$'one\ntwo\nsecret\nsecret'
    [ "$status" -eq 0 ]
    [[ "$output" == *"The passwords do not match"* ]]
    [[ "$output" == *"RESULT=secret"* ]]
}

@test "password (interactive): never shows the typed characters" {
    OM_TEST_INTERACTIVE=1 run om_shared 'om::ui::password p "Root" "Password" && printf "\nLEN=%s\n" "${#p}"' \
        < <(printf 'hunter2\rhunter2\r')
    [ "$status" -eq 0 ]
    [[ "$output" != *"hunter2"* ]]
    [[ "$output" == *"> *******_"* ]]
    [[ "$output" == *"LEN=7"* ]]
}

@test "password: an empty password is never accepted" {
    run om_shared 'om::ui::password p "Root" "Password"' <<<$'\n\n'
    [ "$status" -eq 1 ]
    [[ "$output" == *"Invalid value"* ]]
}

# --- confirm ---------------------------------------------------------------

@test "confirm (plain): only y/yes confirms; default is no" {
    run om_shared 'om::ui::confirm "Q" "Proceed?"' <<<'y'
    [ "$status" -eq 0 ]
    run om_shared 'om::ui::confirm "Q" "Proceed?"' <<<'YES'
    [ "$status" -eq 0 ]
    run om_shared 'om::ui::confirm "Q" "Proceed?"' <<<''
    [ "$status" -eq 1 ]
    run om_shared 'om::ui::confirm "Q" "Proceed?"' <<<'nope'
    [ "$status" -eq 1 ]
    run om_shared 'om::ui::confirm "Q" "Proceed?"' </dev/null
    [ "$status" -eq 1 ]
}

@test "confirm (interactive): y confirms, Enter means no" {
    OM_TEST_INTERACTIVE=1 run om_shared 'om::ui::confirm "Q" "Proceed?"' < <(printf 'xy')
    [ "$status" -eq 0 ]
    OM_TEST_INTERACTIVE=1 run om_shared 'om::ui::confirm "Q" "Proceed?"' < <(printf '\r')
    [ "$status" -eq 1 ]
}

# --- confirm_typed ---------------------------------------------------------

@test "confirm_typed: exact text confirms" {
    run om_shared 'om::ui::confirm_typed "Erase" "ERASE disk" "All data will be lost."' <<<'ERASE disk'
    [ "$status" -eq 0 ]
    [[ "$output" == *"All data will be lost."* ]]
    [[ "$output" == *"Type 'ERASE disk' to confirm"* ]]
}

@test "confirm_typed: mismatch, case differences or empty input cancel" {
    run om_shared 'om::ui::confirm_typed "Erase" "ERASE disk"' <<<'erase disk'
    [ "$status" -eq 1 ]
    [[ "$output" == *"Nothing was changed"* ]]

    run om_shared 'om::ui::confirm_typed "Erase" "ERASE disk"' <<<''
    [ "$status" -eq 1 ]

    run om_shared 'om::ui::confirm_typed "Erase" "ERASE disk"' </dev/null
    [ "$status" -eq 1 ]
}

# --- end of input ------------------------------------------------------------

@test "read_line: accepts a last line without newline, then reports end of input" {
    run om_shared 'om::ui::read_line a; printf "A=%s\n" "$a"; om::ui::input_closed && echo CLOSED
                   if ! om::ui::read_line b; then echo "EOF"; fi' < <(printf 'last')
    [ "$status" -eq 0 ]
    [[ "$output" == *"A=last"* ]]
    [[ "$output" == *"CLOSED"* ]]
    [[ "$output" == *"EOF"* ]]
}

@test "input_closed: stays false while input is available" {
    run om_shared 'om::ui::read_line a; om::ui::input_closed || echo OPEN' <<<$'one\ntwo'
    [[ "$output" == *"OPEN"* ]]
}
