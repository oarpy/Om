#!/usr/bin/env bats
# What a catalog item can bring beyond packages and config files: AUR
# packages, services, a login manager and system files. pacman, sudo, the AUR
# helper and systemctl are test doubles; system files go below a temporary root.

# Each @test runs in its own subshell, so exported test variables are local to
# it on purpose; some globals are read by the code under test.
# shellcheck disable=SC2030,SC2031,SC2034,SC2317

load ../test_helper

setup() {
    om_test_env
    export OM_TEST_PACMAN_LOG="${BATS_TEST_TMPDIR}/pacman.log"
    export OM_TEST_AUR_LOG="${BATS_TEST_TMPDIR}/aur.log"
    export OM_TEST_SYSTEMCTL_LOG="${BATS_TEST_TMPDIR}/systemctl.log"
    export OMS_SYSTEM_ROOT="${BATS_TEST_TMPDIR}/system"
    export OM_SYS_EUID=1000
    mkdir -p "$OMS_SYSTEM_ROOT"
    for log in "$OM_TEST_PACMAN_LOG" "$OM_TEST_AUR_LOG" "$OM_TEST_SYSTEMCTL_LOG"; do : >"$log"; done
    om_load_oms
    export OMS_COMPONENT_PATHS="${OM_FIXTURES}/oms/catalog"
    oms::registry::load
    om::log::init "${BATS_TEST_TMPDIR}/om.log"
    with_paru() { export PATH="${OM_FIXTURES}/oms/aur:${PATH}"; }
}

log_of() { cat "$1"; }

# --- the schema ------------------------------------------------------------

@test "catalog: category, conflicts, needs_any and login_manager are read and validated" {
    [ "$(oms::registry::get aur-app category)" = "browser" ]
    [ "$(oms::registry::get dm-one conflicts)" = "dm-two" ]
    [ "$(oms::registry::get dm-one login_manager)" = "dm-one.service" ]

    local dir="${BATS_TEST_TMPDIR}/bad" field value
    for field in 'category=Bad Cat' 'needs_any=a,,b' 'conflicts=UPPER' 'login_manager=x;y'; do
        rm -rf "$dir"; mkdir -p "${dir}/odd"
        printf '%s\n' id=odd name=Odd description=x type=component order=9 available=true "$field" >"${dir}/odd/component.conf"
        export OMS_COMPONENT_PATHS="$dir"
        oms::registry::load
        run ! oms::registry::has odd
        [[ "${OMS_COMPONENT_ERRORS[*]}" == *"invalid ${field%%=*}"* ]] || { printf 'accepted: %s\n' "$field" >&2; return 1; }
    done
}

# --- inspecting -----------------------------------------------------------------

@test "inspect: AUR packages, services, the login manager and system files are collected" {
    oms::component::inspect aur-app
    [ "${OMS_INSPECT_REQUIRED[*]}" = "repo-pkg" ]
    [ "${OMS_INSPECT_AUR[*]}" = "aur-pkg-one aur-pkg-two" ]
    [ "${OMS_INSPECT_AUR_MISSING[*]}" = "aur-pkg-one aur-pkg-two" ]
    [ "$OMS_INSPECT_STATE" = "absent" ]

    OM_TEST_INSTALLED="repo-pkg aur-pkg-one" oms::component::inspect aur-app
    [ "${OMS_INSPECT_AUR_MISSING[*]}" = "aur-pkg-two" ]
    [ "$OMS_INSPECT_STATE" = "partial" ]

    oms::component::inspect dm-one
    [ "${OMS_INSPECT_SERVICES[*]}" = "extra.service" ]
    [ "$OMS_INSPECT_LOGIN_MANAGER" = "dm-one.service" ]
    [ "${OMS_INSPECT_SYSTEM[*]}" = "/etc/dm-one.d/10-test.conf /usr/local/bin/tool-one" ]
}

@test "inspect: a component is applied only when its AUR packages and system files are in place" {
    OM_TEST_INSTALLED="repo-pkg" oms::component::inspect aur-app
    [ "$OMS_INSPECT_STATE" = "partial" ]
    OM_TEST_INSTALLED="repo-pkg aur-pkg-one aur-pkg-two" oms::component::inspect aur-app
    [ "$OMS_INSPECT_STATE" = "applied" ]

    OM_TEST_INSTALLED="dm-one-pkg" oms::component::inspect dm-one
    [ "$OMS_INSPECT_STATE" = "partial" ]
}

