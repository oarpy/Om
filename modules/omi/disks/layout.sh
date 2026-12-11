#!/usr/bin/env bash
# modules/omi/disks/layout.sh — the partition layout OMI applies (data only).
# Requires: Bash >= 4.4, modules/omi/disks/probe.sh, plan/model.sh.
#
# Phase 2 supports one layout: the WHOLE disk is erased and gets a GPT table.
#   1  EFI system partition  OMI_ESP_SIZE_MIB  FAT32  /boot
#   2  root                  rest of the disk  ext4 | btrfs  /
#      optionally inside a LUKS2 container
# Btrfs root uses the subvolumes in OMI_BTRFS_SUBVOLUMES.
#
# Partitions are addressed through the disk's stable link ("<id>-partN"),
# never through kernel names. This file only DESCRIBES the layout; the
# installation engine (phase 2.4) applies it with om::exec::run.
#
# Public API:
#   omi::layout::partition <stable_id> <number>   "<id>-part<number>"
#   omi::layout::describe <lines_var>             human-readable description

[[ -n "${__OMI_DISKS_LAYOUT_LOADED:-}" ]] && return 0
__OMI_DISKS_LAYOUT_LOADED=1

readonly OMI_ESP_SIZE_MIB=1024
# name:mountpoint
readonly -a OMI_BTRFS_SUBVOLUMES=(
    "@:/"
    "@home:/home"
    "@log:/var/log"
    "@pkg:/var/cache/pacman/pkg"
    "@snapshots:/.snapshots"
)

omi::layout::partition() {
    printf '%s-part%s' "$1" "$2"
}

omi::layout::describe() {
    local -n __ld_lines="$1"
    local id dev fs encrypt root_size entry subvolumes=""
    local -i size reserved

    __ld_lines=()
    id="$(omi::plan::get disk)"
    fs="$(omi::plan::get filesystem)"
    encrypt="$(omi::plan::get encrypt)"
    dev="$(omi::disks::find_by_id "$id")" || dev=""

    if [[ -z "$dev" ]]; then
        __ld_lines+=("No disk selected.")
        return 1
    fi

    size="$(omi::disks::get "$dev" size)"
    reserved=$(( (OMI_ESP_SIZE_MIB + 2) * 1024 * 1024 ))
    root_size="$(omi::disks::human_size "$(( size > reserved ? size - reserved : 0 ))")"

    __ld_lines+=("GPT partition table on $(omi::disks::label "$dev") - the whole disk is erased")
    __ld_lines+=("Partition 1: EFI system, $(omi::disks::human_size "$(( OMI_ESP_SIZE_MIB * 1024 * 1024 ))"), FAT32, mounted at /boot")
    if [[ "$encrypt" == "true" ]]; then
        __ld_lines+=("Partition 2: about ${root_size}, LUKS2 encrypted, ${fs} inside, mounted at /")
    else
        __ld_lines+=("Partition 2: about ${root_size}, ${fs}, mounted at /")
    fi
    if [[ "$fs" == "btrfs" ]]; then
        for entry in "${OMI_BTRFS_SUBVOLUMES[@]}"; do
            subvolumes+="${subvolumes:+, }${entry%%:*} (${entry#*:})"
        done
        __ld_lines+=("Btrfs subvolumes: ${subvolumes}")
    fi
    return 0
}
