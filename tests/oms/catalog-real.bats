#!/usr/bin/env bats
# The real catalog shipped with OMS (modules/oms): its categories and items are
# valid data, SDDM is the default login manager, and its theme is complete.
# Nothing is installed.

# Each @test runs in its own subshell, so exported test variables are local to
# it on purpose; some globals are read by the code under test.
# shellcheck disable=SC2030,SC2031,SC2034,SC2119

load ../test_helper

THEME="${BATS_TEST_DIRNAME}/../../modules/oms/apps/sddm/system/usr/share/sddm/themes/oms"

setup() {
    om_test_env
    export OM_SYS_EUID=1000
    om_load_oms
    # shellcheck source=modules/oms/setup/categories.sh
    source "${OM_TEST_ROOT}/modules/oms/setup/categories.sh"
    # shellcheck source=modules/oms/setup/selection.sh
    source "${OM_TEST_ROOT}/modules/oms/setup/selection.sh"
    unset OMS_COMPONENT_PATHS OMS_CATEGORY_PATHS
    oms::registry::load
    oms::setup::load_categories
}

@test "catalog: every category and every component of the catalog is valid" {
    [ "${#OMS_CATEGORY_ERRORS[@]}" -eq 0 ]
    [ "${#OMS_COMPONENT_ERRORS[@]}" -eq 0 ]
    [ "${OMS_CATEGORY_IDS[*]}" = "desktop shell login terminal browser files fonts ai tools" ]
}

@test "catalog: every item belongs to a category that exists and is available" {
    local id category
    for id in "${OMS_COMPONENT_IDS[@]}"; do
        category="$(oms::registry::get "$id" category)"
        [[ -z "$category" ]] && continue
        [ -n "$(oms::setup::category_get "$category" id)" ] || { printf '%s: unknown category %s\n' "$id" "$category" >&2; return 1; }
        [ "$(oms::registry::get "$id" available)" = "true" ] || { printf '%s is not available\n' "$id" >&2; return 1; }
    done
}

@test "catalog: every category has items, and the ids they name (defaults, conflicts, needs_any) exist" {
    local category id ref
    local -a items=() refs=()
    for category in "${OMS_CATEGORY_IDS[@]}"; do
        oms::setup::items "$category" items
        [ "${#items[@]}" -gt 0 ] || { printf 'no items in %s\n' "$category" >&2; return 1; }
        IFS=, read -r -a refs <<<"$(oms::setup::category_get "$category" default)"
        for ref in "${refs[@]}"; do
            [ "$(oms::registry::get "$ref" category)" = "$category" ] || { printf 'default %s is not in %s\n' "$ref" "$category" >&2; return 1; }
        done
        for id in "${items[@]}"; do
            IFS=, read -r -a refs <<<"$(oms::registry::get "$id" conflicts),$(oms::registry::get "$id" needs_any)"
            for ref in "${refs[@]}"; do
                [[ -z "$ref" ]] || oms::registry::has "$ref" || { printf '%s names unknown %s\n' "$id" "$ref" >&2; return 1; }
            done
        done
    done
}

