#!/usr/bin/env bats
# The setup engine: a whole selection installed as one transaction.
# pacman, sudo, the AUR helper and systemctl are test doubles; system files go
# below a temporary root.

# Each @test runs in its own subshell, so exported test variables are local to
# it on purpose; some globals are read by the code under test.
# shellcheck disable=SC2016,SC2030,SC2031,SC2034

load ../test_helper

setup() {
    om_test_env
    export OM_TEST_PACMAN_LOG="${BATS_TEST_TMPDIR}/pacman.log"
    export OM_TEST_AUR_LOG="${BATS_TEST_TMPDIR}/aur.log"
    export OM_TEST_SYSTEMCTL_LOG="${BATS_TEST_TMPDIR}/systemctl.log"
    export OMS_SYSTEM_ROOT="${BATS_TEST_TMPDIR}/system"
    export OM_SYS_EUID=1000
    export OMS_SUDO_KEEPALIVE_INTERVAL=1
    mkdir -p "$OMS_SYSTEM_ROOT"
    for log in "$OM_TEST_PACMAN_LOG" "$OM_TEST_AUR_LOG" "$OM_TEST_SYSTEMCTL_LOG"; do : >"$log"; done
    export PATH="${OM_FIXTURES}/oms/aur:${PATH}"
    om_load_oms
    export OMS_COMPONENT_PATHS="${OM_FIXTURES}/oms/catalog"
    export OMS_CATEGORY_PATHS="${OM_FIXTURES}/oms/categories"
    oms::registry::load
    oms::setup::load_categories
    om::log::init "${BATS_TEST_TMPDIR}/om.log"
    oms::selection::detect
    oms::selection::reset
}

# A selection with a desktop, a login manager, a terminal and a browser with AUR packages.
choose_all() {
    oms::selection::set desktop wm-a
    oms::selection::set login dm-one
    oms::selection::set terminal term-a
    oms::selection::set browser aur-app
}

# How many times pacman was asked to INSTALL (queries are not counted).
installs() { grep -c '^sudo pacman -S --needed' "$OM_TEST_PACMAN_LOG" || true; }

# How many times sudo was used at all.
sudo_calls() { grep -c '^sudo ' "$OM_TEST_PACMAN_LOG" || true; }

@test "prepare: an invalid selection is refused with the reasons" {
    oms::selection::set shell shell-x
    local -a lines=()
    run oms::setup::prepare lines
    [ "$status" -eq 1 ]
    oms::setup::prepare lines || true
    [[ "${OMS_SETUP_ERRORS[*]}" == *"Shell X needs one of: wm-a"* ]]
}

@test "prepare: nothing to do when everything is installed" {
    export OM_TEST_INSTALLED="wm-a-pkg term-a-pkg"
    oms::selection::detect
    oms::selection::reset
    oms::selection::set login ""
    oms::selection::set shell ""
    local -a lines=()
    local rc=0
    oms::setup::prepare lines || rc=$?
    [ "$rc" -eq 3 ]
    [[ "${lines[*]}" == *"already installed"* ]]
}

@test "prepare: the summary names the choices, the packages, every AUR package and --noconfirm" {
    choose_all
    local -a lines=()
    oms::setup::prepare lines
    local text
    printf -v text '%s\n' "${lines[@]}"
    [[ "$text" == *"Desktop:"*"WM A"* ]]
    [[ "$text" == *"Login manager: DM One"* ]]
    [[ "$text" == *"Browser:"*"AUR App"* ]]
    [[ "$text" == *"Packages from the repositories: 4"* ]]
    [[ "$text" == *"Packages from the AUR: 2, built from recipes nobody at OM reviewed:"* ]]
    [[ "$text" == *"    aur-pkg-one"* ]]
    [[ "$text" == *"    aur-pkg-two"* ]]
    [[ "$text" == *"dm-one.service will be enabled as the login manager"* ]]
    [[ "$text" == *"Everything is installed with --noconfirm"* ]]
}

@test "prepare: a login manager that is replaced is said so; a missing AUR helper too" {
    choose_all
    mkdir -p "${OMS_SYSTEM_ROOT}/etc/systemd/system"
    ln -s /usr/lib/systemd/system/dm-two.service "${OMS_SYSTEM_ROOT}/etc/systemd/system/display-manager.service"
    export PATH="${OM_FIXTURES}/core/bin:/usr/bin:/bin"
    local -a lines=() 
    oms::setup::prepare lines
    local text
    printf -v text '%s\n' "${lines[@]}"
    [[ "$text" == *"(dm-two.service is disabled, not removed)"* ]]
    [[ "$text" == *"there is no AUR helper: paru-bin is built from the AUR first"* ]]
}

@test "install: ONE pacman call for the repositories, ONE for the AUR, --noconfirm in both" {
    choose_all
    local -a lines=()
    oms::setup::prepare lines
    oms::setup::install
    [ "$(installs)" -eq 1 ]
    grep -qx 'sudo pacman -S --needed --noconfirm -- wm-a-pkg dm-one-pkg term-a-pkg repo-pkg' "$OM_TEST_PACMAN_LOG"
    [ "$(cat "$OM_TEST_AUR_LOG")" = "paru -S --needed --noconfirm --skipreview -- aur-pkg-one aur-pkg-two" ]
}

