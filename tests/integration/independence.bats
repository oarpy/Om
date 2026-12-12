#!/usr/bin/env bats
# Architectural guarantees: OMI and OMS are independent of each other and of
# Core internals; they only need the shared layer (core/lib + core/tui).

load ../test_helper

setup() {
    om_test_env
}

# Builds a minimal tree with the shared layer and a single module.
isolated_tree() {
    local module="$1" tree="${BATS_TEST_TMPDIR}/tree"
    mkdir -p "${tree}/core" "${tree}/modules"
    cp -r "${OM_TEST_ROOT}/core/lib" "${OM_TEST_ROOT}/core/tui" "${tree}/core/"
    cp -r "${OM_TEST_ROOT}/modules/${module}" "${tree}/modules/"
    printf '%s' "$tree"
}

@test "independence: OMI never references OMS" {
    run grep -rniE '\boms\b|omshell|modules/oms' "${OM_TEST_ROOT}/modules/omi"
    [ "$status" -eq 1 ]
}

@test "independence: OMS never references OMI" {
    run grep -rniE '\bomi\b|ominstaller|modules/omi' "${OM_TEST_ROOT}/modules/oms"
    [ "$status" -eq 1 ]
}

@test "independence: modules only use the shared layer of Core" {
    run grep -rnE 'core/(main|config|environment|registry|dispatcher)\.sh|om::(registry|dispatcher|config|env|menu|main)::' \
        "${OM_TEST_ROOT}/modules"
    [ "$status" -eq 1 ]
}

@test "independence: installing and updating OM belongs to Core alone" {
    run grep -rnE 'core/release|om::release::|bootstrap/' "${OM_TEST_ROOT}/modules" \
        --include='*.sh' --include='*.conf'
    [ "$status" -eq 1 ]
    # The remote installer knows nothing about the modules.
    run grep -niE '\b(omi|oms)\b|modules/' "${OM_TEST_ROOT}/bootstrap/install.sh"
    [ "$status" -eq 1 ]
}

@test "independence: OMI runs with only the shared layer and itself" {
    local tree
    tree="$(isolated_tree omi)"
    [ ! -e "${tree}/modules/oms" ]

    run "${tree}/modules/omi/main.sh" --export-plan "${BATS_TEST_TMPDIR}/plan.conf" \
        <<<$'1\n\n\n\n\nalice\npw\npw\n1\n1\n1\n1\n1\n1\n1\n'
    [ "$status" -eq 0 ]
    [[ "$output" == *"Distribution - step 1 of 12"* ]]
    [ -f "${BATS_TEST_TMPDIR}/plan.conf" ]
}

@test "independence: OMS runs with only the shared layer and itself" {
    local tree
    tree="$(isolated_tree oms)"
    [ ! -e "${tree}/modules/omi" ]

    run "${tree}/modules/oms/main.sh" <<<'6'
    [ "$status" -eq 0 ]
    [[ "$output" == *"== OMSHELL =="* ]]
}
