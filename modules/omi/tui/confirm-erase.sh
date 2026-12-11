#!/usr/bin/env bash
# modules/omi/tui/confirm-erase.sh — the last gate before a disk is erased.
# Requires: Bash >= 4.4, OM shared layer, OMI disks and plan files.
#
# Shows the disk's identity and current contents plus the layout, and asks
# the user to type "ERASE <kernel name>". The kernel name is only used as the
# confirmation word; the disk itself is addressed by its stable link.
#
# Public API:
#   omi::confirm::erase    0 only when the user typed the exact text

[[ -n "${__OMI_CONFIRM_ERASE_LOADED:-}" ]] && return 0
__OMI_CONFIRM_ERASE_LOADED=1

omi::confirm::erase() {
    local id dev children serial
    local -a lines=() layout=()

    omi::disks::probe || return 1
    id="$(omi::plan::get disk)"
    if ! dev="$(omi::disks::find_by_id "$id")"; then
        om::ui::error "Erase disk" "The selected disk (${id}) is no longer present."
        return 1
    fi
    if ! omi::disks::usable "$dev" "$(omi::validate::disk_mode)" >/dev/null; then
        om::ui::error "Erase disk" "The selected disk cannot be used: $(omi::disks::usable "$dev" install)"
        return 1
    fi

    children="$(omi::disks::get "$dev" children)"
    serial="$(omi::disks::get "$dev" serial)"
    omi::layout::describe layout || return 1

    lines=(
        "Disk:     $(omi::disks::label "$dev")"
        "Device:   ${dev}"
        "ID:       ${id}"
        "Serial:   ${serial:-unknown}"
        "Contents: ${children:-empty}"
        ""
        "ALL DATA ON THIS DISK WILL BE PERMANENTLY ERASED."
        ""
        "${layout[@]}"
    )
    om::log::info "erase confirmation requested for ${id} (${dev})"
    local title="Erase disk"
    if om::exec::is_dry_run; then
        title="Erase disk (simulation: nothing will be erased)"
    fi
    if om::ui::confirm_typed "$title" "ERASE $(omi::disks::get "$dev" name)" "${lines[@]}"; then
        om::log::info "erase confirmed for ${id}"
        return 0
    fi
    om::log::info "erase not confirmed for ${id}"
    return 1
}
