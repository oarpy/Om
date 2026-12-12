#!/usr/bin/env bats
# What OMS does after a desktop component is applied: connect the Oms shell to
# the compositors and start the session at login. The real components are
# used; pacman, sudo and the `oms` program are test doubles.

# Each @test runs in its own subshell, so exported test variables are local to
# it on purpose; some globals are read by the code under test.
# shellcheck disable=SC2016,SC2030,SC2031,SC2034

load ../test_helper

setup() {
    om_test_env
    export OM_TEST_PACMAN_LOG="${BATS_TEST_TMPDIR}/pacman.log"
    export OM_TEST_OMS_LOG="${BATS_TEST_TMPDIR}/oms.log"
    export OMS_BIN_DIR="${BATS_TEST_TMPDIR}/bin"
    mkdir -p "$OMS_BIN_DIR"
    : >"$OM_TEST_OMS_LOG"
    om_load_oms
    unset OMS_COMPONENT_PATHS
    oms::registry::load
    om::log::init "${BATS_TEST_TMPDIR}/om.log"
    PROFILE="${HOME}/.bash_profile"
    DATA="${HOME}/.local/share/oms"
}

# Makes the `oms` double visible, as after the Oms shell was built.
oms_is_built() {
    export PATH="${OM_FIXTURES}/oms/bin:${PATH}"
}

block_count() {
    grep -c '^# BEGIN OMS session$' "$PROFILE"
}

# --- starting the session --------------------------------------------------

@test "session: an environment starts at login on tty1" {
    OMS_APPLY_LOG=()
    oms::session::after_apply hyprland

    grep -qx '# BEGIN OMS session' "$PROFILE"
    grep -qx '    exec start-hyprland' "$PROFILE"
    grep -qF '[ "${XDG_VTNR:-}" = "1" ]' "$PROFILE"
    grep -qx '# END OMS session' "$PROFILE"
    [[ "${OMS_APPLY_LOG[*]}" == *"Hyprland starts when you log in on tty1"* ]]
    bash -n "$PROFILE"
}

@test "session: each environment uses its own command" {
    oms::session::after_apply niri
    grep -qx '    exec niri-session' "$PROFILE"
    oms::session::after_apply umbriel
    grep -qx '    exec start-umbriel' "$PROFILE"
}

@test "session: applying again, or another environment, keeps a single block" {
    oms::session::after_apply hyprland
    oms::session::after_apply hyprland
    [ "$(block_count)" -eq 1 ]

    oms::session::after_apply niri
    [ "$(block_count)" -eq 1 ]
    grep -qx '    exec niri-session' "$PROFILE"
    run ! grep -qx '    exec start-hyprland' "$PROFILE"
}

