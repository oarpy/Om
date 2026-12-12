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
# requires (see `requires` in registry.sh): their package lists, sources and
# files are merged, requirements first. Order of an apply: packages, pinned
# sources (sources.sh), configuration files.
#
# Files come from "file providers": functions that map a component's files
# to absolute destinations with oms::component::add_file. The built-in one
# maps <component>/config/ to ~/.config/; other subsystems register theirs
# in OMS_FILE_PROVIDERS (for example ai/assets.sh).
#
# Public API:
#   oms::component::add_file <source> <dest> <component_id>   for providers
#   oms::component::closure <id> <array_var>   required components, then <id>
#   oms::component::notes <id> <array_var>     lines of the component's notes.txt
#   oms::component::inspect <id>
#       Fills OMS_INSPECT_* (see below) and OMS_INSPECT_STATE:
#       applied | partial | absent
#   oms::component::apply <id> <with_optional:0|1>
#       Afterwards connects the Oms shell to the compositors and sets the
#       session to start at login (components/session.sh).
#       Returns 0 on success; fills OMS_APPLY_LOG (lines) and OMS_APPLY_BACKUPS
#       (backup directory, empty when nothing was replaced).

# The OMS_INSPECT_* and OMS_APPLY_* results are read by the TUI files, and
# "~/.config/..." in messages is display text, not a path to expand.
# shellcheck disable=SC2034,SC2088

[[ -n "${__OMS_MANAGER_LOADED:-}" ]] && return 0
__OMS_MANAGER_LOADED=1

declare -ga OMS_INSPECT_REQUIRED=() OMS_INSPECT_REQUIRED_MISSING=()
declare -ga OMS_INSPECT_OPTIONAL=() OMS_INSPECT_OPTIONAL_MISSING=()
# AUR packages (packages/aur.list) and which of them are missing; see setup/aur.sh.
declare -ga OMS_INSPECT_AUR=() OMS_INSPECT_AUR_MISSING=()
# Missing required packages that the sync databases do not offer.
declare -ga OMS_INSPECT_UNAVAILABLE=()
# Absolute destination paths.
declare -ga OMS_INSPECT_FILES=() OMS_INSPECT_FILES_CREATE=() OMS_INSPECT_FILES_UPDATE=()
# Destination path -> source file.
declare -gA OMS_INSPECT_SOURCES=()
# Functions called as `<provider> <component_id>` for every inspected
# component; they add files with oms::component::add_file.
declare -ga OMS_FILE_PROVIDERS=(oms::component::_config_files oms::component::_tree_files)
# Above this many files, lists are summarized instead of printed in full.
readonly OMS_FILE_LIST_LIMIT=12
# Pinned sources (keys of OMS_SRC) that are not in place yet, and problems
# that make the component impossible to apply here.
declare -ga OMS_INSPECT_FETCH_PENDING=() OMS_INSPECT_BLOCKERS=()
OMS_INSPECT_STATE=""
declare -ga OMS_APPLY_LOG=()
OMS_APPLY_BACKUPS=""
# The stage of an apply that is running, or the one that failed. With
# OMS_SHOW_STAGES=1 each stage is announced on the terminal (the setup wizard).
OMS_APPLY_STAGE=""

oms::component::_stage() {
    OMS_APPLY_STAGE="$1"
    if [[ "${OMS_SHOW_STAGES:-0}" == "1" ]]; then
        printf '\n==> %s\n' "$1"
    fi
}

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

