#!/usr/bin/env bats
# OMS placeholder: standalone behavior and module contract.

load ../test_helper

setup() {
    om_test_env
    OMS="${OM_TEST_ROOT}/modules/oms/main.sh"
}

@test "oms: --version and --help work standalone" {
    run "$OMS" --version
    [ "$status" -eq 0 ]
    [ "$output" = "oms 0.1.0" ]

    run "$OMS" --help
    [ "$status" -eq 0 ]
    [[ "$output" == *"OmShell 0.1.0"* ]]
}

@test "oms: unknown arguments are a usage error" {
    run "$OMS" --bogus
    [ "$status" -eq 2 ]
    [[ "$output" == *"oms: error: unknown argument: '--bogus'"* ]]
}

@test "oms: standalone menu offers Exit and returns 0" {
    run "$OMS" <<<$'1\n2'
    [ "$status" -eq 0 ]
    [[ "$output" == *"== OMSHELL =="* ]]
    [[ "$output" == *"[About OmShell]"* ]]
    [[ "$output" == *"2) Exit"* ]]
}

@test "oms: offers 'Back to OM' when launched by OM" {
    OM_LAUNCHED_BY=om run "$OMS" <<<'2'
    [ "$status" -eq 0 ]
    [[ "$output" == *"2) Back to OM"* ]]
}

@test "oms: end of input returns control cleanly" {
    run "$OMS" </dev/null
    [ "$status" -eq 0 ]
}

@test "oms: logs with its own tag" {
    local log="${BATS_TEST_TMPDIR}/oms.log"
    OM_LOG_FILE="$log" run "$OMS" <<<'2'
    grep -q "\[INFO\] \[oms\] OmShell 0.1.0 started (launched by: standalone)" "$log"
}

@test "oms: fails with INCOMPATIBLE when the shared library is missing" {
    local copy="${BATS_TEST_TMPDIR}/lonely/oms"
    mkdir -p "$copy"
    cp "${OM_TEST_ROOT}/modules/oms/"* "$copy/"

    run "$copy/main.sh" --version
    [ "$status" -eq 3 ]
    [[ "$output" == *"OM shared library not found"* ]]

    OM_LIB_DIR="${OM_TEST_ROOT}/core/lib" run "$copy/main.sh" --version
    [ "$status" -eq 0 ]
}
