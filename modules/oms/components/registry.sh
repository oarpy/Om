#!/usr/bin/env bash
# modules/oms/components/registry.sh — discovery of OMS components.
# Requires: Bash >= 4.4, OM shared layer, modules/oms/config.sh.
#
# A component is anything OMS can manage: a desktop environment today,
# appearance or application sets later. Each one is a directory:
#   <id>/component.conf           metadata (data only, never executed)
#   <id>/packages/required.list   packages the component needs
#   <id>/packages/optional.list   packages offered but not required
#   <id>/config/...               files deployed under ~/.config/
#   <id>/notes.txt                what the user should know after applying
#
# component.conf:
#   id name description   required; id must equal the directory name
#   type                  environment | component | tool | skill | agent |
#                         orchestrator (the last four belong to the AI
#                         subsystem, see ai/assets.sh)
#   order                 positive integer used for sorting
#   available             true | false, with unavailable_reason when false
#   session               (environments) XDG_CURRENT_DESKTOP names, comma list
#   detect_package        (environments) package that means "installed"
#   session_command       (environments) the command that starts the session
#                         from a TTY; OMS starts it at login (components/session.sh)
#   category              the wizard page the component is listed on (setup/categories.conf)
#   needs_any             ids of which at least one must be installed or selected
#   conflicts             ids that cannot be selected together with this one
#   login_manager         systemd unit of a login manager (enabled as THE login manager)
#   compositors           (the Oms shell) environment ids it can be connected
#                         to, comma list (components/session.sh)
#   requires              other components applied together with this one
#                         (comma list); a component whose requirements are
#                         missing or unavailable becomes unavailable itself
#
# Public API:
#   oms::registry::load
#   oms::registry::get <id> <field>     also: dir
#   oms::registry::has <id>
#   oms::registry::ids <type> <array_var>
#   OMS_COMPONENT_IDS, OMS_COMPONENT_ERRORS

[[ -n "${__OMS_REGISTRY_LOADED:-}" ]] && return 0
__OMS_REGISTRY_LOADED=1

declare -ga OMS_COMPONENT_IDS=()
declare -gA OMS_COMPONENTS=()
declare -ga OMS_COMPONENT_ERRORS=()

oms::registry::get() {
    printf '%s' "${OMS_COMPONENTS["${1:-}:${2:-}"]:-}"
}

oms::registry::has() {
    [[ -n "${OMS_COMPONENTS["${1:-}:id"]:-}" ]]
}

oms::registry::ids() {
    local type="$1" id
    local -n __ri_out="$2"
    __ri_out=()
    for id in "${OMS_COMPONENT_IDS[@]}"; do
        [[ "${OMS_COMPONENTS["${id}:type"]}" == "$type" ]] && __ri_out+=("$id")
    done
    return 0
}

oms::registry::_error() {
    OMS_COMPONENT_ERRORS+=("$1: $2")
    om::log::warn "components: $1: $2"
    return 1
}

oms::registry::_load_one() {
    local conf="$1" dir id field error=""
    local -A entry=()

    dir="$(cd -- "$(dirname -- "$conf")" && pwd -P)" || return 1
    om::kv::parse "$conf" entry error || { oms::registry::_error "$conf" "$error"; return 1; }
    for field in id name description type order available; do
        [[ -n "${entry[$field]:-}" ]] || { oms::registry::_error "$conf" "missing '${field}'"; return 1; }
    done

    id="${entry[id]}"
    om::validate::module_id "$id" || { oms::registry::_error "$conf" "invalid id '${id}'"; return 1; }
    [[ "$id" == "$(basename -- "$dir")" ]] || { oms::registry::_error "$conf" "id must match its directory"; return 1; }
    if oms::registry::has "$id"; then
        oms::registry::_error "$conf" "duplicate id '${id}'"
        return 1
    fi
    case "${entry[type]}" in
        environment | component | tool | skill | agent | orchestrator) ;;
        *)
            oms::registry::_error "$conf" "unknown type '${entry[type]}'"
            return 1
            ;;
    esac
    om::validate::positive_int "${entry[order]}" \
        || { oms::registry::_error "$conf" "order must be a positive integer"; return 1; }
    om::validate::bool "${entry[available]}" \
        || { oms::registry::_error "$conf" "available must be true or false"; return 1; }
    if [[ -n "${entry[detect_package]:-}" ]] && ! om::pkg::valid_name "${entry[detect_package]}"; then
        oms::registry::_error "$conf" "invalid detect_package"
        return 1
    fi

    if [[ -n "${entry[session_command]:-}" && ! "${entry[session_command]}" =~ ^[a-z][a-z0-9-]{0,63}$ ]]; then
        oms::registry::_error "$conf" "invalid session_command"
        return 1
    fi
    for field in category login_manager; do
        if [[ -n "${entry[$field]:-}" && ! "${entry[$field]}" =~ ^[a-z][a-z0-9.@-]*$ ]]; then
            oms::registry::_error "$conf" "invalid ${field}"
            return 1
        fi
    done
    for field in needs_any conflicts; do
        if [[ -n "${entry[$field]:-}" && ! "${entry[$field]}" =~ ^[a-z][a-z0-9-]*(,[a-z][a-z0-9-]*)*$ ]]; then
            oms::registry::_error "$conf" "invalid ${field}"
            return 1
        fi
    done
    if [[ -n "${entry[compositors]:-}" && ! "${entry[compositors]}" =~ ^[a-z][a-z0-9-]*(,[a-z][a-z0-9-]*)*$ ]]; then
        oms::registry::_error "$conf" "invalid compositors"
        return 1
    fi

    for field in id name description type order available unavailable_reason session detect_package requires \
        session_command compositors category needs_any conflicts login_manager; do
        OMS_COMPONENTS["${id}:${field}"]="${entry[$field]:-}"
    done
    OMS_COMPONENTS["${id}:dir"]="$dir"
}

