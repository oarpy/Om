#!/usr/bin/env bats
# Layered configuration loading.

load ../test_helper

setup() {
    om_test_env
    om_load_core
}

@test "config: defaults are loaded and placeholders expanded" {
    om::config::load

    [ "$(om::config::get log_level)" = "info" ]
    [ "$(om::config::get color)" = "never" ] # OM_COLOR=never from the test env
    [ "$(om::config::get log_file)" = "${XDG_DATA_HOME}/om/logs/om.log" ]
    [ "$(om::config::get module_paths)" = "${OM_ROOT}/modules:${XDG_DATA_HOME}/om/modules" ]
    [ "$(om::config::get release_url)" = "https://install.oarpy.com/releases/om" ]
    [ "${#OM_CONFIG_WARNINGS[@]}" -eq 0 ]
}

@test "config: the release URL must be https and have no trailing slash" {
    OM_RELEASE_URL="https://mirror.example.invalid/om" om::config::load
    [ "$(om::config::get release_url)" = "https://mirror.example.invalid/om" ]

    local bad
    for bad in "http://mirror.example.invalid/om" "https://mirror.example.invalid/om/" "file:///srv/om"; do
        OM_RELEASE_URL="$bad" om::config::load
        [ "$(om::config::get release_url)" = "https://install.oarpy.com/releases/om" ]
        [ "${#OM_CONFIG_WARNINGS[@]}" -eq 1 ]
    done
}

@test "config: system < user < environment precedence" {
    om_system_config "log_level=debug" "log_file=/tmp/system.log"
    om_user_config "log_level=warn"

    om::config::load
    [ "$(om::config::get log_level)" = "warn" ]
    [ "$(om::config::get log_file)" = "/tmp/system.log" ]

    OM_LOG_LEVEL=error om::config::load
    [ "$(om::config::get log_level)" = "error" ]
}

@test "config: unknown keys and invalid values are ignored with warnings" {
    om_user_config "log_level=loud" "favourite_color=blue" "log_file=relative/path.log"

    om::config::load

    [ "$(om::config::get log_level)" = "info" ]
    [ "$(om::config::get log_file)" = "${XDG_DATA_HOME}/om/logs/om.log" ]
    [ "${#OM_CONFIG_WARNINGS[@]}" -eq 3 ]
}

@test "config: a malformed user file is ignored entirely" {
    om_user_config "log_level=warn" "garbage line"

    om::config::load

    [ "$(om::config::get log_level)" = "info" ]
    [[ "${OM_CONFIG_WARNINGS[0]}" == *"line 2: expected key=value; file ignored" ]]
}

@test "config: tilde paths are expanded, other shell syntax is not" {
    # shellcheck disable=SC2016 # literal shell syntax that must NOT expand
    om_user_config 'log_file=~/om.log' 'module_paths=$(id):/opt/x'

    om::config::load

    [ "$(om::config::get log_file)" = "${HOME}/om.log" ]
    # shellcheck disable=SC2016
    [ "$(om::config::get module_paths)" = '$(id):/opt/x' ]
}

@test "config: missing defaults is a fatal error" {
    local fake_root="${BATS_TEST_TMPDIR}/fake-root"
    mkdir -p "${fake_root}/config"

    OM_ROOT="$fake_root" run om::config::load
    [ "$status" -eq 1 ]
}
