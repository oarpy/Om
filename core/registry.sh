#!/usr/bin/env bash
# core/registry.sh — module discovery and metadata.
# Requires: Bash >= 4.4, core/lib/shared.sh, core/config.sh, core/environment.sh.
#
# A module is a directory containing a declarative `module.conf` manifest
# (never executed). The registry knows module metadata only, never module
# logic. See docs/architecture.md for the manifest reference.
#
# Every valid module gets a status:
#   available     can be launched
#   incompatible  valid manifest, but cannot run here (reason recorded)
# Broken manifests are kept apart in OM_REGISTRY_INVALID ("<path>: <reason>").
#
# Public API:
#   om::registry::discover               scan the configured module_paths
#   om::registry::ids [status]           print module ids, one per line
#   om::registry::has <id>
#   om::registry::get <id> <field>       id name version description entry dir
#                                        om_api min_om_version requires_root
#                                        requires_cmds compatible_envs target_setup
#                                        target_setup_args status reason

[[ -n "${__OM_CORE_REGISTRY_LOADED:-}" ]] && return 0
__OM_CORE_REGISTRY_LOADED=1

declare -ga OM_REGISTRY_IDS=()
declare -gA OM_REGISTRY=()
declare -ga OM_REGISTRY_INVALID=()
declare -gra OM_MODULE_REQUIRED_FIELDS=(id name version description entry om_api)

om::registry::reset() {
    OM_REGISTRY_IDS=()
    OM_REGISTRY=()
    OM_REGISTRY_INVALID=()
}

om::registry::has() {
    [[ -n "${OM_REGISTRY["${1:-}:id"]:-}" ]]
}

om::registry::get() {
    printf '%s' "${OM_REGISTRY["${1:-}:${2:-}"]:-}"
}

om::registry::ids() {
    local wanted="${1:-}" id
    for id in "${OM_REGISTRY_IDS[@]}"; do
        if [[ -z "$wanted" || "${OM_REGISTRY["${id}:status"]}" == "$wanted" ]]; then
            printf '%s\n' "$id"
        fi
    done
}

om::registry::_invalid() {
    OM_REGISTRY_INVALID+=("$1: $2")
    om::log::warn "invalid module manifest $1: $2"
    return 1
}

# Splits a comma/space separated list into the named array.
om::registry::_split_list() {
    local -n __sl_out="$2"
    local value="${1//,/ }"
    __sl_out=()
    read -r -a __sl_out <<<"$value"
}

# om::registry::_check_compat <id> — prints the incompatibility reason, if any.
om::registry::_check_compat() {
    local id="$1" token cmd
    local -a tokens=() cmds=() like=()
    local api="${OM_REGISTRY["${id}:om_api"]}"
    local min_version="${OM_REGISTRY["${id}:min_om_version"]}"

    if [[ "$api" != "$OM_API_VERSION" ]]; then
        printf 'requires module API v%s (this OM provides v%s)' "$api" "$OM_API_VERSION"
        return
    fi
    if [[ -n "$min_version" ]] && ! om::validate::version_ge "$OM_VERSION" "$min_version"; then
        printf 'requires OM %s or newer (installed: %s)' "$min_version" "$OM_VERSION"
        return
    fi
    if [[ "${OM_REGISTRY["${id}:requires_root"]}" == "true" && "$(om::env::get is_root)" != "true" ]]; then
        printf 'requires root privileges'
        return
    fi

    om::registry::_split_list "${OM_REGISTRY["${id}:requires_cmds"]}" cmds
    for cmd in "${cmds[@]}"; do
        if ! om::validate::command_exists "$cmd"; then
            printf 'missing required command: %s' "$cmd"
            return
        fi
    done

    om::registry::_split_list "${OM_REGISTRY["${id}:compatible_envs"]}" tokens
    (( ${#tokens[@]} == 0 )) && return
    om::registry::_split_list "$(om::env::get distro_like)" like
    for token in "${tokens[@]}"; do
        case "$token" in
            any) return ;;
            archiso) [[ "$(om::env::get is_live_iso)" == "true" ]] && return ;;
            *)
                [[ "$token" == "$(om::env::get distro_id)" ]] && return
                for cmd in "${like[@]}"; do
                    [[ "$token" == "$cmd" ]] && return
                done
                ;;
        esac
    done
    printf 'not compatible with %s' "$(om::env::get distro_name)"
}

