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

# --- managed blocks -----------------------------------------------------

@test "fs: a managed block is appended, replaced in place and never duplicated" {
    local file="${BATS_TEST_TMPDIR}/home/.bash_profile"
    mkdir -p "$(dirname "$file")"
    printf '%s\n' '# mine' 'export A=1' >"$file"

    [ "$(om::fs::managed_block "$file" "OMS session" $'echo one\n' "$BACKUPS")" = "updated" ]
    [ "$(cat "$file")" = "# mine
export A=1

# BEGIN OMS session
echo one
# END OMS session" ]
    [ "$(cat "${BACKUPS}${file}")" = "# mine
export A=1" ]

    [ "$(om::fs::managed_block "$file" "OMS session" $'echo one\n' "$BACKUPS")" = "unchanged" ]

    [ "$(om::fs::managed_block "$file" "OMS session" $'echo two\n' "$BACKUPS")" = "updated" ]
    [ "$(grep -c 'BEGIN OMS session' "$file")" -eq 1 ]
    grep -qx 'echo two' "$file"
    run ! grep -qx 'echo one' "$file"
    grep -qx 'export A=1' "$file"
}

@test "fs: a managed block creates a missing file and keeps other blocks and the mode" {
    local file="${BATS_TEST_TMPDIR}/home/.profile"
    mkdir -p "$(dirname "$file")"

    [ "$(om::fs::managed_block "$file" "first" 'a=1' "$BACKUPS")" = "created" ]
    head -1 "$file" | grep -qx '# BEGIN first'
    [ ! -e "$BACKUPS" ]

    chmod 600 "$file"
    om::fs::managed_block "$file" "second" 'b=2' "$BACKUPS" >/dev/null
    om::fs::managed_block "$file" "first" 'a=3' "$BACKUPS" >/dev/null
    grep -qx 'a=3' "$file"
    grep -qx 'b=2' "$file"
    run stat -c %a "$file"
    [ "$output" = "600" ]
}

@test "fs: a managed block rejects unsafe arguments and respects dry-run" {
    local file="${BATS_TEST_TMPDIR}/home/.bash_profile"

    run om::fs::managed_block relative "x" 'a' "$BACKUPS"
    [ "$status" -eq 2 ]
    run om::fs::managed_block "$file" $'bad\nid' 'a' "$BACKUPS"
    [ "$status" -eq 2 ]
    run om::fs::managed_block "$file" "x" $'a\n# END x\nrm -rf ~' "$BACKUPS"
    [ "$status" -eq 2 ]

    om::exec::set_dry_run true
    run om::fs::managed_block "$file" "x" 'a' "$BACKUPS"
    [ "$status" -eq 0 ]
    [[ "$output" == *"created"* ]]
    [ ! -e "$file" ]
}
