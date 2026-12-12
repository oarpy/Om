#!/usr/bin/env bats
# The selection of the setup wizard: categories, defaults, installed items,
# conflicts and rules across categories, and selection files.

# Each @test runs in its own subshell, so exported test variables are local to
# it on purpose; some globals are read by the code under test.
# shellcheck disable=SC2030,SC2031,SC2034,SC2119

load ../test_helper

setup() {
    om_test_env
    export OM_SYS_EUID=1000
    export OMS_SYSTEM_ROOT="${BATS_TEST_TMPDIR}/system"
    export OM_TEST_PACMAN_LOG="${BATS_TEST_TMPDIR}/pacman.log"
    om_load_oms
    # shellcheck source=modules/oms/setup/categories.sh
    source "${OM_TEST_ROOT}/modules/oms/setup/categories.sh"
    # shellcheck source=modules/oms/setup/selection.sh
    source "${OM_TEST_ROOT}/modules/oms/setup/selection.sh"
    export OMS_COMPONENT_PATHS="${OM_FIXTURES}/oms/catalog"
    export OMS_CATEGORY_PATHS="${OM_FIXTURES}/oms/categories"
    oms::registry::load
    oms::setup::load_categories
    om::log::init "${BATS_TEST_TMPDIR}/om.log"
}

fresh() {
    oms::selection::detect
    oms::selection::reset
}

chosen() {
    local -a list=()
    oms::selection::get "$1" list
    printf '%s' "${list[*]}"
}

@test "categories: loaded in order, items ordered, bad files reported" {
    [ "${OMS_CATEGORY_IDS[*]}" = "desktop shell login terminal browser" ]
    [ "$(oms::setup::category_get shell mode)" = "multi" ]
    local -a items=()
    oms::setup::items desktop items
    [ "${items[*]}" = "wm-a wm-b" ]

    local dir="${BATS_TEST_TMPDIR}/cats"
    mkdir -p "$dir"
    printf '%s\n' id=odd title=T description=D order=1 mode=sometimes >"${dir}/odd.conf"
    printf '%s\n' id=other title=T description=D order=1 mode=single >"${dir}/different.conf"
    OMS_CATEGORY_PATHS="$dir" oms::setup::load_categories
    [ "${#OMS_CATEGORY_IDS[@]}" -eq 0 ]
    [ "${#OMS_CATEGORY_ERRORS[@]}" -eq 2 ]
}

@test "reset: defaults apply where nothing is installed, unless they need something that is not there" {
    fresh
    [ "$(chosen login)" = "dm-one" ]
    # shell-x is a default but needs wm-a, which is not chosen.
    [ -z "$(chosen shell)" ]
    [ -z "$(chosen desktop)" ]
}

@test "reset: what is installed is chosen and locked; a default that now fits is kept" {
    OM_TEST_INSTALLED="wm-a-pkg" fresh
    [ "$(chosen desktop)" = "wm-a" ]
    [ "$(chosen shell)" = "shell-x" ]
    local -a locked=()
    oms::selection::locked desktop locked
    [ "${locked[*]}" = "wm-a" ]
    oms::selection::installed wm-a
    run oms::selection::installed wm-b
    [ "$status" -eq 1 ]
}

@test "reset: an installed item in a single category replaces its default" {
    OM_TEST_INSTALLED="dm-one-pkg extra" fresh
    oms::selection::installed dm-one || true
    OM_TEST_INSTALLED="dm-one-pkg" fresh
    [ "$(chosen login)" = "dm-one" ]
}

@test "label: AUR items are marked, installed items too" {
    [ "$(oms::selection::label aur-app)" = "AUR App  [AUR]" ]
    OM_TEST_INSTALLED="wm-a-pkg" fresh
    [ "$(oms::selection::label wm-a)" = "WM A  (installed)" ]
}

@test "apply_page: choosing an item drops what it conflicts with in another category" {
    fresh
    oms::selection::set desktop wm-b
    local -a messages=()
    oms::selection::apply_page browser messages aur-app
    [ "$(chosen browser)" = "aur-app" ]
    [ -z "$(chosen desktop)" ]
    [[ "${messages[*]}" == *"WM B was unselected: it conflicts with AUR App."* ]]
}

