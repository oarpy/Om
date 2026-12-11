#!/usr/bin/env bats
# The Oms shell and omctl: guards on their sources (modules/oms/shell and
# modules/oms/omctl), the component that installs them (file tree, builds
# from source, pinned downloads) and the om-omakase agent. go, curl, pacman
# and sudo are test doubles.

# Each @test runs in its own subshell, so exported test variables are local
# to it on purpose; some globals are read by the code under test.
# Markdown text with backticks is single-quoted on purpose.
# shellcheck disable=SC2030,SC2031,SC2034,SC2016

load ../test_helper

setup() {
    om_test_env
    export OM_TEST_PACMAN_LOG="${BATS_TEST_TMPDIR}/pacman.log"
    export OM_TEST_GO_LOG="${BATS_TEST_TMPDIR}/go.log"
    export OMS_BIN_DIR="${BATS_TEST_TMPDIR}/bin"
    export OMS_MACHINE="x86_64"
    mkdir -p "$OMS_BIN_DIR"
    om_load_oms
    unset OMS_COMPONENT_PATHS
    oms::registry::load
    om::log::init "${BATS_TEST_TMPDIR}/om.log"
    SHELL_DIR="${OM_TEST_ROOT}/modules/oms/shell"
    OMCTL_DIR="${OM_TEST_ROOT}/modules/oms/omctl"
}

# --- licenses and notices ------------------------------------------------------

# The program a NOTICE file names as the original one, and its copyright
# holder. Read from the notice so these tests carry no such name themselves.
original_of() {
    sed -n 's/^This program is a modified version of \([A-Za-z]*\), Copyright (c) .*/\1/p' "$1/NOTICE"
}
holder_of() {
    sed -n 's/^This program is a modified version of [A-Za-z]*, Copyright (c) \(.*\),$/\1/p' "$1/NOTICE"
}

@test "license: both programs keep the AGPL text and the notice it requires" {
    local dir
    for dir in "$SHELL_DIR" "$OMCTL_DIR"; do
        grep -q 'GNU AFFERO GENERAL PUBLIC LICENSE' "${dir}/LICENSE"
        grep -q '^This program is a modified version of ' "${dir}/NOTICE"
        grep -q 'It was modified by the OM$' "${dir}/NOTICE"
        grep -q 'project in December 2026' "${dir}/NOTICE"
        [ -n "$(original_of "$dir")" ]
        [ -n "$(holder_of "$dir")" ]
    done
}

@test "notice: the original programs and their author are named nowhere else" {
    local dir name
    local -a names=()
    for dir in "$SHELL_DIR" "$OMCTL_DIR"; do
        names+=("$(original_of "$dir")" "$(holder_of "$dir")")
    done

    for name in "${names[@]}"; do
        run grep -rIilF --exclude-dir=.git -- "$name" "$OM_TEST_ROOT"
        # Only the files the license obliges to keep may carry the name.
        [ "$(LC_ALL=C sort <<<"$output")" = "$(grep -lF -- "$name" "${SHELL_DIR}/NOTICE" "${SHELL_DIR}/LICENSE" \
            "${OMCTL_DIR}/NOTICE" "${OMCTL_DIR}/LICENSE" | LC_ALL=C sort)" ]
        run find "$OM_TEST_ROOT" -path "${OM_TEST_ROOT}/.git" -prune -o -iname "*${name}*" -print
        [ -z "$output" ]
    done
}

@test "shell: ships its own logo and no prebuilt executable" {
    [ ! -e "${SHELL_DIR}/backend/vendor" ]
    run bash -c "find '${SHELL_DIR}' '${OMCTL_DIR}' -type f -exec file {} + | grep -c 'ELF'"
    [ "$output" = "0" ]
    run ls "${SHELL_DIR}/assets/oms"
    [ "$output" = $'oms-icon-color.svg\noms-icon.svg\noms-logo-color.svg\noms-logo.svg' ]
    grep -q 'aria-label="Om"' "${SHELL_DIR}/assets/oms/oms-icon.svg"
}

@test "shell: only the default preset, Gruvbox and the four Om wallpapers" {
    run ls "${SHELL_DIR}/assets/presets"
    [ "$output" = "Oms Default" ]
    run ls "${SHELL_DIR}/assets/colors"
    [ "$output" = "Gruvbox" ]
    run ls "${SHELL_DIR}/assets/wallpapers_example"
    [ "$output" = $'oms-mono.png\noms-red.png\noms-retro-dark.png\noms-retro-light.png' ]
}

