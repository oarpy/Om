#!/usr/bin/env bats
# The setup wizard and `om run oms setup`, through OMS's entry point, in plain
# mode with scripted answers. The catalog and categories are fixtures; pacman,
# sudo, the AUR helper and systemctl are test doubles.

# Each @test runs in its own subshell, so exported test variables are local to
# it on purpose; some globals are read by the code under test.
# shellcheck disable=SC2030,SC2031,SC2034

load ../test_helper

setup() {
    om_test_env
    OMS="${OM_TEST_ROOT}/modules/oms/main.sh"
    export OMS_COMPONENT_PATHS="${OM_FIXTURES}/oms/catalog"
    export OMS_CATEGORY_PATHS="${OM_FIXTURES}/oms/categories"
    export OMS_SYSTEM_ROOT="${BATS_TEST_TMPDIR}/system"
    export OM_TEST_PACMAN_LOG="${BATS_TEST_TMPDIR}/pacman.log"
    export OM_TEST_AUR_LOG="${BATS_TEST_TMPDIR}/aur.log"
    export OM_TEST_SYSTEMCTL_LOG="${BATS_TEST_TMPDIR}/systemctl.log"
    export OM_SYS_EUID=1000
    export OMS_SUDO_KEEPALIVE_INTERVAL=1
    export PATH="${OM_FIXTURES}/oms/aur:${PATH}"
    mkdir -p "$OMS_SYSTEM_ROOT"
    for log in "$OM_TEST_PACMAN_LOG" "$OM_TEST_AUR_LOG" "$OM_TEST_SYSTEMCTL_LOG"; do : >"$log"; done
}

installs() { grep -c '^sudo pacman -S --needed' "$OM_TEST_PACMAN_LOG" || true; }


@test "wizard: the menu offers Install first" {
    run "$OMS" <<<'6'
    [[ "$output" == *"1) Install"* ]]
    [[ "$output" == *"Choose programs by category and install them all at once"* ]]
}

@test "wizard: pages by category, a summary, one confirmation, then everything is installed" {
    # 1 Install -> 1 Start -> desktop: WM A -> shell: Shell X -> login: (DM One by default)
    # -> terminal: (Term A by default) -> browser: AUR App -> y -> Enter (finish) -> 6 Exit
    run "$OMS" <<<$'1\n1\n1\n\n1\n\n\n\n1\n\ny\n\n6\n'
    [ "$status" -eq 0 ]
    [[ "$output" == *"OmShell setup"* ]]
    [[ "$output" == *"== Desktop  (2/7) =="* ]]
    [[ "$output" == *"== Login manager  (4/7) =="* ]]
    [[ "$output" == *"== Browser  (6/7) =="* ]]
    [[ "$output" == *"Packages from the AUR: 2"* ]]
    [[ "$output" == *"    aur-pkg-one"* ]]
    [[ "$output" == *"Everything is installed with --noconfirm"* ]]
    [[ "$output" == *"==> packages"* ]]
    [[ "$output" == *"==> AUR packages"* ]]
    [[ "$output" == *"==> services"* ]]
    [[ "$output" == *"[Setup finished]"* ]]
    [ "$(installs)" -eq 1 ]
    grep -qx 'sudo pacman -S --needed --noconfirm -- wm-a-pkg shell-x-pkg dm-one-pkg term-a-pkg repo-pkg' "$OM_TEST_PACMAN_LOG"
    [ "$(cat "$OM_TEST_AUR_LOG")" = "paru -S --needed --noconfirm --skipreview -- aur-pkg-one aur-pkg-two" ]
}

@test "wizard: items marked [AUR] and the hint with their packages are shown on the page" {
    run "$OMS" <<<$'1\n1\n\n\n\n\n\nn\nq\nq\nq\nq\nq\nq\nq\n6\n'
    [[ "$output" == *"AUR App  [AUR]"* ]]
    [[ "$output" == *"From the AUR: aur-pkg-one aur-pkg-two"* ]]
}

@test "wizard: declining the summary installs nothing" {
    run "$OMS" <<<$'1\n1\n1\n\n1\n\n\n\n\nn\nq\nq\nq\nq\nq\nq\n6\n'
    [ "$status" -eq 0 ]
    [ "$(installs)" -eq 0 ]
    [ ! -s "$OM_TEST_AUR_LOG" ]
}

@test "wizard: a selection that breaks a rule is explained and nothing is installed" {
    # Shell X without any desktop.
    run "$OMS" <<<$'1\n1\n\n1\n\n\n\n\ny\nq\nq\nq\nq\nq\nq\n6\n'
    [[ "$output" == *"This cannot be installed"* ]]
    [[ "$output" == *"Shell X needs one of: wm-a (installed or chosen)"* ]]
    [ "$(installs)" -eq 0 ]
}

@test "wizard: in a single-choice category choosing another item replaces the choice" {
    # login: DM One is the default; choosing DM Two replaces it.
    run "$OMS" <<<$'1\n1\n\n\n2\n\n\n\nn\nq\nq\nq\nq\nq\nq\n6\n'
    [ "$status" -eq 0 ]
    [[ "$output" == *"Login manager: DM Two"* ]]
    [[ "$output" != *"Login manager: DM One"* ]]
}

@test "wizard: Leave on the welcome page and Back on every page go back; nothing changes" {
    run "$OMS" <<<$'1\n2\n6\n'
    [ "$status" -eq 0 ]
    [ "$(installs)" -eq 0 ]
    run "$OMS" <<<$'1\n1\nq\n6\n'
    [ "$status" -eq 0 ]
}

