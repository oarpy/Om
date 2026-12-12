#!/usr/bin/env bash
# modules/omi/tui/confirm-erase.sh — the last gate before a disk is erased.
# Requires: Bash >= 4.4, OM shared layer, OMI disks and plan files.
#
# Shows each disk's identity and current contents plus its layout, and asks
# the user to type "ERASE <kernel name>". The kernel name is only used as the
# confirmation word; the disk itself is addressed by its stable link.
# When /home has its own disk, that disk gets its own, separate confirmation:
# one typed answer never covers two disks.
#
# Public API:
#   omi::confirm::erase    0 only when the user typed the exact text for
#                          every disk that will be erased

[[ -n "${__OMI_CONFIRM_ERASE_LOADED:-}" ]] && return 0
__OMI_CONFIRM_ERASE_LOADED=1

omi::confirm::erase() {
    local -a layout=()

    omi::disks::probe || return 1
    omi::layout::describe layout || {
        om::ui::error "Erase disk" "The selected disk ($(omi::plan::get disk)) is no longer present."
        return 1
    }
    omi::confirm::_erase_disk "$(omi::plan::get disk)" "Erase disk" "${layout[@]}" || return 1

    if [[ -n "$(omi::plan::get home_disk)" ]]; then
        omi::layout::describe_home layout || {
            om::ui::error "Erase home disk" "The home disk ($(omi::plan::get home_disk)) is no longer present."
            return 1
        }
        omi::confirm::_erase_disk "$(omi::plan::get home_disk)" "Erase home disk" "${layout[@]}" || return 1
    fi
    return 0
}

# omi::confirm::_erase_disk <stable id> <title> <layout line>...
omi::confirm::_erase_disk() {
    local id="$1" title="$2"
    shift 2
    local dev children serial
    local -a lines=()

    omi::disks::probe || return 1
    if ! dev="$(omi::disks::find_by_id "$id")"; then
        om::ui::error "$title" "The selected disk (${id}) is no longer present."
        return 1
    fi
    if ! omi::disks::usable "$dev" "$(omi::validate::disk_mode)" >/dev/null; then
        om::ui::error "$title" "The selected disk cannot be used: $(omi::disks::usable "$dev" install)"
        return 1
    fi

    children="$(omi::disks::get "$dev" children)"
    serial="$(omi::disks::get "$dev" serial)"

    lines=(
        "Disk:     $(omi::disks::label "$dev")"
        "Device:   ${dev}"
        "ID:       ${id}"
        "Serial:   ${serial:-unknown}"
        "Contents: ${children:-empty}"
        ""
        "ALL DATA ON THIS DISK WILL BE PERMANENTLY ERASED."
        ""
        "$@"
    )
    om::log::info "erase confirmation requested for ${id} (${dev})"
    if om::exec::is_dry_run; then
        title+=" (simulation: nothing will be erased)"
    fi
    if om::ui::confirm_typed "$title" "ERASE $(omi::disks::get "$dev" name)" "${lines[@]}"; then
        om::log::info "erase confirmed for ${id}"
        return 0
    fi
    om::log::info "erase not confirmed for ${id}"
    return 1
}
