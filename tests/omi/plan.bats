#!/usr/bin/env bats
# OMI internals: catalog, data sources, validation and the plan model.

# Literal crypt hashes ('$6$...') are single-quoted on purpose.
# shellcheck disable=SC2016

load ../test_helper

setup() {
    om_test_env
    om_load_omi
}

@test "catalog: Arch and CachyOS are available; Omarchy is listed as unavailable" {
    [ "${OMI_DISTRO_IDS[*]}" = "archlinux cachyos omarchy" ]
    [ "$(omi::catalog::distro archlinux available)" = "true" ]
    [ "$(omi::catalog::distro cachyos available)" = "true" ]
    [ "$(omi::catalog::distro omarchy available)" = "false" ]
    [ "$(omi::catalog::distro omarchy unavailable_reason)" = "Omarchy 4 installs only from its official ISO (omarchy.org)" ]
    [ "$(omi::catalog::default_distro)" = "archlinux" ]
    [ "${#OMI_CATALOG_ERRORS[@]}" -eq 0 ]
}

@test "catalog: environments are ordered and allowed per distro" {
    [ "${OMI_ENV_IDS[*]}" = "minimal desktop tiling" ]
    [ "$(omi::catalog::env desktop name)" = "Desktop (KDE Plasma)" ]
    omi::catalog::distro_allows archlinux environments tiling
    omi::catalog::distro_allows archlinux bootloaders grub
    run omi::catalog::distro_allows archlinux bootloaders limine
    [ "$status" -eq 1 ]
}

@test "catalog: invalid entries are skipped with a reason" {
    local dir="${BATS_TEST_TMPDIR}/omi"
    mkdir -p "${dir}/environments/minimal" "${dir}/distros/bad" "${dir}/distros/good"
    cp "${OMI_DIR}/environments/minimal/environment.conf" "${dir}/environments/minimal/"
    printf 'id=bad\nname=Bad\ndescription=x\navailable=true\nenvironments=gnome\nbootloaders=grub\ndefault_bootloader=grub\nfilesystems=ext4\ndefault_filesystem=ext4\n' \
        >"${dir}/distros/bad/distro.conf"
    printf 'id=good\nname=Good\ndescription=x\navailable=true\nenvironments=minimal\nbootloaders=grub\ndefault_bootloader=grub\nfilesystems=ext4\ndefault_filesystem=ext4\n' \
        >"${dir}/distros/good/distro.conf"

    omi::catalog::load "$dir"

    [ "${OMI_DISTRO_IDS[*]}" = "good" ]
    [[ "${OMI_CATALOG_ERRORS[0]}" == *"unknown environment 'gnome'"* ]]
}

@test "sources: keymaps, UTF-8 locales and time zones come from the data files" {
    [ "${OMI_SRC_KEYMAPS[*]}" = "dvorak es la-latin1 us" ]
    [ "${OMI_SRC_LOCALES[*]}" = "en_US.UTF-8 es_AR.UTF-8 es_ES.UTF-8" ]
    [ "${OMI_SRC_TIMEZONES[*]}" = "America/Argentina/Buenos_Aires Asia/Tokyo Europe/Madrid UTC" ]
}

@test "sources: missing data is reported" {
    OMI_ZONE_TAB="${BATS_TEST_TMPDIR}/none" run omi::sources::load
    [ "$status" -eq 1 ]
    OMI_ZONE_TAB="${BATS_TEST_TMPDIR}/none" omi::sources::load || true
    [[ "${OMI_SOURCES_ERRORS[*]}" == *"no time zones found"* ]]
}

@test "validate: host names follow RFC 1123 (lowercase)" {
    omi::validate::hostname om
    omi::validate::hostname my-box-01
    run omi::validate::hostname -box
    [ "$status" -eq 1 ]
    run omi::validate::hostname box-
    [ "$status" -eq 1 ]
    run omi::validate::hostname MyBox
    [ "$status" -eq 1 ]
    run omi::validate::hostname "my.box"
    [ "$status" -eq 1 ]
    run omi::validate::hostname "$(printf 'a%.0s' {1..64})"
    [ "$status" -eq 1 ]
}

@test "validate: user names reject system accounts and bad syntax" {
    omi::validate::username alice
    omi::validate::username _svc-1
    for bad in root nobody systemd-network sddm Alice 1alice "al ice" "$(printf 'a%.0s' {1..33})"; do
        run omi::validate::username "$bad"
        [ "$status" -eq 1 ]
    done
}

