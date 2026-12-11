#!/usr/bin/env bash
# modules/omi/installation/bootloader.sh — UEFI boot loader.
#
# Firmware boot entries: the partitions of the chosen disk are recorded before
# it is erased, and the entries that pointed at them are removed before the new
# boot loader is registered. Entries of other disks are never touched.
#
# Both boot loaders install their files from the chroot without touching the
# firmware, and the entry is created with efibootmgr from the live system:
#   - inside a chroot bootctl cannot see udev, and the entry it writes names no
#     partition (an all-zero GUID)
#   - grub-install leaves the firmware alone when an entry with the same label
#     and path exists, even one for another disk

# Partition GUIDs of the chosen disk before it was erased.
declare -ga OMI_ERASED_PARTUUIDS=()

# Kernel command line for the installed system.
omi::install::cmdline() {
    local cmdline uuid

    if [[ "$(omi::plan::get encrypt)" == "true" ]]; then
        uuid="$(omi::install::uuid "$(omi::install::root_partition)")" || return 1
        cmdline="rd.luks.name=${uuid}=${OMI_LUKS_NAME} root=/dev/mapper/${OMI_LUKS_NAME}"
    else
        uuid="$(omi::install::uuid "$(omi::install::root_device)")" || return 1
        cmdline="root=UUID=${uuid}"
    fi
    [[ "$(omi::plan::get filesystem)" == "btrfs" ]] && cmdline+=" rootflags=subvol=@"
    printf '%s rw' "$cmdline"
}

# omi::install::disk_partuuids <disk> — GUIDs of the disk's partitions, one per line.
omi::install::disk_partuuids() {
    local disk="$1" name partition

    name="$(readlink -f -- "$disk")" || return 0
    name="${name##*/}"
    for partition in "/sys/class/block/${name}/${name}"*; do
        [[ -e "$partition" ]] || continue
        blkid -s PARTUUID -o value -- "/dev/${partition##*/}" 2>/dev/null || true
    done
}

# omi::install::efi_entries — the firmware boot entries (efibootmgr -v).
omi::install::efi_entries() {
    efibootmgr -v 2>/dev/null || true
}

omi::install::remember_erased_partitions() {
    local uuid
    OMI_ERASED_PARTUUIDS=()
    while IFS= read -r uuid; do
        [[ -n "$uuid" ]] && OMI_ERASED_PARTUUIDS+=("${uuid,,}")
    done < <(omi::install::disk_partuuids "$1")
    return 0
}

# omi::install::register_boot_entry <loader> — firmware entry for the new ESP
# (partition 1, see step::partition), named after the distribution.
omi::install::register_boot_entry() {
    local loader="$1" title

    title="$(omi::catalog::distro "$(omi::plan::get distro)" name)"
    om::exec::run -- efibootmgr --create --disk "$(omi::plan::get disk)" --part 1 \
        --label "$title" --loader "$loader"
}

# Removes the firmware boot entries that pointed at the erased partitions.
omi::install::forget_erased_boot_entries() {
    local line number uuid

    (( ${#OMI_ERASED_PARTUUIDS[@]} > 0 )) || return 0
    while IFS= read -r line; do
        [[ "$line" =~ ^Boot([0-9A-Fa-f]{4}) ]] || continue
        number="${BASH_REMATCH[1]}"
        for uuid in "${OMI_ERASED_PARTUUIDS[@]}"; do
            [[ "${line,,}" == *"${uuid}"* ]] || continue
            om::exec::run -- efibootmgr --bootnum "$number" --delete-bootnum \
                || om::log::warn "bootloader: could not remove the old boot entry ${number}"
            break
        done
    done < <(omi::install::efi_entries)
    return 0
}

omi::install::step::bootloader() {
    omi::install::forget_erased_boot_entries
    case "$(omi::plan::get bootloader)" in
        systemd-boot) omi::install::_systemd_boot ;;
        grub) omi::install::_grub ;;
        *)
            om::log::error "bootloader: unsupported boot loader"
            return 1
            ;;
    esac
}

omi::install::_systemd_boot() {
    local cmdline kernel title
    cmdline="$(omi::install::cmdline)" || return 1
    kernel="$(omi::catalog::distro "$(omi::plan::get distro)" kernel)"
    title="$(omi::catalog::distro "$(omi::plan::get distro)" name)"

    omi::install::chroot bootctl install --variables=no || return 1
    omi::install::register_boot_entry '\EFI\systemd\systemd-bootx64.efi' || return 1
    omi::install::write_file /boot/loader/loader.conf 0644 \
        "default arch.conf"$'\n'"timeout 3"$'\n'"console-mode max"$'\n'"editor no"$'\n' || return 1
    omi::install::write_file /boot/loader/entries/arch.conf 0644 \
        "title   ${title}"$'\n'"linux   /vmlinuz-${kernel}"$'\n'"initrd  /initramfs-${kernel}.img"$'\n'"options ${cmdline}"$'\n'
}

omi::install::_grub() {
    local extra="" uuid

    if [[ "$(omi::plan::get encrypt)" == "true" ]]; then
        uuid="$(omi::install::uuid "$(omi::install::root_partition)")" || return 1
        extra="rd.luks.name=${uuid}=${OMI_LUKS_NAME}"
    fi

    omi::install::chroot grub-install --target=x86_64-efi --efi-directory=/boot --bootloader-id=GRUB --no-nvram || return 1
    omi::install::register_boot_entry '\EFI\GRUB\grubx64.efi' || return 1
    omi::install::chroot sed -i -e "s|^GRUB_CMDLINE_LINUX=.*|GRUB_CMDLINE_LINUX=\"${extra}\"|" /etc/default/grub || return 1
    omi::install::chroot grub-mkconfig -o /boot/grub/grub.cfg
}