@test "shell: it never updates itself, polls a server or links outside" {
    run grep -c 'curl' "${SHELL_DIR}/backend/cmd/oms/commands.go"
    [ "$output" = "0" ]
    grep -q 'readonly property string repoUrl: ""' "${SHELL_DIR}/modules/services/UpdateService.qml"
    grep -q '"updateServiceEnabled": false' "${SHELL_DIR}/config/defaults/system.js"
    grep -q '"updateServiceEnabled": false' "${SHELL_DIR}/assets/presets/Oms Default/system.json"
    run grep -c 'xdg-open", "http' "${SHELL_DIR}/modules/widgets/dashboard/controls/ShellPanel.qml"
    [ "$output" = "0" ]
}

@test "shell: every JSON file parses and the Go module is named oms" {
    local file
    while IFS= read -r -d '' file; do
        jq empty "$file"
    done < <(find "$SHELL_DIR" -name '*.json' -print0)

    [ "$(head -1 "${SHELL_DIR}/backend/go.mod")" = "module oms/backend" ]
    [ -d "${SHELL_DIR}/backend/cmd/oms" ]
    [ -f "${SHELL_DIR}/backend/go.sum" ]
    [ "$(cat "${SHELL_DIR}/version")" = "1.0.0" ]
}

@test "shell: it drives omctl" {
    grep -q 'hasBinary("omctl")' "${SHELL_DIR}/backend/cmd/oms/brightness.go"
    [ -f "${SHELL_DIR}/modules/services/OmctlService.qml" ]
}

@test "omctl: its own module, version and paths; desktop-touching tests are opt-in" {
    [ "$(head -1 "${OMCTL_DIR}/go.mod")" = "module omctl" ]
    [ "$(cat "${OMCTL_DIR}/VERSION")" = "1.0.0" ]
    [ ! -e "${OMCTL_DIR}/install.sh" ]
    [ ! -e "${OMCTL_DIR}/assets" ]
    grep -q '".local", "share", "oms", "omctl.toml"' "${OMCTL_DIR}/pkg/config/loader.go"
    grep -q 'OMCTL_TEST_DESKTOP' "${OMCTL_DIR}/pkg/server/darkmode_test.go"
    grep -q 'OMCTL_TEST_DESKTOP' "${OMCTL_DIR}/pkg/tray/service_test.go"
    grep -q 'env -i' "${OM_TEST_ROOT}/scripts/shell-check.sh"
}

# --- the component -------------------------------------------------------------

@test "oms-shell: installs the shell tree, without the backend sources" {
    oms::component::inspect oms-shell

    [ "${#OMS_INSPECT_BLOCKERS[@]}" -eq 0 ]
    [ "${#OMS_INSPECT_FILES[@]}" -gt 300 ]
    [[ " ${OMS_INSPECT_FILES[*]} " == *" ${HOME}/.local/src/oms/shell.qml "* ]]
    [[ " ${OMS_INSPECT_FILES[*]} " == *" ${HOME}/.local/src/oms/LICENSE "* ]]
    [[ " ${OMS_INSPECT_FILES[*]} " == *" ${HOME}/.local/src/oms/NOTICE "* ]]
    [ -n "${OMS_INSPECT_SOURCES["${HOME}/.local/src/oms/assets/presets/Oms Default/theme.json"]}" ]
    [[ "${OMS_INSPECT_FILES[*]}" != *"/.local/src/oms/backend/"* ]]
}

