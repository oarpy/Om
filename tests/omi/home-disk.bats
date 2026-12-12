#!/usr/bin/env bats
# OMI: /home on its own disk (plan field home_disk). Everything runs in
# simulation or against the fake lsblk and /dev/disk tree of tests/fixtures/omi;
# nothing touches a real disk.

# Some globals set here are read by the code under test.
# shellcheck disable=SC2016,SC2034

load ../test_helper

SYSTEM_DISK="/dev/disk/by-id/ata-TEST_SSD_500_S1"
HOME_DISK="/dev/disk/by-path/pci-0000:00:05.0"

setup() {
    om_test_env
    om_load_omi
    # shellcheck source=modules/omi/tui/steps/disk.sh
    source "${OMI_DIR}/tui/steps/disk.sh"
    # shellcheck source=modules/omi/tui/steps/home.sh
    source "${OMI_DIR}/tui/steps/home.sh"
    # shellcheck source=modules/omi/tui/summary.sh
    source "${OMI_DIR}/tui/summary.sh"
    local -a errors=()
    omi::plan::load "${OM_FIXTURES}/omi/valid-plan.conf" errors
    omi::secrets::set user_password_hash '$6$salt$secrethash'
    omi::secrets::set luks_passphrase 'luks-secret-99'
    omi::disks::probe
}

commands() {
    sed -n 's/^\[dry-run\] //p' "$OMI_TRANSCRIPT"
}

in_order() {
    local expected line=0 found
    for expected in "$@"; do
        found="$(commands | grep -n -F -x -- "$expected" | cut -d: -f1 | head -1)"
        if [[ -z "$found" ]] || (( found <= line )); then
            printf 'missing or out of order: %s\n' "$expected" >&2
            return 1
        fi
        line=$found
    done
}

# --- plan ---------------------------------------------------------------

@test "home disk: a plan without home_disk keeps /home on the system disk" {
    [ -z "$(omi::plan::get home_disk)" ]
    local -a errors=()
    omi::plan::validate errors || true
    [[ "${errors[*]}" != *"home_disk"* ]]
}

@test "home disk: it is saved and loaded with the plan" {
    local file="${BATS_TEST_TMPDIR}/plan.conf"
    local -a errors=()
    omi::plan::set home_disk "$HOME_DISK"
    omi::plan::save "$file"
    grep -qx "home_disk=${HOME_DISK}" "$file"

    omi::plan::reset
    omi::plan::load "$file" errors
    [ "$(omi::plan::get home_disk)" = "$HOME_DISK" ]
}

# --- validation ---------------------------------------------------------

@test "home disk: a free second disk is accepted" {
    local -a errors=()
    omi::plan::set home_disk "$HOME_DISK"
    omi::plan::validate errors
    [ "${#errors[@]}" -eq 0 ]
}

@test "home disk: it cannot be the system disk" {
    local -a errors=()
    omi::plan::set home_disk "$SYSTEM_DISK"
    omi::plan::validate errors || true
    [[ "${errors[*]}" == *"home_disk: it is the same disk as the system disk"* ]]
}

@test "home disk: missing, malformed and in-use disks are rejected" {
    local -a errors=()

    omi::plan::set home_disk /dev/disk/by-id/ata-GONE
    omi::plan::validate errors || true
    [[ "${errors[*]}" == *"home_disk: /dev/disk/by-id/ata-GONE is not present on this system"* ]]

    omi::plan::set home_disk /dev/sdb
    omi::plan::validate errors || true
    [[ "${errors[*]}" == *"home_disk: '/dev/sdb' is not a /dev/disk/by-id or by-path link"* ]]

    omi::plan::set home_disk /dev/disk/by-id/ata-TEST_HDD_250_S2
    omi::plan::validate errors || true
    [[ "${errors[*]}" == *"home_disk: /dev/disk/by-id/ata-TEST_HDD_250_S2 cannot be used: in use (/mnt/data is mounted)"* ]]
}

@test "home disk: a disk that is only in use is accepted in simulation" {
    local -a errors=()
    om::exec::set_dry_run true
    omi::plan::set home_disk /dev/disk/by-id/ata-TEST_HDD_250_S2
    omi::plan::validate errors
    [ "${#errors[@]}" -eq 0 ]
}

# --- layout -------------------------------------------------------------

@test "layout: btrfs has no @home subvolume when /home has its own disk" {
    local -a subvolumes=() lines=()

    omi::layout::btrfs_subvolumes subvolumes
    [[ " ${subvolumes[*]} " == *" @home:/home "* ]]

    omi::plan::set home_disk "$HOME_DISK"
    omi::layout::btrfs_subvolumes subvolumes
    [[ " ${subvolumes[*]} " != *"@home"* ]]
    [ "${#subvolumes[@]}" -eq 4 ]

    omi::layout::describe lines
    [[ "${lines[*]}" != *"@home (/home)"* ]]
    [[ "${lines[*]}" == *"/home is on another disk"* ]]
}

