#!/usr/bin/env bats
# core/lib/packages.sh — pacman abstraction, with fake pacman and sudo.

load ../test_helper

setup() {
    om_test_env
    om_load_core
    export PATH="${OM_FIXTURES}/core/bin:${PATH}"
    export OM_TEST_INSTALLED="bash pacman foot"
    export OM_TEST_REPO="foot sway niri"
    export OM_TEST_PACMAN_LOG="${BATS_TEST_TMPDIR}/pacman.log"
    om::log::init "${BATS_TEST_TMPDIR}/om.log"
}

@test "packages: backend and name validation" {
    [ "$(om::pkg::backend)" = "pacman" ]
    [ -z "$(PATH=/nonexistent om::pkg::backend)" ]
    om::pkg::valid_name foot
    om::pkg::valid_name lib32-mesa
    om::pkg::valid_name gtk2+extra
    run om::pkg::valid_name "-rf"
    [ "$status" -eq 1 ]
    run om::pkg::valid_name "a b"
    [ "$status" -eq 1 ]
    run om::pkg::valid_name "Foot"
    [ "$status" -eq 1 ]
}

@test "packages: installed and missing come from one pacman -T call" {
    local -a missing=()
    om::pkg::is_installed foot
    run om::pkg::is_installed sway
    [ "$status" -eq 1 ]

    : >"$OM_TEST_PACMAN_LOG"
    om::pkg::missing missing foot sway niri "bad name"
    [ "${missing[*]}" = "sway niri" ]
    [ "$(grep -c '^pacman -T' "$OM_TEST_PACMAN_LOG")" -eq 1 ]
}

@test "packages: availability in the sync databases" {
    om::pkg::available niri
    run om::pkg::available hyprland-nonexistent
    [ "$status" -eq 1 ]
}

@test "packages: install uses sudo pacman -S --needed and honours dry-run" {
    om::pkg::install sway niri
    grep -qx 'sudo pacman -S --needed -- sway niri' "$OM_TEST_PACMAN_LOG"

    : >"$OM_TEST_PACMAN_LOG"
    om::exec::set_dry_run true
    run om::pkg::install sway
    [ "$output" = "[dry-run] sudo pacman -S --needed -- sway" ]
    [ ! -s "$OM_TEST_PACMAN_LOG" ]
}

@test "packages: install as root skips sudo; invalid names are refused" {
    OM_SYS_EUID=0 om::pkg::install sway
    grep -qx 'pacman -S --needed -- sway' "$OM_TEST_PACMAN_LOG"
    run grep -c '^sudo' "$OM_TEST_PACMAN_LOG"
    [ "$output" = "0" ]

    run om::pkg::install sway '--overwrite=*'
    [ "$status" -eq 2 ]
}

@test "packages: AUR helpers are detected, never required" {
    local bin="${BATS_TEST_TMPDIR}/bin"
    mkdir -p "$bin"
    run env PATH="${OM_FIXTURES}/core/bin:/usr/bin" bash -c "source '${OM_TEST_ROOT}/core/lib/shared.sh'; PATH='${bin}:/nonexistent'; om::pkg::aur_helper"
    [ -z "$output" ]
    printf '#!/bin/sh\n' >"${bin}/yay" && chmod +x "${bin}/yay"
    run env PATH="${bin}:/usr/bin" bash -c "source '${OM_TEST_ROOT}/core/lib/shared.sh'; PATH='${bin}'; om::pkg::aur_helper"
    [ "$output" = "yay" ]
}