oms::component::add_file() {
    local source="$1" dest="$2" id="$3"

    if [[ "$dest" != /* || "/${dest}/" == *"/../"* ]]; then
        om::log::error "components: unsafe destination '${dest}' in ${id}"
        return 1
    fi
    if [[ -n "${OMS_INSPECT_SOURCES[$dest]:-}" ]]; then
        om::log::warn "components: ${id} overrides ${dest} from a required component"
    else
        OMS_INSPECT_FILES+=("$dest")
    fi
    OMS_INSPECT_SOURCES["$dest"]="$source"
}

# oms::component::add_tree <source_dir> <dest_dir> <component_id> [exclude...]
#   Maps every file under source_dir to the same relative path in dest_dir.
#   Each exclude is a path relative to source_dir (a file or a directory).
oms::component::add_tree() {
    local source_dir="$1" dest_dir="$2" id="$3" file skip excluded
    shift 3

    [[ -d "$source_dir" ]] || return 0
    while IFS= read -r file; do
        file="${file#./}"
        skip=0
        for excluded in "$@"; do
            if [[ -n "$excluded" && ( "$file" == "$excluded" || "$file" == "${excluded}/"* ) ]]; then
                skip=1
                break
            fi
        done
        (( skip )) && continue
        if ! om::validate::tree_path "$file"; then
            om::log::error "components: unsafe file path '${file}' in ${id}"
            return 1
        fi
        oms::component::add_file "${source_dir}/${file}" "${dest_dir}/${file}" "$id" || return 1
    done < <(cd -- "$source_dir" && find . -type f | LC_ALL=C sort)
}

# Built-in provider: <component>/config/ goes to ~/.config/.
oms::component::_config_files() {
    oms::component::add_tree "$(oms::registry::get "$1" dir)/config" "$(oms::config::config_home)" "$1"
}

# Built-in provider: <component>/trees/<name>.conf installs a directory of
# the OMS module somewhere else, file by file:
#   source=<path relative to the OMS module>   root=bin|fonts|src
#   dest=<relative path under the root>         exclude=<path>[,<path>]
oms::component::_tree_files() {
    local id="$1" conf root error=""
    local -A entry=()
    local -a excludes=()

    for conf in "$(oms::registry::get "$id" dir)"/trees/*.conf; do
        [[ -f "$conf" ]] || continue
        entry=()
        if ! om::kv::parse "$conf" entry error; then
            OMS_INSPECT_BLOCKERS+=("$(basename -- "$conf"): invalid manifest: ${error}")
            continue
        fi
        root="$(oms::config::root "${entry[root]:-}")" || root=""
        if [[ -z "$root" ]] || ! om::validate::relative_path "${entry[source]:-}" \
            || ! om::validate::relative_path "${entry[dest]:-}" || [[ ! -d "${OMS_DIR}/${entry[source]}" ]]; then
            OMS_INSPECT_BLOCKERS+=("$(basename -- "$conf"): invalid source, root or dest")
            continue
        fi
        IFS=',' read -r -a excludes <<<"${entry[exclude]:-}"
        oms::component::add_tree "${OMS_DIR}/${entry[source]}" "${root}/${entry[dest]}" "$id" "${excludes[@]}" || return 1
    done
}

oms::component::inspect() {
    local id="$1" member dir file package key provider
    local -a members=() list=()
    local -i present_required applied_files applied_sources

    OMS_INSPECT_REQUIRED=() OMS_INSPECT_REQUIRED_MISSING=()
    OMS_INSPECT_OPTIONAL=() OMS_INSPECT_OPTIONAL_MISSING=()
    OMS_INSPECT_AUR=() OMS_INSPECT_AUR_MISSING=()
    OMS_INSPECT_SERVICES=() OMS_INSPECT_LOGIN_MANAGER=""
    OMS_INSPECT_SYSTEM=() OMS_INSPECT_SYSTEM_PENDING=() OMS_INSPECT_SYSTEM_SRC=()
    OMS_INSPECT_UNAVAILABLE=()
    OMS_INSPECT_FILES=() OMS_INSPECT_FILES_CREATE=() OMS_INSPECT_FILES_UPDATE=()
    OMS_INSPECT_SOURCES=()
    OMS_INSPECT_FETCH_PENDING=() OMS_INSPECT_BLOCKERS=()
    OMS_INSPECT_STATE=""
    oms::sources::reset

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
        list=()
        om::pkg::read_list "${dir}/packages/aur.list" list || return 1
        oms::component::_merge OMS_INSPECT_AUR "${list[@]}"
        list=()
        om::pkg::read_list "${dir}/services.list" list || return 1
        oms::component::_merge OMS_INSPECT_SERVICES "${list[@]}"
        [[ -z "$(oms::registry::get "$member" login_manager)" ]] \
            || OMS_INSPECT_LOGIN_MANAGER="$(oms::registry::get "$member" login_manager)"
        oms::system::collect "$member" || return 1
        for provider in "${OMS_FILE_PROVIDERS[@]}"; do
            "$provider" "$member" || return 1
        done
        oms::sources::collect "$member"
    done

    for key in "${OMS_SRC_KEYS[@]}"; do
        if [[ -n "$(oms::sources::get "$key" error)" ]]; then
            OMS_INSPECT_BLOCKERS+=("$(oms::sources::get "$key" name): $(oms::sources::get "$key" error)")
            OMS_INSPECT_FETCH_PENDING+=("$key")
        elif ! oms::sources::is_applied "$key"; then
            OMS_INSPECT_FETCH_PENDING+=("$key")
        fi
    done

    om::pkg::missing OMS_INSPECT_REQUIRED_MISSING "${OMS_INSPECT_REQUIRED[@]}"
    om::pkg::missing OMS_INSPECT_OPTIONAL_MISSING "${OMS_INSPECT_OPTIONAL[@]}"
    om::pkg::missing OMS_INSPECT_AUR_MISSING "${OMS_INSPECT_AUR[@]}"
    oms::system::pending
    for package in "${OMS_INSPECT_REQUIRED_MISSING[@]}"; do
        om::pkg::available "$package" || OMS_INSPECT_UNAVAILABLE+=("$package")
    done

    for file in "${OMS_INSPECT_FILES[@]}"; do
        if [[ ! -e "$file" ]]; then
            OMS_INSPECT_FILES_CREATE+=("$file")
        elif ! om::fs::same "${OMS_INSPECT_SOURCES[$file]}" "$file"; then
            OMS_INSPECT_FILES_UPDATE+=("$file")
        fi
    done

    present_required=$(( ${#OMS_INSPECT_REQUIRED[@]} - ${#OMS_INSPECT_REQUIRED_MISSING[@]} ))
    applied_files=$(( ${#OMS_INSPECT_FILES[@]} - ${#OMS_INSPECT_FILES_CREATE[@]} - ${#OMS_INSPECT_FILES_UPDATE[@]} ))
    applied_sources=$(( ${#OMS_SRC_KEYS[@]} - ${#OMS_INSPECT_FETCH_PENDING[@]} ))
    if (( ${#OMS_INSPECT_REQUIRED_MISSING[@]} == 0 && applied_files == ${#OMS_INSPECT_FILES[@]} \
        && ${#OMS_INSPECT_FETCH_PENDING[@]} == 0 && ${#OMS_INSPECT_AUR_MISSING[@]} == 0 \
        && ${#OMS_INSPECT_SYSTEM_PENDING[@]} == 0 )); then
        OMS_INSPECT_STATE="applied"
    elif (( present_required == 0 && applied_files == 0 && applied_sources == 0 \
        && ${#OMS_INSPECT_AUR_MISSING[@]} == ${#OMS_INSPECT_AUR[@]} )); then
        OMS_INSPECT_STATE="absent"
    else
        OMS_INSPECT_STATE="partial"
    fi
    return 0
}

oms::component::apply() {
    local id="$1" with_optional="${2:-0}" file result stamp backup_root package key
    local -a packages=() skipped=() pending=()
    local -i created=0 updated=0 many=0

    OMS_APPLY_LOG=()
    OMS_APPLY_BACKUPS=""
    oms::component::_stage "checks"
    oms::component::inspect "$id" || return 1
    if [[ "$(oms::registry::get "$id" available)" != "true" ]]; then
        om::log::error "components: ${id} is not available"
        OMS_APPLY_LOG+=("Not available: $(oms::registry::get "$id" unavailable_reason)")
        return 1
    fi
    if (( ${#OMS_INSPECT_BLOCKERS[@]} > 0 )); then
        om::log::error "components: ${id}: ${OMS_INSPECT_BLOCKERS[*]}"
        OMS_APPLY_LOG+=("Cannot be applied on this system:" "${OMS_INSPECT_BLOCKERS[@]}")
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
    oms::component::_stage "packages"
    if (( ${#packages[@]} > 0 )); then
        om::log::info "components: ${id}: installing ${packages[*]}"
        if ! om::pkg::install "${packages[@]}"; then
            OMS_APPLY_LOG+=("Package installation failed or was cancelled.")
            return 1
        fi
        if om::exec::is_dry_run; then
            OMS_APPLY_LOG+=("Packages that would be installed: ${packages[*]}")
        else
            OMS_APPLY_LOG+=("Packages installed: ${packages[*]}")
        fi
    else
        OMS_APPLY_LOG+=("Packages: nothing to install")
    fi
    (( ${#skipped[@]} == 0 )) \
        || OMS_APPLY_LOG+=("Optional packages skipped (not in your repositories): ${skipped[*]}")
    oms::component::_stage "AUR packages"
    oms::aur::stage || return 1

    oms::component::_stage "downloads and builds"
    # inspect's results are reused below; keep the list before sources run.
    pending=("${OMS_INSPECT_FETCH_PENDING[@]}")
    for key in "${pending[@]}"; do
        om::log::info "components: ${id}: fetching $(oms::sources::get "$key" label)"
        if ! oms::sources::apply "$key"; then
            OMS_APPLY_LOG+=("Failed: $(oms::sources::get "$key" label) (download or verification); see the log")
            return 1
        fi
        if om::exec::is_dry_run; then
            OMS_APPLY_LOG+=("Would fetch and verify: $(oms::sources::get "$key" label) -> $(oms::sources::get "$key" dest)")
        else
            OMS_APPLY_LOG+=("Verified and installed: $(oms::sources::get "$key" label) -> $(oms::sources::get "$key" dest)")
        fi
    done

    oms::component::_stage "files"
    printf -v stamp '%(%Y%m%d-%H%M%S)T' -1
    backup_root="$(oms::config::backups_dir)/${stamp}"
    (( ${#OMS_INSPECT_FILES_CREATE[@]} + ${#OMS_INSPECT_FILES_UPDATE[@]} > OMS_FILE_LIST_LIMIT )) && many=1
    for file in "${OMS_INSPECT_FILES_CREATE[@]}" "${OMS_INSPECT_FILES_UPDATE[@]}"; do
        result="$(om::fs::deploy "${OMS_INSPECT_SOURCES[$file]}" "$file" "$backup_root" 2>/dev/null)" || {
            OMS_APPLY_LOG+=("Failed to write $(oms::config::display_path "$file")")
            om::log::error "components: ${id}: cannot deploy ${file}"
            return 1
        }
        case "$result" in
            created) created+=1 ;;
            updated)
                updated+=1
                OMS_APPLY_BACKUPS="$backup_root"
                ;;
        esac
        (( many )) || OMS_APPLY_LOG+=("$(oms::config::display_path "$file"): ${result}")
    done
    (( many )) && OMS_APPLY_LOG+=("Files: ${created} created, ${updated} replaced")
    if (( ${#OMS_INSPECT_FILES[@]} == 0 )); then
        OMS_APPLY_LOG+=("Configuration: this component ships no files")
    elif (( ${#OMS_INSPECT_FILES_CREATE[@]} + ${#OMS_INSPECT_FILES_UPDATE[@]} == 0 )); then
        OMS_APPLY_LOG+=("Configuration: already up to date")
    fi

    oms::component::_stage "system files"
    oms::system::stage "$backup_root" || return 1
    oms::component::_stage "services"
    oms::services::stage || return 1
    oms::component::_stage "connections"
    oms::session::after_apply "$id"
    OMS_APPLY_STAGE=""

    om::log::info "components: ${id} applied"
    return 0
}
