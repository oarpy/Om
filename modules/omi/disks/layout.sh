#!/usr/bin/env bash
# modules/omi/disks/layout.sh — the partition layout OMI applies (data only).
# Requires: Bash >= 4.4, modules/omi/disks/probe.sh, plan/model.sh.
#
# The WHOLE system disk is erased and gets a GPT table:
#   1  EFI system partition  OMI_ESP_SIZE_MIB  FAT32  /boot
#   2  root                  rest of the disk  ext4 | btrfs  /
#      optionally inside a LUKS2 container
# Btrfs root uses the subvolumes in OMI_BTRFS_SUBVOLUMES.
#
# Optionally /home lives on a SECOND disk (plan field home_disk), also erased
# completely, with a single partition:
#   1  home                  the whole disk    same file system as root  /home
#      optionally inside a LUKS2 container, unlocked at boot with a key file
#      kept on the encrypted root (see installation/system.sh)
# In that case the btrfs root has no @home subvolume.
#
# Partitions are addressed through the disk's stable link ("<id>-partN"),
# never through kernel names. This file only DESCRIBES the layout; the
# installation engine (phase 2.4) applies it with om::exec::run.
#
# Public API:
#   omi::layout::partition <stable_id> <number>   "<id>-part<number>"
#   omi::layout::btrfs_subvolumes <array_var>     "name:mountpoint" entries of root
#   omi::layout::describe <lines_var>             human-readable description
#   omi::layout::describe_home <lines_var>        same, for the /home disk (1 if none)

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

# The btrfs subvolumes of the root file system. @home is left out when /home
# has its own disk.
omi::layout::btrfs_subvolumes() {
    local -n __bs_out="$1"
    local entry

    __bs_out=()
    for entry in "${OMI_BTRFS_SUBVOLUMES[@]}"; do
        if [[ "${entry%%:*}" == "@home" && -n "$(omi::plan::get home_disk)" ]]; then
            continue
        fi
        __bs_out+=("$entry")
    done
}

omi::layout::describe() {
    local -n __ld_lines="$1"
    local id dev fs encrypt root_size entry subvolumes=""
    local -i size reserved
    local -a entries=()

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
        omi::layout::btrfs_subvolumes entries
        for entry in "${entries[@]}"; do
            subvolumes+="${subvolumes:+, }${entry%%:*} (${entry#*:})"
        done
        __ld_lines+=("Btrfs subvolumes: ${subvolumes}")
    fi
    if [[ -n "$(omi::plan::get home_disk)" ]]; then
        __ld_lines+=("/home is on another disk, described in its own confirmation")
    fi
    return 0
}

# Describes the disk that holds /home. Returns 1 (no lines) when /home stays on
# the system disk or the disk is not present.
omi::layout::describe_home() {
    local -n __lh_lines="$1"
    local id dev fs encrypt

    __lh_lines=()
    id="$(omi::plan::get home_disk)"
    [[ -n "$id" ]] || return 1
    dev="$(omi::disks::find_by_id "$id")" || return 1
    fs="$(omi::plan::get filesystem)"
    encrypt="$(omi::plan::get encrypt)"

    __lh_lines+=("GPT partition table on $(omi::disks::label "$dev") - the whole disk is erased")
    if [[ "$encrypt" == "true" ]]; then
        __lh_lines+=("Partition 1: the whole disk, LUKS2 encrypted, ${fs} inside, mounted at /home")
        __lh_lines+=("Unlocked at boot with a key file stored on the encrypted system partition")
    else
        __lh_lines+=("Partition 1: the whole disk, ${fs}, mounted at /home")
    fi
    return 0
}
