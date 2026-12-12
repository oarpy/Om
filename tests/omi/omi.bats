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
# environment 1 (minimal), boot loader 2 (grub), disk 1 (sda), /home on the
# system disk (1), all the space (1), file system 2 (btrfs), encryption 2
# (LUKS) + passphrase.
WIZARD_INPUT=$'1\n\n\n\n\nalice\nhunter22\nhunter22\n1\n2\n1\n1\n1\n2\n2\nluks-pass-99\nluks-pass-99\n'
# Shortest complete run: no encryption.
QUICK_TAIL=$'alice\npw\npw\n1\n1\n1\n1\n1\n1\n1\n'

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
    [[ "$output" == *"Distribution - step 1 of 12"* ]]
    [[ "$output" == *"File system - step 12 of 12"* ]]
    [[ "$output" == *"Encryption - step 12 of 12"* ]]
    [[ "$output" == *"Disk (will be erased) - step 9 of 12"* ]]
    [[ "$output" == *"Home disk (will be erased) - step 10 of 12"* ]]
    [[ "$output" == *"Partition sizes - step 11 of 12"* ]]
    [[ "$output" == *"Plan saved to ${PLAN}"* ]]

    grep -qx 'distro=archlinux' "$PLAN"
    grep -qx 'keymap=us' "$PLAN"
    grep -qx 'timezone=UTC' "$PLAN"
    grep -qx 'hostname=om' "$PLAN"
    grep -qx 'username=alice' "$PLAN"
    grep -qx 'environment=minimal' "$PLAN"
    grep -qx 'bootloader=grub' "$PLAN"
    grep -qx 'disk=/dev/disk/by-id/ata-TEST_SSD_500_S1' "$PLAN"
    grep -qx 'home_disk=' "$PLAN"
    grep -qx 'root_size=' "$PLAN"
    grep -qx 'home_size=' "$PLAN"
    grep -qx 'filesystem=btrfs' "$PLAN"
    grep -qx 'encrypt=true' "$PLAN"
}

@test "omi: passwords and the passphrase never appear in output, log or plan" {
    local log="${BATS_TEST_TMPDIR}/omi.log"
    OM_LOG_FILE="$log" run "$OMI" --export-plan "$PLAN" <<<"$WIZARD_INPUT"
    [ "$status" -eq 0 ]
    [[ "$output" != *"hunter22"* ]]
    [[ "$output" != *"luks-pass-99"* ]]
    run grep -q -e hunter22 -e luks-pass-99 "$log"
    [ "$status" -eq 1 ]
    run grep -q -e hunter22 -e luks-pass-99 "$PLAN"
    [ "$status" -eq 1 ]
}

@test "omi: invalid answers are re-asked" {
    run "$OMI" --export-plan "$PLAN" <<<$'1\n\n\n\nBad Host\nmybox\nroot\n'"$QUICK_TAIL"
    [ "$status" -eq 0 ]
    [[ "$output" == *"Use lowercase letters, digits and '-'"* ]]
    [[ "$output" == *"not a system account"* ]]
    grep -qx 'hostname=mybox' "$PLAN"
}

@test "omi: going back returns to the previous step" {
    # keyboard step: q goes back to the distribution step.
    run "$OMI" --export-plan "$PLAN" <<<$'1\nq\n1\n\n\n\n\n'"$QUICK_TAIL"
    [ "$status" -eq 0 ]
    [ "$(grep -c 'Distribution - step 1 of 12' <<<"$output")" -eq 2 ]
}

@test "omi: backing out of the first step asks before leaving" {
    run "$OMI" <<<$'q\nn\nq\ny\n'
    [ "$status" -eq 130 ]
    [ "$(grep -c 'Leave the installer?' <<<"$output")" -eq 2 ]
}

@test "omi: --plan starts at the summary with the plan's values" {
    run "$OMI" --plan "${OM_FIXTURES}/omi/valid-plan.conf" <<<$'15\ny\n'
    [ "$status" -eq 0 ]
    [[ "$output" == *"== Installation summary =="* ]]
    [[ "$output" == *"Host name        testbox"* ]]
    [[ "$output" == *"User account     alice (password not set)"* ]]
    [[ "$output" == *"Environment      Minimal"* ]]
    [[ "$output" == *"Disk             TEST SSD 500  465.7 GiB  sata (erased)"* ]]
    [[ "$output" == *"Storage          btrfs, encrypted (passphrase not set)"* ]]
    [[ "$output" == *"14) Install (simulation) - Rehearse every installation step; nothing is changed"* ]]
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
    # 5 = host name -> newbox; 13 = save -> path; 15 = exit -> y
    run "$OMI" --plan "${OM_FIXTURES}/omi/valid-plan.conf" <<<"5"$'\n'"newbox"$'\n'"13"$'\n'"${saved}"$'\n'"15"$'\n'"y"$'\n'
    [ "$status" -eq 0 ]
    [[ "$output" == *"Plan saved to ${saved}"* ]]
    grep -qx 'hostname=newbox' "$saved"
    grep -qx 'username=alice' "$saved"
}

@test "omi: offers 'Exit (back to OM)' when launched by OM" {
    OM_LAUNCHED_BY=om run "$OMI" --plan "${OM_FIXTURES}/omi/valid-plan.conf" <<<$'15\ny\n'
    [ "$status" -eq 0 ]
    [[ "$output" == *"15) Exit (back to OM)"* ]]
}

