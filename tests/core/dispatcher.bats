#!/usr/bin/env bats
# Module dispatching and the exit-code contract.

load ../test_helper

setup() {
    om_test_env
    om_load_core_with_fixtures
    om::log::init "${BATS_TEST_TMPDIR}/om.log"
    om::registry::discover
}

@test "dispatcher: passes the environment contract and arguments" {
    run om::dispatcher::run good --flag value
    [ "$status" -eq 0 ]
    [[ "$output" == *"OM_MODULE_ID=good"* ]]
    [[ "$output" == *"OM_LAUNCHED_BY=om"* ]]
    [[ "$output" == *"OM_LIB_DIR=${OM_ROOT}/core/lib"* ]]
    [[ "$output" == *"OM_API_VERSION=1"* ]]
    [[ "$output" == *"OM_MODULE_DIR=${OM_FIXTURES}/modules/good"* ]]
    [[ "$output" == *"ARGS=--flag value"* ]]
}

@test "dispatcher: returns the module's exit code without exiting OM" {
    run om::dispatcher::run failing
    [ "$status" -eq 1 ]

    FIXTURE_EXIT_CODE=130 run om::dispatcher::run good
    [ "$status" -eq 130 ]
}

@test "dispatcher: unknown modules are a usage error" {
    run om::dispatcher::run does-not-exist
    [ "$status" -eq 2 ]
    [[ "$output" == *"unknown module: 'does-not-exist'"* ]]
}

@test "dispatcher: incompatible modules are never launched" {
    run om::dispatcher::run other-distro
    [ "$status" -eq 3 ]
    [[ "$output" == *"module 'other-distro' cannot run: not compatible with Arch Linux"* ]]
}

@test "dispatcher: module runs are logged" {
    om::dispatcher::run failing >/dev/null || true

    run cat "${BATS_TEST_TMPDIR}/om.log"
    [[ "$output" == *"launching module failing 1.0.0"* ]]
    [[ "$output" == *"module failing failed with an error (exit 1)"* ]]
}
