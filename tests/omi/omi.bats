#!/usr/bin/env bats
# OMI placeholder: standalone behavior and module contract.

load ../test_helper

setup() {
    om_test_env
    OMI="${OM_TEST_ROOT}/modules/omi/main.sh"
}

@test "omi: --version and --help work standalone" {
    run "$OMI" --version
    [ "$status" -eq 0 ]
    [ "$output" = "omi 0.1.0" ]

    run "$OMI" --help
    [ "$status" -eq 0 ]
    [[ "$output" == *"OmInstaller 0.1.0"* ]]
}

@test "omi: unknown arguments are a usage error" {
    run "$OMI" --bogus
    [ "$status" -eq 2 ]
    [[ "$output" == *"omi: error: unknown argument: '--bogus'"* ]]
}

@test "omi: standalone menu offers Exit and returns 0" {
    run "$OMI" <<<$'1\n2'
    [ "$status" -eq 0 ]
    [[ "$output" == *"== OMINSTALLER =="* ]]
    [[ "$output" == *"[About OmInstaller]"* ]]
    [[ "$output" == *"2) Exit"* ]]
}

@test "omi: offers 'Back to OM' when launched by OM" {
    OM_LAUNCHED_BY=om run "$OMI" <<<'2'
    [ "$status" -eq 0 ]
    [[ "$output" == *"2) Back to OM"* ]]
}

@test "omi: end of input returns control cleanly" {
    run "$OMI" </dev/null
    [ "$status" -eq 0 ]
}

@test "omi: logs with its own tag" {
    local log="${BATS_TEST_TMPDIR}/omi.log"
    OM_LOG_FILE="$log" run "$OMI" <<<'2'
    grep -q "\[INFO\] \[omi\] OmInstaller 0.1.0 started (launched by: standalone)" "$log"
}

@test "omi: fails with INCOMPATIBLE when the shared library is missing" {
    local copy="${BATS_TEST_TMPDIR}/lonely/omi"
    mkdir -p "$copy"
    cp "${OM_TEST_ROOT}/modules/omi/"* "$copy/"

    run "$copy/main.sh" --version
    [ "$status" -eq 3 ]
    [[ "$output" == *"OM shared library not found"* ]]

    OM_LIB_DIR="${OM_TEST_ROOT}/core/lib" run "$copy/main.sh" --version
    [ "$status" -eq 0 ]
}