@test "layout: the home disk is described on its own" {
    local -a lines=()

    run omi::layout::describe_home lines
    [ "$status" -eq 1 ]

    omi::plan::set home_disk "$HOME_DISK"
    omi::layout::describe_home lines
    [[ "${lines[0]}" == "GPT partition table on "*"the whole disk is erased" ]]
    [ "${lines[1]}" = "Partition 1: the whole disk, LUKS2 encrypted, btrfs inside, mounted at /home" ]
    [[ "${lines[2]}" == *"key file"* ]]

    omi::plan::set encrypt false
    omi::plan::set filesystem ext4
    omi::layout::describe_home lines
    [ "${lines[1]}" = "Partition 1: the whole disk, ext4, mounted at /home" ]
    [ "${#lines[@]}" -eq 2 ]
}

# --- installation (simulation) -------------------------------------------

@test "install: ext4 with /home on its own disk" {
    om::exec::set_dry_run true
    omi::plan::set filesystem ext4
    omi::plan::set encrypt false
    omi::plan::set bootloader systemd-boot
    omi::plan::set home_disk "$HOME_DISK"

    omi::install::run >/dev/null

    in_order \
        "sgdisk --zap-all ${SYSTEM_DISK}" \
        "sgdisk --zap-all ${HOME_DISK}" \
        "sgdisk --new=1:0:0 --typecode=1:8300 --change-name=1:home ${HOME_DISK}" \
        "mkfs.ext4 -F -L root ${SYSTEM_DISK}-part2" \
        "mkfs.ext4 -F -L home ${HOME_DISK}-part1" \
        "mount ${SYSTEM_DISK}-part2 /mnt" \
        "mount --mkdir ${HOME_DISK}-part1 /mnt/home" \
        "genfstab -U /mnt" \
        "arch-chroot /mnt useradd -m -G wheel -s /bin/bash alice" \
        "umount -R /mnt"
    run commands
    [[ "$output" != *"cryptsetup"* ]]
    [[ "$output" != *"crypttab"* ]]
}

@test "install: btrfs + LUKS + /home on its own encrypted disk" {
    om::exec::set_dry_run true
    omi::plan::set home_disk "$HOME_DISK"

    omi::install::run >/dev/null

    in_order \
        "sgdisk --new=1:0:0 --typecode=1:8309 --change-name=1:home ${HOME_DISK}" \
        "cryptsetup luksFormat --type luks2 --batch-mode --key-file=- ${SYSTEM_DISK}-part2 <<< [stdin redacted]" \
        "cryptsetup open --key-file=- ${SYSTEM_DISK}-part2 omi-root <<< [stdin redacted]" \
        "cryptsetup luksFormat --type luks2 --batch-mode --key-file=- ${HOME_DISK}-part1 <<< [stdin redacted]" \
        "cryptsetup open --key-file=- ${HOME_DISK}-part1 omi-home <<< [stdin redacted]" \
        "mkfs.btrfs -f -L root /dev/mapper/omi-root" \
        "mkfs.btrfs -f -L home /dev/mapper/omi-home" \
        'mount --mkdir -o noatime\,compress=zstd /dev/mapper/omi-home /mnt/home' \
        "genfstab -U /mnt" \
        "install -d -m 0700 /mnt/etc/cryptsetup-keys.d" \
        "install -m 0400 /dev/null /mnt/etc/cryptsetup-keys.d/home.key" \
        "dd if=/dev/urandom of=/mnt/etc/cryptsetup-keys.d/home.key bs=64 count=1 iflag=fullblock conv=notrunc status=none" \
        "cryptsetup luksAddKey --key-file=- ${HOME_DISK}-part1 /mnt/etc/cryptsetup-keys.d/home.key <<< [stdin redacted]" \
        "umount -R /mnt" \
        "cryptsetup close omi-home" \
        "cryptsetup close omi-root"

    run commands
    [[ "$output" != *"btrfs subvolume create /mnt/@home"* ]]
    [[ "$output" == *"btrfs subvolume create /mnt/@log"* ]]

    # The crypttab line is shown for review and holds no secret.
    grep -qxF "    | home UUID=SIMULATED-UUID-pci-0000:00:05.0-part1 /etc/cryptsetup-keys.d/home.key luks" "$OMI_TRANSCRIPT"
}

@test "install: the passphrase of an encrypted /home never reaches the transcript" {
    om::exec::set_dry_run true
    omi::plan::set home_disk "$HOME_DISK"

    omi::install::run >/dev/null

    run grep -c -e luks-secret-99 -e secrethash "$OMI_TRANSCRIPT"
    [ "$output" = "0" ]
}

