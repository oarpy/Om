#!/usr/bin/env bash
# modules/omi/tui/steps/bootloader.sh — boot loader (UEFI).
# Step contract: return 0 = next, 1 = back/cancel, 3 = nothing to ask (skip).
#
# Skipped when the distribution offers a single boot loader.

declare -grA OMI_BOOTLOADER_HINTS=(
    [systemd-boot]="Simple UEFI boot manager from systemd (recommended)"
    [grub]="GRUB 2 for UEFI; more features, more configuration"
)

# labels/enabled/hints are passed by name to om::nav::menu (namerefs).
# shellcheck disable=SC2034
omi::step::bootloader() {
    local distro id choice
    local -a ids=() labels=() enabled=() hints=()

    distro="$(omi::plan::get distro)"
    omi::catalog::distro_list "$distro" bootloaders ids
    if (( ${#ids[@]} <= 1 )); then
        omi::plan::set bootloader "${ids[0]:-}"
        return 3
    fi

    for id in "${ids[@]}"; do
        labels+=("$id")
        enabled+=(1)
        hints+=("${OMI_BOOTLOADER_HINTS[$id]:-}")
    done

    om::nav::menu choice "$(omi::wizard::heading "Boot loader")" "$(omi::wizard::subtitle)" \
        labels enabled hints || return 1
    omi::plan::set bootloader "${ids[choice]}"
}