@test "apply_page: an installed item is never dropped" {
    OM_TEST_INSTALLED="wm-b-pkg" fresh
    local -a messages=()
    oms::selection::apply_page browser messages aur-app
    [ "$(chosen desktop)" = "wm-b" ]
    [ "${#messages[@]}" -eq 0 ]
    local -a errors=()
    run oms::selection::validate errors
    [ "$status" -eq 1 ]
}

@test "validate: a rule across categories (needs_any) blocks the selection" {
    fresh
    oms::selection::set shell shell-x
    local -a errors=()
    run oms::selection::validate errors
    [ "$status" -eq 1 ]
    oms::selection::validate errors || true
    [[ "${errors[*]}" == *"Shell X needs one of: wm-a (installed or chosen)"* ]]

    oms::selection::set desktop wm-a
    oms::selection::validate errors
}

@test "validate: one choice in a single category, no two conflicting items, known items only" {
    fresh
    local -a errors=()
    oms::selection::set login dm-one dm-two
    oms::selection::validate errors || true
    [[ "${errors[*]}" == *"login: only one can be chosen"* ]]
    [[ "${errors[*]}" == *"cannot be used together with"* ]]

    oms::selection::set login ""
    oms::selection::set browser nope wm-a
    oms::selection::validate errors || true
    [[ "${errors[*]}" == *"browser: 'nope' is not an item of this category"* ]]
}

@test "validate: AUR packages are refused as root, accepted as a user" {
    fresh
    oms::selection::set browser aur-app
    local -a errors=()
    oms::selection::validate errors
    OM_SYS_EUID=0 oms::selection::validate errors || true
    [[ "${errors[*]}" == *"AUR App: AUR packages are built as your normal user, never as root"* ]]
}

@test "ids and pending: everything chosen, and only what still needs work" {
    OM_TEST_INSTALLED="wm-a-pkg" fresh
    oms::selection::set browser aur-app
    local -a all=() pending=()
    oms::selection::ids all
    oms::selection::pending pending
    [[ " ${all[*]} " == *" wm-a "* ]]
    [[ " ${pending[*]} " != *" wm-a "* ]]
    [[ " ${pending[*]} " == *" aur-app "* ]]
}

@test "selection files: saved privately, loaded back, and checked" {
    fresh
    oms::selection::set desktop wm-a
    oms::selection::set browser aur-app
    local file="${BATS_TEST_TMPDIR}/sel/selection.conf"
    oms::selection::save "$file"
    run stat -c %a "$file"
    [ "$output" = "600" ]
    grep -qx 'selection_version=1' "$file"
    grep -qx 'browser=aur-app' "$file"

    local -a errors=()
    fresh
    oms::selection::load "$file" errors
    [ "$(chosen desktop)" = "wm-a" ]
    [ "$(chosen browser)" = "aur-app" ]
}

@test "selection files: unknown categories, wrong versions and bad ids are errors" {
    fresh
    local -a errors=()
    printf '%s\n' selection_version=1 nothing=x >"${BATS_TEST_TMPDIR}/a.conf"
    run oms::selection::load "${BATS_TEST_TMPDIR}/a.conf" errors
    [ "$status" -eq 1 ]
    oms::selection::load "${BATS_TEST_TMPDIR}/a.conf" errors || true
    [[ "${errors[*]}" == *"unknown category 'nothing'"* ]]

    printf '%s\n' selection_version=9 >"${BATS_TEST_TMPDIR}/b.conf"
    oms::selection::load "${BATS_TEST_TMPDIR}/b.conf" errors || true
    [[ "${errors[*]}" == *"selection_version must be 1"* ]]

    printf '%s\n' selection_version=1 browser=ghost >"${BATS_TEST_TMPDIR}/c.conf"
    oms::selection::load "${BATS_TEST_TMPDIR}/c.conf" errors || true
    [[ "${errors[*]}" == *"'ghost' is not an item"* ]]

    run oms::selection::save relative.conf
    [ "$status" -eq 1 ]
}

@test "detect: a component with nothing to install is not 'installed'" {
    local dir="${BATS_TEST_TMPDIR}/empty"
    mkdir -p "${dir}/hollow"
    printf '%s\n' id=hollow name=Hollow description=x type=component order=1 available=true category=browser >"${dir}/hollow/component.conf"
    export OMS_COMPONENT_PATHS="$dir"
    oms::registry::load
    oms::selection::detect
    run oms::selection::installed hollow
    [ "$status" -eq 1 ]
}