@test "session: what is already in the profile stays, and is backed up" {
    mkdir -p "$HOME"
    printf '%s\n' '# mine' 'export EDITOR=nano' >"$PROFILE"
    OMS_APPLY_LOG=()
    OMS_APPLY_BACKUPS=""

    oms::session::after_apply hyprland

    grep -qx 'export EDITOR=nano' "$PROFILE"
    [ -n "$OMS_APPLY_BACKUPS" ]
    [ "$(cat "${OMS_APPLY_BACKUPS}${PROFILE}")" = "# mine
export EDITOR=nano" ]
}

@test "session: the block is valid shell and only starts on tty1 outside a session" {
    oms::session::after_apply hyprland
    local fake="${BATS_TEST_TMPDIR}/fakebin"
    mkdir -p "$fake"
    printf '#!/usr/bin/env bash\necho STARTED "$0"\n' >"${fake}/start-hyprland"
    chmod +x "${fake}/start-hyprland"

    run env -i PATH="${fake}:/usr/bin:/bin" XDG_VTNR=1 bash --norc -c ". '$PROFILE'; echo reached"
    [[ "$output" == *"STARTED"* ]]
    [[ "$output" != *"reached"* ]]

    run env -i PATH="${fake}:/usr/bin:/bin" XDG_VTNR=2 bash --norc -c ". '$PROFILE'; echo reached"
    [ "$output" = "reached" ]

    run env -i PATH="${fake}:/usr/bin:/bin" XDG_VTNR=1 WAYLAND_DISPLAY=wayland-1 bash --norc -c ". '$PROFILE'; echo reached"
    [ "$output" = "reached" ]

    run env -i PATH="/usr/bin:/bin" XDG_VTNR=1 bash --norc -c ". '$PROFILE'; echo reached"
    [ "$output" = "reached" ]
}

@test "session: session_autostart=false leaves the profile alone" {
    oms::settings::set session_autostart false
    OMS_APPLY_LOG=()
    oms::session::after_apply hyprland
    [ ! -e "$PROFILE" ]
    [[ "${OMS_APPLY_LOG[*]}" == *"not started at login"* ]]
}

@test "session: the setting only accepts true or false" {
    run oms::settings::set session_autostart maybe
    [ "$status" -eq 1 ]
    oms::settings::set session_autostart true
}

@test "session: components that are not environments start nothing" {
    oms::session::after_apply desktop-base
    [ ! -e "$PROFILE" ]
}

@test "session: dry-run writes nothing" {
    om::exec::set_dry_run true
    OMS_APPLY_LOG=()
    oms_is_built
    OM_TEST_INSTALLED="hyprland niri" oms::session::after_apply hyprland >/dev/null
    [ ! -e "$PROFILE" ]
    [ ! -e "$DATA" ]
    [[ "${OMS_APPLY_LOG[*]}" == *"would start"* ]]
    [ ! -s "$OM_TEST_OMS_LOG" ]
}

# --- connecting the shell ---------------------------------------------------

@test "connect: the Oms shell is connected to every supported compositor that is installed" {
    oms_is_built
    OMS_APPLY_LOG=()
    OM_TEST_INSTALLED="hyprland niri umbriel" oms::session::after_apply oms-shell

    [ "$(cat "$OM_TEST_OMS_LOG")" = "oms install hyprland
oms install niri" ]
    [[ "${OMS_APPLY_LOG[*]}" == *"Oms shell: connected to Hyprland"* ]]
    [[ "${OMS_APPLY_LOG[*]}" == *"Oms shell: connected to Niri"* ]]
    [[ "${OMS_APPLY_LOG[*]}" != *"Umbriel"* ]]
    # Applying the shell is not applying an environment: no session block.
    [ ! -e "$PROFILE" ]
}

@test "connect: compositors that are not installed are skipped" {
    oms_is_built
    OM_TEST_INSTALLED="niri" oms::session::after_apply oms-shell
    [ "$(cat "$OM_TEST_OMS_LOG")" = "oms install niri" ]
}

@test "connect: starter files are left for the first start, and never overwritten" {
    oms_is_built
    OM_TEST_INSTALLED="hyprland niri" oms::session::after_apply oms-shell

    grep -qx 'exec-once = oms' "${DATA}/hyprland.conf"
    grep -qF 'hl.exec_cmd("oms")' "${DATA}/hyprland.lua"
    grep -qx 'spawn-at-startup "oms"' "${DATA}/niri.kdl"

    # The shell rewrites these files itself once it runs.
    printf '%s\n' '# generated by the shell' >"${DATA}/hyprland.conf"
    OM_TEST_INSTALLED="hyprland niri" oms::session::after_apply oms-shell
    [ "$(cat "${DATA}/hyprland.conf")" = "# generated by the shell" ]
}

@test "connect: applying an environment connects it when the shell is already there" {
    oms_is_built
    OM_TEST_INSTALLED="hyprland" oms::session::after_apply hyprland

    [ "$(cat "$OM_TEST_OMS_LOG")" = "oms install hyprland" ]
    grep -qx '    exec start-hyprland' "$PROFILE"
}

@test "connect: without the shell built there is nothing to connect yet" {
    OMS_APPLY_LOG=()
    OM_TEST_INSTALLED="hyprland" oms::session::after_apply hyprland
    [ ! -s "$OM_TEST_OMS_LOG" ]
    [ ! -e "$DATA" ]
    [[ "${OMS_APPLY_LOG[*]}" != *"Oms shell:"* ]]
}

@test "connect: a failure is reported with the command to run, and the apply goes on" {
    oms_is_built
    OMS_APPLY_LOG=()
    OM_TEST_OMS_FAIL=1 OM_TEST_INSTALLED="hyprland" run oms::session::after_apply oms-shell
    [ "$status" -eq 0 ]

    OM_TEST_OMS_FAIL=1 OM_TEST_INSTALLED="hyprland" oms::session::after_apply oms-shell
    [[ "${OMS_APPLY_LOG[*]}" == *"could not connect it to Hyprland; run: oms install hyprland"* ]]
    [ ! -e "${DATA}/hyprland.conf" ]
}

# --- as part of applying a component ---------------------------------------------

@test "apply: applying an environment sets the session up" {
    OM_TEST_INSTALLED="" oms::component::apply hyprland 0
    grep -qx '    exec start-hyprland' "$PROFILE"
    [[ "${OMS_APPLY_LOG[*]}" == *"Session: Hyprland starts when you log in on tty1"* ]]
}

@test "apply: a failed apply does not touch the session" {
    OM_TEST_REPO="nothing-here" run oms::component::apply hyprland 0
    [ "$status" -eq 1 ]
    [ ! -e "$PROFILE" ]
}

# --- the components ------------------------------------------------------------

@test "components: environments declare how their session starts" {
    [ "$(oms::registry::get hyprland session_command)" = "start-hyprland" ]
    [ "$(oms::registry::get niri session_command)" = "niri-session" ]
    [ "$(oms::registry::get umbriel session_command)" = "start-umbriel" ]
    [ "$(oms::registry::get oms-shell compositors)" = "hyprland,niri" ]
}

@test "components: invalid session fields are rejected" {
    local dir="${BATS_TEST_TMPDIR}/components/odd"
    mkdir -p "$dir"
    printf '%s\n' id=odd name=Odd description=x type=environment order=9 available=true \
        'session_command=start; reboot' >"${dir}/component.conf"
    export OMS_COMPONENT_PATHS="${BATS_TEST_TMPDIR}/components"
    oms::registry::load
    run ! oms::registry::has odd
    [[ "${OMS_COMPONENT_ERRORS[*]}" == *"invalid session_command"* ]]
}
