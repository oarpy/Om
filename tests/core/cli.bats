#!/usr/bin/env bats
# The `om` executable: commands, arguments and exit codes.

load ../test_helper

setup() {
    om_test_env
    OM="${OM_TEST_ROOT}/om"
}

@test "cli: --version prints the VERSION file" {
    run "$OM" --version
    [ "$status" -eq 0 ]
    [ "$output" = "om $(cat "${OM_TEST_ROOT}/VERSION")" ]
}

@test "cli: --help prints usage" {
    run "$OM" --help
    [ "$status" -eq 0 ]
    [[ "$output" == "Usage: om [command]"* ]]
}

@test "cli: unknown commands exit with a usage error" {
    run "$OM" frobnicate
    [ "$status" -eq 2 ]
    [[ "$output" == *"unknown command: 'frobnicate'"* ]]
}

@test "cli: list shows OMI and OMS as available" {
    run "$OM" list
    [ "$status" -eq 0 ]
    [[ "${lines[1]}" =~ ^omi\ +OmInstaller\ +$(om_module_version omi)\ +available ]]
    [[ "${lines[2]}" =~ ^oms\ +OmShell\ +$(om_module_version oms)\ +available ]]
}

@test "cli: list reports invalid manifests from extra module paths" {
    OM_MODULE_PATHS="${OM_FIXTURES}/modules" run "$OM" list
    [ "$status" -eq 0 ]
    [[ "$output" == *"Invalid module manifests:"* ]]
    [[ "$output" == *"other-distro"*"incompatible"*"not compatible with Arch Linux"* ]]
}

@test "cli: list and menu take no arguments" {
    run "$OM" list extra
    [ "$status" -eq 2 ]
}

@test "cli: run launches a module directly and propagates its exit code" {
    run "$OM" run omi --version
    [ "$status" -eq 0 ]
    [ "$output" = "omi $(om_module_version omi)" ]

    OM_MODULE_PATHS="${OM_FIXTURES}/modules" run "$OM" run failing
    [ "$status" -eq 1 ]
}

@test "cli: run requires a known module id" {
    run "$OM" run
    [ "$status" -eq 2 ]
    run "$OM" run nope
    [ "$status" -eq 2 ]
}

@test "cli: a symlinked executable resolves OM_ROOT" {
    ln -s "$OM" "${BATS_TEST_TMPDIR}/om-link"
    run "${BATS_TEST_TMPDIR}/om-link" list
    [ "$status" -eq 0 ]
    [[ "$output" == *"OmInstaller"* ]]
}

@test "cli: writes its log to the configured location" {
    run "$OM" list
    [ -s "${XDG_DATA_HOME}/om/logs/om.log" ]
    grep -q "module discovery: 2 valid, 0 invalid" "${XDG_DATA_HOME}/om/logs/om.log"
}
