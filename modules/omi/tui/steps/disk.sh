#!/usr/bin/env bash
# modules/omi/tui/steps/disk.sh — the disk that will be ERASED.
# Step contract: return 0 = next, 1 = back/cancel, 3 = nothing to ask (skip).
#
# Every disk is listed with model, size and transport. Disks that cannot be
# used are shown disabled with the reason. In simulation mode, disks that are
# only "in use" can be chosen (marked), so the flow can be explored safely on
# a running system; installation mode never offers them.

# labels/enabled/hints are passed by name to om::nav::menu (namerefs).
# shellcheck disable=SC2034
omi::step::disk() {
    local dev reason choice mode label hint
    local -a devs=() labels=() enabled=() hints=() problems=()
    local -i usable=0

    if ! omi::disks::probe; then
        om::ui::error "Disk" "The disks could not be listed (is lsblk available?)."
        return 1
    fi
    mode="$(omi::validate::disk_mode)"

    for dev in "${OMI_DISK_PATHS[@]}"; do
        label="$(omi::disks::label "$dev")"
        hint="$(omi::disks::get "$dev" children)"
        hint="${hint:+Contains: ${hint}}"
        hint="${hint:-Empty disk}"
        if reason="$(omi::disks::usable "$dev" "$mode")"; then
            if [[ -n "$(omi::disks::get "$dev" in_use)" ]]; then
                label+="  [in use: simulation only]"
                hint="Disk $(omi::disks::get "$dev" in_use). ${hint}"
            fi
            enabled+=(1)
            usable+=1
        else
            enabled+=(0)
            hint="$reason"
            problems+=("$(omi::disks::get "$dev" name): ${reason}")
        fi
        devs+=("$dev")
        labels+=("$label")
        hints+=("$hint")
    done

    if (( usable == 0 )); then
        om::ui::error "Disk" "No disk can be used for the installation." "" "${problems[@]}"
        return 1
    fi

    om::nav::menu choice "$(omi::wizard::heading "Disk (will be erased)")" "$(omi::wizard::subtitle)" \
        labels enabled hints || return 1
    omi::plan::set disk "$(omi::disks::get "${devs[choice]}" id)"
}
