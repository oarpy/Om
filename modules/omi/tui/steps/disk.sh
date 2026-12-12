#!/usr/bin/env bash
# modules/omi/tui/steps/disk.sh — the disk that will be ERASED.
# Step contract: return 0 = next, 1 = back/cancel, 3 = nothing to ask (skip).
#
# Every disk is listed with model, size and transport. Disks that cannot be
# used are shown disabled with the reason. In simulation mode, disks that are
# only "in use" can be chosen (marked), so the flow can be explored safely on
# a running system; installation mode never offers them.
#
# omi::step::_disk_entries builds the menu entries and is shared with the
# /home disk step (steps/home.sh), which lists the same disks.

declare -ga OMI_PICK_DEVS=() OMI_PICK_LABELS=() OMI_PICK_HINTS=() OMI_PICK_PROBLEMS=()
declare -ga OMI_PICK_ENABLED=()
declare -gi OMI_PICK_USABLE=0

# omi::step::_disk_entries [excluded stable id]
#   Fills OMI_PICK_DEVS / LABELS / ENABLED / HINTS (one entry per disk, the
#   excluded one left out), OMI_PICK_PROBLEMS (why disks are disabled) and
#   OMI_PICK_USABLE (how many can be chosen). Probe the disks first.
omi::step::_disk_entries() {
    local exclude="${1:-}" dev reason label hint mode

    OMI_PICK_DEVS=()
    OMI_PICK_LABELS=()
    OMI_PICK_ENABLED=()
    OMI_PICK_HINTS=()
    OMI_PICK_PROBLEMS=()
    OMI_PICK_USABLE=0
    mode="$(omi::validate::disk_mode)"

    for dev in "${OMI_DISK_PATHS[@]}"; do
        [[ -n "$exclude" && "$(omi::disks::get "$dev" id)" == "$exclude" ]] && continue
        label="$(omi::disks::label "$dev")"
        hint="$(omi::disks::get "$dev" children)"
        hint="${hint:+Contains: ${hint}}"
        hint="${hint:-Empty disk}"
        if reason="$(omi::disks::usable "$dev" "$mode")"; then
            if [[ -n "$(omi::disks::get "$dev" in_use)" ]]; then
                label+="  [in use: simulation only]"
                hint="Disk $(omi::disks::get "$dev" in_use). ${hint}"
            fi
            OMI_PICK_ENABLED+=(1)
            OMI_PICK_USABLE+=1
        else
            OMI_PICK_ENABLED+=(0)
            hint="$reason"
            OMI_PICK_PROBLEMS+=("$(omi::disks::get "$dev" name): ${reason}")
        fi
        OMI_PICK_DEVS+=("$dev")
        OMI_PICK_LABELS+=("$label")
        OMI_PICK_HINTS+=("$hint")
    done
}

omi::step::disk() {
    local choice

    if ! omi::disks::probe; then
        om::ui::error "Disk" "The disks could not be listed (is lsblk available?)."
        return 1
    fi
    omi::step::_disk_entries ""

    if (( OMI_PICK_USABLE == 0 )); then
        om::ui::error "Disk" "No disk can be used for the installation." "" "${OMI_PICK_PROBLEMS[@]}"
        return 1
    fi

    om::nav::menu choice "$(omi::wizard::heading "Disk (will be erased)")" "$(omi::wizard::subtitle)" \
        OMI_PICK_LABELS OMI_PICK_ENABLED OMI_PICK_HINTS || return 1
    # Sizes were chosen for another disk.
    if [[ "$(omi::plan::get disk)" != "$(omi::disks::get "${OMI_PICK_DEVS[choice]}" id)" ]]; then
        omi::plan::set root_size ""
    fi
    omi::plan::set disk "$(omi::disks::get "${OMI_PICK_DEVS[choice]}" id)"

    # The same disk cannot hold the system and /home.
    if [[ "$(omi::plan::get home_disk)" == "$(omi::plan::get disk)" ]]; then
        omi::plan::set home_disk ""
    fi
}
