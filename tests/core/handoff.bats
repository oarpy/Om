#!/usr/bin/env bats
# The handoff between modules, coordinated by OM Core: a module that leaves an
# installed system mounted, OM offering to set it up, and releasing it.
# Everything that would change the system runs in dry-run mode, so the
# commands are printed and nothing is executed.

# Some globals set here are read by the code under test.
# shellcheck disable=SC2030,SC2031,SC2034,SC2317,SC2329

load ../test_helper

setup() {
    om_test_env
    export TMPDIR="$BATS_TEST_TMPDIR"
    export FIXTURE_LOG="${BATS_TEST_TMPDIR}/fixture.log"
    export FIXTURE_TARGET="${BATS_TEST_TMPDIR}/mnt"
    mkdir -p "$FIXTURE_TARGET"
    : >"$FIXTURE_LOG"
    om_load_core
    om::config::load
    om::ui::init never
    om::env::detect
    om::log::init "${BATS_TEST_TMPDIR}/om.log"
}

# Modules from the handoff fixtures; "$1" lists which ones are present.
use_modules() {
    local dir="${BATS_TEST_TMPDIR}/modules" id
    mkdir -p "$dir"
    for id in "$@"; do
        cp -r "${OM_FIXTURES}/handoff-modules/${id}" "$dir/"
    done
    export OM_MODULE_PATHS="$dir"
    om::config::load
    om::registry::discover
}

write_handoff() {
    printf '%s\n' "$@" >"${BATS_TEST_TMPDIR}/handoff.conf"
}

# --- the file -------------------------------------------------------------

@test "handoff: a complete file is accepted" {
    local -A h=()
    write_handoff handoff_version=1 kind=target-system target=/mnt username=alice volumes=omi-home,omi-root
    om::handoff::read "${BATS_TEST_TMPDIR}/handoff.conf" h
    [ "${h[target]}" = "/mnt" ]
    [ "${h[username]}" = "alice" ]
    [ "${h[volumes]}" = "omi-home,omi-root" ]
}

@test "handoff: a system without encrypted volumes needs none" {
    local -A h=()
    write_handoff handoff_version=1 kind=target-system target=/mnt username=alice volumes=
    om::handoff::read "${BATS_TEST_TMPDIR}/handoff.conf" h
    [ -z "${h[volumes]}" ]
}

@test "handoff: unusable files are rejected" {
    local -A h=()
    local good=(handoff_version=1 kind=target-system target=/mnt username=alice volumes=omi-root)

    write_handoff handoff_version=2 kind=target-system target=/mnt username=alice
    run om::handoff::read "${BATS_TEST_TMPDIR}/handoff.conf" h
    [ "$status" -eq 1 ]

    write_handoff handoff_version=1 kind=something target=/mnt username=alice
    run om::handoff::read "${BATS_TEST_TMPDIR}/handoff.conf" h
    [ "$status" -eq 1 ]

    local bad
    for bad in target=/ target=relative target=/mnt/../etc 'target=/mnt;reboot' target= \
        username=Root username='a;b' username= volumes='omi-root;x' volumes=-bad 'volumes=omi-root,'; do
        write_handoff "${good[@]}" "$bad"
        run om::handoff::read "${BATS_TEST_TMPDIR}/handoff.conf" h
        [ "$status" -eq 1 ] || { printf 'accepted: %s\n' "$bad" >&2; return 1; }
    done
}

# --- who can set up a system ---------------------------------------------

@test "handoff: the module that can set up a system is found through its manifest" {
    use_modules installer target-setup
    [ "$(om::registry::get target-setup target_setup)" = "true" ]
    [ "$(om::registry::get installer target_setup)" = "false" ]
    [ "$(om::handoff::setup_module)" = "target-setup" ]
}

@test "handoff: nothing is offered when no module can set up a system" {
    use_modules installer
    run om::handoff::setup_module
    [ "$status" -eq 1 ]
}

@test "registry: target_setup must be true or false" {
    local dir="${BATS_TEST_TMPDIR}/modules"
    mkdir -p "${dir}/odd"
    printf '%s\n' id=odd name=Odd version=1.0.0 description=x entry=main.sh om_api=1 target_setup=maybe >"${dir}/odd/module.conf"
    printf '#!/usr/bin/env bash\n' >"${dir}/odd/main.sh"
    export OM_MODULE_PATHS="$dir"
    om::config::load
    om::registry::discover
    run ! om::registry::has odd
    [[ "${OM_REGISTRY_INVALID[*]}" == *"target_setup must be true or false"* ]]
}

# --- the whole flow ------------------------------------------------------------

# The dry-run lines can follow a prompt on the same line, so they are cut out.
commands() { grep -o '\[dry-run\] .*$' <<<"$output" | sed 's/^\[dry-run\] //'; }

