#!/usr/bin/env bats
# Module discovery and metadata.

load ../test_helper

setup() {
    om_test_env
    om_load_core_with_fixtures
    om::registry::discover
}

invalid_reason_for() {
    local entry
    for entry in "${OM_REGISTRY_INVALID[@]}"; do
        if [[ "$entry" == *"/$1/module.conf: "* ]]; then
            printf '%s' "${entry#*module.conf: }"
            return 0
        fi
    done
    return 1
}

@test "registry: valid modules are discovered in alphabetical order" {
    run om::registry::ids
    [ "${lines[0]}" = "arch-only" ]
    [ "${lines[1]}" = "failing" ]
    [[ " ${lines[*]} " == *" good "* ]]
}

@test "registry: metadata is exposed without module logic" {
    [ "$(om::registry::get good name)" = "Good Module" ]
    [ "$(om::registry::get good version)" = "1.0.0" ]
    [ "$(om::registry::get good entry)" = "${OM_FIXTURES}/modules/good/main.sh" ]
    [ "$(om::registry::get good status)" = "available" ]
    [ "$(om::registry::get good compatible_envs)" = "any" ]
}

@test "registry: environment compatibility uses distro id and live ISO marker" {
    [ "$(om::registry::get arch-only status)" = "available" ]
    [ "$(om::registry::get other-distro status)" = "incompatible" ]
    [ "$(om::registry::get other-distro reason)" = "not compatible with Arch Linux" ]
}

@test "registry: incompatible modules record the reason" {
    [ "$(om::registry::get future-api reason)" = "requires module API v99 (this OM provides v1)" ]
    [ "$(om::registry::get newer-om reason)" = "requires OM 99.0.0 or newer (installed: ${OM_VERSION})" ]
    [ "$(om::registry::get missing-cmd reason)" = "missing required command: om-fixture-command-that-does-not-exist" ]
}

@test "registry: root requirement is enforced for non-root users" {
    if (( EUID == 0 )); then
        skip "running as root"
    fi
    [ "$(om::registry::get needs-root status)" = "incompatible" ]
    [ "$(om::registry::get needs-root reason)" = "requires root privileges" ]
}

@test "registry: broken manifests are rejected with a reason" {
    [ "$(invalid_reason_for broken)" = "line 2: expected key=value" ]
    [ "$(invalid_reason_for wrong-dir)" = "id 'mismatch' must match its directory name" ]
    [ "$(invalid_reason_for no-entry)" = "entry point not found: main.sh" ]
    [ "$(invalid_reason_for escape)" = "entry must be a relative path inside the module" ]
    [ "$(invalid_reason_for missing-field)" = "missing required field 'description'" ]

    run ! om::registry::has broken
    run ! om::registry::has mismatch
}

@test "registry: first module path wins on duplicate ids" {
    local second="${BATS_TEST_TMPDIR}/more-modules"
    mkdir -p "$second"
    cp -r "${OM_FIXTURES}/modules/good" "$second/"
    # shellcheck disable=SC2034,SC2154 # OM_CONFIG is an associative array from core/config.sh
    OM_CONFIG[module_paths]="${OM_FIXTURES}/modules:${second}"

    om::registry::discover

    [ "$(om::registry::get good dir)" = "${OM_FIXTURES}/modules/good" ]
    [[ "${OM_REGISTRY_INVALID[*]}" == *"duplicate id 'good'"* ]]
}

@test "registry: missing module paths are skipped" {
    # shellcheck disable=SC2034,SC2154 # OM_CONFIG is an associative array from core/config.sh
    OM_CONFIG[module_paths]="${BATS_TEST_TMPDIR}/nope:${OM_FIXTURES}/modules"

    om::registry::discover

    om::registry::has good
}

@test "registry: the real OMI and OMS modules are available" {
    # shellcheck disable=SC2034,SC2154 # OM_CONFIG is an associative array from core/config.sh
    OM_CONFIG[module_paths]="${OM_ROOT}/modules"

    om::registry::discover

    run om::registry::ids available
    [ "$output" = $'omi\noms' ]
    [ "${#OM_REGISTRY_INVALID[@]}" -eq 0 ]
}
