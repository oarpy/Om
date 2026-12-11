#!/usr/bin/env bats
# core/lib/filesystem.sh — idempotent deployment with backups.

load ../test_helper

setup() {
    om_test_env
    om_load_core
    om::log::init "${BATS_TEST_TMPDIR}/om.log"
    SRC="${BATS_TEST_TMPDIR}/src.conf"
    DEST="${BATS_TEST_TMPDIR}/home/.config/app/app.conf"
    BACKUPS="${BATS_TEST_TMPDIR}/backups"
    printf 'new=1\n' >"$SRC"
}

@test "fs: deploy creates, then reports unchanged" {
    [ "$(om::fs::deploy "$SRC" "$DEST" "$BACKUPS")" = "created" ]
    om::fs::same "$SRC" "$DEST"
    [ "$(om::fs::deploy "$SRC" "$DEST" "$BACKUPS")" = "unchanged" ]
    [ ! -e "$BACKUPS" ]
}

@test "fs: an existing different file is backed up before updating" {
    mkdir -p "$(dirname "$DEST")"
    printf 'mine=1\n' >"$DEST"

    [ "$(om::fs::deploy "$SRC" "$DEST" "$BACKUPS")" = "updated" ]
    [ "$(cat "$DEST")" = "new=1" ]
    [ "$(cat "${BACKUPS}${DEST}")" = "mine=1" ]

    om::fs::restore "$DEST" "$BACKUPS"
    [ "$(cat "$DEST")" = "mine=1" ]
}

@test "fs: dry-run changes nothing" {
    om::exec::set_dry_run true
    run om::fs::deploy "$SRC" "$DEST" "$BACKUPS"
    [ "$status" -eq 0 ]
    [[ "$output" == *"created"* ]]
    [ ! -e "$DEST" ]
}

@test "fs: invalid arguments are rejected" {
    run om::fs::deploy "${BATS_TEST_TMPDIR}/missing" "$DEST" "$BACKUPS"
    [ "$status" -eq 1 ]
    run om::fs::deploy "$SRC" "relative/dest" "$BACKUPS"
    [ "$status" -eq 2 ]
    run om::fs::restore "$DEST" "$BACKUPS"
    [ "$status" -eq 1 ]
}
