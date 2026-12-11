#!/usr/bin/env bash
# modules/omi/disks/probe.sh — read-only disk discovery and eligibility.
# Requires: Bash >= 4.4, OM shared layer, lsblk (util-linux),
#           modules/omi/config.sh.
#
# Disks are identified by a STABLE link (/dev/disk/by-id, or by-path as a
# fallback), never by kernel name or position. A disk is eligible as the
# installation target only when:
#   - it is a real disk (not zram, loop, optical, read-only)
#   - it is at least OMI_MIN_DISK_BYTES large
#   - it has a stable identifier
#   - nothing on it is in use: no mounted file system or active swap, no
#     open LUKS / LVM / RAID volume, and it is not the installation medium
# "In use" disks may still be chosen in simulation mode, clearly marked, so
# the whole flow can be explored on a running system; installation mode
# never accepts them (see omi::disks::usable).
#
# Test hooks: OMI_DEV_ROOT (prefix for /dev/disk/by-*), and a fake `lsblk`
# earlier in PATH.
#
# Public API:
#   omi::disks::probe                    refresh OMI_DISK_PATHS / OMI_DISKS
#   omi::disks::get <dev> <field>        path name size model serial tran
#        id children eligible reason in_use
#   omi::disks::find_by_id <stable_id>   prints the device path
#   omi::disks::usable <dev> <mode>      mode: install | simulate
#   omi::disks::human_size <bytes>
#   omi::disks::label <dev>              "Model  476.9 GiB  nvme"

[[ -n "${__OMI_DISKS_PROBE_LOADED:-}" ]] && return 0
__OMI_DISKS_PROBE_LOADED=1

declare -ga OMI_DISK_PATHS=()
declare -gA OMI_DISKS=()

readonly OMI_LSBLK_COLUMNS="NAME,PATH,PKNAME,TYPE,SIZE,RO,RM,TRAN,MODEL,SERIAL,FSTYPE,LABEL,MOUNTPOINT"

omi::disks::get() {
    printf '%s' "${OMI_DISKS["${1:-}:${2:-}"]:-}"
}

# 476.9 GiB style, binary units, one decimal.
omi::disks::human_size() {
    local -i bytes="${1:-0}" unit=0 scaled tenths
    local -a units=(B KiB MiB GiB TiB PiB)

    scaled=$bytes
    tenths=0
    while (( scaled >= 1024 && unit < ${#units[@]} - 1 )); do
        tenths=$(( (bytes * 10 / (1024 ** (unit + 1))) % 10 ))
        scaled=$(( scaled / 1024 ))
        unit+=1
    done
    if (( unit == 0 )); then
        printf '%d B' "$bytes"
    else
        printf '%d.%d %s' "$scaled" "$tenths" "${units[unit]}"
    fi
}

omi::disks::label() {
    local dev="$1" model
    model="$(omi::disks::get "$dev" model)"
    printf '%s  %s  %s' "${model:-Unknown disk}" \
        "$(omi::disks::human_size "$(omi::disks::get "$dev" size)")" \
        "$(omi::disks::get "$dev" tran)"
}

# lsblk -P escapes special characters as \xNN; decode the common ones.
omi::disks::_unescape() {
    local value="$1"
    value="${value//\\x20/ }"
    value="${value//\\x22/\"}"
    value="${value//\\x5c/\\}"
    printf '%s' "$value"
}

# omi::disks::_parse_line <line> <assoc_var> — KEY="value" pairs, no eval.
omi::disks::_parse_line() {
    local line="$1"
    local -n __pl_out="$2"
    local re='^([A-Z_:]+)="([^"]*)"[[:space:]]*(.*)$'

    __pl_out=()
    while [[ "$line" =~ $re ]]; do
        __pl_out["${BASH_REMATCH[1]}"]="$(omi::disks::_unescape "${BASH_REMATCH[2]}")"
        line="${BASH_REMATCH[3]}"
    done
    [[ -z "$line" ]]
}

# Best stable link for a device: preferred by-id prefixes, other by-id
# links, then by-path. Prints nothing when there is none.
omi::disks::_stable_id() {
    local dev="$1" link target best="" fallback="" by_path=""
    local root="${OMI_DEV_ROOT:-}" name

    for link in "${root}/dev/disk/by-id/"*; do
        [[ -L "$link" ]] || continue
        target="$(readlink -f -- "$link")" || continue
        [[ "$target" == "${root}${dev}" ]] || continue
        name="$(basename -- "$link")"
        [[ "$name" =~ -part[0-9]+$ ]] && continue
        case "$name" in
            wwn-* | nvme-eui.* | dm-* | md-* | lvm-*) [[ -z "$fallback" ]] && fallback="${link#"$root"}" ;;
            ata-* | nvme-* | scsi-* | usb-* | virtio-* | mmc-*) [[ -z "$best" ]] && best="${link#"$root"}" ;;
            *) [[ -z "$fallback" ]] && fallback="${link#"$root"}" ;;
        esac
    done
    for link in "${root}/dev/disk/by-path/"*; do
        [[ -L "$link" ]] || continue
        [[ "$(readlink -f -- "$link")" == "${root}${dev}" ]] || continue
        [[ "$link" =~ -part[0-9]*$ ]] && continue
        by_path="${link#"$root"}"
        break
    done
    printf '%s' "${best:-${fallback:-$by_path}}"
}

