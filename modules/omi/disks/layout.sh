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
# Sizes: by default each partition takes all the space left (root: the rest of
# the system disk, /home: the whole home disk). The plan fields root_size and
# home_size, whole GiB, make them smaller; the rest of the disk stays
# unallocated.
#
# Partitions are addressed through the disk's stable link ("<id>-partN"),
# never through kernel names. This file only DESCRIBES the layout; the
# installation engine (phase 2.4) applies it with om::exec::run.
#
# Public API:
#   omi::layout::partition <stable_id> <number>   "<id>-part<number>"
#   omi::layout::max_root_gib <dev>               largest root partition the disk holds
#   omi::layout::max_home_gib <dev>               largest /home partition the disk holds
#   omi::layout::end_spec <size_gib>              sgdisk end value: "0" or "+<n>G"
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

readonly OMI_GIB=1073741824

# Largest root partition, in whole GiB, that fits on <dev> next to the ESP.
omi::layout::max_root_gib() {
    local -i size reserved
    size="$(omi::disks::get "$1" size)"
    reserved=$(( (OMI_ESP_SIZE_MIB + 2) * 1024 * 1024 ))
    printf '%d' "$(( (size > reserved ? size - reserved : 0) / OMI_GIB ))"
}

# Largest /home partition, in whole GiB, that fits on <dev> (partition table
# overhead is kept free).
omi::layout::max_home_gib() {
    local -i size
    size="$(omi::disks::get "$1" size)"
    printf '%d' "$(( (size > 2097152 ? size - 2097152 : 0) / OMI_GIB ))"
}

# The end of a partition for sgdisk: "0" takes all the space that is left.
omi::layout::end_spec() {
    if [[ -n "${1:-}" ]]; then
        printf '+%sG' "$1"
    else
        printf '0'
    fi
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
    local id dev fs encrypt root_size entry subvolumes="" chosen free=""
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
    chosen="$(omi::plan::get root_size)"
    if [[ -n "$chosen" ]]; then
        root_size="${chosen}.0 GiB"
        free="$(omi::disks::human_size "$(( size - reserved - chosen * OMI_GIB ))")"
    else
        root_size="about $(omi::disks::human_size "$(( size > reserved ? size - reserved : 0 ))")"
    fi

    __ld_lines+=("GPT partition table on $(omi::disks::label "$dev") - the whole disk is erased")
    __ld_lines+=("Partition 1: EFI system, $(omi::disks::human_size "$(( OMI_ESP_SIZE_MIB * 1024 * 1024 ))"), FAT32, mounted at /boot")
    if [[ "$encrypt" == "true" ]]; then
        __ld_lines+=("Partition 2: ${root_size}, LUKS2 encrypted, ${fs} inside, mounted at /")
    else
        __ld_lines+=("Partition 2: ${root_size}, ${fs}, mounted at /")
    fi
    [[ -n "$free" ]] && __ld_lines+=("Left unallocated: ${free}")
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
    local id dev fs encrypt chosen size_text="the whole disk" free=""

    __lh_lines=()
    id="$(omi::plan::get home_disk)"
    [[ -n "$id" ]] || return 1
    dev="$(omi::disks::find_by_id "$id")" || return 1
    fs="$(omi::plan::get filesystem)"
    encrypt="$(omi::plan::get encrypt)"
    chosen="$(omi::plan::get home_size)"
    if [[ -n "$chosen" ]]; then
        size_text="${chosen}.0 GiB"
        free="$(omi::disks::human_size "$(( $(omi::disks::get "$dev" size) - 2097152 - chosen * OMI_GIB ))")"
    fi

    __lh_lines+=("GPT partition table on $(omi::disks::label "$dev") - the whole disk is erased")
    if [[ "$encrypt" == "true" ]]; then
        __lh_lines+=("Partition 1: ${size_text}, LUKS2 encrypted, ${fs} inside, mounted at /home")
        __lh_lines+=("Unlocked at boot with a key file stored on the encrypted system partition")
    else
        __lh_lines+=("Partition 1: ${size_text}, ${fs}, mounted at /home")
    fi
    [[ -n "$free" ]] && __lh_lines+=("Left unallocated: ${free}")
    return 0
}