# --- --noconfirm -----------------------------------------------------------------

@test "packages: --noconfirm only when asked for" {
    om::pkg::install foo
    grep -qx 'sudo pacman -S --needed -- foo' "$OM_TEST_PACMAN_LOG"
    OM_PKG_NOCONFIRM=1 om::pkg::install bar
    grep -qx 'sudo pacman -S --needed --noconfirm -- bar' "$OM_TEST_PACMAN_LOG"
}

# --- AUR ------------------------------------------------------------------------------

@test "aur: one call to the helper, with --needed --noconfirm (--skipreview for paru)" {
    with_paru
    OM_TEST_INSTALLED="repo-pkg" OM_PKG_NOCONFIRM=1 oms::component::apply aur-app 0
    [ "$(log_of "$OM_TEST_AUR_LOG")" = "paru -S --needed --noconfirm --skipreview -- aur-pkg-one aur-pkg-two" ]
    [[ "${OMS_APPLY_LOG[*]}" == *"AUR packages installed: aur-pkg-one aur-pkg-two"* ]]
}

@test "aur: nothing runs when the AUR packages are already installed" {
    with_paru
    OM_TEST_INSTALLED="repo-pkg aur-pkg-one aur-pkg-two" oms::component::apply aur-app 0
    [ ! -s "$OM_TEST_AUR_LOG" ]
}

@test "aur: as root nothing is installed, and the reason is given" {
    with_paru
    OM_SYS_EUID=0 OM_TEST_INSTALLED="repo-pkg" run oms::component::apply aur-app 0
    [ "$status" -eq 1 ]
    [ ! -s "$OM_TEST_AUR_LOG" ]
    OM_SYS_EUID=0 OM_TEST_INSTALLED="repo-pkg" oms::component::apply aur-app 0 || true
    [[ "${OMS_APPLY_LOG[*]}" == *"never as root"* ]]
}

@test "aur: a failing helper is reported and stops the apply" {
    with_paru
    OM_TEST_AUR_FAIL=1 OM_TEST_INSTALLED="repo-pkg" oms::component::apply aur-app 0 || true
    [[ "${OMS_APPLY_LOG[*]}" == *"AUR installation failed (paru)"* ]]
}

@test "aur: without a helper, paru-bin is built as the user first (dry-run shows the commands)" {
    om::exec::set_dry_run true
    export PATH="${OM_FIXTURES}/core/bin:/usr/bin:/bin"
    OMS_INSPECT_AUR_MISSING=(aur-pkg-one)
    run oms::aur::stage
    [ "$status" -eq 0 ]
    [[ "$output" == *"[dry-run] sudo pacman -S --needed --noconfirm -- git base-devel"* ]]
    [[ "$output" == *"[dry-run] git clone --depth 1 https://aur.archlinux.org/paru-bin.git "* ]]
    # (the dry-run line shows the inner script shell-quoted)
    [[ "$output" == *'makepkg\ -si\ --noconfirm'* ]]
    [[ "$output" == *"[dry-run] paru -S --needed --noconfirm --skipreview -- aur-pkg-one"* ]]
}

@test "aur: invalid package names are refused" {
    with_paru
    OMS_INSPECT_AUR_MISSING=('ok-pkg' 'bad;name')
    run oms::aur::stage
    [ "$status" -eq 1 ]
    [ ! -s "$OM_TEST_AUR_LOG" ]
}

# --- system files ----------------------------------------------------------------------

