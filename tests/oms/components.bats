#!/usr/bin/env bats
# OMS internals: settings, component registry, detection, inspect and apply.
# pacman and sudo are test doubles (tests/fixtures/core/bin).

# Each @test runs in its own subshell, so exported test variables are local
# to it on purpose; some globals are read by the code under test.
# shellcheck disable=SC2030,SC2031,SC2034

load ../test_helper

setup() {
    om_test_env
    export OM_TEST_PACMAN_LOG="${BATS_TEST_TMPDIR}/pacman.log"
    om_load_oms
    om::log::init "${BATS_TEST_TMPDIR}/om.log"
    CONFIG="${XDG_CONFIG_HOME}"
}

# --- settings ----------------------------------------------------------------

@test "settings: empty by default; set, save and load round-trip" {
    [ -z "$(oms::settings::get environment)" ]

    oms::settings::set environment demo-env
    oms::settings::save

    [ "$(stat -c %a "${CONFIG}/om/oms.conf")" = "600" ]
    grep -qx 'environment=demo-env' "${CONFIG}/om/oms.conf"
    OMS_SETTINGS=()
    oms::settings::load
    [ "$(oms::settings::get environment)" = "demo-env" ]
}

@test "settings: unknown keys and invalid values are rejected" {
    run oms::settings::set theme dark
    [ "$status" -eq 1 ]
    run oms::settings::set environment "Not Valid"
    [ "$status" -eq 1 ]

    mkdir -p "${CONFIG}/om"
    printf 'environment=demo-env\ntheme=dark\n' >"${CONFIG}/om/oms.conf"
    oms::settings::load
    [ "$(oms::settings::get environment)" = "demo-env" ]
    [ "${#OMS_SETTINGS_WARNINGS[@]}" -eq 1 ]

    printf 'garbage\n' >"${CONFIG}/om/oms.conf"
    run oms::settings::load
    [ "$status" -eq 1 ]
}

# --- registry ----------------------------------------------------------------

@test "registry: valid components are loaded in order; invalid ones are reported" {
    [ "${OMS_COMPONENT_IDS[*]}" = "demo-env announced demo-tool demo-suite needs-missing needs-announced" ]
    [ "$(oms::registry::get demo-env name)" = "Demo Environment" ]
    [ "$(oms::registry::get demo-env dir)" = "${OM_FIXTURES}/oms/components/demo-env" ]
    [ "${#OMS_COMPONENT_ERRORS[@]}" -eq 2 ]
    [[ "${OMS_COMPONENT_ERRORS[*]}" == *"broken/component.conf: missing 'description'"* ]]
    [[ "${OMS_COMPONENT_ERRORS[*]}" == *"wrong-name/component.conf: id must match its directory"* ]]
}

@test "registry: ids can be filtered by type" {
    local -a ids=()
    oms::registry::ids environment ids
    [ "${ids[*]}" = "demo-env announced" ]
    oms::registry::ids component ids
    [ "${ids[*]}" = "demo-tool demo-suite needs-missing needs-announced" ]
}

@test "registry: requirements that are unknown or unavailable disable the component" {
    [ "$(oms::registry::get demo-suite available)" = "true" ]
    [ "$(oms::registry::get needs-missing available)" = "false" ]
    [ "$(oms::registry::get needs-missing unavailable_reason)" = "requires unknown component 'ghost'" ]
    [ "$(oms::registry::get needs-announced unavailable_reason)" = "requires announced, which is not available" ]
}

@test "registry: the real environments and shared sets are declared and valid" {
    local id
    local -a list=()
    unset OMS_COMPONENT_PATHS
    oms::registry::load

    # The catalog grows (apps/); what OMS always had must still be declared.
    for id in umbriel niri hyprland desktop-base oms-terminal oms-shell engram om-status om-explorer om-doctor om-omakase sddm kitty firefox; do
        oms::registry::has "$id" || { printf 'missing component: %s\n' "$id" >&2; return 1; }
    done
    [ "${#OMS_COMPONENT_ERRORS[@]}" -eq 0 ]
    for id in umbriel niri hyprland; do
        [ "$(oms::registry::get "$id" available)" = "true" ]
        [ "$(oms::registry::get "$id" requires)" = "desktop-base" ]
        [ "$(oms::registry::get "$id" detect_package)" = "$id" ]
        [ -s "$(oms::registry::get "$id" dir)/notes.txt" ]
    done
    [ "$(oms::registry::get umbriel session)" = "Umbriel" ]

    oms::component::inspect umbriel
    [[ " ${OMS_INSPECT_REQUIRED[*]} " == *" pipewire "*" umbriel kitty noctalia "* ]]
    oms::component::inspect niri
    [[ " ${OMS_INSPECT_REQUIRED[*]} " == *" niri alacritty fuzzel waybar swaylock "* ]]
    [[ " ${OMS_INSPECT_OPTIONAL[*]} " == *" mako swaybg xwayland-satellite "* ]]
    oms::component::inspect hyprland
    [[ " ${OMS_INSPECT_REQUIRED[*]} " == *" hyprland xdg-desktop-portal-hyprland kitty hyprlauncher "* ]]
    [ "${#OMS_INSPECT_FILES[@]}" -eq 0 ]
}

