#!/usr/bin/env bats
# core/lib/exec.sh — gateway for system-changing commands.

load ../test_helper

setup() {
    om_test_env
    om_load_core
    LOG="${BATS_TEST_TMPDIR}/exec.log"
    om::log::init "$LOG"
    om::exec::set_dry_run false
}

@test "exec: runs the command without a shell and logs it" {
    local target="${BATS_TEST_TMPDIR}/a file; echo pwned"

    om::exec::run -- touch "$target"

    [ -e "$target" ]
    grep -qF 'exec: touch' "$LOG"
}

@test "exec: command output goes to the log, not the screen" {
    run om::exec::run -- printf 'hello from command\n'
    [ "$status" -eq 0 ]
    [ -z "$output" ]
    grep -qF 'hello from command' "$LOG"
}

@test "exec: returns the command's exit code and logs failures" {
    run om::exec::run -- false
    [ "$status" -eq 1 ]
    grep -qF 'exec failed (exit 1): false' "$LOG"
}

@test "exec: dry-run prints the command and changes nothing" {
    local target="${BATS_TEST_TMPDIR}/should-not-exist"
    om::exec::set_dry_run true

    run om::exec::run -- touch "$target"

    [ "$status" -eq 0 ]
    [ "$output" = "[dry-run] touch ${target}" ]
    [ ! -e "$target" ]
    grep -qF "dry-run: touch ${target}" "$LOG"
}

@test "exec: masked secrets never reach the log or the output" {
    # shellcheck disable=SC2016 # a literal '$' makes the secret harder to mask
    local secret='s3cr$t pass'
    om::exec::set_dry_run true

    run om::exec::run --mask "$secret" -- echo "user:${secret}"

    [[ "$output" != *"s3cr"* ]]
    [[ "$output" == *"***"* ]]
    run grep -c 's3cr' "$LOG"
    [ "$output" = "0" ]
}

@test "exec: stdin from a variable is delivered but never logged" {
    local payload="user:\$6\$hash"
    local out="${BATS_TEST_TMPDIR}/stdin.txt"

    om::exec::run --stdin-var payload -- dd of="$out" status=none

    [ "$(cat "$out")" = "$payload" ]
    # Byte for byte: no trailing newline is added (LUKS key files rely on it).
    [ "$(stat -c %s "$out")" -eq "${#payload}" ]
    grep -qF '[stdin redacted]' "$LOG"
    run grep -cF 'hash' "$LOG"
    [ "$output" = "0" ]
}

@test "exec: invalid usage is rejected" {
    run om::exec::run
    [ "$status" -eq 2 ]
    run om::exec::run --bogus -- true
    [ "$status" -eq 2 ]
    run om::exec::run --stdin-var 'bad name' -- true
    [ "$status" -eq 2 ]
    run om::exec::set_dry_run maybe
    [ "$status" -eq 1 ]
}
