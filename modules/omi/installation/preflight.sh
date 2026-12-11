#!/usr/bin/env bash
# modules/omi/installation/preflight.sh — checks before anything is changed.
#
# In installation mode every problem is fatal. In simulation the same checks
# run but only report, so the flow can be rehearsed on any machine.

omi::install::step::preflight() {
    local cmd
    local -a problems=() commands=(
        wipefs sgdisk partprobe udevadm mkfs.fat pacstrap genfstab arch-chroot blkid mount umount efibootmgr
    )

    om::sys::is_root || problems+=("not running as root")
    om::sys::is_live_iso || problems+=("not running from the Arch Linux live ISO")
    om::sys::is_uefi || problems+=("the system did not boot in UEFI mode (BIOS is not supported)")
    om::sys::has_default_route || problems+=("no network connection (no default route)")

    case "$(omi::plan::get filesystem)" in
        ext4) commands+=(mkfs.ext4) ;;
        btrfs) commands+=(mkfs.btrfs btrfs) ;;
    esac
    [[ "$(omi::plan::get encrypt)" == "true" ]] && commands+=(cryptsetup)
    for cmd in "${commands[@]}"; do
        om::validate::command_exists "$cmd" || problems+=("missing command: ${cmd}")
    done

    if (( ${#problems[@]} == 0 )); then
        printf 'Preflight checks passed.\n'
    else
        printf 'Preflight: %s\n' "${problems[@]}"
        if ! om::exec::is_dry_run; then
            om::log::error "preflight failed: ${problems[*]}"
            return 1
        fi
        printf 'Simulation: continuing despite the problems above.\n'
    fi

    om::exec::run -- timedatectl set-ntp true || om::log::warn "could not enable NTP in the live system"
    return 0
}