@test "system files: installed below / with the right modes, backed up when replaced, idempotent" {
    OM_TEST_INSTALLED="dm-one-pkg" oms::component::apply dm-one 0
    [ "$(cat "${OMS_SYSTEM_ROOT}/etc/dm-one.d/10-test.conf")" = "[Theme]
Current=test" ]
    run stat -c %a "${OMS_SYSTEM_ROOT}/usr/local/bin/tool-one"
    [ "$output" = "755" ]
    run stat -c %a "${OMS_SYSTEM_ROOT}/etc/dm-one.d/10-test.conf"
    [ "$output" = "644" ]
    grep -q "sudo install -D -m 0644" "$OM_TEST_PACMAN_LOG"

    # Applying again changes nothing.
    : >"$OM_TEST_PACMAN_LOG"
    OM_TEST_INSTALLED="dm-one-pkg" oms::component::apply dm-one 0
    [[ "${OMS_APPLY_LOG[*]}" == *"System files: already up to date"* ]]
    run ! grep -q "install -D" "$OM_TEST_PACMAN_LOG"

    # A file that differs is saved first.
    printf 'mine\n' >"${OMS_SYSTEM_ROOT}/etc/dm-one.d/10-test.conf"
    OM_TEST_INSTALLED="dm-one-pkg" oms::component::apply dm-one 0
    [ "$(cat "${OMS_SYSTEM_ROOT}/etc/dm-one.d/10-test.conf")" = "[Theme]
Current=test" ]
    [ -n "$OMS_APPLY_BACKUPS" ]
    [ "$(cat "${OMS_APPLY_BACKUPS}/etc/dm-one.d/10-test.conf")" = "mine" ]
}

@test "system files: dry-run writes nothing" {
    om::exec::set_dry_run true
    OM_TEST_INSTALLED="dm-one-pkg" oms::component::apply dm-one 0 >/dev/null
    [ ! -e "${OMS_SYSTEM_ROOT}/etc/dm-one.d/10-test.conf" ]
}

# --- services and the login manager ------------------------------------------------

@test "services: units are enabled (not started) and the login manager is enabled as such" {
    OM_TEST_INSTALLED="dm-one-pkg" oms::component::apply dm-one 0
    [ "$(log_of "$OM_TEST_SYSTEMCTL_LOG")" = "systemctl enable extra.service
systemctl enable dm-one.service" ]
    [[ "${OMS_APPLY_LOG[*]}" == *"Service enabled: dm-one.service"* ]]
}

@test "services: the login manager that is enabled now is disabled first, not removed" {
    mkdir -p "${OMS_SYSTEM_ROOT}/etc/systemd/system"
    ln -s /usr/lib/systemd/system/dm-two.service "${OMS_SYSTEM_ROOT}/etc/systemd/system/display-manager.service"
    [ "$(oms::services::current_login_manager)" = "dm-two.service" ]

    OM_TEST_INSTALLED="dm-one-pkg" oms::component::apply dm-one 0
    # The previous one goes first, then the units, with the login manager last.
    [ "$(log_of "$OM_TEST_SYSTEMCTL_LOG")" = "systemctl disable dm-two.service
systemctl enable extra.service
systemctl enable dm-one.service" ]
    [[ "${OMS_APPLY_LOG[*]}" == *"dm-two.service disabled (not removed)"* ]]
}

@test "services: the same login manager is not disabled and enabled again" {
    mkdir -p "${OMS_SYSTEM_ROOT}/etc/systemd/system"
    ln -s /usr/lib/systemd/system/dm-one.service "${OMS_SYSTEM_ROOT}/etc/systemd/system/display-manager.service"
    OM_TEST_INSTALLED="dm-one-pkg" oms::component::apply dm-one 0
    run ! grep -q "disable" "$OM_TEST_SYSTEMCTL_LOG"
}

@test "services: a failure is reported" {
    OM_TEST_SYSTEMCTL_FAIL=1 OM_TEST_INSTALLED="dm-one-pkg" run oms::component::apply dm-one 0
    [ "$status" -eq 1 ]
}

@test "services: only valid unit names are used" {
    run oms::services::valid_unit "sddm.service"
    [ "$status" -eq 0 ]
    for bad in "x" "a b.service" "../x.service" "x;y.service" ".service" "sddm"; do
        run oms::services::valid_unit "$bad"
        [ "$status" -eq 1 ] || { printf 'accepted: %s\n' "$bad" >&2; return 1; }
    done
}

@test "login manager: a login manager is in charge when chosen or already enabled" {
    OMS_INSPECT_LOGIN_MANAGER=""
    run oms::services::in_charge
    [ "$status" -eq 1 ]
    OMS_INSPECT_LOGIN_MANAGER="dm-one.service"
    oms::services::in_charge
    OMS_INSPECT_LOGIN_MANAGER=""
    mkdir -p "${OMS_SYSTEM_ROOT}/etc/systemd/system"
    ln -s /x/gdm.service "${OMS_SYSTEM_ROOT}/etc/systemd/system/display-manager.service"
    oms::services::in_charge
}
