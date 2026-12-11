#!/usr/bin/env bats
# Shared library: key=value parser, validation and logging.

load ../test_helper

setup() {
    om_test_env
    om_load_core
}

@test "kv: parses keys, trims whitespace, strips quotes, skips comments" {
    local file="${BATS_TEST_TMPDIR}/sample.conf"
    printf '%s\n' '# comment' '' '  name =  Om Shell  ' 'quoted="a b"' "single='c d'" 'hash=value # literal' >"$file"
    local -A out=()

    om::kv::parse "$file" out

    [ "${out[name]}" = "Om Shell" ]
    [ "${out[quoted]}" = "a b" ]
    [ "${out[single]}" = "c d" ]
    [ "${out[hash]}" = "value # literal" ]
    [ "${#out[@]}" -eq 4 ]
}

@test "kv: never executes values" {
    local file="${BATS_TEST_TMPDIR}/evil.conf"
    local marker="${BATS_TEST_TMPDIR}/pwned"
    # shellcheck disable=SC2016 # literal shell syntax that must NOT expand
    printf 'key=$(touch %s)\nother=`touch %s`\n' "$marker" "$marker" >"$file"
    local -A out=()

    om::kv::parse "$file" out

    [ ! -e "$marker" ]
    [ "${out[key]}" = "\$(touch ${marker})" ]
}

@test "kv: rejects lines without '=' and reports the line number" {
    local file="${BATS_TEST_TMPDIR}/bad.conf"
    printf 'ok=1\nnot valid\n' >"$file"
    local -A out=()
    local err=""

    run om::kv::parse "$file" out err
    [ "$status" -eq 1 ]

    om::kv::parse "$file" out err || true
    [ "$err" = "line 2: expected key=value" ]
}

@test "kv: rejects invalid keys and missing files" {
    local file="${BATS_TEST_TMPDIR}/bad-key.conf"
    printf 'bad-key=1\n' >"$file"
    local -A out=()

    run om::kv::parse "$file" out
    [ "$status" -eq 1 ]
    run om::kv::parse "${BATS_TEST_TMPDIR}/missing.conf" out
    [ "$status" -eq 1 ]
}

@test "validate: module ids, semver and relative paths" {
    om::validate::module_id omi
    om::validate::module_id my-module2
    run ! om::validate::module_id Omi
    run ! om::validate::module_id "1abc"
    run ! om::validate::module_id "a b"

    om::validate::semver 1.2.3
    run ! om::validate::semver 1.2
    run ! om::validate::semver 01.2.3

    om::validate::relative_path main.sh
    om::validate::relative_path bin/run.sh
    run ! om::validate::relative_path /etc/passwd
    run ! om::validate::relative_path ../x.sh
    run ! om::validate::relative_path a/../../x.sh
    run ! om::validate::relative_path 'a;rm.sh'
}

@test "validate: version_ge compares numerically" {
    om::validate::version_ge 0.1.0 0.1.0
    om::validate::version_ge 0.10.0 0.9.9
    om::validate::version_ge 1.0.0 0.99.99
    run ! om::validate::version_ge 0.1.0 0.2.0
}

@test "log: writes leveled lines to the file and filters by level" {
    local file="${BATS_TEST_TMPDIR}/logs/test.log"

    om::log::init "$file"
    om::log::set_level warn
    om::log::info "hidden"
    om::log::warn "visible"$'\n'"second line"

    run cat "$file"
    [ "${#lines[@]}" -eq 1 ]
    [[ "${lines[0]}" == *"[WARN] [om] visible second line" ]]
}

@test "log: init fails cleanly on an unwritable location" {
    run om::log::init "/proc/om-cannot-write/om.log"
    [ "$status" -eq 1 ]
    [ -z "$(om::log::file)" ]
}

@test "errors: describe covers the contract exit codes" {
    [ "$(om::error::describe 0)" = "completed" ]
    [ "$(om::error::describe 3)" = "is not compatible with this environment" ]
    [ "$(om::error::describe 42)" = "exited with unexpected code 42" ]
}

@test "kv: write is atomic, private, sorted and round-trips" {
    local file="${BATS_TEST_TMPDIR}/conf/settings.conf"
    # shellcheck disable=SC2034 # passed by name
    local -A data=([zeta]="last one" [alpha]="1" [path]="/a/b") back=()

    om::kv::write "$file" data "Written by a test"

    [ "$(stat -c %a "$file")" = "600" ]
    run cat "$file"
    [ "${lines[0]}" = "# Written by a test" ]
    [ "${lines[1]}" = "alpha=1" ]
    [ "${lines[3]}" = "zeta=last one" ]
    om::kv::parse "$file" back
    [ "${back[path]}" = "/a/b" ]
    [ "$(find "$(dirname "$file")" -name '.kv.*' | wc -l)" -eq 0 ]
}

@test "kv: write rejects bad keys, newlines and relative paths" {
    # shellcheck disable=SC2034 # passed by name
    local -A bad_key=([bad-key]=1) bad_value=([key]=$'two\nlines') ok=([key]=1)
    run om::kv::write "${BATS_TEST_TMPDIR}/a.conf" bad_key
    [ "$status" -eq 1 ]
    run om::kv::write "${BATS_TEST_TMPDIR}/b.conf" bad_value
    [ "$status" -eq 1 ]
    run om::kv::write "relative.conf" ok
    [ "$status" -eq 1 ]
}
