#!/usr/bin/env bats
# OMS entry point: CLI, status, menus and the apply flow.
# pacman and sudo are test doubles (tests/fixtures/core/bin).

load ../test_helper

setup() {
    om_test_env
    OMS="${OM_TEST_ROOT}/modules/oms/main.sh"
    export OMS_COMPONENT_PATHS="${OM_FIXTURES}/oms/components"
    export OM_TEST_PACMAN_LOG="${BATS_TEST_TMPDIR}/pacman.log"
    export XDG_CURRENT_DESKTOP="DemoSession" XDG_SESSION_TYPE="wayland"
}

@test "oms: --version and --help" {
    run "$OMS" --version
    [ "$status" -eq 0 ]
    [ "$output" = "oms $(om_module_version oms)" ]

    run "$OMS" --help
    [ "$status" -eq 0 ]
    [[ "$output" == *"--dry-run"* ]]
    [[ "$output" == *"status"* ]]
}

@test "oms: unknown arguments are a usage error" {
    run "$OMS" --bogus
    [ "$status" -eq 2 ]
    [[ "$output" == *"oms: error: unknown argument: '--bogus'"* ]]
}

@test "oms: status prints the overview and every component" {
    OM_TEST_INSTALLED="demo-wm" run "$OMS" status
    [ "$status" -eq 0 ]
    [[ "$output" == *"Distribution:        Arch Linux"* ]]
    [[ "$output" == *"Package manager:     pacman"* ]]
    [[ "$output" == *"Session:             DemoSession (wayland)"* ]]
    [[ "$output" == *"Running environment: Demo Environment"* ]]
    [[ "$output" == *"Installed:           Demo Environment"* ]]
    [[ "$output" == *"Managed by OMS:      none selected yet"* ]]
    [[ "$output" =~ demo-env\ +environment\ +yes\ +Partially\ applied ]]
    [[ "$output" =~ announced\ +environment\ +no\ +later ]]
    [[ "$output" =~ demo-tool\ +component\ +yes\ +Not\ applied ]]
    [[ "$output" == *"Invalid components:"* ]]
}

@test "oms: main menu lists status, environments, components, AI and exit" {
    run "$OMS" <<<'6'
    [ "$status" -eq 0 ]
    [[ "$output" == *"== OMSHELL =="* ]]
    [[ "$output" == *"1) Install"* ]]
    [[ "$output" == *"2) System status"* ]]
    [[ "$output" == *"3) Environments"* ]]
    [[ "$output" == *"4) Components"* ]]
    [[ "$output" == *"5) AI"* ]]
    [[ "$output" == *"6) Exit"* ]]
}

@test "oms: offers 'Back to OM' when launched by OM; end of input exits cleanly" {
    OM_LAUNCHED_BY=om run "$OMS" <<<'6'
    [[ "$output" == *"6) Back to OM"* ]]
    run "$OMS" </dev/null
    [ "$status" -eq 0 ]
}

@test "oms: environments are tagged and unavailable ones are disabled" {
    OM_TEST_INSTALLED="demo-wm" run "$OMS" <<<$'3\n2\n3\n6\n'
    [ "$status" -eq 0 ]
    [[ "$output" == *"1) Demo Environment  [running,installed]"* ]]
    [[ "$output" == *"2) Announced [unavailable: later]"* ]]
    [[ "$output" == *"Option 2 is not available: later"* ]]
}

@test "oms: applying an environment installs packages and configuration" {
    # 3 Environments -> 1 Demo -> 1 Apply -> optional? n -> apply? y
    # -> 4 Back (component) -> 3 Back (list) -> 6 Exit
    run "$OMS" <<<$'3\n1\n1\nn\ny\n4\n3\n6\n'
    [ "$status" -eq 0 ]
    [[ "$output" == *"Also install the optional packages?"* ]]
    [[ "$output" == *"Required packages: missing demo-wm demo-portal"* ]]
    [[ "$output" == *"[Demo Environment applied]"* ]]
    [[ "$output" == *"~/.config/demo/demo.conf: created"* ]]
    grep -qx 'sudo pacman -S --needed -- demo-wm demo-portal' "$OM_TEST_PACMAN_LOG"
    [ "$(cat "${XDG_CONFIG_HOME}/demo/demo.conf")" = "theme=om" ]
}

@test "oms: declining the confirmation applies nothing" {
    run "$OMS" <<<$'3\n1\n1\nn\nn\n4\n3\n6\n'
    [ "$status" -eq 0 ]
    [ ! -e "${XDG_CONFIG_HOME}/demo" ]
    # Only read-only queries (pacman -T) may have run.
    run grep -c 'pacman -S --needed' "$OM_TEST_PACMAN_LOG"
    [ "$output" = "0" ]
}

@test "oms: --dry-run walks the flow without changing anything" {
    run "$OMS" --dry-run <<<$'3\n1\n1\ny\ny\n4\n3\n6\n'
    [ "$status" -eq 0 ]
    [[ "$output" == *"SIMULATION - nothing will be changed"* ]]
    [[ "$output" == *"[dry-run] sudo pacman -S --needed -- demo-wm demo-portal demo-extra"* ]]
    [[ "$output" == *"Simulation: nothing was changed."* ]]
    [ ! -e "${XDG_CONFIG_HOME}/demo" ]
    run grep -c 'pacman -S --needed' "$OM_TEST_PACMAN_LOG"
    [ "$output" = "0" ]
}