# A component needs every component it requires to exist and be available.
# Repeats until stable, so chains of requirements are resolved.
oms::registry::_check_requirements() {
    local id required changed=1
    local -a names=()

    while (( changed )); do
        changed=0
        for id in "${OMS_COMPONENT_IDS[@]}"; do
            [[ "${OMS_COMPONENTS["${id}:available"]}" == "true" ]] || continue
            IFS=', ' read -r -a names <<<"${OMS_COMPONENTS["${id}:requires"]}"
            for required in "${names[@]}"; do
                [[ -n "$required" ]] || continue
                if ! oms::registry::has "$required"; then
                    OMS_COMPONENTS["${id}:unavailable_reason"]="requires unknown component '${required}'"
                elif [[ "${OMS_COMPONENTS["${required}:available"]}" != "true" ]]; then
                    OMS_COMPONENTS["${id}:unavailable_reason"]="requires ${required}, which is not available"
                else
                    continue
                fi
                OMS_COMPONENTS["${id}:available"]="false"
                om::log::warn "components: ${id}: ${OMS_COMPONENTS["${id}:unavailable_reason"]}"
                changed=1
                break
            done
        done
    done
}

# oms::registry::register_virtual <id> <name> <requires...>
#   A component that exists only in memory and requires other components, so a
#   whole selection can be inspected and applied as one (setup/engine.sh). It
#   is available only when everything it requires is. Registering it again
#   replaces its requirements.
oms::registry::register_virtual() {
    local id="$1" name="$2" required
    shift 2
    local available="true" reason=""

    for required in "$@"; do
        if ! oms::registry::has "$required"; then
            available="false"
            reason="requires unknown component '${required}'"
        elif [[ "$(oms::registry::get "$required" available)" != "true" ]]; then
            available="false"
            reason="requires ${required}, which is not available"
        fi
    done
    if ! oms::registry::has "$id"; then
        OMS_COMPONENT_IDS+=("$id")
    fi
    OMS_COMPONENTS["${id}:id"]="$id"
    OMS_COMPONENTS["${id}:name"]="$name"
    OMS_COMPONENTS["${id}:description"]="A selection of components"
    OMS_COMPONENTS["${id}:type"]="component"
    OMS_COMPONENTS["${id}:order"]="9999"
    OMS_COMPONENTS["${id}:available"]="$available"
    OMS_COMPONENTS["${id}:unavailable_reason"]="$reason"
    OMS_COMPONENTS["${id}:requires"]="$*"
    OMS_COMPONENTS["${id}:category"]=""
    OMS_COMPONENTS["${id}:dir"]="${OMS_DIR}/setup/selection"
}

oms::registry::load() {
    local dir conf line
    local -a paths=() ordered=()

    OMS_COMPONENT_IDS=()
    OMS_COMPONENTS=()
    OMS_COMPONENT_ERRORS=()

    IFS=: read -r -a paths <<<"$(oms::config::component_paths)"
    for dir in "${paths[@]}"; do
        [[ -d "$dir" ]] || continue
        for conf in "$dir"/*/component.conf; do
            [[ -f "$conf" ]] || continue
            oms::registry::_load_one "$conf" || true
        done
    done

    mapfile -t ordered < <(
        for line in "${!OMS_COMPONENTS[@]}"; do
            [[ "$line" == *":id" ]] || continue
            printf '%s %s\n' "${OMS_COMPONENTS["${line%:id}:order"]}" "${line%:id}"
        done | sort -n -k1,1 -k2,2
    )
    for line in "${ordered[@]}"; do
        OMS_COMPONENT_IDS+=("${line#* }")
    done
    oms::registry::_check_requirements
    om::log::debug "components: ${#OMS_COMPONENT_IDS[@]} found, ${#OMS_COMPONENT_ERRORS[@]} invalid"
}
