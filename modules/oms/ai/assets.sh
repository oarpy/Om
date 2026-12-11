#!/usr/bin/env bash
# modules/oms/ai/assets.sh — where skills, agents and orchestrators go.
# Requires: Bash >= 4.4, OM shared layer, modules/oms/ai/targets.sh,
#           modules/oms/components/manager.sh.
#
# AI assets are ordinary OMS components (inspect, apply, backups, requires)
# of type skill, agent or orchestrator. This file is the "file provider"
# that maps their files to every ACTIVE AI agent:
#
#   <id>/skill/...            -> <skills_dir>/<id>/...
#                                (skipped for a target that already reads the
#                                skills_dir of another active target)
#   <id>/agent/<target>.md    -> <agents_dir>/<id>.md
#   <id>/files/<target>/...   -> <root>/...        (anything else an asset
#                                needs inside that agent's configuration)
#
# A skill is one format for every agent; agent definitions differ per agent,
# so each target has its own file. An AI asset with no active agent cannot
# be applied and says so.
#
# Public API:
#   oms::ai::is_asset <component_id>
#   oms::ai::files <component_id>      registered in OMS_FILE_PROVIDERS

[[ -n "${__OMS_AI_ASSETS_LOADED:-}" ]] && return 0
__OMS_AI_ASSETS_LOADED=1

oms::ai::is_asset() {
    case "$(oms::registry::get "$1" type)" in
        skill | agent | orchestrator) return 0 ;;
        *) return 1 ;;
    esac
}

oms::ai::files() {
    local id="$1" dir target via
    local -a targets=()

    oms::ai::is_asset "$id" || return 0
    dir="$(oms::registry::get "$id" dir)"
    oms::ai::targets::active_ids targets

    if (( ${#targets[@]} == 0 )); then
        OMS_INSPECT_BLOCKERS+=("$(oms::registry::get "$id" name): no supported AI agent is installed and enabled")
        return 0
    fi

    for target in "${targets[@]}"; do
        via="$(oms::ai::targets::get "$target" skills_via)"
        if [[ -z "$via" ]] || ! oms::ai::targets::active "$via"; then
            oms::component::add_tree "${dir}/skill" \
                "$(oms::ai::targets::get "$target" skills_dir)/${id}" "$id" || return 1
        fi
        if [[ -f "${dir}/agent/${target}.md" ]]; then
            oms::component::add_file "${dir}/agent/${target}.md" \
                "$(oms::ai::targets::get "$target" agents_dir)/${id}.md" "$id" || return 1
        fi
        oms::component::add_tree "${dir}/files/${target}" \
            "$(oms::ai::targets::get "$target" root)" "$id" || return 1
    done
}

OMS_FILE_PROVIDERS+=(oms::ai::files)
