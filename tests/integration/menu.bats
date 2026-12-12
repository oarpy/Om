#!/usr/bin/env bats
# End-to-end: OM main menu <-> modules, driven through the plain interface.

load ../test_helper

setup() {
    om_test_env
    OM="${OM_TEST_ROOT}/om"
}

# Builds a module directory containing copies of the given fixture modules.
fixture_modules() {
    local dir="${BATS_TEST_TMPDIR}/modules" name
    mkdir -p "$dir"
    for name in "$@"; do
        cp -r "${OM_FIXTURES}/modules/${name}" "$dir/"
    done
    export OM_MODULE_PATHS="$dir"
}

count() {
    grep -c -F -- "$1" <<<"$output" || true
}

@test "menu: lists modules, Update OM and Exit" {
    run "$OM" <<<'4'
    [ "$status" -eq 0 ]
    [[ "$output" == *"== OM ECOSYSTEM =="* ]]
    [[ "$output" == *"1) OmInstaller"* ]]
    [[ "$output" == *"2) OmShell"* ]]
    [[ "$output" == *"3) Update OM"* ]]
    [[ "$output" == *"4) Exit"* ]]
    [[ "$output" == *"Select an option"* ]]
}

@test "menu: OMI and OMS launch and return control to OM" {
    # OM: 1 (OMI) -> OMI wizard: q (back), y (leave) -> OM: 2 (OMS) -> OMS: 6 (back) -> OM: 4 (exit)
    run "$OM" <<<$'1\nq\ny\n2\n6\n4'
    [ "$status" -eq 0 ]
    [ "$(count 'Distribution - step 1 of 12')" -eq 1 ]
    [ "$(count '== OMSHELL ==')" -eq 1 ]
    [ "$(count '== OM ECOSYSTEM ==')" -eq 3 ]
    [[ "$output" == *"6) Back to OM"* ]]
    # Cancelling OMI (exit 130) returns silently: no error dialog.
    [[ "$output" != *"stopped"* ]]
}

@test "menu: invalid selections are reported and the menu continues" {
    run "$OM" <<<$'9\nabc\n\n0\n4'
    [ "$status" -eq 0 ]
    [ "$(count 'Invalid selection')" -eq 4 ]
}

@test "menu: end of input and 'q' exit cleanly" {
    run "$OM" </dev/null
    [ "$status" -eq 0 ]
    run "$OM" <<<'q'
    [ "$status" -eq 0 ]
}

@test "menu: Update OM explains that a source tree is not an installed release" {
    run "$OM" <<<$'3\n4'
    [ "$status" -eq 0 ]
    [[ "$output" == *"[Update OM]"* ]]
    [[ "$output" == *"was not installed from a release"* ]]
    [[ "$output" == *"Installed version: $(cat "${OM_TEST_ROOT}/VERSION")"* ]]
    [ "$(count '== OM ECOSYSTEM ==')" -eq 2 ]
}

@test "menu: a failing module does not terminate OM" {
    fixture_modules failing good
    # 1 failing, 2 good, 3 Update OM, 4 Exit
    run "$OM" <<<$'1\n2\n4'
    [ "$status" -eq 0 ]
    [[ "$output" == *"[Failing Module stopped]"* ]]
    [[ "$output" == *"Failing Module failed with an error (exit code 1)."* ]]
    [[ "$output" == *"OM_MODULE_ID=good"* ]]
    [ "$(count '== OM ECOSYSTEM ==')" -eq 3 ]
}

@test "menu: incompatible modules are shown but cannot be selected" {
    fixture_modules good other-distro
    # 1 good, 2 other-distro (disabled), 3 Update OM, 4 Exit
    run "$OM" <<<$'2\n4'
    [ "$status" -eq 0 ]
    [[ "$output" == *"2) Other Distro [unavailable: not compatible with Arch Linux]"* ]]
    [[ "$output" == *"Option 2 is not available: not compatible with Arch Linux"* ]]
}

@test "menu: works with no modules installed" {
    export OM_MODULE_PATHS="${BATS_TEST_TMPDIR}/empty"
    run "$OM" <<<'2'
    [ "$status" -eq 0 ]
    [[ "$output" == *"1) Update OM"* ]]
    [[ "$output" == *"2) Exit"* ]]
}
