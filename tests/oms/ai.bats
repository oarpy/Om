#!/usr/bin/env bats
# OMS AI subsystem: targets (AI agents), assets (skills, agents,
# orchestrators) and Engram. The real target definitions are used, with their
# detection commands replaced by fake ones, so the host's agents never matter.

# Each @test runs in its own subshell, so exported test variables are local
# to it on purpose; some globals are read by the code under test.
# Fixture files hold literal ${HOME} placeholders and shell text on purpose.
# shellcheck disable=SC2030,SC2031,SC2034,SC2016

load ../test_helper

setup() {
    om_test_env
    export OM_TEST_PACMAN_LOG="${BATS_TEST_TMPDIR}/pacman.log"
    AIBIN="${BATS_TEST_TMPDIR}/aibin"
    mkdir -p "$AIBIN"
    export PATH="${AIBIN}:${PATH}"

    # Real targets, detected through fake commands.
    export OMS_AI_TARGETS_DIR="${BATS_TEST_TMPDIR}/targets"
    cp -r "${OM_TEST_ROOT}/modules/oms/ai/targets" "$OMS_AI_TARGETS_DIR"
    sed -i 's/^command=claude$/command=om-fake-claude/' "${OMS_AI_TARGETS_DIR}/claude-code/target.conf"
    sed -i 's/^command=opencode$/command=om-fake-opencode/' "${OMS_AI_TARGETS_DIR}/opencode/target.conf"

    om_load_oms
    unset OMS_COMPONENT_PATHS
    oms::registry::load
    oms::ai::targets::load
    om::log::init "${BATS_TEST_TMPDIR}/om.log"
    CLAUDE="${HOME}/.claude"
    OPENCODE="${XDG_CONFIG_HOME}/opencode"
}

# Makes a fake agent command available.
have() {
    local name
    for name in "$@"; do
        printf '#!/bin/sh\nexit 0\n' >"${AIBIN}/om-fake-${name}"
        chmod +x "${AIBIN}/om-fake-${name}"
    done
}

# A fake `engram` that records how it was called.
fake_engram() {
    printf '#!/bin/sh\nprintf "engram %%s\\n" "$*" >>"%s"\nexit "${OM_TEST_ENGRAM_RC:-0}"\n' \
        "${BATS_TEST_TMPDIR}/engram.log" >"${AIBIN}/engram"
    chmod +x "${AIBIN}/engram"
}

# --- targets -------------------------------------------------------------------

@test "targets: Claude Code and OpenCode are defined with expanded paths" {
    [ "${OMS_AI_TARGET_IDS[*]}" = "claude-code opencode" ]
    [ "${#OMS_AI_TARGET_ERRORS[@]}" -eq 0 ]
    [ "$(oms::ai::targets::get claude-code skills_dir)" = "${CLAUDE}/skills" ]
    [ "$(oms::ai::targets::get claude-code agents_dir)" = "${CLAUDE}/agents" ]
    [ "$(oms::ai::targets::get opencode skills_dir)" = "${OPENCODE}/skills" ]
    [ "$(oms::ai::targets::get opencode agents_dir)" = "${OPENCODE}/agents" ]
    [ "$(oms::ai::targets::get opencode skills_via)" = "claude-code" ]
}

@test "targets: the shipped definitions detect the real commands" {
    grep -qx 'command=claude' "${OM_TEST_ROOT}/modules/oms/ai/targets/claude-code/target.conf"
    grep -qx 'command=opencode' "${OM_TEST_ROOT}/modules/oms/ai/targets/opencode/target.conf"
}

@test "targets: active means installed and not excluded" {
    local -a active=()
    oms::ai::targets::active_ids active
    [ "${#active[@]}" -eq 0 ]

    have claude opencode
    oms::ai::targets::active_ids active
    [ "${active[*]}" = "claude-code opencode" ]

    oms::ai::targets::set_enabled opencode false
    oms::ai::targets::active_ids active
    [ "${active[*]}" = "claude-code" ]
    grep -qx 'ai_targets=claude-code' "${XDG_CONFIG_HOME}/om/oms.conf"

    oms::ai::targets::set_enabled claude-code false
    grep -qx 'ai_targets=none' "${XDG_CONFIG_HOME}/om/oms.conf"
    oms::ai::targets::active_ids active
    [ "${#active[@]}" -eq 0 ]

    oms::ai::targets::set_enabled opencode true
    oms::ai::targets::active_ids active
    [ "${active[*]}" = "opencode" ]
}

