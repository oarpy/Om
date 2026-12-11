#!/usr/bin/env bash
# modules/oms/ai/engram.sh — connecting Engram to the AI agents.
# Requires: Bash >= 4.4, OM shared layer, modules/oms/ai/targets.sh; jq to
#           read the agents' configuration.
#
# Installing Engram is the job of the `engram` component (ai/engram/, a
# pinned and verified binary). Connecting it to an agent is done by Engram's
# own command, `engram setup <agent>`, which edits that agent's
# configuration. OMS never edits those files itself: it shows what will run
# and runs it only after the user confirms.
#
# Public API:
#   oms::ai::engram::installed
#   oms::ai::engram::state <target>     prints connected | not-connected | unknown
#   oms::ai::engram::connect <target>   runs `engram setup <arg>`

[[ -n "${__OMS_AI_ENGRAM_LOADED:-}" ]] && return 0
__OMS_AI_ENGRAM_LOADED=1

oms::ai::engram::installed() {
    om::validate::command_exists engram
}

# Looks for an "engram" MCP server in the agent's JSON configuration. Both
# `<key>.engram` and `<key>.servers.engram` are accepted. A missing file means
# not connected; a file jq cannot read (for example JSON with comments) is
# reported as unknown rather than guessed.
oms::ai::engram::state() {
    local target="$1" file key
    file="$(oms::ai::targets::get "$target" engram_config)"
    key="$(oms::ai::targets::get "$target" engram_key)"

    if [[ -z "$file" || -z "$key" ]] || ! om::validate::command_exists jq; then
        printf 'unknown'
        return 0
    fi
    if [[ ! -e "$file" ]]; then
        printf 'not-connected'
        return 0
    fi
    case "$(jq -r --arg k "$key" \
        'if (.[$k].engram // .[$k].servers.engram) != null then "yes" else "no" end' "$file" 2>/dev/null)" in
        yes) printf 'connected' ;;
        no) printf 'not-connected' ;;
        *) printf 'unknown' ;;
    esac
}

oms::ai::engram::connect() {
    local target="$1" argument
    argument="$(oms::ai::targets::get "$target" engram_setup)"

    if [[ -z "$argument" ]]; then
        om::log::error "engram: no setup known for ${target}"
        return 1
    fi
    if ! om::exec::is_dry_run && ! oms::ai::engram::installed; then
        om::log::error "engram: the engram command is not installed"
        return 1
    fi
    om::log::info "engram: connecting to ${target}"
    om::exec::run --passthrough -- engram setup "$argument"
}
