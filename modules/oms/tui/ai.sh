#!/usr/bin/env bash
# modules/oms/tui/ai.sh — the AI menu: agents, Engram, skills, agents and
# orchestrators.
# Requires: Bash >= 4.4, OM shared layer, OMS ai/*.sh, tui/components.sh.
#
# Public API:
#   oms::tui::ai                       the AI menu
#   oms::ai::status_lines <array_var>  overview lines for `status`

[[ -n "${__OMS_TUI_AI_LOADED:-}" ]] && return 0
__OMS_TUI_AI_LOADED=1

oms::ai::status_lines() {
    local -n __as_out="$1"
    local id agents="" connected=""

    __as_out=()
    for id in "${OMS_AI_TARGET_IDS[@]}"; do
        agents+="${agents:+, }$(oms::ai::targets::get "$id" name) "
        if ! oms::ai::targets::detected "$id"; then
            agents+="(not installed)"
        elif oms::ai::targets::enabled "$id"; then
            agents+="(active)"
            [[ "$(oms::ai::engram::state "$id")" == "connected" ]] \
                && connected+="${connected:+, }$(oms::ai::targets::get "$id" name)"
        else
            agents+="(installed, excluded)"
        fi
    done
    __as_out+=("AI agents:           ${agents:-none known}")
    if oms::ai::engram::installed; then
        __as_out+=("Engram:              installed; connected to: ${connected:-no agent}")
    else
        __as_out+=("Engram:              not installed")
    fi
}

# labels/enabled/hints are passed by name to om::nav::menu (namerefs).
# shellcheck disable=SC2034
oms::tui::ai_targets() {
    local id label choice
    local -a labels=() enabled=() hints=()

    while true; do
        labels=() enabled=() hints=()
        for id in "${OMS_AI_TARGET_IDS[@]}"; do
            label="$(oms::ai::targets::get "$id" name)"
            if ! oms::ai::targets::detected "$id"; then
                labels+=("$label")
                enabled+=(0)
                hints+=("not installed (command '$(oms::ai::targets::get "$id" command)' not found)")
            elif oms::ai::targets::enabled "$id"; then
                labels+=("${label}  [active]")
                enabled+=(1)
                hints+=("Select to stop setting up this agent")
            else
                labels+=("${label}  [excluded]")
                enabled+=(1)
                hints+=("Select to set up this agent again")
            fi
        done
        labels+=("Back")
        enabled+=(1)
        hints+=("Return to the AI menu")

        om::nav::menu choice "AI AGENTS" "Skills, agents and Engram are set up for the active ones" \
            labels enabled hints || return 0
        (( choice < ${#OMS_AI_TARGET_IDS[@]} )) || return 0
        id="${OMS_AI_TARGET_IDS[choice]}"
        if oms::ai::targets::enabled "$id"; then
            oms::ai::targets::set_enabled "$id" false || om::ui::error "AI agents" "The setting could not be saved."
        else
            oms::ai::targets::set_enabled "$id" true || om::ui::error "AI agents" "The setting could not be saved."
        fi
        om::ui::input_closed && return 0
    done
}

oms::tui::engram_connect() {
    local target="$1" name file rc
    name="$(oms::ai::targets::get "$target" name)"
    file="$(oms::ai::targets::get "$target" engram_config)"

    if ! om::ui::confirm "Connect Engram to ${name}" \
        "OMS will run:  engram setup $(oms::ai::targets::get "$target" engram_setup)" "" \
        "Engram itself changes ${name}'s configuration: it registers its MCP server in $(oms::config::display_path "$file") and may add its memory instructions and plugin." \
        "It may ask you questions in the terminal."; then
        return 1
    fi

    om::ui::screen_leave
    oms::ai::engram::connect "$target"
    rc=$?
    om::ui::screen_enter

    if (( rc != 0 )); then
        om::ui::error "Engram" "Engram could not be connected to ${name} (exit ${rc})." "See the log for details."
        return 1
    fi
    if om::exec::is_dry_run; then
        om::ui::message "Engram" "Simulation: nothing was changed."
    else
        om::ui::message "Engram" "Engram setup for ${name} finished." \
            "Restart ${name} so it loads the new configuration."
    fi
}

# shellcheck disable=SC2034
oms::tui::engram() {
    local id choice state
    local -a actions=() labels=() enabled=() hints=() targets=()

    while true; do
        actions=(component)
        enabled=(1)
        if oms::ai::engram::installed; then
            labels=("Engram  [installed]")
        else
            labels=("Engram  [not installed]")
        fi
        hints=("Install or check the pinned, verified Engram binary")

        oms::ai::targets::active_ids targets
        for id in "${targets[@]}"; do
            [[ -n "$(oms::ai::targets::get "$id" engram_setup)" ]] || continue
            state="$(oms::ai::engram::state "$id")"
            actions+=("connect:${id}")
            labels+=("Connect to $(oms::ai::targets::get "$id" name)  [${state//-/ }]")
            if oms::ai::engram::installed || om::exec::is_dry_run; then
                enabled+=(1)
                hints+=("Run 'engram setup $(oms::ai::targets::get "$id" engram_setup)' after asking")
            else
                enabled+=(0)
                hints+=("install Engram first")
            fi
        done
        actions+=(back)
        labels+=("Back")
        enabled+=(1)
        hints+=("Return to the AI menu")

        om::nav::menu choice "ENGRAM" "Persistent memory for your AI agents" labels enabled hints || return 0
        case "${actions[choice]}" in
            component) oms::tui::component engram ;;
            connect:*) oms::tui::engram_connect "${actions[choice]#connect:}" || true ;;
            *) return 0 ;;
        esac
        om::ui::input_closed && return 0
    done
}

# shellcheck disable=SC2034
oms::tui::ai() {
    local choice
    local -a labels=("AI agents" "Engram" "Skills" "Agents" "Orchestrators" "Back")
    local -a enabled=(1 1 1 1 1 1)
    local -a hints=(
        "Which AI coding agents OMS sets up"
        "Persistent memory, connected to each agent"
        "Reusable capabilities and instructions"
        "Specialized agents with one responsibility"
        "Coordinators of agents and skills"
        "Return to the OmShell menu"
    )

    while true; do
        om::nav::menu choice "AI" "$(oms::status::subtitle)" labels enabled hints || return 0
        case "$choice" in
            0) oms::tui::ai_targets ;;
            1) oms::tui::engram ;;
            2) oms::tui::browse skill "SKILLS" ;;
            3) oms::tui::browse agent "AGENTS" ;;
            4) oms::tui::browse orchestrator "ORCHESTRATORS" ;;
            *) return 0 ;;
        esac
        om::ui::input_closed && return 0
    done
}
