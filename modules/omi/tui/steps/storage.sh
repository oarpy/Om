#!/usr/bin/env bash
# modules/omi/tui/steps/storage.sh — file system and disk encryption.
# Step contract: return 0 = next, 1 = back/cancel, 3 = nothing to ask (skip).
#
# The LUKS passphrase is needed in clear text when the disk is formatted, so
# it is kept in memory only (plan/secrets.sh), never written or logged.

declare -grA OMI_FILESYSTEM_HINTS=(
    [ext4]="Mature and simple journaling file system"
    [btrfs]="Copy-on-write with subvolumes and snapshots"
)

# labels/enabled/hints are passed by name to om::nav::menu (namerefs).
# shellcheck disable=SC2034
omi::step::storage() {
    local distro id choice passphrase=""
    local -a ids=() labels=() enabled=() hints=()

    distro="$(omi::plan::get distro)"
    omi::catalog::distro_list "$distro" filesystems ids
    for id in "${ids[@]}"; do
        labels+=("$id")
        enabled+=(1)
        hints+=("${OMI_FILESYSTEM_HINTS[$id]:-}")
    done
    om::nav::menu choice "$(omi::wizard::heading "File system")" "$(omi::wizard::subtitle)" \
        labels enabled hints || return 1
    omi::plan::set filesystem "${ids[choice]}"

    labels=("No encryption" "Encrypt the system (LUKS2)")
    enabled=(1 1)
    hints=("The disk can be read by anyone with physical access"
        "A passphrase is required at every boot")
    om::nav::menu choice "$(omi::wizard::heading "Encryption")" "$(omi::wizard::subtitle)" \
        labels enabled hints || return 1

    if (( choice == 0 )); then
        omi::plan::set encrypt false
        omi::secrets::set luks_passphrase ""
        return 0
    fi

    om::ui::password passphrase "$(omi::wizard::heading "Encryption")" "Disk encryption passphrase" \
        omi::validate::passphrase "Use at least 8 characters" || return 1
    omi::plan::set encrypt true
    omi::secrets::set luks_passphrase "$passphrase"
    passphrase=""
}