@test "targets: unsafe definitions are rejected" {
    local dir="${BATS_TEST_TMPDIR}/bad-targets"
    mkdir -p "${dir}/escape" "${dir}/shell" "${dir}/wrong"
    printf 'id=escape\nname=E\norder=1\ncommand=x\nroot=${HOME}/../etc\nskills_dir=${HOME}/s\nagents_dir=${HOME}/a\n' >"${dir}/escape/target.conf"
    printf 'id=shell\nname=S\norder=1\ncommand=x;rm\nroot=${HOME}/r\nskills_dir=${HOME}/s\nagents_dir=${HOME}/a\n' >"${dir}/shell/target.conf"
    printf 'id=other\nname=W\norder=1\ncommand=x\nroot=$(id)\nskills_dir=${HOME}/s\nagents_dir=${HOME}/a\n' >"${dir}/wrong/target.conf"

    OMS_AI_TARGETS_DIR="$dir" oms::ai::targets::load

    [ "${#OMS_AI_TARGET_IDS[@]}" -eq 0 ]
    [ "${#OMS_AI_TARGET_ERRORS[@]}" -eq 3 ]
}

@test "settings: ai_targets accepts a list or none, nothing else" {
    oms::settings::set ai_targets "claude-code,opencode"
    oms::settings::set ai_targets "none"
    oms::settings::set ai_targets ""
    run oms::settings::set ai_targets "claude code"
    [ "$status" -eq 1 ]
    run oms::settings::set ai_targets "a,,b"
    [ "$status" -eq 1 ]
}

# --- assets --------------------------------------------------------------------

@test "assets: without an active agent they cannot be applied" {
    oms::component::inspect om-status
    [[ "${OMS_INSPECT_BLOCKERS[*]}" == *"OM status: no supported AI agent is installed and enabled"* ]]

    run oms::component::apply om-status 0
    [ "$status" -eq 1 ]
    [ ! -e "$CLAUDE" ]
}

@test "assets: with Claude Code only, everything goes under ~/.claude" {
    have claude

    oms::component::inspect om-status
    [ "${OMS_INSPECT_FILES[*]}" = "${CLAUDE}/skills/om-status/SKILL.md" ]
    oms::component::inspect om-explorer
    [ "${OMS_INSPECT_FILES[*]}" = "${CLAUDE}/agents/om-explorer.md" ]
    oms::component::inspect om-doctor
    [ "${OMS_INSPECT_FILES[*]}" = "${CLAUDE}/skills/om-status/SKILL.md ${CLAUDE}/agents/om-explorer.md ${CLAUDE}/skills/om-doctor/SKILL.md" ]
    [ "${#OMS_INSPECT_BLOCKERS[@]}" -eq 0 ]
}

@test "assets: with both agents, a skill is installed once and agents per agent" {
    have claude opencode

    oms::component::inspect om-status
    [ "${OMS_INSPECT_FILES[*]}" = "${CLAUDE}/skills/om-status/SKILL.md" ]

    oms::component::inspect om-explorer
    [ "${OMS_INSPECT_FILES[*]}" = "${CLAUDE}/agents/om-explorer.md ${OPENCODE}/agents/om-explorer.md" ]
    [ "${OMS_INSPECT_SOURCES["${OPENCODE}/agents/om-explorer.md"]}" = "${OMS_DIR}/ai/agents/om-explorer/agent/opencode.md" ]

    oms::component::inspect om-doctor
    [[ " ${OMS_INSPECT_FILES[*]} " == *" ${OPENCODE}/agents/om-doctor.md "* ]]
    [[ " ${OMS_INSPECT_FILES[*]} " == *" ${CLAUDE}/skills/om-doctor/SKILL.md "* ]]
}

@test "assets: with OpenCode only, skills go to OpenCode's own directory" {
    have opencode

    oms::component::inspect om-status
    [ "${OMS_INSPECT_FILES[*]}" = "${OPENCODE}/skills/om-status/SKILL.md" ]
    oms::component::inspect om-doctor
    [[ " ${OMS_INSPECT_FILES[*]} " != *"${CLAUDE}"* ]]
}

@test "assets: an excluded agent receives nothing" {
    have claude opencode
    oms::ai::targets::set_enabled claude-code false

    oms::component::inspect om-explorer
    [ "${OMS_INSPECT_FILES[*]}" = "${OPENCODE}/agents/om-explorer.md" ]
}

