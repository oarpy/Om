#!/usr/bin/env bats
# core/lib/system.sh — read-only host detection.

load ../test_helper

setup() {
    om_test_env
    om_load_core
}

@test "system: os-release is parsed from the configured file" {
    local -A release=()
    om::sys::read_os_release release
    [ "${release[ID]}" = "arch" ]
    [ "${release[PRETTY_NAME]}" = "Arch Linux" ]

    OM_OS_RELEASE="${BATS_TEST_TMPDIR}/missing" run om::sys::read_os_release release
    [ "$status" -eq 1 ]
}

@test "system: root, live ISO and UEFI detection use their markers" {
    OM_SYS_EUID=0 om::sys::is_root
    OM_SYS_EUID=1000 run om::sys::is_root
    [ "$status" -eq 1 ]

    run om::sys::is_live_iso
    [ "$status" -eq 1 ]
    mkdir -p "$OM_LIVE_ISO_MARKER"
    om::sys::is_live_iso

    OM_SYS_EFI_DIR="${BATS_TEST_TMPDIR}/efi" run om::sys::is_uefi
    [ "$status" -eq 1 ]
    mkdir -p "${BATS_TEST_TMPDIR}/efi"
    OM_SYS_EFI_DIR="${BATS_TEST_TMPDIR}/efi" om::sys::is_uefi
}

@test "system: cpu vendor is read from cpuinfo" {
    local cpuinfo="${BATS_TEST_TMPDIR}/cpuinfo"

    printf 'processor\t: 0\nvendor_id\t: AuthenticAMD\n' >"$cpuinfo"
    [ "$(OM_SYS_CPUINFO="$cpuinfo" om::sys::cpu_vendor)" = "amd" ]

    printf 'processor\t: 0\nvendor_id\t: GenuineIntel\n' >"$cpuinfo"
    [ "$(OM_SYS_CPUINFO="$cpuinfo" om::sys::cpu_vendor)" = "intel" ]

    printf 'processor\t: 0\n' >"$cpuinfo"
    [ "$(OM_SYS_CPUINFO="$cpuinfo" om::sys::cpu_vendor)" = "unknown" ]
    [ "$(OM_SYS_CPUINFO="${BATS_TEST_TMPDIR}/none" om::sys::cpu_vendor)" = "unknown" ]
}

@test "system: default route detection reads the routing table" {
    local routes="${BATS_TEST_TMPDIR}/route"

    printf 'Iface\tDestination\tGateway\nwlan0\t0000A8C0\t00000000\n' >"$routes"
    OM_SYS_ROUTE_FILE="$routes" run om::sys::has_default_route
    [ "$status" -eq 1 ]

    printf 'Iface\tDestination\tGateway\nwlan0\t00000000\t0100A8C0\n' >"$routes"
    OM_SYS_ROUTE_FILE="$routes" om::sys::has_default_route
}

@test "system: the environment snapshot includes the new probes" {
    mkdir -p "${BATS_TEST_TMPDIR}/efi"
    printf 'vendor_id\t: GenuineIntel\n' >"${BATS_TEST_TMPDIR}/cpuinfo"
    export OM_SYS_EFI_DIR="${BATS_TEST_TMPDIR}/efi" OM_SYS_CPUINFO="${BATS_TEST_TMPDIR}/cpuinfo"

    om::env::detect

    [ "$(om::env::get distro_id)" = "arch" ]
    [ "$(om::env::get is_uefi)" = "true" ]
    [ "$(om::env::get cpu_vendor)" = "intel" ]
    [ "$(om::env::get is_live_iso)" = "false" ]
}
