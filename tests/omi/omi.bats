#!/usr/bin/env bats
# OMI entry point: CLI, simulation mode, wizard, summary and plan files.
# All runs are non-root and outside the live ISO, so OMI always simulates.

load ../test_helper

setup() {
    om_test_env
    OMI="${OM_TEST_ROOT}/modules/omi/main.sh"
    PLAN="${BATS_TEST_TMPDIR}/plan.conf"
}

# Answers for a complete wizard run in plain mode:
# distro 1, keep keymap/locale/time zone/host name, user alice + password,
# environment 2 (desktop), boot loader 2 (grub).
WIZARD_INPUT=$'1\n\n\n\n\nalice\nhunter22\nhunter22\n2\n2\n'

@test "omi: --version and --help" {
    run "$OMI" --version
    [ "$status" -eq 0 ]
    [ "$output" = "omi $(om_module_version omi)" ]

    run "$OMI" --help
    [ "$status" -eq 0 ]
    [[ "$output" == *"--plan FILE"* ]]
    [[ "$output" == *"--export-plan FILE"* ]]
}

@test "omi: invalid arguments are usage errors" {
    run "$OMI" --bogus
    [ "$status" -eq 2 ]
    [[ "$output" == *"omi: error: unknown argument: '--bogus'"* ]]

    run "$OMI" --plan
    [ "$status" -eq 2 ]
    run "$OMI" --export-plan relative.conf
    [ "$status" -eq 2 ]
}

@test "omi: explains why it runs in simulation mode" {
    run "$OMI" --dry-run </dev/null
    [[ "$output" == *"[Simulation mode]"* ]]
    [[ "$output" == *"- --dry-run was requested"* ]]
    [[ "$output" == *"- not running from the Arch Linux live ISO"* ]]
    [[ "$output" == *"- not running as root"* ]]
    [[ "$output" == *"SIMULATION - nothing will be changed"* ]]
}

@test "omi: end of input cancels the wizard with the CANCELLED code" {
    run "$OMI" </dev/null
    [ "$status" -eq 130 ]
}

@test "omi: the wizard walks every step and exports the plan" {
    run "$OMI" --export-plan "$PLAN" <<<"$WIZARD_INPUT"
    [ "$status" -eq 0 ]
    [[ "$output" == *"Distribution - step 1 of 8"* ]]
    [[ "$output" == *"Boot loader - step 8 of 8"* ]]
    [[ "$output" == *"Plan saved to ${PLAN}"* ]]

    grep -qx 'distro=archlinux' "$PLAN"
    grep -qx 'keymap=us' "$PLAN"
    grep -qx 'timezone=UTC' "$PLAN"
    grep -qx 'hostname=om' "$PLAN"
    grep -qx 'username=alice' "$PLAN"
    grep -qx 'environment=desktop' "$PLAN"
    grep -qx 'bootloader=grub' "$PLAN"
}

@test "omi: the password never appears in output, log or plan" {
    local log="${BATS_TEST_TMPDIR}/omi.log"
    OM_LOG_FILE="$log" run "$OMI" --export-plan "$PLAN" <<<"$WIZARD_INPUT"
    [ "$status" -eq 0 ]
    [[ "$output" != *"hunter22"* ]]
    run grep -q hunter22 "$log"
    [ "$status" -eq 1 ]
    run grep -q hunter22 "$PLAN"
    [ "$status" -eq 1 ]
}

@test "omi: invalid answers are re-asked" {
    run "$OMI" --export-plan "$PLAN" <<<$'1\n\n\n\nBad Host\nmybox\nroot\nalice\npw\npw\n1\n1\n'
    [ "$status" -eq 0 ]
    [[ "$output" == *"Use lowercase letters, digits and '-'"* ]]
    [[ "$output" == *"not a system account"* ]]
    grep -qx 'hostname=mybox' "$PLAN"
}

