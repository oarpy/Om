#!/usr/bin/env bash
# modules/omi/catalog.sh — the distributions and environment profiles OMI offers.
# Requires: Bash >= 4.4, OM shared layer.
#
# Each distribution lives in distros/<id>/distro.conf and each environment
# profile in environments/<id>/environment.conf. Both are data only, parsed
# with om::kv::parse. Invalid entries are skipped and recorded.
#
# distro.conf:      id name description available [unavailable_reason]
#                   environments bootloaders default_bootloader
#                   filesystems default_filesystem          (when available)
#                   [kernel]            kernel package / image name (default: linux)
#                   [pacstrap_keyring]  fresh (pacstrap -K) | host (copy the live
#                                       system's keyring; needed for third-party
#                                       repositories signed with an extra key)
# environment.conf: id name description order available [unavailable_reason]
#                   [services]  (comma list enabled on the installed system)
#                   [keyboard]  sway: also write the keyboard layout for Sway
#
# Public API:
#   omi::catalog::load <omi_dir>
#   omi::catalog::distro <id> <field>        omi::catalog::env <id> <field>
#   omi::catalog::distro_list <id> <field> <array_var>   comma list -> array
#   omi::catalog::distro_allows <id> <field> <value>
#   OMI_DISTRO_IDS, OMI_ENV_IDS, OMI_CATALOG_ERRORS

[[ -n "${__OMI_CATALOG_LOADED:-}" ]] && return 0
__OMI_CATALOG_LOADED=1

declare -ga OMI_DISTRO_IDS=()
declare -gA OMI_DISTROS=()
declare -ga OMI_ENV_IDS=()
declare -gA OMI_ENVS=()
declare -ga OMI_CATALOG_ERRORS=()

readonly OMI_BOOTLOADERS_SUPPORTED="systemd-boot grub"
readonly OMI_FILESYSTEMS_SUPPORTED="ext4 btrfs"

omi::catalog::distro() {
    printf '%s' "${OMI_DISTROS["${1:-}:${2:-}"]:-}"
}

omi::catalog::env() {
    printf '%s' "${OMI_ENVS["${1:-}:${2:-}"]:-}"
}

# omi::catalog::split <comma_list> <array_var>
omi::catalog::split() {
    local -n __cs_out="$2"
    local value="${1//,/ }"
    __cs_out=()
    read -r -a __cs_out <<<"$value"
}

omi::catalog::distro_list() {
    omi::catalog::split "$(omi::catalog::distro "$1" "$2")" "$3"
}

omi::catalog::distro_allows() {
    local item
    local -a items=()
    omi::catalog::distro_list "$1" "$2" items
    for item in "${items[@]}"; do
        [[ "$item" == "$3" ]] && return 0
    done
    return 1
}

omi::catalog::_error() {
    OMI_CATALOG_ERRORS+=("$1: $2")
    om::log::warn "catalog: $1: $2"
    return 1
}

omi::catalog::_load_env() {
    local conf="$1" id field
    local -A entry=()
    local error=""

    om::kv::parse "$conf" entry error || { omi::catalog::_error "$conf" "$error"; return 1; }
    for field in id name description order available; do
        [[ -n "${entry[$field]:-}" ]] || { omi::catalog::_error "$conf" "missing '${field}'"; return 1; }
    done
    id="${entry[id]}"
    om::validate::module_id "$id" || { omi::catalog::_error "$conf" "invalid id '${id}'"; return 1; }
    [[ "$id" == "$(basename -- "$(dirname -- "$conf")")" ]] \
        || { omi::catalog::_error "$conf" "id must match its directory"; return 1; }
    om::validate::positive_int "${entry[order]}" \
        || { omi::catalog::_error "$conf" "order must be a positive integer"; return 1; }
    om::validate::bool "${entry[available]}" \
        || { omi::catalog::_error "$conf" "available must be true or false"; return 1; }
    [[ -z "${entry[keyboard]:-}" || "${entry[keyboard]}" == "sway" ]] \
        || { omi::catalog::_error "$conf" "keyboard must be empty or sway"; return 1; }

    for field in id name description order available unavailable_reason services keyboard; do
        OMI_ENVS["${id}:${field}"]="${entry[$field]:-}"
    done
}