@test "assets: applying an orchestrator installs what it coordinates, with backups" {
    have claude opencode
    mkdir -p "${CLAUDE}/agents"
    printf 'my own agent\n' >"${CLAUDE}/agents/om-explorer.md"

    oms::component::apply om-doctor 0

    grep -q '^name: om-status$' "${CLAUDE}/skills/om-status/SKILL.md"
    grep -q '^tools: Read, Grep, Glob, Bash$' "${CLAUDE}/agents/om-explorer.md"
    grep -q '^mode: subagent$' "${OPENCODE}/agents/om-explorer.md"
    grep -q '^mode: primary$' "${OPENCODE}/agents/om-doctor.md"
    grep -q '^name: om-doctor$' "${CLAUDE}/skills/om-doctor/SKILL.md"
    [ "$(cat "${OMS_APPLY_BACKUPS}${CLAUDE}/agents/om-explorer.md")" = "my own agent" ]
    [[ "${OMS_APPLY_LOG[*]}" == *"~/.claude/skills/om-doctor/SKILL.md: created"* ]]

    oms::component::inspect om-doctor
    [ "$OMS_INSPECT_STATE" = "applied" ]
}

@test "assets: the example files have the frontmatter each agent needs" {
    local file
    for file in "${OMS_DIR}"/ai/skills/*/skill/SKILL.md "${OMS_DIR}"/ai/orchestrators/*/files/claude-code/skills/*/SKILL.md; do
        [ "$(head -1 "$file")" = "---" ]
        grep -q '^name: [a-z0-9-]*$' "$file"
        grep -q '^description: ' "$file"
    done
    for file in "${OMS_DIR}"/ai/agents/*/agent/claude-code.md; do
        grep -q '^name: ' "$file"
        grep -q '^description: ' "$file"
    done
    for file in "${OMS_DIR}"/ai/agents/*/agent/opencode.md "${OMS_DIR}"/ai/orchestrators/*/files/opencode/agents/*.md; do
        grep -q '^description: ' "$file"
        grep -qE '^mode: (primary|subagent|all)$' "$file"
    done
}

# --- Engram --------------------------------------------------------------------

@test "engram: the component is pinned to 3.7.2 and valid" {
    oms::component::inspect engram

    [ "${#OMS_INSPECT_BLOCKERS[@]}" -eq 0 ]
    [ "$(oms::registry::get engram type)" = "tool" ]
    [ "$(oms::sources::get engram/download/engram kind)" = "archive-file" ]
    [ "$(oms::sources::get engram/download/engram dest)" = "/usr/local/bin/engram" ]
    [ "$(oms::sources::get engram/download/engram url)" = "https://github.com/Gentleman-Programming/engram/releases/download/v3.7.2/engram_3.7.2_linux_amd64.tar.gz" ]
    [ "$(oms::sources::get engram/download/engram pin)" = "8db9d5db1c1574b8b830aac4ffbe86c024014aed6b9a3f0406ac3361a152cdf0" ]
    [ "${OMS_INSPECT_REQUIRED[*]}" = "jq curl" ]

    OMS_MACHINE=aarch64 oms::component::inspect engram
    [ "$(oms::sources::get engram/download/engram pin)" = "cdbbcb68d3e842d3e52e27edccef55e6fe98ce3cdbc90cd79894323b029efb50" ]
}

@test "engram: connection state is read from the agent's configuration" {
    [ "$(oms::ai::engram::state claude-code)" = "not-connected" ]

    printf '{"mcpServers":{"other":{}}}\n' >"${HOME}/.claude.json"
    [ "$(oms::ai::engram::state claude-code)" = "not-connected" ]
    printf '{"mcpServers":{"engram":{"command":"engram","args":["mcp"]}}}\n' >"${HOME}/.claude.json"
    [ "$(oms::ai::engram::state claude-code)" = "connected" ]

    mkdir -p "$OPENCODE"
    printf '{"mcp":{"servers":{"engram":{"type":"local"}}}}\n' >"${OPENCODE}/opencode.json"
    [ "$(oms::ai::engram::state opencode)" = "connected" ]
    printf '{"mcp":{"engram":{"type":"local"}}}\n' >"${OPENCODE}/opencode.json"
    [ "$(oms::ai::engram::state opencode)" = "connected" ]
    printf '// comment\n{"mcp":{}}\n' >"${OPENCODE}/opencode.json"
    [ "$(oms::ai::engram::state opencode)" = "unknown" ]
}

@test "engram: connect runs engram's own setup for that agent" {
    fake_engram

    oms::ai::engram::connect claude-code
    oms::ai::engram::connect opencode

    [ "$(cat "${BATS_TEST_TMPDIR}/engram.log")" = $'engram setup claude-code\nengram setup opencode' ]
}

@test "engram: connect needs engram installed, reports failures and honours dry-run" {
    run oms::ai::engram::connect claude-code
    [ "$status" -eq 1 ]

    fake_engram
    OM_TEST_ENGRAM_RC=4 run oms::ai::engram::connect claude-code
    [ "$status" -eq 4 ]

    : >"${BATS_TEST_TMPDIR}/engram.log"
    om::exec::set_dry_run true
    run oms::ai::engram::connect claude-code
    [ "$output" = "[dry-run] engram setup claude-code" ]
    [ ! -s "${BATS_TEST_TMPDIR}/engram.log" ]
}

# --- entry point ---------------------------------------------------------------

@test "oms: status reports AI agents and Engram" {
    have claude
    fake_engram
    printf '{"mcpServers":{"engram":{}}}\n' >"${HOME}/.claude.json"

    run "${OM_TEST_ROOT}/modules/oms/main.sh" status
    [ "$status" -eq 0 ]
    [[ "$output" == *"AI agents:           Claude Code (active), OpenCode (not installed)"* ]]
    [[ "$output" == *"Engram:              installed; connected to: Claude Code"* ]]
}

@test "oms: the AI menu lists agents and lets the user exclude one" {
    have claude
    # 5 AI -> 1 AI agents -> 1 Claude Code (exclude) -> 3 Back -> 6 Back -> 6 Exit
    run "${OM_TEST_ROOT}/modules/oms/main.sh" <<<$'5\n1\n1\n3\n6\n6\n'
    [ "$status" -eq 0 ]
    [[ "$output" == *"== AI =="* ]]
    [[ "$output" == *"1) Claude Code  [active]"* ]]
    [[ "$output" == *"2) OpenCode [unavailable: not installed (command 'om-fake-opencode' not found)]"* ]]
    [[ "$output" == *"1) Claude Code  [excluded]"* ]]
    # OpenCode stays enabled for when it gets installed.
    grep -qx 'ai_targets=opencode' "${XDG_CONFIG_HOME}/om/oms.conf"
}

@test "oms: Engram is connected only after confirmation" {
    have claude
    fake_engram
    # 5 AI -> 2 Engram -> 2 Connect to Claude Code -> n ; again -> y -> 3 Back -> 6 Back -> 6 Exit
    run "${OM_TEST_ROOT}/modules/oms/main.sh" <<<$'5\n2\n2\nn\n2\ny\n3\n6\n6\n'
    [ "$status" -eq 0 ]
    [[ "$output" == *"1) Engram  [installed]"* ]]
    [[ "$output" == *"2) Connect to Claude Code  [not connected]"* ]]
    [[ "$output" == *"OMS will run:  engram setup claude-code"* ]]
    [[ "$output" == *"~/.claude.json"* ]]
    [[ "$output" == *"Engram setup for Claude Code finished."* ]]
    [ "$(cat "${BATS_TEST_TMPDIR}/engram.log")" = "engram setup claude-code" ]
}

@test "oms: connecting is disabled until Engram is installed" {
    have claude
    run "${OM_TEST_ROOT}/modules/oms/main.sh" <<<$'5\n2\n2\n3\n6\n6\n'
    [ "$status" -eq 0 ]
    [[ "$output" == *"1) Engram  [not installed]"* ]]
    [[ "$output" == *"2) Connect to Claude Code  [not connected] [unavailable: install Engram first]"* ]]
}

@test "oms: skills, agents and orchestrators can be browsed and applied" {
    have claude
    # 5 AI -> 5 Orchestrators -> 1 OM doctor -> 1 Apply -> y -> 3 Back -> 2 Back -> 6 Back -> 6 Exit
    run "${OM_TEST_ROOT}/modules/oms/main.sh" <<<$'5\n5\n1\n1\ny\n3\n2\n6\n6\n'
    [ "$status" -eq 0 ]
    [[ "$output" == *"== ORCHESTRATORS =="* ]]
    [[ "$output" == *"Includes: OM status, OM explorer"* ]]
    [[ "$output" == *"[OM doctor applied]"* ]]
    [ -f "${HOME}/.claude/skills/om-doctor/SKILL.md" ]
    [ -f "${HOME}/.claude/agents/om-explorer.md" ]
}