@test "omi: going back returns to the previous step" {
    # keyboard step: q goes back to the distribution step.
    run "$OMI" --export-plan "$PLAN" <<<$'1\nq\n1\n\n\n\n\nalice\npw\npw\n1\n1\n'
    [ "$status" -eq 0 ]
    [ "$(grep -c 'Distribution - step 1 of 8' <<<"$output")" -eq 2 ]
}

@test "omi: backing out of the first step asks before leaving" {
    run "$OMI" <<<$'q\nn\nq\ny\n'
    [ "$status" -eq 130 ]
    [ "$(grep -c 'Leave the installer?' <<<"$output")" -eq 2 ]
}

@test "omi: --plan starts at the summary with the plan's values" {
    run "$OMI" --plan "${OM_FIXTURES}/omi/valid-plan.conf" <<<$'12\ny\n'
    [ "$status" -eq 0 ]
    [[ "$output" == *"== Installation summary =="* ]]
    [[ "$output" == *"Host name        testbox"* ]]
    [[ "$output" == *"User account     alice (password not set)"* ]]
    [[ "$output" == *"Environment      Desktop (KDE Plasma)"* ]]
    [[ "$output" == *"Install [unavailable: Disk setup and installation arrive in phases 2.3 and 2.4]"* ]]
    [[ "$output" != *"Distribution - step"* ]]
}

@test "omi: an invalid plan is rejected with its errors" {
    sed 's/^hostname=.*/hostname=-bad-/' "${OM_FIXTURES}/omi/valid-plan.conf" >"$PLAN"
    run "$OMI" --plan "$PLAN" </dev/null
    [ "$status" -eq 2 ]
    [[ "$output" == *"[Invalid plan]"* ]]
    [[ "$output" == *"hostname: '-bad-' is not a valid host name"* ]]
}

@test "omi: the summary edits a step and saves the plan" {
    local saved="${BATS_TEST_TMPDIR}/saved/plan.conf"
    # 5 = host name -> newbox; 10 = save -> path; 12 = exit -> y
    run "$OMI" --plan "${OM_FIXTURES}/omi/valid-plan.conf" <<<"5"$'\n'"newbox"$'\n'"10"$'\n'"${saved}"$'\n'"12"$'\n'"y"$'\n'
    [ "$status" -eq 0 ]
    [[ "$output" == *"Plan saved to ${saved}"* ]]
    grep -qx 'hostname=newbox' "$saved"
    grep -qx 'username=alice' "$saved"
}

@test "omi: offers 'Exit (back to OM)' when launched by OM" {
    OM_LAUNCHED_BY=om run "$OMI" --plan "${OM_FIXTURES}/omi/valid-plan.conf" <<<$'12\ny\n'
    [ "$status" -eq 0 ]
    [[ "$output" == *"12) Exit (back to OM)"* ]]
}

@test "omi: fails with INCOMPATIBLE when the shared library is missing or too old" {
    local copy="${BATS_TEST_TMPDIR}/lonely/omi" fake="${BATS_TEST_TMPDIR}/old-lib"
    mkdir -p "$copy" "$fake"
    cp -r "${OM_TEST_ROOT}/modules/omi/." "$copy/"

    run "$copy/main.sh" --version
    [ "$status" -eq 3 ]
    [[ "$output" == *"OM shared library not found"* ]]

    printf '# an old shared layer without the 0.3.0 API\n' >"${fake}/shared.sh"
    OM_LIB_DIR="$fake" run "$copy/main.sh" --version
    [ "$status" -eq 3 ]
    [[ "$output" == *"too old"* ]]

    OM_LIB_DIR="${OM_TEST_ROOT}/core/lib" run "$copy/main.sh" --version
    [ "$status" -eq 0 ]
}

@test "omi: missing system data is reported as INCOMPATIBLE" {
    OMI_LOCALES_FILE="${BATS_TEST_TMPDIR}/none" run "$OMI" </dev/null
    [ "$status" -eq 3 ]
    [[ "$output" == *"no UTF-8 locales found"* ]]
}