omi::catalog::_load_distro() {
    local conf="$1" id field item
    local -A entry=()
    local -a items=()
    local error=""

    om::kv::parse "$conf" entry error || { omi::catalog::_error "$conf" "$error"; return 1; }
    for field in id name description available; do
        [[ -n "${entry[$field]:-}" ]] || { omi::catalog::_error "$conf" "missing '${field}'"; return 1; }
    done
    id="${entry[id]}"
    om::validate::module_id "$id" || { omi::catalog::_error "$conf" "invalid id '${id}'"; return 1; }
    [[ "$id" == "$(basename -- "$(dirname -- "$conf")")" ]] \
        || { omi::catalog::_error "$conf" "id must match its directory"; return 1; }
    om::validate::bool "${entry[available]}" \
        || { omi::catalog::_error "$conf" "available must be true or false"; return 1; }

    if [[ "${entry[available]}" == "true" ]]; then
        omi::catalog::split "${entry[environments]:-}" items
        for item in "${items[@]}"; do
            [[ -n "$(omi::catalog::env "$item" id)" ]] \
                || { omi::catalog::_error "$conf" "unknown environment '${item}'"; return 1; }
        done
        omi::catalog::split "${entry[bootloaders]:-}" items
        (( ${#items[@]} > 0 )) || { omi::catalog::_error "$conf" "no bootloaders"; return 1; }
        for item in "${items[@]}"; do
            [[ " ${OMI_BOOTLOADERS_SUPPORTED} " == *" ${item} "* ]] \
                || { omi::catalog::_error "$conf" "unsupported bootloader '${item}'"; return 1; }
        done
        [[ " ${items[*]} " == *" ${entry[default_bootloader]:-} "* ]] \
            || { omi::catalog::_error "$conf" "default_bootloader must be one of the bootloaders"; return 1; }

        omi::catalog::split "${entry[filesystems]:-}" items
        (( ${#items[@]} > 0 )) || { omi::catalog::_error "$conf" "no filesystems"; return 1; }
        for item in "${items[@]}"; do
            [[ " ${OMI_FILESYSTEMS_SUPPORTED} " == *" ${item} "* ]] \
                || { omi::catalog::_error "$conf" "unsupported filesystem '${item}'"; return 1; }
        done
        [[ " ${items[*]} " == *" ${entry[default_filesystem]:-} "* ]] \
            || { omi::catalog::_error "$conf" "default_filesystem must be one of the filesystems"; return 1; }

        entry[kernel]="${entry[kernel]:-linux}"
        [[ "${entry[kernel]}" =~ ^[a-z0-9][a-z0-9._+-]*$ ]] \
            || { omi::catalog::_error "$conf" "invalid kernel '${entry[kernel]}'"; return 1; }
        entry[pacstrap_keyring]="${entry[pacstrap_keyring]:-fresh}"
        [[ "${entry[pacstrap_keyring]}" == "fresh" || "${entry[pacstrap_keyring]}" == "host" ]] \
            || { omi::catalog::_error "$conf" "pacstrap_keyring must be fresh or host"; return 1; }
    fi

    for field in id name description available unavailable_reason environments bootloaders \
        default_bootloader filesystems default_filesystem kernel pacstrap_keyring; do
        OMI_DISTROS["${id}:${field}"]="${entry[$field]:-}"
    done
    OMI_DISTRO_IDS+=("$id")
}

omi::catalog::load() {
    local omi_dir="$1" conf line
    local -a ordered=()

    OMI_DISTRO_IDS=()
    OMI_DISTROS=()
    OMI_ENV_IDS=()
    OMI_ENVS=()
    OMI_CATALOG_ERRORS=()

    for conf in "${omi_dir}"/environments/*/environment.conf; do
        [[ -f "$conf" ]] || continue
        omi::catalog::_load_env "$conf" || true
    done
    mapfile -t ordered < <(
        for line in "${!OMI_ENVS[@]}"; do
            [[ "$line" == *":id" ]] || continue
            printf '%s %s\n' "${OMI_ENVS["${line%:id}:order"]}" "${line%:id}"
        done | sort -n -k1,1 -k2,2
    )
    for line in "${ordered[@]}"; do
        OMI_ENV_IDS+=("${line#* }")
    done

    for conf in "${omi_dir}"/distros/*/distro.conf; do
        [[ -f "$conf" ]] || continue
        omi::catalog::_load_distro "$conf" || true
    done

    om::log::debug "catalog: ${#OMI_DISTRO_IDS[@]} distros, ${#OMI_ENV_IDS[@]} environments, ${#OMI_CATALOG_ERRORS[@]} errors"
}

# Prints the first available distribution, if any.
omi::catalog::default_distro() {
    local id
    for id in "${OMI_DISTRO_IDS[@]}"; do
        if [[ "$(omi::catalog::distro "$id" available)" == "true" ]]; then
            printf '%s' "$id"
            return 0
        fi
    done
    return 1
}
