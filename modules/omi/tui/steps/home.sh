#!/usr/bin/env bash
# modules/omi/tui/steps/home.sh — where /home lives (optional second disk).
# Step contract: return 0 = next, 1 = back/cancel, 3 = nothing to ask (skip).
#
# By default /home stays on the system disk. When the computer has another
# disk, it can hold /home instead; that whole disk is erased and has its own
# typed confirmation before the installation (tui/confirm-erase.sh).
# The disk list is the one the system disk step uses (steps/disk.sh).

# labels/enabled/hints are passed by name to om::nav::menu (namerefs).
# shellcheck disable=SC2034
omi::step::home() {
    local choice disk
    local -a labels=() enabled=() hints=() devs=()

    if ! omi::disks::probe; then
        om::ui::error "Home disk" "The disks could not be listed (is lsblk available?)."
        return 1
    fi
    disk="$(omi::plan::get disk)"
    omi::step::_disk_entries "$disk"

    if (( ${#OMI_PICK_DEVS[@]} == 0 )); then
        omi::plan::set home_disk ""
        omi::plan::set home_size ""
        return 3
    fi

    devs=("" "${OMI_PICK_DEVS[@]}")
    labels=("Keep /home on the system disk" "${OMI_PICK_LABELS[@]}")
    enabled=(1 "${OMI_PICK_ENABLED[@]}")
    hints=("No other disk is touched" "${OMI_PICK_HINTS[@]}")

    om::nav::menu choice "$(omi::wizard::heading "Home disk (will be erased)")" "$(omi::wizard::subtitle)" \
        labels enabled hints || return 1

    local chosen=""
    [[ -n "${devs[choice]}" ]] && chosen="$(omi::disks::get "${devs[choice]}" id)"
    # A size chosen for another disk (or for none) does not carry over.
    [[ "$chosen" == "$(omi::plan::get home_disk)" ]] || omi::plan::set home_size ""
    omi::plan::set home_disk "$chosen"
}
