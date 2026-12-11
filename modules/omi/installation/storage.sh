#!/usr/bin/env bash
# modules/omi/installation/storage.sh — partition, encrypt, format and mount.
#
# Applies the layout described in disks/layout.sh to the disk in the plan,
# always addressed through its stable link. Nothing here runs before the
# user has typed the erase confirmation.

omi::install::step::partition() {
    local disk root_type="8300"

    disk="$(omi::plan::get disk)"
    [[ "$(omi::plan::get encrypt)" == "true" ]] && root_type="8309"

    omi::install::remember_erased_partitions "$disk"
    om::exec::run -- wipefs --all --force "$disk" || return 1
    om::exec::run -- sgdisk --zap-all "$disk" || return 1
    om::exec::run -- sgdisk \
        "--new=1:0:+${OMI_ESP_SIZE_MIB}M" --typecode=1:ef00 --change-name=1:EFI \
        --new=2:0:0 "--typecode=2:${root_type}" --change-name=2:root \
        "$disk" || return 1
    om::exec::run -- partprobe "$disk" || om::log::warn "partprobe reported an error; waiting for udev"
    om::exec::run -- udevadm settle || true
    omi::install::wait_for "$(omi::install::esp_partition)" || return 1
    omi::install::wait_for "$(omi::install::root_partition)"
}

omi::install::step::encrypt() {
    local passphrase

    if [[ "$(omi::plan::get encrypt)" != "true" ]]; then
        printf 'Encryption not requested.\n'
        return 0
    fi
    passphrase="$(omi::secrets::get luks_passphrase)"
    if [[ -z "$passphrase" ]]; then
        om::log::error "encrypt: no passphrase available"
        return 1
    fi

    om::exec::run --stdin-var passphrase -- cryptsetup luksFormat --type luks2 --batch-mode \
        --key-file=- "$(omi::install::root_partition)" || return 1
    om::exec::run --stdin-var passphrase -- cryptsetup open --key-file=- \
        "$(omi::install::root_partition)" "$OMI_LUKS_NAME" || return 1
    passphrase=""
    omi::install::wait_for "/dev/mapper/${OMI_LUKS_NAME}"
}

omi::install::step::format() {
    local root
    root="$(omi::install::root_device)"

    om::exec::run -- mkfs.fat -F 32 -n EFI "$(omi::install::esp_partition)" || return 1
    case "$(omi::plan::get filesystem)" in
        ext4) om::exec::run -- mkfs.ext4 -F -L root "$root" ;;
        btrfs) om::exec::run -- mkfs.btrfs -f -L root "$root" ;;
        *)
            om::log::error "format: unsupported file system"
            return 1
            ;;
    esac
}

readonly OMI_BTRFS_MOUNT_OPTIONS="noatime,compress=zstd"

omi::install::step::mount() {
    local root entry name mountpoint
    root="$(omi::install::root_device)"

    if [[ "$(omi::plan::get filesystem)" == "btrfs" ]]; then
        om::exec::run -- mount "$root" "$OMI_TARGET" || return 1
        for entry in "${OMI_BTRFS_SUBVOLUMES[@]}"; do
            om::exec::run -- btrfs subvolume create "${OMI_TARGET}/${entry%%:*}" || return 1
        done
        om::exec::run -- umount "$OMI_TARGET" || return 1
        for entry in "${OMI_BTRFS_SUBVOLUMES[@]}"; do
            name="${entry%%:*}"
            mountpoint="${entry#*:}"
            om::exec::run -- mount --mkdir -o "subvol=${name},${OMI_BTRFS_MOUNT_OPTIONS}" \
                "$root" "${OMI_TARGET}${mountpoint%/}" || return 1
        done
    else
        om::exec::run -- mount "$root" "$OMI_TARGET" || return 1
    fi

    om::exec::run -- mount --mkdir -o fmask=0077,dmask=0077 \
        "$(omi::install::esp_partition)" "${OMI_TARGET}/boot"
}