@test "catalog: every item brings something to install, with valid package names" {
    local id dir list name
    local -a names=()
    for id in "${OMS_COMPONENT_IDS[@]}"; do
        [[ -n "$(oms::registry::get "$id" category)" ]] || continue
        dir="$(oms::registry::get "$id" dir)"
        names=()
        om::pkg::read_list "${dir}/packages/required.list" names
        om::pkg::read_list "${dir}/packages/aur.list" names
        for name in "${names[@]}"; do
            om::pkg::valid_name "$name" || { printf '%s: bad package name %s\n' "$id" "$name" >&2; return 1; }
        done
        # Environments, assets and the shell carry their own definitions; the apps need a package.
        if [[ "$dir" == */modules/oms/apps/* ]]; then
            [ "${#names[@]}" -gt 0 ] || { printf '%s installs nothing\n' "$id" >&2; return 1; }
        fi
    done
}

@test "catalog: AUR items are exactly those with an aur.list, and are never defaults" {
    local category id ref
    local -a refs=() aur=()
    for category in "${OMS_CATEGORY_IDS[@]}"; do
        IFS=, read -r -a refs <<<"$(oms::setup::category_get "$category" default)"
        for ref in "${refs[@]}"; do
            oms::selection::aur_of "$ref" aur
            [ "${#aur[@]}" -eq 0 ] || { printf 'AUR item %s is a default\n' "$ref" >&2; return 1; }
        done
    done
    oms::selection::aur_of zen-browser aur
    [ "${aur[*]}" = "zen-browser-bin" ]
    oms::selection::aur_of claude-code aur
    [ "${aur[*]}" = "claude-code" ]
    oms::selection::aur_of firefox aur
    [ "${#aur[@]}" -eq 0 ]
}

@test "catalog: SDDM is the default login manager, enabled as such" {
    [ "$(oms::setup::category_get login default)" = "sddm" ]
    [ "$(oms::registry::get sddm login_manager)" = "sddm.service" ]
    [ "$(oms::registry::get sddm category)" = "login" ]
    OM_TEST_INSTALLED="" oms::selection::detect
    oms::selection::reset
    local -a list=()
    oms::selection::get login list
    [ "${list[*]}" = "sddm" ]
}

@test "catalog: the Oms shell needs Hyprland or Niri; Umbriel alone is refused" {
    [ "$(oms::registry::get oms-shell needs_any)" = "hyprland,niri" ]
    oms::selection::detect
    oms::selection::reset
    oms::selection::set desktop umbriel
    oms::selection::set shell oms-shell
    local -a errors=()
    run oms::selection::validate errors
    [ "$status" -eq 1 ]
    oms::selection::validate errors || true
    [[ "${errors[*]}" == *"needs one of: hyprland,niri"* ]]
    oms::selection::set desktop hyprland
    oms::selection::validate errors
}

@test "catalog: every terminal brings oms-terminal, and the AI assets need an AI CLI" {
    local id
    local -a items=()
    oms::setup::items terminal items
    for id in "${items[@]}"; do
        [ "$(oms::registry::get "$id" requires)" = "oms-terminal" ] || { printf '%s does not require oms-terminal\n' "$id" >&2; return 1; }
    done
    for id in om-status om-explorer om-omakase om-doctor; do
        [ "$(oms::registry::get "$id" needs_any)" = "claude-code,opencode" ]
    done
}

@test "catalog: the first selection a person would make resolves to one transaction" {
    export OM_TEST_PACMAN_LOG="${BATS_TEST_TMPDIR}/pacman.log"
    oms::selection::detect
    oms::selection::reset
    oms::selection::set desktop hyprland
    oms::selection::set shell oms-shell
    oms::selection::set terminal kitty
    oms::selection::set browser firefox zen-browser
    local -a errors=() pending=() aur=()
    oms::selection::validate errors
    oms::selection::pending pending
    [[ " ${pending[*]} " == *" sddm "* ]]
    oms::selection::aur_of zen-browser aur
    [ "${aur[*]}" = "zen-browser-bin" ]
}

# --- the SDDM theme -----------------------------------------------------------------

@test "sddm theme: its files exist and agree with each other" {
    local file
    for file in Main.qml metadata.desktop theme.conf assets/om-symbol-white.svg \
        assets/oms-mono.png assets/oms-red.png assets/oms-retro-dark.png assets/oms-retro-light.png; do
        [ -s "${THEME}/${file}" ] || { printf 'missing: %s\n' "$file" >&2; return 1; }
    done
    grep -qx 'MainScript=Main.qml' "${THEME}/metadata.desktop"
    grep -qx 'ConfigFile=theme.conf' "${THEME}/metadata.desktop"
    grep -qx 'Theme-Id=oms' "${THEME}/metadata.desktop"
    # SDDM 0.21 picks the Qt 6 greeter (sddm-greeter-qt6) from "QtVersion", read
    # with that exact spelling; anything else falls back to 5, the Qt 5 greeter,
    # which does not run on a Qt 6 system (the login screen stays black, exit 127).
    grep -qx 'QtVersion=6' "${THEME}/metadata.desktop"
    run ! grep -qi '^qtversion=[^6]' "${THEME}/metadata.desktop"
    [ "$(grep -ci '^qtversion=' "${THEME}/metadata.desktop")" -eq 1 ]
    grep -qx 'Current=oms' "${BATS_TEST_DIRNAME}/../../modules/oms/apps/sddm/system/etc/sddm.conf.d/10-oms.conf"
}

@test "sddm theme: the wallpaper in theme.conf is one of the shell's, and the images are the originals" {
    local background
    background="$(sed -n 's/^background=//p' "${THEME}/theme.conf")"
    [ -s "${THEME}/${background}" ]
    local wallpaper
    for wallpaper in oms-mono oms-red oms-retro-dark oms-retro-light; do
        cmp "${THEME}/assets/${wallpaper}.png" "${OM_TEST_ROOT}/modules/oms/shell/assets/wallpapers_example/${wallpaper}.png"
    done
    cmp "${THEME}/assets/om-symbol-white.svg" "${OM_TEST_ROOT}/shared/assets/brand/variants/om-symbol-white.svg"
}

@test "sddm theme: every file Main.qml names exists, and only brand colors are used" {
    local ref
    while IFS= read -r ref; do
        [ -e "${THEME}/${ref}" ] || { printf 'Main.qml names a missing file: %s\n' "$ref" >&2; return 1; }
    done < <(grep -oE '"assets/[^"]+"' "${THEME}/Main.qml" | tr -d '"')
    # The palette of the brand guide, and nothing else.
    local color
    while IFS= read -r color; do
        case "${color,,}" in
            '#9beb46' | '#141414' | '#f4f1e8' | '#2fd158' | '#d7ff3c') ;;
            *) printf 'a color outside the brand palette: %s\n' "$color" >&2; return 1 ;;
        esac
    done < <(grep -oE '#[0-9A-Fa-f]{6}' "${THEME}/Main.qml")
}

@test "sddm theme: it has no syntax errors (qmllint, when it is installed)" {
    local qmllint
    qmllint="$(command -v qmllint || true)"
    [[ -n "$qmllint" || ! -x /usr/lib/qt6/bin/qmllint ]] || qmllint=/usr/lib/qt6/bin/qmllint
    [[ -n "$qmllint" ]] || skip "qmllint is not installed"
    run "$qmllint" "${THEME}/Main.qml"
    [[ "$output" != *"syntax error"* ]]
    [[ "$output" != *"Failed to parse"* ]]
    [[ "$output" != *"Expected token"* ]]
}

@test "sddm: its files are installed by the setup, with the login manager enabled" {
    export OMS_SYSTEM_ROOT="${BATS_TEST_TMPDIR}/system"
    export OM_TEST_PACMAN_LOG="${BATS_TEST_TMPDIR}/pacman.log"
    export OM_TEST_SYSTEMCTL_LOG="${BATS_TEST_TMPDIR}/systemctl.log"
    mkdir -p "$OMS_SYSTEM_ROOT"
    oms::component::inspect sddm
    [[ " ${OMS_INSPECT_SYSTEM[*]} " == *" /etc/sddm.conf.d/10-oms.conf "* ]]
    [[ " ${OMS_INSPECT_SYSTEM[*]} " == *" /usr/share/sddm/themes/oms/Main.qml "* ]]
    [ "$OMS_INSPECT_LOGIN_MANAGER" = "sddm.service" ]

    oms::component::apply sddm 0
    [ -f "${OMS_SYSTEM_ROOT}/usr/share/sddm/themes/oms/Main.qml" ]
    [ "$(cat "${OMS_SYSTEM_ROOT}/etc/sddm.conf.d/10-oms.conf")" = "[Theme]
Current=oms" ]
    grep -qx 'systemctl enable sddm.service' "$OM_TEST_SYSTEMCTL_LOG"
}
