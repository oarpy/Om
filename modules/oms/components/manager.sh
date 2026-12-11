#!/usr/bin/env bash
# modules/oms/components/manager.sh — inspect and apply components.
# Requires: Bash >= 4.4, OM shared layer, modules/oms/config.sh,
#           modules/oms/components/registry.sh.
#
# The state of a component is always computed from the system (installed
# packages, deployed files), never from a record that could go stale. Applying
# is idempotent: it installs only missing packages (pacman --needed) and
# deploys only files that differ, backing up what it replaces.
#
# Public API:
#   oms::component::inspect <id>
#       Fills OMS_INSPECT_* (see below) and OMS_INSPECT_STATE:
#       applied | partial | absent
#   oms::component::apply <id> <with_optional:0|1>
#       Returns 0 on success; fills OMS_APPLY_LOG (lines) and OMS_APPLY_BACKUPS
#       (backup directory, empty when nothing was replaced).

# The OMS_INSPECT_* and OMS_APPLY_* results are read by the TUI files, and
# "~/.config/..." in messages is display text, not a path to expand.
# shellcheck disable=SC2034,SC2088

[[ -n "${__OMS_MANAGER_LOADED:-}" ]] && return 0
__OMS_MANAGER_LOADED=1

declare -ga OMS_INSPECT_REQUIRED=() OMS_INSPECT_REQUIRED_MISSING=()
declare -ga OMS_INSPECT_OPTIONAL=() OMS_INSPECT_OPTIONAL_MISSING=()
declare -ga OMS_INSPECT_FILES=() OMS_INSPECT_FILES_CREATE=() OMS_INSPECT_FILES_UPDATE=()
OMS_INSPECT_STATE=""
declare -ga OMS_APPLY_LOG=()
OMS_APPLY_BACKUPS=""

# oms::component::_files <id> <array_var> — config files, relative paths.
oms::component::_files() {
    local dir file
    local -n __cf_out="$2"

    __cf_out=()
    dir="$(oms::registry::get "$1" dir)/config"
    [[ -d "$dir" ]] || return 0
    while IFS= read -r file; do
        file="${file#./}"
        if ! om::validate::relative_path "$file"; then
            om::log::error "components: unsafe config path '${file}' in $1"
            return 1
        fi
        __cf_out+=("$file")
    done < <(cd -- "$dir" && find . -type f | LC_ALL=C sort)
}

oms::component::inspect() {
    local id="$1" dir file source dest
    local -i present_required applied_files

    dir="$(oms::registry::get "$id" dir)"
    OMS_INSPECT_REQUIRED=() OMS_INSPECT_REQUIRED_MISSING=()
    OMS_INSPECT_OPTIONAL=() OMS_INSPECT_OPTIONAL_MISSING=()
    OMS_INSPECT_FILES=() OMS_INSPECT_FILES_CREATE=() OMS_INSPECT_FILES_UPDATE=()
    OMS_INSPECT_STATE=""

    if [[ -z "$dir" ]]; then
        om::log::error "components: unknown component '${id}'"
        return 1
    fi

    om::pkg::read_list "${dir}/packages/required.list" OMS_INSPECT_REQUIRED || return 1
    om::pkg::read_list "${dir}/packages/optional.list" OMS_INSPECT_OPTIONAL || return 1
    om::pkg::missing OMS_INSPECT_REQUIRED_MISSING "${OMS_INSPECT_REQUIRED[@]}"
    om::pkg::missing OMS_INSPECT_OPTIONAL_MISSING "${OMS_INSPECT_OPTIONAL[@]}"

    oms::component::_files "$id" OMS_INSPECT_FILES || return 1
    for file in "${OMS_INSPECT_FILES[@]}"; do
        source="${dir}/config/${file}"
        dest="$(oms::config::config_home)/${file}"
        if [[ ! -e "$dest" ]]; then
            OMS_INSPECT_FILES_CREATE+=("$file")
        elif ! om::fs::same "$source" "$dest"; then
            OMS_INSPECT_FILES_UPDATE+=("$file")
        fi
    done

    present_required=$(( ${#OMS_INSPECT_REQUIRED[@]} - ${#OMS_INSPECT_REQUIRED_MISSING[@]} ))
    applied_files=$(( ${#OMS_INSPECT_FILES[@]} - ${#OMS_INSPECT_FILES_CREATE[@]} - ${#OMS_INSPECT_FILES_UPDATE[@]} ))
    if (( ${#OMS_INSPECT_REQUIRED_MISSING[@]} == 0 && applied_files == ${#OMS_INSPECT_FILES[@]} )); then
        OMS_INSPECT_STATE="applied"
    elif (( present_required == 0 && applied_files == 0 )); then
        OMS_INSPECT_STATE="absent"
    else
        OMS_INSPECT_STATE="partial"
    fi
    return 0
}

oms::component::apply() {
    local id="$1" with_optional="${2:-0}" dir file result stamp backup_root
    local -a packages=()

    OMS_APPLY_LOG=()
    OMS_APPLY_BACKUPS=""
    oms::component::inspect "$id" || return 1
    if [[ "$(oms::registry::get "$id" available)" != "true" ]]; then
        om::log::error "components: ${id} is not available"
        return 1
    fi
    dir="$(oms::registry::get "$id" dir)"

    packages=("${OMS_INSPECT_REQUIRED_MISSING[@]}")
    [[ "$with_optional" == "1" ]] && packages+=("${OMS_INSPECT_OPTIONAL_MISSING[@]}")
    if (( ${#packages[@]} > 0 )); then
        om::log::info "components: ${id}: installing ${packages[*]}"
        if ! om::pkg::install "${packages[@]}"; then
            OMS_APPLY_LOG+=("Package installation failed or was cancelled.")
            return 1
        fi
        OMS_APPLY_LOG+=("Packages installed: ${packages[*]}")
    else
        OMS_APPLY_LOG+=("Packages: nothing to install")
    fi

    printf -v stamp '%(%Y%m%d-%H%M%S)T' -1
    backup_root="$(oms::config::backups_dir)/${stamp}"
    for file in "${OMS_INSPECT_FILES_CREATE[@]}" "${OMS_INSPECT_FILES_UPDATE[@]}"; do
        result="$(om::fs::deploy "${dir}/config/${file}" "$(oms::config::config_home)/${file}" "$backup_root" 2>/dev/null)" || {
            OMS_APPLY_LOG+=("Failed to write ~/.config/${file}")
            om::log::error "components: ${id}: cannot deploy ${file}"
            return 1
        }
        OMS_APPLY_LOG+=("~/.config/${file}: ${result}")
        [[ "$result" == "updated" ]] && OMS_APPLY_BACKUPS="$backup_root"
    done
    if (( ${#OMS_INSPECT_FILES[@]} == 0 )); then
        OMS_APPLY_LOG+=("Configuration: this component ships no files")
    elif (( ${#OMS_INSPECT_FILES_CREATE[@]} + ${#OMS_INSPECT_FILES_UPDATE[@]} == 0 )); then
        OMS_APPLY_LOG+=("Configuration: already up to date")
    fi

    om::log::info "components: ${id} applied"
    return 0
}