@test "oms-shell: builds oms and omctl from source and pins the fonts" {
    oms::component::inspect oms-shell

    [ "${#OMS_SRC_KEYS[@]}" -eq 4 ]
    [ "$(oms::sources::get oms-shell/build/omctl kind)" = "go-build" ]
    [ "$(oms::sources::get oms-shell/build/omctl dest)" = "${OMS_BIN_DIR}/omctl" ]
    [ "$(oms::sources::get oms-shell/build/omctl source)" = "${OM_TEST_ROOT}/modules/oms/omctl" ]
    [ "$(oms::sources::get oms-shell/build/omctl package)" = "." ]
    [ "$(oms::sources::get oms-shell/build/omctl ldflags)" = "-X main.Version=1.0.0" ]
    [ "$(oms::sources::get oms-shell/build/oms ldflags)" = "-X main.version=1.0.0" ]
    [ "$(cat "${SHELL_DIR}/version")" = "1.0.0" ]
    [ "$(oms::sources::get oms-shell/build/oms kind)" = "go-build" ]
    [ "$(oms::sources::get oms-shell/build/oms dest)" = "${OMS_BIN_DIR}/oms" ]
    [ "$(oms::sources::get oms-shell/build/oms source)" = "${SHELL_DIR}/backend" ]
    [[ "$(oms::sources::get oms-shell/build/oms pin)" =~ ^[0-9a-f]{64}$ ]]
    [[ "$(oms::sources::get oms-shell/download/phosphor-icons pin)" =~ ^[0-9a-f]{64}$ ]]
    [[ " ${OMS_INSPECT_REQUIRED[*]} " == *" quickshell "* ]]
    [[ " ${OMS_INSPECT_REQUIRED[*]} " == *" go "* ]]
    [[ " ${OMS_INSPECT_REQUIRED[*]} " != *" git "* ]]
}

@test "oms-shell: the details summarize hundreds of files" {
    local -a lines=()
    oms::component::inspect oms-shell
    oms::tui::detail_lines lines oms-shell
    [[ "${lines[*]}" == *"To create: ${#OMS_INSPECT_FILES[@]} files"* ]]
    [ "${#lines[@]}" -lt 12 ]
}

# --- trees and builds (engine) -------------------------------------------------

# A component in a temporary OMS module with a tree and a Go build.
engine_fixture() {
    OMS_DIR="${BATS_TEST_TMPDIR}/module"
    mkdir -p "${OMS_DIR}/stuff/keep/a dir" "${OMS_DIR}/stuff/skip" "${OMS_DIR}/prog/cmd/tool" \
        "${OMS_DIR}/comp/built/trees" "${OMS_DIR}/comp/built/builds"
    printf 'one\n' >"${OMS_DIR}/stuff/keep/a dir/file one.txt"
    printf 'two\n' >"${OMS_DIR}/stuff/top.txt"
    printf 'no\n' >"${OMS_DIR}/stuff/skip/secret.txt"
    printf 'no\n' >"${OMS_DIR}/stuff/NOTES.md"
    printf 'module demo\n' >"${OMS_DIR}/prog/go.mod"
    printf 'package main\n' >"${OMS_DIR}/prog/cmd/tool/main.go"
    printf 'id=built\ntype=component\nname=Built\ndescription=Fixture with a tree and a build\norder=1\navailable=true\n' \
        >"${OMS_DIR}/comp/built/component.conf"
    printf 'source=stuff\nroot=src\ndest=demo\nexclude=skip,NOTES.md\n' >"${OMS_DIR}/comp/built/trees/stuff.conf"
    printf '9.9.9\n' >"${OMS_DIR}/prog/version"
    printf 'label=tool (built)\ntype=go\nsource=prog\npackage=./cmd/tool\nroot=bin\ndest=tool\nversion_file=prog/version\nversion_var=main.version\n' \
        >"${OMS_DIR}/comp/built/builds/tool.conf"
    export OMS_COMPONENT_PATHS="${OMS_DIR}/comp"
    oms::registry::load
}

@test "trees: files are mapped with their names, minus the excluded paths" {
    engine_fixture
    oms::component::inspect built

    [ "${#OMS_INSPECT_FILES[@]}" -eq 2 ]
    [ -n "${OMS_INSPECT_SOURCES["${HOME}/.local/src/demo/keep/a dir/file one.txt"]}" ]
    [ -n "${OMS_INSPECT_SOURCES["${HOME}/.local/src/demo/top.txt"]}" ]
}

@test "builds: the program is built, installed and tracked by its sources" {
    engine_fixture

    oms::component::apply built 0

    [ "$("${OMS_BIN_DIR}/tool")" = "built by fake go" ]
    [ "$(stat -c %a "${OMS_BIN_DIR}/tool")" = "755" ]
    grep -q "^go -C ${OMS_DIR}/prog build -trimpath -ldflags -X main.version=9.9.9 -o .*/program ./cmd/tool$" "$OM_TEST_GO_LOG"
    [ "$(cat "${HOME}/.local/src/demo/keep/a dir/file one.txt")" = "one" ]
    oms::component::inspect built
    [ "$OMS_INSPECT_STATE" = "applied" ]

    # A source change makes the build pending again; nothing else is.
    printf 'package main // changed\n' >"${OMS_DIR}/prog/cmd/tool/main.go"
    oms::component::inspect built
    [ "${OMS_INSPECT_FETCH_PENDING[*]}" = "built/build/tool" ]
}

