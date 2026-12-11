#!/usr/bin/env bash
# modules/omi/installation/system.sh — base system configuration (chroot).

# HOOKS for an encrypted root (systemd-based initramfs with sd-encrypt).
readonly OMI_MKINITCPIO_LUKS_HOOKS="base systemd autodetect microcode modconf kms keyboard sd-vconsole block sd-encrypt filesystems fsck"

omi::install::step::system() {
    local timezone locale keymap hostname locales

    timezone="$(omi::plan::get timezone)"
    locale="$(omi::plan::get locale)"
    keymap="$(omi::plan::get keymap)"
    hostname="$(omi::plan::get hostname)"

    omi::install::chroot ln -sf "/usr/share/zoneinfo/${timezone}" /etc/localtime || return 1
    omi::install::chroot hwclock --systohc || return 1

    locales="${locale} UTF-8"$'\n'
    [[ "$locale" == "en_US.UTF-8" ]] || locales+="en_US.UTF-8 UTF-8"$'\n'
    omi::install::write_file /etc/locale.gen 0644 "$locales" || return 1
    omi::install::chroot locale-gen || return 1
    omi::install::write_file /etc/locale.conf 0644 "LANG=${locale}"$'\n' || return 1
    omi::install::write_file /etc/vconsole.conf 0644 "KEYMAP=${keymap}"$'\n' || return 1

    omi::install::write_file /etc/hostname 0644 "${hostname}"$'\n' || return 1
    omi::install::write_file /etc/hosts 0644 \
        "127.0.0.1 localhost"$'\n'"::1 localhost"$'\n'"127.0.1.1 ${hostname}.localdomain ${hostname}"$'\n' || return 1

    if [[ "$(omi::plan::get encrypt)" == "true" ]]; then
        omi::install::write_file /etc/mkinitcpio.conf.d/omi.conf 0644 \
            "HOOKS=(${OMI_MKINITCPIO_LUKS_HOOKS})"$'\n' || return 1
    fi
    omi::install::chroot mkinitcpio -P || return 1
    omi::install::chroot systemctl enable NetworkManager.service fstrim.timer
}

omi::install::step::users() {
    local username hash credentials

    username="$(omi::plan::get username)"
    hash="$(omi::secrets::get user_password_hash)"
    if [[ -z "$hash" ]]; then
        om::log::error "users: no password hash available"
        return 1
    fi

    omi::install::chroot useradd -m -G wheel -s /bin/bash "$username" || return 1
    credentials="${username}:${hash}"$'\n'
    om::exec::run --stdin-var credentials -- arch-chroot "$OMI_TARGET" chpasswd -e || return 1
    # shellcheck disable=SC2034 # wipe the hash from memory as soon as it is used
    credentials=""
    omi::install::chroot passwd -l root || return 1
    omi::install::write_file /etc/sudoers.d/10-wheel 0440 "%wheel ALL=(ALL:ALL) ALL"$'\n' || return 1
    omi::install::chroot visudo -cf /etc/sudoers.d/10-wheel
}
