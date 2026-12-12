#!/usr/bin/env bats
# OMI: choosing how much of each disk the partitions use (plan fields
# root_size and home_size, whole GiB). Simulation and the fake lsblk of
# tests/fixtures/omi only: nothing touches a real disk.

# Some globals set here are read by the code under test.
# shellcheck disable=SC2016,SC2034

load ../test_helper

SYSTEM_DISK="/dev/disk/by-id/ata-TEST_SSD_500_S1"
HOME_DISK="/dev/disk/by-path/pci-0000:00:05.0"

setup() {
    om_test_env
    om_load_omi
    # shellcheck source=modules/omi/tui/steps/disk.sh
    source "${OMI_DIR}/tui/steps/disk.sh"
    # shellcheck source=modules/omi/tui/steps/home.sh
    source "${OMI_DIR}/tui/steps/home.sh"
    # shellcheck source=modules/omi/tui/steps/sizes.sh
    source "${OMI_DIR}/tui/steps/sizes.sh"
    # shellcheck source=modules/omi/tui/summary.sh
    source "${OMI_DIR}/tui/summary.sh"
    local -a errors=()
    omi::plan::load "${OM_FIXTURES}/omi/valid-plan.conf" errors
    omi::secrets::set user_password_hash '$6$salt$secrethash'
    omi::secrets::set luks_passphrase 'luks-secret-99'
    omi::disks::probe
}

commands() {
    sed -n 's/^\[dry-run\] //p' "$OMI_TRANSCRIPT"
}

errors_of() {
    local -a found=()
    omi::plan::validate found || true
    printf '%s\n' "${found[@]}"
}

# --- the numbers ----------------------------------------------------------

@test "sizes: what each disk can hold, in whole GiB" {
    # 465.7 GiB disk: the ESP (1 GiB) and the table overhead come off the root.
    [ "$(omi::layout::max_root_gib /dev/sda)" = "464" ]
    # 64 GiB disk: only the table overhead comes off /home.
    [ "$(omi::layout::max_home_gib /dev/vda)" = "63" ]
}

@test "sizes: sgdisk gets the rest of the disk by default and +<n>G otherwise" {
    [ "$(omi::layout::end_spec "")" = "0" ]
    [ "$(omi::layout::end_spec 100)" = "+100G" ]
}

# --- the plan --------------------------------------------------------------

@test "sizes: they are saved and loaded with the plan, and old plans have none" {
    local file="${BATS_TEST_TMPDIR}/plan.conf"
    local -a errors=()

    [ -z "$(omi::plan::get root_size)" ]
    [ -z "$(omi::plan::get home_size)" ]

    omi::plan::set home_disk "$HOME_DISK"
    omi::plan::set root_size 100
    omi::plan::set home_size 50
    omi::plan::save "$file"
    grep -qx 'root_size=100' "$file"
    grep -qx 'home_size=50' "$file"

    omi::plan::reset
    omi::plan::load "$file" errors
    [ "$(omi::plan::get root_size)" = "100" ]
    [ "$(omi::plan::get home_size)" = "50" ]
}

@test "validate: sizes that fit are accepted" {
    omi::plan::set root_size 100
    [ -z "$(errors_of)" ]

    omi::plan::set home_disk "$HOME_DISK"
    omi::plan::set home_size 50
    [ -z "$(errors_of)" ]

    omi::plan::set root_size 464
    omi::plan::set home_size 63
    [ -z "$(errors_of)" ]
}

@test "validate: the root size must be a whole number that fits the disk" {
    local bad
    for bad in abc 10.5 -5 0 010 ' 20' 1000000; do
        omi::plan::set root_size "$bad"
        [[ "$(errors_of)" == *"root_size:"* ]] || { printf 'accepted: %s\n' "$bad" >&2; return 1; }
    done

    omi::plan::set root_size 9
    [[ "$(errors_of)" == *"root_size: 9 GiB is too small (at least 10 GiB)"* ]]

    omi::plan::set root_size 465
    [[ "$(errors_of)" == *"root_size: 465 GiB does not fit on the system disk (at most 464 GiB)"* ]]
}

@test "validate: the home size needs a home disk and must fit it" {
    omi::plan::set home_size 50
    [[ "$(errors_of)" == *"home_size: there is no separate home disk to size"* ]]

    omi::plan::set home_disk "$HOME_DISK"
    omi::plan::set home_size 64
    [[ "$(errors_of)" == *"home_size: 64 GiB does not fit on the home disk (at most 63 GiB)"* ]]

    omi::plan::set home_size abc
    [[ "$(errors_of)" == *"home_size: 'abc' is not a whole number of GiB"* ]]
}

# --- the layout ------------------------------------------------------------

@test "layout: the confirmation shows the chosen size and what stays free" {
    local -a lines=()
    omi::plan::set root_size 100

    omi::layout::describe lines
    [[ "${lines[*]}" == *"Partition 2: 100.0 GiB, LUKS2 encrypted, btrfs inside, mounted at /"* ]]
    [[ "${lines[*]}" == *"Left unallocated: 364.7 GiB"* ]]

    omi::plan::set root_size ""
    omi::layout::describe lines
    [[ "${lines[*]}" == *"Partition 2: about 464.7 GiB"* ]]
    [[ "${lines[*]}" != *"unallocated"* ]]
}