@test "install: the sudo password is asked once, up front" {
    choose_all
    local -a lines=()
    oms::setup::prepare lines
    oms::setup::install
    [ "$(grep -c '^sudo -v$' "$OM_TEST_PACMAN_LOG")" -eq 1 ]
    [ "$(grep '^sudo ' "$OM_TEST_PACMAN_LOG" | sed -n 1p)" = "sudo -v" ]
}

@test "install: services, system files and the login manager are done, and the terminal is remembered" {
    choose_all
    local -a lines=()
    oms::setup::prepare lines
    oms::setup::install
    [[ "$(cat "$OM_TEST_SYSTEMCTL_LOG")" == *"systemctl enable dm-one.service"* ]]
    [ -f "${OMS_SYSTEM_ROOT}/etc/dm-one.d/10-test.conf" ]
    [ "$(oms::settings::get terminal)" = "term-a" ]
    grep -qx 'terminal=term-a' "${XDG_CONFIG_HOME}/om/oms.conf"
}

@test "install: with a login manager the session is not started from tty1, and an old block goes" {
    choose_all
    mkdir -p "$HOME"
    printf '%s\n' '# mine' >"${HOME}/.bash_profile"
    om::fs::managed_block "${HOME}/.bash_profile" "OMS session" 'exec wm-a-session' "${BATS_TEST_TMPDIR}/b" >/dev/null
    grep -q "BEGIN OMS session" "${HOME}/.bash_profile"

    local -a lines=()
    oms::setup::prepare lines
    oms::setup::install
    run ! grep -q "BEGIN OMS session" "${HOME}/.bash_profile"
    grep -qx '# mine' "${HOME}/.bash_profile"
    [[ "${OMS_APPLY_LOG[*]}" == *"a login manager starts WM A"* ]]
}

@test "install: without a login manager the chosen desktop starts from tty1" {
    oms::selection::set desktop wm-a
    oms::selection::set login ""
    local -a lines=()
    oms::setup::prepare lines
    oms::setup::install
    grep -qx '    exec wm-a-session' "${HOME}/.bash_profile"
}

@test "install: a failing stage is named, and a second run only does what is missing" {
    choose_all
    local -a lines=()
    oms::setup::prepare lines
    OM_TEST_AUR_FAIL=1 run oms::setup::install
    [ "$status" -eq 1 ]
    OM_TEST_AUR_FAIL=1 oms::setup::install || true
    [ "$OMS_SETUP_FAILED_STAGE" = "AUR packages" ]
    [[ "${OMS_APPLY_LOG[*]}" == *"AUR installation failed"* ]]
    # Nothing after the failed stage ran.
    run ! grep -q "enable dm-one.service" "$OM_TEST_SYSTEMCTL_LOG"
    [ ! -f "${OMS_SYSTEM_ROOT}/etc/dm-one.d/10-test.conf" ]

    # Fixed: it goes on from there (the repository packages are installed now).
    : >"$OM_TEST_SYSTEMCTL_LOG"
    OM_TEST_INSTALLED="wm-a-pkg dm-one-pkg term-a-pkg repo-pkg" oms::setup::prepare lines
    OM_TEST_INSTALLED="wm-a-pkg dm-one-pkg term-a-pkg repo-pkg" oms::setup::install
    [[ "$(cat "$OM_TEST_SYSTEMCTL_LOG")" == *"enable dm-one.service"* ]]
}

@test "install: a wrong sudo password stops before anything is installed" {
    choose_all
    printf '%s\n' '#!/usr/bin/env bash' '[[ "${1:-}" == "-v" ]] && exit 1' 'exit 0' >"${BATS_TEST_TMPDIR}/sudo"
    chmod +x "${BATS_TEST_TMPDIR}/sudo"
    export PATH="${BATS_TEST_TMPDIR}:${PATH}"
    local -a lines=()
    oms::setup::prepare lines
    run oms::setup::install
    [ "$status" -eq 1 ]
    [ ! -s "$OM_TEST_AUR_LOG" ]
}

@test "install: as root AUR packages are refused before anything is installed" {
    choose_all
    local -a lines=()
    OM_SYS_EUID=0 run oms::setup::prepare lines
    [ "$status" -eq 1 ]
    [ "$(installs)" -eq 0 ]
    [ "$(sudo_calls)" -eq 0 ]
}

@test "install: dry-run installs nothing, asks for no password and writes nothing" {
    choose_all
    om::exec::set_dry_run true
    local -a lines=()
    oms::setup::prepare lines
    run oms::setup::install
    [ "$status" -eq 0 ]
    [[ "$output" == *"[dry-run] sudo pacman -S --needed --noconfirm -- wm-a-pkg dm-one-pkg term-a-pkg repo-pkg"* ]]
    [ "$(sudo_calls)" -eq 0 ]
    [ ! -f "${OMS_SYSTEM_ROOT}/etc/dm-one.d/10-test.conf" ]
}