in_order() {
    local expected line=0 found
    for expected in "$@"; do
        found="$(commands | grep -n -F -x -- "$expected" | cut -d: -f1 | head -1)"
        if [[ -z "$found" ]] || (( found <= line )); then
            printf 'missing or out of order: %s\n' "$expected" >&2
            return 1
        fi
        line=$found
    done
}

@test "handoff: accepting sets the system up inside it, then releases it" {
    use_modules installer target-setup
    om::exec::set_dry_run true

    run om::dispatcher::run installer <<<$'y\nn\n'
    [ "$status" -eq 0 ]
    [[ "$output" == *"Install Fixture Shell on the new system"* ]]

    in_order \
        "env OM_INSTALL_ROOT=${FIXTURE_TARGET} ${OM_ROOT}/om install" \
        "install -D -m 0440 /dev/stdin ${FIXTURE_TARGET}/etc/sudoers.d/99-om-setup <<< [stdin redacted]" \
        "arch-chroot ${FIXTURE_TARGET} visudo -cf /etc/sudoers.d/99-om-setup" \
        "arch-chroot ${FIXTURE_TARGET} runuser -l alice -c exec\\ /usr/bin/om\\ run\\ target-setup" \
        "rm -f -- ${FIXTURE_TARGET}/etc/sudoers.d/99-om-setup"

    # The module that mounted the system was asked to release it, with the
    # file that described it.
    grep -q "^released .*/om-handoff\..*/handoff.conf$" "$FIXTURE_LOG"
}

@test "handoff: declining runs nothing in the new system but still releases it" {
    use_modules installer target-setup
    om::exec::set_dry_run true

    run om::dispatcher::run installer <<<$'n\nn\n'
    [ "$status" -eq 0 ]
    [[ "$output" != *"arch-chroot"* ]]
    [[ "$output" != *"sudoers"* ]]
    [ "$(wc -l <"$FIXTURE_LOG")" -eq 1 ]
}

@test "handoff: with no module able to set the system up, it is only released" {
    use_modules installer
    om::exec::set_dry_run true

    run om::dispatcher::run installer <<<$'n\n'
    [ "$status" -eq 0 ]
    [[ "$output" != *"Install "* ]]
    [[ "$output" != *"arch-chroot"* ]]
    [ "$(wc -l <"$FIXTURE_LOG")" -eq 1 ]
}

@test "handoff: the restart question follows a released system" {
    use_modules installer
    om::exec::set_dry_run true

    run om::dispatcher::run installer <<<$'y\n'
    [ "$status" -eq 0 ]
    [[ "$output" == *"Remove the installation medium, then restart"* ]]
    in_order "systemctl reboot"

    run om::dispatcher::run installer <<<$'n\n'
    [[ "$output" != *"systemctl reboot"* ]]
}

@test "handoff: the temporary sudo rule is removed even when the setup fails" {
    use_modules installer target-setup
    om::exec::set_dry_run true
    eval "$(declare -f om::exec::run | sed '1s/om::exec::run/orig_exec_run/')"
    # shellcheck disable=SC2329 # the setup command fails; everything else is a dry run
    om::exec::run() {
        if [[ "$*" == *"runuser"* ]]; then
            return 1
        fi
        orig_exec_run "$@"
    }

    run om::dispatcher::run installer <<<$'y\n'
    [ "$status" -eq 0 ]
    [[ "$output" == *"could not be set up on the new system"* ]]
    [[ "$output" == *"om run target-setup"* ]]
    in_order \
        "install -D -m 0440 /dev/stdin ${FIXTURE_TARGET}/etc/sudoers.d/99-om-setup <<< [stdin redacted]" \
        "rm -f -- ${FIXTURE_TARGET}/etc/sudoers.d/99-om-setup"
    [ "$(wc -l <"$FIXTURE_LOG")" -eq 1 ]
}

@test "handoff: the new system must really be installed (outside dry run)" {
    use_modules installer target-setup
    # shellcheck disable=SC2329 # the real checks run; commands that change things do not
    om::exec::run() { printf '[exec] %s\n' "$*"; }

    run om::handoff::_prepare "$FIXTURE_TARGET" alice
    [ "$status" -eq 1 ]
    [[ "$(cat "${BATS_TEST_TMPDIR}/om.log")" == *"does not hold an installed system"* ]]
}

# A real (not dry-run) run with an arch-chroot that draws something, like the
# module's screen would, and an `om` that reports its progress.
fake_system() {
    mkdir -p "${BATS_TEST_TMPDIR}/bin" "${FIXTURE_TARGET}/etc" "${BATS_TEST_TMPDIR}/om-root"
    : >"${FIXTURE_TARGET}/etc/os-release"
    printf '%s\n' '#!/usr/bin/env bash' 'printf "SCREEN-OF-THE-MODULE %s\n" "$*"' >"${BATS_TEST_TMPDIR}/bin/arch-chroot"
    printf '%s\n' '#!/usr/bin/env bash' 'printf "INSTALL-PROGRESS %s\n" "$*"' >"${BATS_TEST_TMPDIR}/om-root/om"
    chmod +x "${BATS_TEST_TMPDIR}/bin/arch-chroot" "${BATS_TEST_TMPDIR}/om-root/om"
    export PATH="${BATS_TEST_TMPDIR}/bin:${PATH}"
    OM_ROOT="${BATS_TEST_TMPDIR}/om-root"
}