@test "omi: fails with INCOMPATIBLE when the shared library is missing or too old" {
    local copy="${BATS_TEST_TMPDIR}/lonely/omi" fake="${BATS_TEST_TMPDIR}/old-lib"
    mkdir -p "$copy" "$fake"
    cp -r "${OM_TEST_ROOT}/modules/omi/." "$copy/"

    run "$copy/main.sh" --version
    [ "$status" -eq 3 ]
    [[ "$output" == *"OM shared library not found"* ]]

    printf '# an old shared layer without the 0.5.1 API\n' >"${fake}/shared.sh"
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

@test "omi: the disk step shows every disk; unusable ones are disabled with a reason" {
    run "$OMI" --export-plan "$PLAN" <<<$'1\n\n\n\n\nalice\npw\npw\n1\n1\n4\n6\n1\n1\n1\n1\n'
    [ "$status" -eq 0 ]
    [[ "$output" == *"1) TEST SSD 500  465.7 GiB  sata - Empty disk"* ]]
    [[ "$output" == *"2) TEST HDD 250  232.8 GiB  sata  [in use: simulation only] - Disk in use (/mnt/data is mounted). Contains: sdb1 ext4 232.8 GiB"* ]]
    [[ "$output" == *"4) ARCH ISO STICK  14.9 GiB  usb [unavailable: smaller than 20.0 GiB]"* ]]
    [[ "$output" == *"8) TEST READONLY  60.0 GiB  sata [unavailable: read-only device]"* ]]
    [[ "$output" == *"Option 4 is not available"* ]]
    grep -qx 'disk=/dev/disk/by-path/pci-0000:00:05.0' "$PLAN"
}

@test "omi: a short encryption passphrase is rejected" {
    run "$OMI" --export-plan "$PLAN" <<<$'1\n\n\n\n\nalice\npw\npw\n1\n1\n1\n1\n1\n1\n2\nshort\nlong-enough\nlong-enough\n'
    [ "$status" -eq 0 ]
    [[ "$output" == *"Use at least 8 characters"* ]]
    grep -qx 'encrypt=true' "$PLAN"
}

@test "omi: no usable disk stops the disk step with the reasons" {
    printf '%s\n' 'NAME="sde" PATH="/dev/sde" PKNAME="" TYPE="disk" SIZE="64424509440" RO="1" RM="0" TRAN="sata" MODEL="RO" SERIAL="" FSTYPE="" LABEL="" MOUNTPOINT=""' \
        >"${BATS_TEST_TMPDIR}/lsblk.txt"
    OMI_TEST_LSBLK="${BATS_TEST_TMPDIR}/lsblk.txt" run "$OMI" <<<$'1\n\n\n\n\nalice\npw\npw\n1\n1\n'
    [ "$status" -eq 130 ]
    [[ "$output" == *"No disk can be used for the installation."* ]]
    [[ "$output" == *"sde: read-only device"* ]]
}

@test "omi: a plan whose disk is not present is rejected" {
    sed 's|^disk=.*|disk=/dev/disk/by-id/ata-ELSEWHERE|' "${OM_FIXTURES}/omi/valid-plan.conf" >"$PLAN"
    run "$OMI" --plan "$PLAN" </dev/null
    [ "$status" -eq 2 ]
    [[ "$output" == *"disk: /dev/disk/by-id/ata-ELSEWHERE is not present on this system"* ]]
}

@test "omi: Install from the summary runs the whole simulated installation" {
    # summary: 14 = Install -> passwords -> ERASE sda -> result; 15 = exit -> y
    run "$OMI" --plan "${OM_FIXTURES}/omi/valid-plan.conf" \
        <<<$'14\nsecret1\nsecret1\nluks-pass-1\nluks-pass-1\nERASE sda\n15\ny\n'
    [ "$status" -eq 0 ]
    [[ "$output" == *"Erase disk (simulation: nothing will be erased)"* ]]
    [[ "$output" == *"[1/14] Checking the system"* ]]
    [[ "$output" == *"[14/14] Finishing"* ]]
    [[ "$output" == *"[Simulation complete]"* ]]

    local transcript
    transcript="$(ls "${XDG_DATA_HOME}/om/omi/"install-*.log)"
    grep -qF "[dry-run] sgdisk --zap-all /dev/disk/by-id/ata-TEST_SSD_500_S1" "$transcript"
    run grep -c -e secret1 -e luks-pass-1 "$transcript"
    [ "$output" = "0" ]
}

@test "omi: a wrong erase confirmation runs nothing" {
    run "$OMI" --plan "${OM_FIXTURES}/omi/valid-plan.conf" \
        <<<$'14\nsecret1\nsecret1\nluks-pass-1\nluks-pass-1\nERASE sdb\n15\ny\n'
    [ "$status" -eq 0 ]
    [[ "$output" == *"Nothing was changed"* ]]
    [[ "$output" != *"[1/14]"* ]]
    run ls "${XDG_DATA_HOME}/om/omi/"
    [[ "$output" != *"install-"* ]]
}

@test "omi: --experimental-install is accepted and still simulates off the live ISO" {
    run "$OMI" --experimental-install --plan "${OM_FIXTURES}/omi/valid-plan.conf" <<<$'15\ny\n'
    [ "$status" -eq 0 ]
    [[ "$output" == *"SIMULATION - nothing will be changed"* ]]
}

@test "omi: Omarchy is listed but points to its official ISO" {
    run "$OMI" --export-plan "$PLAN" <<<$'3\n1\n\n\n\n\nalice\npw\npw\n1\n1\n1\n1\n1\n1\n1\n'
    [ "$status" -eq 0 ]
    [[ "$output" == *"3) Omarchy [unavailable: Omarchy 4 installs only from its official ISO (omarchy.org)]"* ]]
    [[ "$output" == *"Option 3 is not available"* ]]
    grep -qx 'distro=archlinux' "$PLAN"
}