@test "layout: the home disk confirmation shows its size too" {
    local -a lines=()
    omi::plan::set home_disk "$HOME_DISK"
    omi::plan::set home_size 50

    omi::layout::describe_home lines
    [ "${lines[1]}" = "Partition 1: 50.0 GiB, LUKS2 encrypted, btrfs inside, mounted at /home" ]
    [[ "${lines[*]}" == *"Left unallocated: 13.9 GiB"* ]]
}

# --- the installation ------------------------------------------------------------

@test "install: the partitions have the chosen sizes" {
    om::exec::set_dry_run true
    omi::plan::set home_disk "$HOME_DISK"
    omi::plan::set root_size 100
    omi::plan::set home_size 50

    omi::install::run >/dev/null

    run commands
    [[ "$output" == *"sgdisk --new=1:0:+1024M --typecode=1:ef00 --change-name=1:EFI --new=2:0:+100G --typecode=2:8309 --change-name=2:root ${SYSTEM_DISK}"* ]]
    [[ "$output" == *"sgdisk --new=1:0:+50G --typecode=1:8309 --change-name=1:home ${HOME_DISK}"* ]]
}

@test "install: without sizes the partitions take all the space, as before" {
    om::exec::set_dry_run true
    omi::plan::set home_disk "$HOME_DISK"

    omi::install::run >/dev/null

    run commands
    [[ "$output" == *"--new=2:0:0 --typecode=2:8309"* ]]
    [[ "$output" == *"sgdisk --new=1:0:0 --typecode=1:8309 --change-name=1:home ${HOME_DISK}"* ]]
}

@test "install: sizes that no longer fit are refused before anything runs" {
    omi::plan::set root_size 465
    local -a errors=()
    run omi::plan::validate errors
    [ "$status" -eq 1 ]
}

# --- the wizard --------------------------------------------------------------------

@test "sizes step: 'Use all the space' clears both sizes" {
    omi::plan::set root_size 100
    omi::plan::set home_disk "$HOME_DISK"
    omi::plan::set home_size 50

    omi::step::sizes <<<'1' >/dev/null
    [ -z "$(omi::plan::get root_size)" ]
    [ -z "$(omi::plan::get home_size)" ]
}

@test "sizes step: choosing sizes asks for the root and, with a home disk, /home" {
    omi::plan::set home_disk "$HOME_DISK"

    run omi::step::sizes <<<$'2\n100\n50\n'
    [ "$status" -eq 0 ]
    [[ "$output" == *"Root partition (/) size in GiB (10 to 464)"* ]]
    [[ "$output" == *"Home partition (/home) size in GiB (1 to 63)"* ]]

    omi::step::sizes <<<$'2\n100\n50\n' >/dev/null
    [ "$(omi::plan::get root_size)" = "100" ]
    [ "$(omi::plan::get home_size)" = "50" ]
}

@test "sizes step: only the root is asked when /home stays on the system disk" {
    omi::plan::set home_disk ""
    omi::plan::set home_size 50

    omi::step::sizes <<<$'2\n200\n' >/dev/null
    [ "$(omi::plan::get root_size)" = "200" ]
    [ -z "$(omi::plan::get home_size)" ]
}

@test "sizes step: invalid answers are asked again; Enter takes the largest" {
    run omi::step::sizes <<<$'2\nabc\n9\n465\n150\n'
    [ "$status" -eq 0 ]
    [[ "$output" == *"Enter a whole number of GiB from 10 to 464"* ]]

    omi::step::sizes <<<$'2\n\n' >/dev/null
    [ "$(omi::plan::get root_size)" = "464" ]
}

@test "sizes step: an interrupted answer changes nothing" {
    omi::plan::set root_size 100
    # The input ends right after "Choose the sizes" (no here-string: it would add an Enter).
    run omi::step::sizes < <(printf '2\n')
    [ "$status" -eq 1 ]
    [ "$(omi::plan::get root_size)" = "100" ]
}

@test "sizes step: nothing to ask before a disk is chosen" {
    omi::plan::set disk ""
    run omi::step::sizes </dev/null
    [ "$status" -eq 3 ]
}

@test "disk and home steps: a size chosen for another disk is dropped" {
    om::exec::set_dry_run true
    omi::plan::set disk "$SYSTEM_DISK"
    omi::plan::set root_size 100
    omi::plan::set home_disk "$HOME_DISK"
    omi::plan::set home_size 50

    # Same system disk again: its size stays.
    omi::step::disk <<<'1' >/dev/null
    [ "$(omi::plan::get root_size)" = "100" ]

    # No separate /home any more: its size goes.
    omi::step::home <<<'1' >/dev/null
    [ -z "$(omi::plan::get home_disk)" ]
    [ -z "$(omi::plan::get home_size)" ]
}

@test "summary: shows the sizes" {
    [ "$(omi::summary::value sizes)" = "All the space" ]
    omi::plan::set root_size 100
    [ "$(omi::summary::value sizes)" = "Root 100 GiB" ]
    omi::plan::set home_disk "$HOME_DISK"
    [ "$(omi::summary::value sizes)" = "Root 100 GiB, /home the whole disk" ]
    omi::plan::set home_size 50
    omi::plan::set root_size ""
    [ "$(omi::summary::value sizes)" = "Root the rest of the disk, /home 50 GiB" ]
}
