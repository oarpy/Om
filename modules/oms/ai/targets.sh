#!/usr/bin/env bash
# modules/oms/ai/targets.sh — the AI coding agents OMS can set up.
# Requires: Bash >= 4.4, OM shared layer, modules/oms/config.sh,
#           modules/oms/settings.sh.
#
# A target is described by data in ai/targets/<id>/target.conf:
#   id name order      identity; id must equal the directory name
#   command            executable that means "installed"
#   root               the agent's configuration directory
#   skills_dir         where a skill directory is installed
#   agents_dir         where an agent definition file is installed
#   skills_via         optional: another target whose skills_dir this agent
#                      also reads (skills are then installed only once)
#   engram_setup       optional: argument for `engram setup`
#   engram_config      optional: JSON file where Engram's MCP entry lives
#   engram_key         optional: top-level key holding the MCP servers
# Paths may use ${HOME} and ${XDG_CONFIG_HOME}; nothing else is expanded.
#
# A target is ACTIVE when its command exists and the user has not excluded
# it (setting `ai_targets`: empty = every detected agent, or a comma list).
#
# Test hook: OMS_AI_TARGETS_DIR.
#
# Public API:
#   oms::ai::targets::load
#   oms::ai::targets::get <id> <field>
#   oms::ai::targets::detected <id> / enabled <id> / active <id>
#   oms::ai::targets::active_ids <array_var>
#   oms::ai::targets::set_enabled <id> <true|false>   updates the setting
#   OMS_AI_TARGET_IDS, OMS_AI_TARGET_ERRORS

[[ -n "${__OMS_AI_TARGETS_LOADED:-}" ]] && return 0
__OMS_AI_TARGETS_LOADED=1

declare -ga OMS_AI_TARGET_IDS=()
declare -gA OMS_AI_TARGETS=()
declare -ga OMS_AI_TARGET_ERRORS=()

oms::ai::targets::get() {
    printf '%s' "${OMS_AI_TARGETS["${1:-}:${2:-}"]:-}"
}

oms::ai::targets::_expand() {
    local value="$1"
    value="${value//\$\{HOME\}/$HOME}"
    value="${value//\$\{XDG_CONFIG_HOME\}/${XDG_CONFIG_HOME:-${HOME}/.config}}"
    printf '%s' "$value"
}

oms::ai::targets::_error() {
    OMS_AI_TARGET_ERRORS+=("$1: $2")
    om::log::warn "ai targets: $1: $2"
    return 1
}

oms::ai::targets::_load_one() {
    local conf="$1" id field value error=""
    local -A entry=()

    om::kv::parse "$conf" entry error || { oms::ai::targets::_error "$conf" "$error"; return 1; }
    for field in id name order command root skills_dir agents_dir; do
        [[ -n "${entry[$field]:-}" ]] || { oms::ai::targets::_error "$conf" "missing '${field}'"; return 1; }
    done
    id="${entry[id]}"
    om::validate::module_id "$id" || { oms::ai::targets::_error "$conf" "invalid id '${id}'"; return 1; }
    [[ "$id" == "$(basename -- "$(dirname -- "$conf")")" ]] \
        || { oms::ai::targets::_error "$conf" "id must match its directory"; return 1; }
    om::validate::positive_int "${entry[order]}" \
        || { oms::ai::targets::_error "$conf" "order must be a positive integer"; return 1; }
    [[ "${entry[command]}" =~ ^[A-Za-z0-9._+-]+$ ]] \
        || { oms::ai::targets::_error "$conf" "invalid command"; return 1; }

    for field in root skills_dir agents_dir engram_config; do
        value="$(oms::ai::targets::_expand "${entry[$field]:-}")"
        if [[ -n "$value" && ( "$value" != /* || "/${value}/" == *"/../"* || "$value" == *'$'* ) ]]; then
            oms::ai::targets::_error "$conf" "invalid path in '${field}'"
            return 1
        fi
        OMS_AI_TARGETS["${id}:${field}"]="$value"
    done
    for field in id name order command skills_via engram_setup engram_key; do
        OMS_AI_TARGETS["${id}:${field}"]="${entry[$field]:-}"
    done
    [[ -z "${entry[engram_setup]:-}" || "${entry[engram_setup]}" =~ ^[a-z0-9-]+$ ]] \
        || { oms::ai::targets::_error "$conf" "invalid engram_setup"; unset "OMS_AI_TARGETS[${id}:id]"; return 1; }
    [[ -z "${entry[engram_key]:-}" || "${entry[engram_key]}" =~ ^[A-Za-z_]+$ ]] \
        || { oms::ai::targets::_error "$conf" "invalid engram_key"; unset "OMS_AI_TARGETS[${id}:id]"; return 1; }
}

oms::ai::targets::load() {
    local dir conf line
    local -a ordered=()

    OMS_AI_TARGET_IDS=()
    OMS_AI_TARGETS=()
    OMS_AI_TARGET_ERRORS=()
    dir="${OMS_AI_TARGETS_DIR:-${OMS_DIR}/ai/targets}"

    for conf in "$dir"/*/target.conf; do
        [[ -f "$conf" ]] || continue
        oms::ai::targets::_load_one "$conf" || true
    done
    mapfile -t ordered < <(
        for line in "${!OMS_AI_TARGETS[@]}"; do
            [[ "$line" == *":id" ]] || continue
            printf '%s %s\n' "${OMS_AI_TARGETS["${line%:id}:order"]}" "${line%:id}"
        done | sort -n -k1,1 -k2,2
    )
    for line in "${ordered[@]}"; do
        OMS_AI_TARGET_IDS+=("${line#* }")
    done
}

oms::ai::targets::detected() {
    om::validate::command_exists "$(oms::ai::targets::get "$1" command)"
}

oms::ai::targets::enabled() {
    local selected
    selected="$(oms::settings::get ai_targets)"
    [[ -z "$selected" || ",${selected}," == *",$1,"* ]]
}

oms::ai::targets::active() {
    [[ -n "$(oms::ai::targets::get "$1" id)" ]] \
        && oms::ai::targets::detected "$1" && oms::ai::targets::enabled "$1"
}

oms::ai::targets::active_ids() {
    local -n __ai_out="$1"
    local id
    __ai_out=()
    for id in "${OMS_AI_TARGET_IDS[@]}"; do
        oms::ai::targets::active "$id" && __ai_out+=("$id")
    done
    return 0
}

# Stores an explicit list in the setting. "none" means no agent at all.
oms::ai::targets::set_enabled() {
    local target="$1" wanted="$2" id list=""

    for id in "${OMS_AI_TARGET_IDS[@]}"; do
        if [[ "$id" == "$target" ]]; then
            [[ "$wanted" == "true" ]] && list+="${list:+,}${id}"
        elif oms::ai::targets::enabled "$id"; then
            list+="${list:+,}${id}"
        fi
    done
    oms::settings::set ai_targets "${list:-none}" && oms::settings::save
}
