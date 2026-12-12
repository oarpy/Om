#!/usr/bin/env bats
# OMI's side of the handoff to OM Core: keep the installed system mounted and
# describe it, then unmount it when asked. Nothing touches a real disk: the
# commands run in dry-run mode or are replaced by a recorder.

# Some globals set here are read by the code under test.
# shellcheck disable=SC2016,SC2034,SC2317,SC2329

load ../test_helper

setup() {
    om_test_env
    om_load_omi
    local -a errors=()
    omi::plan::load "${OM_FIXTURES}/omi/valid-plan.conf" errors
    omi::secrets::set user_password_hash '$6$salt$secrethash'
    omi::secrets::set luks_passphrase 'luks-secret-99'
    export OM_HANDOFF_FILE="${BATS_TEST_TMPDIR}/handoff.conf"
    OMI="${OM_TEST_ROOT}/modules/omi/main.sh"
}

@test "handoff: wanted only when OM asked for it and the installation is real" {
    om::exec::set_dry_run true
    run omi::handoff::wanted
    [ "$status" -eq 1 ]

    om::exec::set_dry_run false
    omi::handoff::wanted

    unset OM_HANDOFF_FILE
    run omi::handoff::wanted
    [ "$status" -eq 1 ]
}

@test "handoff: the file names the target, the user and the open volumes" {
    om::exec::set_dry_run false
    omi::plan::set home_disk /dev/disk/by-path/pci-0000:00:05.0
    omi::handoff::write

    [ "$OMI_HANDOFF_WRITTEN" -eq 1 ]
    run stat -c %a "$OM_HANDOFF_FILE"
    [ "$output" = "600" ]
    grep -qx 'handoff_version=1' "$OM_HANDOFF_FILE"
    grep -qx 'kind=target-system' "$OM_HANDOFF_FILE"
    grep -qx 'target=/mnt' "$OM_HANDOFF_FILE"
    grep -qx 'username=alice' "$OM_HANDOFF_FILE"
    # /home was opened after the root volume, so it is closed first.
    grep -qx 'volumes=omi-home,omi-root' "$OM_HANDOFF_FILE"
    run grep -c -e secrethash -e luks-secret-99 "$OM_HANDOFF_FILE"
    [ "$output" = "0" ]
}

@test "handoff: an unencrypted system has no volumes to close" {
    om::exec::set_dry_run false
    omi::plan::set encrypt false
    omi::handoff::write
    grep -qx 'volumes=' "$OM_HANDOFF_FILE"
}

@test "handoff: the finalize step leaves the system mounted for OM" {
    om::exec::set_dry_run false
    local log="${BATS_TEST_TMPDIR}/exec.log"
    : >"$log"
    om::exec::run() { printf '%s\n' "$*" >>"$log"; }

    omi::install::step::finalize

    [ "$OMI_HANDOFF_WRITTEN" -eq 1 ]
    run cat "$log"
    [[ "$output" != *"umount"* ]]
    [[ "$output" != *"cryptsetup close"* ]]
    [[ "$output" == *"install -D -m 0600 /dev/stdin ${OM_HANDOFF_FILE}"* ]]
}

@test "handoff: without OM the finalize step unmounts and closes as before" {
    unset OM_HANDOFF_FILE
    om::exec::set_dry_run false
    local log="${BATS_TEST_TMPDIR}/exec.log"
    : >"$log"
    om::exec::run() { printf '%s\n' "$*" >>"$log"; }

    omi::install::step::finalize

    [ "$OMI_HANDOFF_WRITTEN" -eq 0 ]
    run cat "$log"
    [[ "$output" == *"umount -R /mnt"* ]]
    [[ "$output" == *"cryptsetup close omi-root"* ]]
}

@test "handoff: a simulation never leaves anything for OM" {
    om::exec::set_dry_run true
    OMI_TRANSCRIPT=""
    omi::install::step::finalize >"${BATS_TEST_TMPDIR}/out.txt"
    [ "$OMI_HANDOFF_WRITTEN" -eq 0 ]
    [ ! -e "$OM_HANDOFF_FILE" ]
    grep -q "umount -R /mnt" "${BATS_TEST_TMPDIR}/out.txt"
}

@test "release: unmounts the target and closes the volumes in order" {
    printf '%s\n' handoff_version=1 kind=target-system target=/mnt username=alice \
        volumes=omi-home,omi-root >"$OM_HANDOFF_FILE"
    om::exec::set_dry_run true

    run omi::handoff::release "$OM_HANDOFF_FILE"
    [ "$status" -eq 0 ]
    [ "$(sed -n 's/^\[dry-run\] //p' <<<"$output")" = "umount -R /mnt
cryptsetup close omi-home
cryptsetup close omi-root" ]
}

@test "release: refuses a target or volume it did not create" {
    om::exec::set_dry_run true

    printf '%s\n' handoff_version=1 target=/mnt/../etc volumes= >"$OM_HANDOFF_FILE"
    run omi::handoff::release "$OM_HANDOFF_FILE"
    [ "$status" -eq 2 ]
    [[ "$output" != *"umount"* ]]

    printf '%s\n' handoff_version=1 target=/mnt 'volumes=cryptroot' >"$OM_HANDOFF_FILE"
    run omi::handoff::release "$OM_HANDOFF_FILE"
    [ "$status" -eq 2 ]
    [[ "$output" == *"unexpected volume: cryptroot"* ]]
    [[ "$output" != *"cryptsetup close"* ]]

    run omi::handoff::release "${BATS_TEST_TMPDIR}/missing.conf"
    [ "$status" -eq 2 ]
}

@test "omi: --release is part of the command line" {
    printf '%s\n' handoff_version=1 kind=target-system target=/mnt username=alice \
        volumes=omi-root >"$OM_HANDOFF_FILE"

    run "$OMI" --dry-run --release "$OM_HANDOFF_FILE"
    [ "$status" -eq 0 ]
    [[ "$output" == *"[dry-run] umount -R /mnt"* ]]
    [[ "$output" == *"[dry-run] cryptsetup close omi-root"* ]]

    run "$OMI" --release
    [ "$status" -eq 2 ]
    [[ "$output" == *"--release requires a file argument"* ]]

    run "$OMI" --help
    [[ "$output" == *"--release FILE"* ]]
}