@test "oms: an environment can be selected and the choice persists" {
    # 3 Environments -> 1 Demo -> 2 Manage with OMS -> 4 Back -> 3 Back -> 6 Exit
    run "$OMS" <<<$'3\n1\n2\n4\n3\n6\n'
    [ "$status" -eq 0 ]
    [[ "$output" == *"OMS now manages Demo Environment."* ]]
    grep -qx 'environment=demo-env' "${XDG_CONFIG_HOME}/om/oms.conf"

    run "$OMS" status
    [[ "$output" == *"Managed by OMS:      Demo Environment"* ]]
    run "$OMS" <<<$'3\n3\n6\n'
    [[ "$output" == *"Demo Environment  [running,managed]"* ]]
}

@test "oms: an applied component offers nothing to apply" {
    export OM_TEST_INSTALLED="demo-tool-pkg"
    # 4 Components -> 1 Demo Tool -> 1 Apply (disabled) -> 3 Back -> 5 Back -> 6 Exit
    run "$OMS" <<<$'4\n1\n1\n3\n5\n6\n'
    [ "$status" -eq 0 ]
    [[ "$output" == *"1) Apply [unavailable: already up to date]"* ]]
    [[ "$output" == *"Up to date"* ]]
}

@test "oms: details show packages and files" {
    run "$OMS" <<<$'3\n1\n3\n4\n3\n6\n'
    [ "$status" -eq 0 ]
    [[ "$output" == *"Fixture environment with packages and configuration"* ]]
    [[ "$output" == *"Optional packages: not installed demo-extra"* ]]
    [[ "$output" == *"To create: ~/.config/demo/demo.conf ~/.config/demo/sub/nested.conf"* ]]
}

@test "oms: logs with its own tag" {
    local log="${BATS_TEST_TMPDIR}/oms.log"
    OM_LOG_FILE="$log" run "$OMS" <<<'6'
    grep -q "\[INFO\] \[oms\] OmShell $(om_module_version oms) started (launched by: standalone)" "$log"
}

@test "oms: fails with INCOMPATIBLE without the shared library or with an old one" {
    local copy="${BATS_TEST_TMPDIR}/lonely/oms" fake="${BATS_TEST_TMPDIR}/old-lib"
    mkdir -p "$copy" "$fake"
    cp -r "${OM_TEST_ROOT}/modules/oms/." "$copy/"

    run "$copy/main.sh" --version
    [ "$status" -eq 3 ]
    [[ "$output" == *"OM shared library not found"* ]]

    printf '# an old shared layer\n' >"${fake}/shared.sh"
    OM_LIB_DIR="$fake" run "$copy/main.sh" --version
    [ "$status" -eq 3 ]
    [[ "$output" == *"too old"* ]]
}

@test "oms: details list included components and notes; applying shows the next steps" {
    # 4 Components -> 2 Demo Suite -> 2 Details -> 1 Apply -> optional? n -> apply? y
    # -> 3 Back -> 5 Back -> 6 Exit
    run "$OMS" <<<$'4\n2\n2\n1\nn\ny\n3\n5\n6\n'
    [ "$status" -eq 0 ]
    [[ "$output" == *"Includes: Demo Tool"* ]]
    [[ "$output" == *"Notes:"* ]]
    [[ "$output" == *"[Demo Suite applied]"* ]]
    [[ "$output" == *"Next steps:"* ]]
    [[ "$output" == *"Start it with: demo-suite"* ]]
    grep -qx 'sudo pacman -S --needed -- demo-tool-pkg demo-suite-pkg' "$OM_TEST_PACMAN_LOG"
}

@test "oms: components with unmet requirements are disabled with the reason" {
    run "$OMS" <<<$'4\n3\n5\n6\n'
    [ "$status" -eq 0 ]
    [[ "$output" == *"3) Needs Missing [unavailable: requires unknown component 'ghost']"* ]]
    [[ "$output" == *"4) Needs Announced [unavailable: requires announced, which is not available]"* ]]
}

@test "oms: packages your repositories do not offer are reported, not installed" {
    export OM_TEST_REPO="demo-tool-pkg"
    # 3 Components -> 2 Demo Suite -> 1 Apply -> (error) -> 3 Back -> 5 Back -> 5 Exit
    run "$OMS" <<<$'4\n2\n1\n3\n5\n6\n'
    [ "$status" -eq 0 ]
    [[ "$output" == *"Your repositories do not offer: demo-suite-pkg"* ]]
    [[ "$output" == *"sudo pacman -Syu"* ]]
    run grep -c 'pacman -S --needed' "$OM_TEST_PACMAN_LOG"
    [ "$output" = "0" ]

    run "$OMS" status
    [[ "$output" == *"demo-suite"*"(not in your repositories: demo-suite-pkg)"* ]]
}