# om::registry::load_manifest <path/to/module.conf>
om::registry::load_manifest() {
    local conf="$1"
    local mod_dir id field error="" reason token
    local -A manifest=()
    local -a cmds=()

    mod_dir="$(cd -- "$(dirname -- "$conf")" && pwd -P)" \
        || { om::registry::_invalid "$conf" "cannot resolve module directory"; return 1; }

    om::kv::parse "$conf" manifest error \
        || { om::registry::_invalid "$conf" "$error"; return 1; }

    for field in "${OM_MODULE_REQUIRED_FIELDS[@]}"; do
        [[ -n "${manifest[$field]:-}" ]] \
            || { om::registry::_invalid "$conf" "missing required field '${field}'"; return 1; }
    done

    id="${manifest[id]}"
    om::validate::module_id "$id" \
        || { om::registry::_invalid "$conf" "invalid id '${id}'"; return 1; }
    [[ "$id" == "$(basename -- "$mod_dir")" ]] \
        || { om::registry::_invalid "$conf" "id '${id}' must match its directory name"; return 1; }
    if om::registry::has "$id"; then
        om::registry::_invalid "$conf" "duplicate id '${id}' (already provided by $(om::registry::get "$id" dir))"
        return 1
    fi
    om::validate::semver "${manifest[version]}" \
        || { om::registry::_invalid "$conf" "invalid version '${manifest[version]}'"; return 1; }
    om::validate::positive_int "${manifest[om_api]}" \
        || { om::registry::_invalid "$conf" "invalid om_api '${manifest[om_api]}'"; return 1; }
    if [[ -n "${manifest[min_om_version]:-}" ]] && ! om::validate::semver "${manifest[min_om_version]}"; then
        om::registry::_invalid "$conf" "invalid min_om_version '${manifest[min_om_version]}'"
        return 1
    fi
    manifest[requires_root]="${manifest[requires_root]:-false}"
    om::validate::bool "${manifest[requires_root]}" \
        || { om::registry::_invalid "$conf" "requires_root must be true or false"; return 1; }
    om::registry::_split_list "${manifest[requires_cmds]:-}" cmds
    for token in "${cmds[@]}"; do
        [[ "$token" =~ ^[A-Za-z0-9._+-]+$ ]] \
            || { om::registry::_invalid "$conf" "invalid command name '${token}'"; return 1; }
    done
    if [[ -n "${manifest[target_setup_args]:-}" && ! "${manifest[target_setup_args]}" =~ ^[a-z][a-z0-9-]*$ ]]; then
        om::registry::_invalid "$conf" "target_setup_args must be one word of letters, digits and hyphens"
        return 1
    fi
    manifest[target_setup]="${manifest[target_setup]:-false}"
    om::validate::bool "${manifest[target_setup]}" \
        || { om::registry::_invalid "$conf" "target_setup must be true or false"; return 1; }
    om::validate::relative_path "${manifest[entry]}" \
        || { om::registry::_invalid "$conf" "entry must be a relative path inside the module"; return 1; }
    [[ -f "${mod_dir}/${manifest[entry]}" && -r "${mod_dir}/${manifest[entry]}" ]] \
        || { om::registry::_invalid "$conf" "entry point not found: ${manifest[entry]}"; return 1; }

    OM_REGISTRY["${id}:id"]="$id"
    OM_REGISTRY["${id}:name"]="${manifest[name]}"
    OM_REGISTRY["${id}:version"]="${manifest[version]}"
    OM_REGISTRY["${id}:description"]="${manifest[description]}"
    OM_REGISTRY["${id}:entry"]="${mod_dir}/${manifest[entry]}"
    OM_REGISTRY["${id}:dir"]="$mod_dir"
    OM_REGISTRY["${id}:om_api"]="${manifest[om_api]}"
    OM_REGISTRY["${id}:min_om_version"]="${manifest[min_om_version]:-}"
    OM_REGISTRY["${id}:requires_root"]="${manifest[requires_root]}"
    OM_REGISTRY["${id}:requires_cmds"]="${manifest[requires_cmds]:-}"
    OM_REGISTRY["${id}:compatible_envs"]="${manifest[compatible_envs]:-any}"
    OM_REGISTRY["${id}:target_setup"]="${manifest[target_setup]}"
    OM_REGISTRY["${id}:target_setup_args"]="${manifest[target_setup_args]:-}"

    reason="$(om::registry::_check_compat "$id")"
    if [[ -n "$reason" ]]; then
        OM_REGISTRY["${id}:status"]="incompatible"
        OM_REGISTRY["${id}:reason"]="$reason"
        om::log::info "module ${id} ${manifest[version]} is incompatible: ${reason}"
    else
        OM_REGISTRY["${id}:status"]="available"
        OM_REGISTRY["${id}:reason"]=""
        om::log::debug "module ${id} ${manifest[version]} available at ${mod_dir}"
    fi
    OM_REGISTRY_IDS+=("$id")
    return 0
}

om::registry::discover() {
    local dir conf
    local -a paths=() manifests=()

    om::registry::reset
    IFS=: read -r -a paths <<<"$(om::config::get module_paths)"

    for dir in "${paths[@]}"; do
        [[ -n "$dir" ]] || continue
        if [[ ! -d "$dir" ]]; then
            om::log::debug "module path not found, skipped: ${dir}"
            continue
        fi
        manifests=()
        for conf in "$dir"/*/module.conf; do
            [[ -f "$conf" ]] && manifests+=("$conf")
        done
        for conf in "${manifests[@]}"; do
            om::registry::load_manifest "$conf" || true
        done
    done

    om::log::info "module discovery: ${#OM_REGISTRY_IDS[@]} valid, ${#OM_REGISTRY_INVALID[@]} invalid"
    return 0
}