@test "handoff: what runs in the new system is shown on the terminal, not sent to the log" {
    use_modules installer target-setup
    fake_system
    om::handoff::_prepare() { return 0; }
    om::handoff::_cleanup() { return 0; }

    run om::handoff::_setup target-setup "$FIXTURE_TARGET" alice
    [ "$status" -eq 0 ]
    [[ "$output" == *"SCREEN-OF-THE-MODULE ${FIXTURE_TARGET} runuser -l alice -c exec /usr/bin/om run target-setup"* ]]
    run grep -c SCREEN-OF-THE-MODULE "${BATS_TEST_TMPDIR}/om.log"
    [ "$output" = "0" ]
}

@test "handoff: OM's own installation in the new system shows its progress" {
    use_modules installer target-setup
    fake_system

    run om::handoff::_prepare "$FIXTURE_TARGET" alice
    [ "$status" -eq 0 ]
    [[ "$output" == *"INSTALL-PROGRESS install"* ]]
    # The temporary sudo rule was written.
    [ -f "${FIXTURE_TARGET}/etc/sudoers.d/99-om-setup" ]
    run stat -c %a "${FIXTURE_TARGET}/etc/sudoers.d/99-om-setup"
    [ "$output" = "440" ]
}

@test "handoff: the module's own argument is added to the command run in the new system" {
    use_modules installer target-setup
    printf 'target_setup_args=setup\n' >>"${BATS_TEST_TMPDIR}/modules/target-setup/module.conf"
    om::registry::discover
    [ "$(om::registry::get target-setup target_setup_args)" = "setup" ]
    om::exec::set_dry_run true

    run om::dispatcher::run installer <<<$'y\nn\n'
    in_order "arch-chroot ${FIXTURE_TARGET} runuser -l alice -c exec\\ /usr/bin/om\\ run\\ target-setup\\ setup"
}

@test "registry: target_setup_args must be one safe word" {
    local dir="${BATS_TEST_TMPDIR}/modules" bad
    for bad in 'two words' 'x;reboot' 'UPPER' '-x'; do
        rm -rf "$dir"
        mkdir -p "${dir}/odd"
        printf '%s\n' id=odd name=Odd version=1.0.0 description=x entry=main.sh om_api=1 "target_setup_args=${bad}" >"${dir}/odd/module.conf"
        printf '#!/usr/bin/env bash\n' >"${dir}/odd/main.sh"
        export OM_MODULE_PATHS="$dir"
        om::config::load
        om::registry::discover
        run ! om::registry::has odd
        [[ "${OM_REGISTRY_INVALID[*]}" == *"target_setup_args must be one word"* ]] || { printf 'accepted: %s\n' "$bad" >&2; return 1; }
    done
}

@test "handoff: a failed installation is only released, never set up" {
    use_modules installer target-setup
    om::exec::set_dry_run true

    FIXTURE_EXIT_CODE=1 run om::dispatcher::run installer </dev/null
    [ "$status" -eq 1 ]
    [[ "$output" != *"Install Fixture Shell"* ]]
    [[ "$output" != *"arch-chroot"* ]]
    [ "$(wc -l <"$FIXTURE_LOG")" -eq 1 ]
}

@test "handoff: a release that fails tells how to unmount by hand" {
    use_modules installer
    om::exec::set_dry_run true

    FIXTURE_RELEASE_EXIT=1 run om::dispatcher::run installer <<<$'n\n'
    [[ "$output" == *"could not be unmounted cleanly"* ]]
    [[ "$output" == *"umount -R ${FIXTURE_TARGET}"* ]]
    [[ "$output" != *"systemctl reboot"* ]]
}

@test "handoff: an unusable file is reported and nothing is run" {
    use_modules installer target-setup
    om::exec::set_dry_run true

    FIXTURE_TARGET='/mnt;reboot' run om::dispatcher::run installer <<<$'y\n'
    [[ "$output" == *"left a handoff file OM cannot use"* ]]
    [[ "$output" != *"arch-chroot"* ]]
}

@test "handoff: modules that leave nothing behind are not affected" {
    use_modules installer
    run om::dispatcher::run installer --release "${BATS_TEST_TMPDIR}/x" </dev/null
    [ "$status" -eq 0 ]
    [[ "$output" != *"Install "* ]]
}

@test "handoff: the private directory is gone after the module exits" {
    use_modules installer
    om::exec::set_dry_run true
    om::dispatcher::run installer <<<$'n\nn\n' >/dev/null
    run bash -c "ls -d ${BATS_TEST_TMPDIR}/om-handoff.* 2>/dev/null"
    [ "$status" -ne 0 ]
}