@test "validate: keymap, locale and time zone must exist in the sources" {
    omi::validate::keymap la-latin1
    omi::validate::locale es_AR.UTF-8
    omi::validate::timezone Asia/Tokyo
    run omi::validate::keymap fr
    [ "$status" -eq 1 ]
    run omi::validate::locale en_US
    [ "$status" -eq 1 ]
    run omi::validate::timezone ../../etc/passwd
    [ "$status" -eq 1 ]
}

@test "plan: reset uses the defaults and the default distro" {
    omi::plan::reset

    [ "$(omi::plan::get distro)" = "archlinux" ]
    [ "$(omi::plan::get keymap)" = "us" ]
    [ "$(omi::plan::get timezone)" = "UTC" ]
    [ "$(omi::plan::get environment)" = "minimal" ]
    [ "$(omi::plan::get bootloader)" = "systemd-boot" ]
    [ "$(omi::plan::get filesystem)" = "ext4" ]
    [ "$(omi::plan::get encrypt)" = "false" ]
    [ -z "$(omi::plan::get username)" ]
    [ -z "$(omi::plan::get disk)" ]
}

@test "plan: validation reports every invalid field" {
    local -a errors=()
    omi::plan::reset
    omi::plan::set hostname "Bad Host"
    omi::plan::set bootloader limine

    run omi::plan::validate errors
    [ "$status" -eq 1 ]

    omi::plan::validate errors || true
    [ "${#errors[@]}" -eq 4 ]
    [[ "${errors[*]}" == *"disk: '' is not a /dev/disk/by-id or by-path link"* ]]
    [[ "${errors[*]}" == *"hostname: 'Bad Host'"* ]]
    [[ "${errors[*]}" == *"username: ''"* ]]
    [[ "${errors[*]}" == *"bootloader: 'limine' is not offered for archlinux"* ]]
}

@test "plan: unavailable distributions are rejected" {
    local -a errors=()
    omi::plan::reset
    omi::plan::set username alice
    omi::plan::set distro omarchy

    omi::plan::validate errors || true
    [[ "${errors[0]}" == "distro: omarchy is not available (Omarchy 4 installs only from its official ISO (omarchy.org))" ]]
}

@test "plan: save and load round-trip, file is private and has no secrets" {
    local file="${BATS_TEST_TMPDIR}/plans/plan.conf"
    local -a errors=()
    omi::plan::reset
    omi::plan::set username alice
    omi::plan::set timezone Asia/Tokyo
    omi::plan::set disk /dev/disk/by-id/ata-TEST_SSD_500_S1
    omi::secrets::set user_password_hash '$6$salt$hash'
    omi::secrets::set luks_passphrase 'luks-secret'

    omi::plan::save "$file"

    [ "$(stat -c %a "$file")" = "600" ]
    run grep -c -e 'hash' -e 'luks-secret' "$file"
    [ "$output" = "0" ]

    omi::plan::reset
    omi::plan::load "$file" errors
    [ "$(omi::plan::get username)" = "alice" ]
    [ "$(omi::plan::get timezone)" = "Asia/Tokyo" ]
    [ "$(omi::plan::get disk)" = "/dev/disk/by-id/ata-TEST_SSD_500_S1" ]
}

@test "plan: save refuses relative paths" {
    run omi::plan::save "relative/plan.conf"
    [ "$status" -eq 1 ]
}

@test "plan: load rejects unknown keys, wrong versions and invalid values" {
    local file="${BATS_TEST_TMPDIR}/plan.conf"
    local -a errors=()

    sed 's/^plan_version=1$/plan_version=2/' "${OM_FIXTURES}/omi/valid-plan.conf" >"$file"
    printf 'swap=yes\n' >>"$file"
    omi::plan::load "$file" errors || true
    [[ "${errors[*]}" == *"plan_version must be 1"* ]]
    [[ "${errors[*]}" == *"unknown key 'swap'"* ]]

    sed 's/^timezone=.*/timezone=Mars\/Olympus/' "${OM_FIXTURES}/omi/valid-plan.conf" >"$file"
    run omi::plan::load "$file" errors
    [ "$status" -eq 1 ]

    omi::plan::load "${OM_FIXTURES}/omi/valid-plan.conf" errors
    [ "${#errors[@]}" -eq 0 ]
}

@test "secrets: passwords are hashed with SHA-512 crypt" {
    local hash=""
    omi::secrets::hash_password 'correct horse' hash
    [[ "$hash" == '$6$'* ]]
    [[ "$hash" != *"correct"* ]]
}