# --- detection ---------------------------------------------------------------

@test "detect: running environment from XDG_CURRENT_DESKTOP (case-insensitive, lists)" {
    XDG_CURRENT_DESKTOP="demosession" oms::detect::is_running demo-env
    XDG_CURRENT_DESKTOP="other:demo-alt" oms::detect::is_running demo-env
    [ "$(XDG_CURRENT_DESKTOP="DemoSession" oms::detect::running_environment)" = "demo-env" ]

    XDG_CURRENT_DESKTOP="GNOME" run oms::detect::is_running demo-env
    [ "$status" -eq 1 ]
    XDG_CURRENT_DESKTOP="" run oms::detect::running_environment
    [ "$status" -eq 1 ]
}

@test "detect: installed environment from its package" {
    run oms::detect::is_installed demo-env
    [ "$status" -eq 1 ]
    OM_TEST_INSTALLED="demo-wm" oms::detect::is_installed demo-env
    run oms::detect::is_installed announced
    [ "$status" -eq 1 ]
}

# --- inspect -----------------------------------------------------------------

@test "inspect: nothing applied" {
    oms::component::inspect demo-env

    [ "$OMS_INSPECT_STATE" = "absent" ]
    [ "${OMS_INSPECT_REQUIRED[*]}" = "demo-wm demo-portal" ]
    [ "${OMS_INSPECT_REQUIRED_MISSING[*]}" = "demo-wm demo-portal" ]
    [ "${OMS_INSPECT_OPTIONAL_MISSING[*]}" = "demo-extra" ]
    [ "${OMS_INSPECT_FILES[*]}" = "${CONFIG}/demo/demo.conf ${CONFIG}/demo/sub/nested.conf" ]
    [ "${OMS_INSPECT_FILES_CREATE[*]}" = "${CONFIG}/demo/demo.conf ${CONFIG}/demo/sub/nested.conf" ]
}

@test "inspect: partial and applied states; optional packages do not count" {
    export OM_TEST_INSTALLED="demo-wm"
    oms::component::inspect demo-env
    [ "$OMS_INSPECT_STATE" = "partial" ]
    [ "${OMS_INSPECT_REQUIRED_MISSING[*]}" = "demo-portal" ]

    export OM_TEST_INSTALLED="demo-wm demo-portal"
    mkdir -p "${CONFIG}/demo/sub"
    cp "${OM_FIXTURES}/oms/components/demo-env/config/demo/demo.conf" "${CONFIG}/demo/"
    printf 'mine\n' >"${CONFIG}/demo/sub/nested.conf"
    oms::component::inspect demo-env
    [ "$OMS_INSPECT_STATE" = "partial" ]
    [ "${OMS_INSPECT_FILES_UPDATE[*]}" = "${CONFIG}/demo/sub/nested.conf" ]
    [ "${#OMS_INSPECT_FILES_CREATE[@]}" -eq 0 ]

    cp "${OM_FIXTURES}/oms/components/demo-env/config/demo/sub/nested.conf" "${CONFIG}/demo/sub/"
    oms::component::inspect demo-env
    [ "$OMS_INSPECT_STATE" = "applied" ]
    [ "${OMS_INSPECT_OPTIONAL_MISSING[*]}" = "demo-extra" ]
}

@test "inspect: unknown components fail" {
    run oms::component::inspect nope
    [ "$status" -eq 1 ]
}

# --- apply -------------------------------------------------------------------

@test "apply: installs only missing required packages and deploys the files" {
    export OM_TEST_INSTALLED="demo-wm"

    oms::component::apply demo-env 0

    grep -qx 'sudo pacman -S --needed -- demo-portal' "$OM_TEST_PACMAN_LOG"
    [ "$(cat "${CONFIG}/demo/demo.conf")" = "theme=om" ]
    [ "$(cat "${CONFIG}/demo/sub/nested.conf")" = "nested=1" ]
    [[ "${OMS_APPLY_LOG[*]}" == *"Packages installed: demo-portal"* ]]
    [[ "${OMS_APPLY_LOG[*]}" == *"~/.config/demo/demo.conf: created"* ]]
    [ -z "$OMS_APPLY_BACKUPS" ]
}

@test "apply: optional packages only on request" {
    oms::component::apply demo-env 1
    grep -qx 'sudo pacman -S --needed -- demo-wm demo-portal demo-extra' "$OM_TEST_PACMAN_LOG"
}

