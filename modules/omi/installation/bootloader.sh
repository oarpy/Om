#!/usr/bin/env bash
# modules/omi/installation/bootloader.sh — UEFI boot loader.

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

omi::install::step::bootloader() {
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

    omi::install::chroot bootctl install || return 1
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

    omi::install::chroot grub-install --target=x86_64-efi --efi-directory=/boot --bootloader-id=GRUB || return 1
    omi::install::chroot sed -i -e "s|^GRUB_CMDLINE_LINUX=.*|GRUB_CMDLINE_LINUX=\"${extra}\"|" /etc/default/grub || return 1
    omi::install::chroot grub-mkconfig -o /boot/grub/grub.cfg
}