@test "install: a failure closes the encrypted /home volume before the root one" {
    om::exec::set_dry_run true
    omi::plan::set home_disk "$HOME_DISK"
    # shellcheck disable=SC2329 # make a late step fail
    omi::install::step::packages() { return 1; }

    local rc=0
    omi::install::run >/dev/null || rc=$?
    [ "$rc" -eq 1 ]
    [ "$OMI_INSTALL_FAILED_STEP" = "packages" ]

    # Cleanup closes /home first (it was opened after the root volume).
    in_order \
        "umount -R /mnt" \
        "cryptsetup close omi-home" \
        "cryptsetup close omi-root"
}

# --- erase confirmation ------------------------------------------------

@test "confirm erase: each disk needs its own typed confirmation" {
    # shellcheck source=modules/omi/tui/confirm-erase.sh
    source "${OMI_DIR}/tui/confirm-erase.sh"
    omi::plan::set home_disk "$HOME_DISK"

    run omi::confirm::erase <<<$'ERASE sda\nERASE vda'
    [ "$status" -eq 0 ]
    [[ "$output" == *"Erase disk"* ]]
    [[ "$output" == *"Erase home disk"* ]]
    [[ "$output" == *"Type 'ERASE sda' to confirm"* ]]
    [[ "$output" == *"Type 'ERASE vda' to confirm"* ]]
    [[ "$output" == *"mounted at /home"* ]]
}

@test "confirm erase: confirming the system disk does not cover the home disk" {
    # shellcheck source=modules/omi/tui/confirm-erase.sh
    source "${OMI_DIR}/tui/confirm-erase.sh"
    omi::plan::set home_disk "$HOME_DISK"

    run omi::confirm::erase <<<$'ERASE sda\nERASE sda'
    [ "$status" -eq 1 ]
    run omi::confirm::erase <<<$'ERASE sda\n'
    [ "$status" -eq 1 ]
    run omi::confirm::erase <<<$'ERASE vda\nERASE vda'
    [ "$status" -eq 1 ]
}

@test "confirm erase: a home disk that disappeared is refused" {
    # shellcheck source=modules/omi/tui/confirm-erase.sh
    source "${OMI_DIR}/tui/confirm-erase.sh"
    omi::plan::set home_disk /dev/disk/by-id/ata-GONE

    run omi::confirm::erase <<<$'ERASE sda\nERASE vda'
    [ "$status" -eq 1 ]
    [[ "$output" == *"home disk (/dev/disk/by-id/ata-GONE) is no longer present"* ]]
}

# --- wizard step and summary ------------------------------------------------

@test "home step: lists the other disks and stores the chosen one" {
    om::exec::set_dry_run true
    omi::plan::set disk "$SYSTEM_DISK"

    # 1 = keep on the system disk; the system disk itself is not listed.
    run omi::step::home <<<'1'
    [ "$status" -eq 0 ]
    [[ "$output" == *"1) Keep /home on the system disk"* ]]
    [[ "$output" != *"TEST SSD 500"* ]]

    omi::step::home <<<'1' >/dev/null
    [ -z "$(omi::plan::get home_disk)" ]

    local -i choice
    choice=$(( ${#OMI_PICK_DEVS[@]} ))
    # vda is the one eligible disk in installation mode; find its menu number.
    local i n=0
    for i in "${!OMI_PICK_DEVS[@]}"; do
        [[ "${OMI_PICK_DEVS[i]}" == /dev/vda ]] && n=$(( i + 2 ))
    done
    (( n > 0 ))
    omi::step::home <<<"${n}" >/dev/null
    [ "$(omi::plan::get home_disk)" = "$HOME_DISK" ]
}

@test "home step: disks that cannot be used are shown disabled" {
    omi::plan::set disk "$SYSTEM_DISK"
    run omi::step::home <<<'1'
    [[ "$output" == *"[disabled"* || "$output" == *"has an open crypt volume"* ]]
}

@test "home step: with a single disk there is nothing to ask" {
    omi::plan::set disk "$SYSTEM_DISK"
    omi::plan::set home_disk "$HOME_DISK"
    # shellcheck disable=SC2329 # a computer with one disk
    omi::disks::probe() { OMI_DISK_PATHS=(/dev/sda); return 0; }

    run omi::step::home </dev/null
    [ "$status" -eq 3 ]
    omi::step::home </dev/null || true
    [ -z "$(omi::plan::get home_disk)" ]
}

@test "disk step: choosing the home disk as the system disk clears the home disk" {
    om::exec::set_dry_run true
    omi::plan::set home_disk "$SYSTEM_DISK"
    omi::step::disk <<<'1' >/dev/null
    [ "$(omi::plan::get disk)" = "$SYSTEM_DISK" ]
    [ -z "$(omi::plan::get home_disk)" ]
}

@test "summary: shows where /home lives" {
    [ "$(omi::summary::value home)" = "On the system disk" ]
    omi::plan::set home_disk "$HOME_DISK"
    [[ "$(omi::summary::value home)" == *"(erased, mounted at /home)" ]]
}
