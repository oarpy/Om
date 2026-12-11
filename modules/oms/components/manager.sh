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
# A component is inspected and applied together with the components it
# requires (see `requires` in registry.sh): their package lists and files
# are merged, requirements first.
#
# Public API:
#   oms::component::closure <id> <array_var>   required components, then <id>
#   oms::component::notes <id> <array_var>     lines of the component's notes.txt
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
# Missing required packages that the sync databases do not offer.
declare -ga OMS_INSPECT_UNAVAILABLE=()
declare -ga OMS_INSPECT_FILES=() OMS_INSPECT_FILES_CREATE=() OMS_INSPECT_FILES_UPDATE=()
# Relative config path -> source file.
declare -gA OMS_INSPECT_SOURCES=()
OMS_INSPECT_STATE=""
declare -ga OMS_APPLY_LOG=()
OMS_APPLY_BACKUPS=""

# Depth-first: requirements before the component, each once (cycle-safe).
oms::component::closure() {
    local -n __cc_out="$2"
    local -A __cc_seen=()
    __cc_out=()
    oms::component::_visit "$1"
}

oms::component::_visit() {
    local id="$1" required
    local -a names=()

    [[ -z "${__cc_seen[$id]:-}" ]] || return 0
    __cc_seen["$id"]=1
    IFS=', ' read -r -a names <<<"$(oms::registry::get "$id" requires)"
    for required in "${names[@]}"; do
        if [[ -n "$required" ]] && oms::registry::has "$required"; then
            oms::component::_visit "$required"
        fi
    done
    __cc_out+=("$id")
}

oms::component::notes() {
    local file line
    local -n __cn_out="$2"

    __cn_out=()
    file="$(oms::registry::get "$1" dir)/notes.txt"
    [[ -r "$file" ]] || return 0
    while IFS= read -r line || [[ -n "$line" ]]; do
        __cn_out+=("$line")
    done <"$file"
}

# Appends values to the named array, skipping ones it already holds.
oms::component::_merge() {
    local -n __mg_out="$1"
    shift
    local value existing found

    for value in "$@"; do
        found=0
        for existing in "${__mg_out[@]}"; do
            if [[ "$existing" == "$value" ]]; then
                found=1
                break
            fi
        done
        (( found )) || __mg_out+=("$value")
    done
}

# oms::component::_collect_files <id> — adds the component's config files.
oms::component::_collect_files() {
    local id="$1" dir file

    dir="$(oms::registry::get "$id" dir)/config"
    [[ -d "$dir" ]] || return 0
    while IFS= read -r file; do
        file="${file#./}"
        if ! om::validate::relative_path "$file"; then
            om::log::error "components: unsafe config path '${file}' in ${id}"
            return 1
        fi
        if [[ -n "${OMS_INSPECT_SOURCES[$file]:-}" ]]; then
            om::log::warn "components: ${id} overrides ${file} from a required component"
        else
            OMS_INSPECT_FILES+=("$file")
        fi
        OMS_INSPECT_SOURCES["$file"]="${dir}/${file}"
    done < <(cd -- "$dir" && find . -type f | LC_ALL=C sort)
}

oms::component::inspect() {
    local id="$1" member dir file dest package
    local -a members=() list=()
    local -i present_required applied_files

    OMS_INSPECT_REQUIRED=() OMS_INSPECT_REQUIRED_MISSING=()
    OMS_INSPECT_OPTIONAL=() OMS_INSPECT_OPTIONAL_MISSING=()
    OMS_INSPECT_UNAVAILABLE=()
    OMS_INSPECT_FILES=() OMS_INSPECT_FILES_CREATE=() OMS_INSPECT_FILES_UPDATE=()
    OMS_INSPECT_SOURCES=()
    OMS_INSPECT_STATE=""

    if ! oms::registry::has "$id"; then
        om::log::error "components: unknown component '${id}'"
        return 1
    fi

    oms::component::closure "$id" members
    for member in "${members[@]}"; do
        dir="$(oms::registry::get "$member" dir)"
        list=()
        om::pkg::read_list "${dir}/packages/required.list" list || return 1
        oms::component::_merge OMS_INSPECT_REQUIRED "${list[@]}"
        list=()
        om::pkg::read_list "${dir}/packages/optional.list" list || return 1
        oms::component::_merge OMS_INSPECT_OPTIONAL "${list[@]}"
        oms::component::_collect_files "$member" || return 1
    done

    om::pkg::missing OMS_INSPECT_REQUIRED_MISSING "${OMS_INSPECT_REQUIRED[@]}"
    om::pkg::missing OMS_INSPECT_OPTIONAL_MISSING "${OMS_INSPECT_OPTIONAL[@]}"
    for package in "${OMS_INSPECT_REQUIRED_MISSING[@]}"; do
        om::pkg::available "$package" || OMS_INSPECT_UNAVAILABLE+=("$package")
    done

    for file in "${OMS_INSPECT_FILES[@]}"; do
        dest="$(oms::config::config_home)/${file}"
        if [[ ! -e "$dest" ]]; then
            OMS_INSPECT_FILES_CREATE+=("$file")
        elif ! om::fs::same "${OMS_INSPECT_SOURCES[$file]}" "$dest"; then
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
    local id="$1" with_optional="${2:-0}" file result stamp backup_root package
    local -a packages=() skipped=()

    OMS_APPLY_LOG=()
    OMS_APPLY_BACKUPS=""
    oms::component::inspect "$id" || return 1
    if [[ "$(oms::registry::get "$id" available)" != "true" ]]; then
        om::log::error "components: ${id} is not available"
        OMS_APPLY_LOG+=("Not available: $(oms::registry::get "$id" unavailable_reason)")
        return 1
    fi
    if (( ${#OMS_INSPECT_UNAVAILABLE[@]} > 0 )); then
        om::log::error "components: ${id}: packages not in the repositories: ${OMS_INSPECT_UNAVAILABLE[*]}"
        OMS_APPLY_LOG+=("Your repositories do not offer: ${OMS_INSPECT_UNAVAILABLE[*]}"
            "Update the system (sudo pacman -Syu) and try again; a mirror may also lag behind.")
        return 1
    fi

    packages=("${OMS_INSPECT_REQUIRED_MISSING[@]}")
    if [[ "$with_optional" == "1" ]]; then
        for package in "${OMS_INSPECT_OPTIONAL_MISSING[@]}"; do
            if om::pkg::available "$package"; then
                packages+=("$package")
            else
                skipped+=("$package")
            fi
        done
    fi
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
    (( ${#skipped[@]} == 0 )) \
        || OMS_APPLY_LOG+=("Optional packages skipped (not in your repositories): ${skipped[*]}")

    printf -v stamp '%(%Y%m%d-%H%M%S)T' -1
    backup_root="$(oms::config::backups_dir)/${stamp}"
    for file in "${OMS_INSPECT_FILES_CREATE[@]}" "${OMS_INSPECT_FILES_UPDATE[@]}"; do
        result="$(om::fs::deploy "${OMS_INSPECT_SOURCES[$file]}" "$(oms::config::config_home)/${file}" "$backup_root" 2>/dev/null)" || {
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