@test "builds: a failed build installs nothing; dry-run builds nothing" {
    engine_fixture

    OM_TEST_GO_RC=1 run oms::component::apply built 0
    [ "$status" -eq 1 ]
    [ ! -e "${OMS_BIN_DIR}/tool" ]

    : >"$OM_TEST_GO_LOG"
    om::exec::set_dry_run true
    run oms::component::apply built 0
    [ "$status" -eq 0 ]
    [[ "$output" == *"[dry-run] go -C ${OMS_DIR}/prog build"* ]]
    [ ! -s "$OM_TEST_GO_LOG" ]
    [ ! -e "${OMS_BIN_DIR}/tool" ]
}

@test "builds and trees: unsafe manifests block the component" {
    engine_fixture
    printf 'type=go\nsource=prog\npackage=./../../etc\nroot=bin\ndest=tool\n' >"${OMS_DIR}/comp/built/builds/tool.conf"
    printf 'source=../outside\nroot=src\ndest=demo\n' >"${OMS_DIR}/comp/built/trees/stuff.conf"

    oms::component::inspect built

    [[ "${OMS_INSPECT_BLOCKERS[*]}" == *"tool: invalid build"* ]]
    [[ "${OMS_INSPECT_BLOCKERS[*]}" == *"stuff.conf: invalid source, root or dest"* ]]
}

@test "validate: tree paths accept spaces but never escape or control characters" {
    om::validate::tree_path "assets/presets/Oms Default/theme.json"
    run om::validate::tree_path "../x"
    [ "$status" -eq 1 ]
    run om::validate::tree_path "/abs"
    [ "$status" -eq 1 ]
    run om::validate::tree_path $'a\nb'
    [ "$status" -eq 1 ]
}

# --- the agent -----------------------------------------------------------------

@test "om-omakase: defined for both agents with an allowlist and a confirmation step" {
    local dir="${OMS_DIR}/ai/agents/om-omakase/agent" file
    [ "$(oms::registry::get om-omakase type)" = "agent" ]
    grep -q '^name: om-omakase$' "${dir}/claude-code.md"
    grep -q '^tools: Bash, Read$' "${dir}/claude-code.md"
    grep -qE '^mode: (primary|subagent|all)$' "${dir}/opencode.md"
    for file in "${dir}/claude-code.md" "${dir}/opencode.md"; do
        grep -q '^## What you may do$' "$file"
        grep -q '^## What you never do$' "$file"
        grep -q 'Apply? (yes / no)' "$file"
        grep -q 'oms-retro-light.png' "$file"
        grep -q 'No `sudo`' "$file"
    done
}

@test "om-omakase: every allowed command and key exists in the shell" {
    local agent="${OMS_DIR}/ai/agents/om-omakase/agent/claude-code.md" name
    # Commands of `oms run` come from the shell's shortcut service.
    for name in launcher clipboard emoji notes dashboard wallpapers overview powermenu tools config \
        screenshot screenrecord lockscreen media-play-pause media-next media-prev brightness-up brightness-down; do
        grep -q "\`${name}\`" "$agent"
        grep -q "\"${name}\"" "${SHELL_DIR}/modules/services/GlobalShortcuts.qml"
    done
    # Schemes come from the backend's validation list.
    for name in scheme-content scheme-expressive scheme-fidelity scheme-fruit-salad scheme-monochrome \
        scheme-neutral scheme-rainbow scheme-tonal-spot; do
        grep -q "\`${name}\`" "$agent"
        grep -q "\"${name}\"" "${SHELL_DIR}/backend/cmd/oms/cmds_wallpaper_preset.go"
    done
    # Settings keys come from the shell's defaults.
    for name in position pinnedOnStartup hoverToReveal use12hFormat frameEnabled; do
        grep -q "\"${name}\"" "${SHELL_DIR}/config/defaults/bar.js"
    done
    for name in lightMode oledMode tintIcons roundness fontSize animDuration; do
        grep -q "\"${name}\"" "${SHELL_DIR}/config/defaults/theme.js"
    done
    for name in enabled position pinnedOnStartup; do
        grep -q "\"${name}\"" "${SHELL_DIR}/config/defaults/dock.js"
    done
}