@test "apply: existing files are backed up before being replaced" {
    export OM_TEST_INSTALLED="demo-wm demo-portal"
    mkdir -p "${CONFIG}/demo"
    printf 'my own settings\n' >"${CONFIG}/demo/demo.conf"

    oms::component::apply demo-env 0

    [ "$(cat "${CONFIG}/demo/demo.conf")" = "theme=om" ]
    [ -n "$OMS_APPLY_BACKUPS" ]
    [ "$(cat "${OMS_APPLY_BACKUPS}${CONFIG}/demo/demo.conf")" = "my own settings" ]
    [[ "$OMS_APPLY_BACKUPS" == "${XDG_DATA_HOME}/om/oms/backups/"* ]]
}

@test "apply: is idempotent" {
    export OM_TEST_INSTALLED="demo-wm demo-portal"
    oms::component::apply demo-env 0
    : >"$OM_TEST_PACMAN_LOG"

    oms::component::apply demo-env 0

    run grep -c 'pacman -S --needed' "$OM_TEST_PACMAN_LOG"
    [ "$output" = "0" ]
    [[ "${OMS_APPLY_LOG[*]}" == *"Packages: nothing to install"* ]]
    [[ "${OMS_APPLY_LOG[*]}" == *"Configuration: already up to date"* ]]
    [ ! -e "${XDG_DATA_HOME}/om/oms/backups" ]
}

@test "apply: dry-run changes nothing" {
    om::exec::set_dry_run true
    run oms::component::apply demo-env 0
    [ "$status" -eq 0 ]
    [ ! -e "${CONFIG}/demo" ]
    run grep -c 'pacman -S --needed' "$OM_TEST_PACMAN_LOG"
    [ "$output" = "0" ]
}

@test "apply: unavailable components and failed installs are refused" {
    run oms::component::apply announced 0
    [ "$status" -eq 1 ]

    om::pkg::install() { return 1; }
    run oms::component::apply demo-env 0
    [ "$status" -eq 1 ]
    [ ! -e "${CONFIG}/demo" ]
}

@test "apply: a component without files only installs packages" {
    oms::component::apply demo-tool 0
    grep -qx 'sudo pacman -S --needed -- demo-tool-pkg' "$OM_TEST_PACMAN_LOG"
    [[ "${OMS_APPLY_LOG[*]}" == *"this component ships no files"* ]]
}

# --- requirements, availability and notes -------------------------------------

@test "closure: requirements come first, once, and cycles end" {
    local -a members=()
    oms::component::closure demo-suite members
    [ "${members[*]}" = "demo-tool demo-suite" ]

    OMS_COMPONENTS["demo-tool:requires"]="demo-suite"
    oms::component::closure demo-suite members
    [ "${members[*]}" = "demo-tool demo-suite" ]
}

@test "inspect: packages and files of required components are merged without duplicates" {
    oms::component::inspect demo-suite

    [ "${OMS_INSPECT_REQUIRED[*]}" = "demo-tool-pkg demo-suite-pkg" ]
    [ "${OMS_INSPECT_OPTIONAL[*]}" = "demo-suite-extra" ]
    [ "${OMS_INSPECT_FILES[*]}" = "${CONFIG}/suite/suite.conf" ]
    [ "$OMS_INSPECT_STATE" = "absent" ]
}

@test "apply: a component is applied together with what it requires" {
    oms::component::apply demo-suite 0

    grep -qx 'sudo pacman -S --needed -- demo-tool-pkg demo-suite-pkg' "$OM_TEST_PACMAN_LOG"
    [ "$(cat "${CONFIG}/suite/suite.conf")" = "suite=1" ]
}

@test "apply: required packages missing from the repositories stop everything" {
    export OM_TEST_REPO="demo-tool-pkg"

    oms::component::inspect demo-suite
    [ "${OMS_INSPECT_UNAVAILABLE[*]}" = "demo-suite-pkg" ]

    run oms::component::apply demo-suite 0
    [ "$status" -eq 1 ]
    oms::component::apply demo-suite 0 || true
    [[ "${OMS_APPLY_LOG[*]}" == *"Your repositories do not offer: demo-suite-pkg"* ]]
    run grep -c 'pacman -S --needed' "$OM_TEST_PACMAN_LOG"
    [ "$output" = "0" ]
    [ ! -e "${CONFIG}/suite" ]
}

@test "apply: optional packages missing from the repositories are skipped" {
    export OM_TEST_REPO="demo-tool-pkg demo-suite-pkg"

    oms::component::apply demo-suite 1

    grep -qx 'sudo pacman -S --needed -- demo-tool-pkg demo-suite-pkg' "$OM_TEST_PACMAN_LOG"
    [[ "${OMS_APPLY_LOG[*]}" == *"Optional packages skipped (not in your repositories): demo-suite-extra"* ]]
}

@test "notes: read from the component, empty when there are none" {
    local -a notes=()
    oms::component::notes demo-suite notes
    [ "${notes[0]}" = "Start it with: demo-suite" ]
    [ "${#notes[@]}" -eq 2 ]
    oms::component::notes demo-tool notes
    [ "${#notes[@]}" -eq 0 ]
}