omi::disks::probe() {
    local line dev top parent name type
    local -A row=() parent_of=() type_of=() fstype_of=() mount_of=() size_of=()
    local -a devices=() disks=()

    OMI_DISK_PATHS=()
    OMI_DISKS=()

    if ! om::validate::command_exists lsblk; then
        om::log::error "disks: lsblk is not available"
        return 1
    fi

    while IFS= read -r line; do
        [[ -n "$line" ]] || continue
        if ! omi::disks::_parse_line "$line" row || [[ -z "${row[PATH]:-}" ]]; then
            om::log::warn "disks: unparsable lsblk line ignored"
            continue
        fi
        dev="${row[PATH]}"
        devices+=("$dev")
        type_of["$dev"]="${row[TYPE]:-}"
        fstype_of["$dev"]="${row[FSTYPE]:-}"
        mount_of["$dev"]="${row[MOUNTPOINT]:-}"
        size_of["$dev"]="${row[SIZE]:-0}"
        # PKNAME is a kernel name; parents are listed before their children.
        if [[ -n "${row[PKNAME]:-}" ]]; then
            for parent in "${devices[@]}"; do
                if [[ "$(basename -- "$parent")" == "${row[PKNAME]}" ]]; then
                    parent_of["$dev"]="$parent"
                    break
                fi
            done
        fi
        if [[ "${row[TYPE]:-}" == "disk" ]]; then
            disks+=("$dev")
            OMI_DISKS["${dev}:path"]="$dev"
            OMI_DISKS["${dev}:name"]="${row[NAME]:-}"
            OMI_DISKS["${dev}:size"]="${row[SIZE]:-0}"
            OMI_DISKS["${dev}:model"]="${row[MODEL]:-}"
            OMI_DISKS["${dev}:serial"]="${row[SERIAL]:-}"
            OMI_DISKS["${dev}:tran"]="${row[TRAN]:-}"
            OMI_DISKS["${dev}:ro"]="${row[RO]:-0}"
            OMI_DISKS["${dev}:children"]=""
            OMI_DISKS["${dev}:in_use"]=""
        fi
    done < <(lsblk -b -P -o "$OMI_LSBLK_COLUMNS" 2>/dev/null)

    # Walk every non-disk device up to its disk to describe and flag it.
    for dev in "${devices[@]}"; do
        top="$dev"
        while [[ -n "${parent_of[$top]:-}" ]]; do
            top="${parent_of[$top]}"
        done
        [[ -n "${OMI_DISKS["${top}:path"]:-}" ]] || continue

        if [[ "$dev" != "$top" ]]; then
            type="${type_of[$dev]}"
            name="$(basename -- "$dev") ${fstype_of[$dev]:-${type}} $(omi::disks::human_size "${size_of[$dev]}")"
            OMI_DISKS["${top}:children"]+="${OMI_DISKS["${top}:children"]:+, }${name}"
            case "$type" in
                crypt | lvm | raid* | md)
                    [[ -n "${OMI_DISKS["${top}:in_use"]}" ]] \
                        || OMI_DISKS["${top}:in_use"]="has an open ${type} volume"
                    ;;
            esac
            if [[ "${fstype_of[$dev]}" == "iso9660" ]]; then
                OMI_DISKS["${top}:in_use"]="is the installation medium"
            fi
        fi
        if [[ -n "${mount_of[$dev]}" ]]; then
            [[ "${OMI_DISKS["${top}:in_use"]}" == "is the installation medium" ]] \
                || OMI_DISKS["${top}:in_use"]="in use (${mount_of[$dev]} is mounted)"
        fi
    done

    for dev in "${disks[@]}"; do
        omi::disks::_classify "$dev"
        OMI_DISK_PATHS+=("$dev")
    done
    om::log::debug "disks: ${#OMI_DISK_PATHS[@]} disks found"
}

omi::disks::_classify() {
    local dev="$1" reason="" id

    id="$(omi::disks::_stable_id "$dev")"
    OMI_DISKS["${dev}:id"]="$id"

    if [[ "$(basename -- "$dev")" == zram* ]]; then
        reason="compressed RAM device"
    elif [[ "${OMI_DISKS["${dev}:ro"]}" == "1" ]]; then
        reason="read-only device"
    elif (( ${OMI_DISKS["${dev}:size"]:-0} < OMI_MIN_DISK_BYTES )); then
        reason="smaller than $(omi::disks::human_size "$OMI_MIN_DISK_BYTES")"
    elif [[ -z "$id" ]]; then
        reason="no stable identifier in /dev/disk/by-id or by-path"
    fi

    OMI_DISKS["${dev}:reason"]="$reason"
    if [[ -n "$reason" || -n "${OMI_DISKS["${dev}:in_use"]}" ]]; then
        OMI_DISKS["${dev}:eligible"]="false"
    else
        OMI_DISKS["${dev}:eligible"]="true"
    fi
}

omi::disks::find_by_id() {
    local dev
    for dev in "${OMI_DISK_PATHS[@]}"; do
        if [[ -n "$1" && "${OMI_DISKS["${dev}:id"]}" == "$1" ]]; then
            printf '%s' "$dev"
            return 0
        fi
    done
    return 1
}

# omi::disks::usable <dev> <install|simulate> — 0 when the disk may be the
# target in that mode; otherwise prints the reason and returns 1.
omi::disks::usable() {
    local dev="$1" mode="$2"
    local reason="${OMI_DISKS["${dev}:reason"]:-}" in_use="${OMI_DISKS["${dev}:in_use"]:-}"

    if [[ -z "${OMI_DISKS["${dev}:path"]:-}" ]]; then
        printf 'disk not found'
        return 1
    fi
    if [[ -n "$reason" ]]; then
        printf '%s' "$reason"
        return 1
    fi
    if [[ -n "$in_use" && "$mode" != "simulate" ]]; then
        printf '%s' "$in_use"
        return 1
    fi
    return 0
}