@test "wizard: when everything chosen is installed there is nothing to do" {
    export OM_TEST_INSTALLED="wm-a-pkg term-a-pkg shell-x-pkg"
    # login: toggle the default off; every other page goes next.
    run "$OMS" <<<$'1\n1\n\n\n1\n\n\n\n\n6\n'
    [ "$status" -eq 0 ]
    [[ "$output" == *"Nothing to do"* ]]
    [[ "$output" == *"already installed. There is nothing to do."* ]]
    [ "$(installs)" -eq 0 ]
}

# --- the command line ------------------------------------------------------------------------

@test "setup --list: categories and their items" {
    run "$OMS" setup --list
    [ "$status" -eq 0 ]
    [[ "$output" == *"desktop  (single)  The compositor"* ]]
    [[ "$output" == *"wm-a"*"WM A"* ]]
    [[ "$output" == *"aur-app"*"AUR App  [AUR]"* ]]
}

@test "setup --help lists a flag per category" {
    run "$OMS" setup --help
    [ "$status" -eq 0 ]
    [[ "$output" == *"--desktop"* ]]
    [[ "$output" == *"--browser"* ]]
    [[ "$output" == *"--yes"* ]]
}

@test "setup flags with --yes: installed without a prompt, in one transaction" {
    run "$OMS" setup --desktop wm-a --terminal term-a --browser aur-app --yes </dev/null
    [ "$status" -eq 0 ]
    [ "$(installs)" -eq 1 ]
    grep -qx 'sudo pacman -S --needed --noconfirm -- wm-a-pkg term-a-pkg repo-pkg' "$OM_TEST_PACMAN_LOG"
    [ "$(cat "$OM_TEST_AUR_LOG")" = "paru -S --needed --noconfirm --skipreview -- aur-pkg-one aur-pkg-two" ]
    [[ "$output" == *"Packages from the AUR: 2"* ]]
}

@test "setup flags choose only what is named: no defaults" {
    run "$OMS" setup --desktop wm-a --yes </dev/null
    [ "$status" -eq 0 ]
    grep -qx 'sudo pacman -S --needed --noconfirm -- wm-a-pkg' "$OM_TEST_PACMAN_LOG"
    [ ! -s "$OM_TEST_SYSTEMCTL_LOG" ]
}

@test "setup without --yes shows the summary and asks once" {
    run "$OMS" setup --desktop wm-a <<<'n'
    [ "$status" -eq 0 ]
    [[ "$output" == *"Packages from the repositories: 1"* ]]
    [[ "$output" == *"Nothing was changed."* ]]
    [ "$(installs)" -eq 0 ]

    run "$OMS" setup --desktop wm-a <<<'y'
    [ "$(installs)" -eq 1 ]
}

@test "setup: unknown categories, items, conflicts and unmet rules are usage errors" {
    run "$OMS" setup --nothing x --yes
    [ "$status" -eq 2 ]
    [[ "$output" == *"unknown option: '--nothing'"* ]]

    run "$OMS" setup --desktop ghost --yes
    [ "$status" -eq 2 ]
    [[ "$output" == *"'ghost' is not an item of --desktop"* ]]

    run "$OMS" setup --browser wm-a --yes
    [ "$status" -eq 2 ]

    run "$OMS" setup --shell shell-x --yes
    [ "$status" -eq 2 ]
    [[ "$output" == *"Shell X needs one of: wm-a"* ]]

    run "$OMS" setup --desktop
    [ "$status" -eq 2 ]
    run "$OMS" setup stray
    [ "$status" -eq 2 ]
    [ "$(installs)" -eq 0 ]
}

@test "setup: 'none' empties a category; a failing stage exits 1 and names it" {
    run "$OMS" setup --desktop wm-a --login none --yes </dev/null
    [ "$status" -eq 0 ]

    OM_TEST_AUR_FAIL=1 run "$OMS" setup --browser aur-app --yes </dev/null
    [ "$status" -eq 1 ]
    [[ "$output" == *"the installation stopped at: AUR packages"* ]]
}

@test "setup: as root an AUR selection is a usage error before anything is installed" {
    OM_SYS_EUID=0 run "$OMS" setup --browser aur-app --yes </dev/null
    [ "$status" -eq 2 ]
    [[ "$output" == *"never as root"* ]]
    [ "$(installs)" -eq 0 ]
}

@test "setup: a selection can be saved and loaded" {
    local file="${BATS_TEST_TMPDIR}/sel.conf"
    run "$OMS" setup --desktop wm-a --browser aur-app --export-selection "$file"
    [ "$status" -eq 0 ]
    [ "$(installs)" -eq 0 ]
    grep -qx 'desktop=wm-a' "$file"

    run "$OMS" setup --selection "$file" --yes </dev/null
    [ "$status" -eq 0 ]
    [ "$(installs)" -eq 1 ]

    printf 'garbage\n' >"${BATS_TEST_TMPDIR}/bad.conf"
    run "$OMS" setup --selection "${BATS_TEST_TMPDIR}/bad.conf" --yes
    [ "$status" -eq 2 ]
}

@test "setup --dry-run shows the commands and changes nothing" {
    run "$OMS" --dry-run setup --desktop wm-a --browser aur-app --yes </dev/null
    [ "$status" -eq 0 ]
    [[ "$output" == *"[dry-run] sudo pacman -S --needed --noconfirm -- wm-a-pkg repo-pkg"* ]]
    [[ "$output" == *"[dry-run] paru -S --needed --noconfirm --skipreview"* ]]
    [ "$(installs)" -eq 0 ]
}

@test "setup: nothing to do when everything named is installed" {
    OM_TEST_INSTALLED="wm-a-pkg" run "$OMS" setup --desktop wm-a --yes </dev/null
    [ "$status" -eq 0 ]
    [[ "$output" == *"already installed. There is nothing to do."* ]]
    [ "$(installs)" -eq 0 ]
}
