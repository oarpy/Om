#!/usr/bin/env bats
# OMI installation engine, run in simulation (dry-run): every command is
# printed to the transcript instead of being executed.

# Literal crypt hashes are single-quoted on purpose; some globals set here
# are read by the code under test.
# shellcheck disable=SC2016,SC2034

load ../test_helper

DISK="/dev/disk/by-id/ata-TEST_SSD_500_S1"

setup() {
    om_test_env
    om_load_omi
    om::exec::set_dry_run true
    local -a errors=()
    omi::plan::load "${OM_FIXTURES}/omi/valid-plan.conf" errors
    omi::secrets::set user_password_hash '$6$salt$secrethash'
    omi::secrets::set luks_passphrase 'luks-secret-99'
}

# Commands of the last transcript, without the "[dry-run] " prefix.
commands() {
    sed -n 's/^\[dry-run\] //p' "$OMI_TRANSCRIPT"
}

# Asserts that the given commands appear in this relative order.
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

@test "install: btrfs + LUKS + GRUB runs every step in order" {
    omi::install::run >/dev/null

    in_order \
        "wipefs --all --force ${DISK}" \
        "sgdisk --zap-all ${DISK}" \
        "sgdisk --new=1:0:+1024M --typecode=1:ef00 --change-name=1:EFI --new=2:0:0 --typecode=2:8309 --change-name=2:root ${DISK}" \
        "cryptsetup luksFormat --type luks2 --batch-mode --key-file=- ${DISK}-part2 <<< [stdin redacted]" \
        "cryptsetup open --key-file=- ${DISK}-part2 omi-root <<< [stdin redacted]" \
        "mkfs.fat -F 32 -n EFI ${DISK}-part1" \
        "mkfs.btrfs -f -L root /dev/mapper/omi-root" \
        "btrfs subvolume create /mnt/@home" \
        'mount --mkdir -o subvol=@\,noatime\,compress=zstd /dev/mapper/omi-root /mnt' \
        "mount --mkdir -o fmask=0077\\,dmask=0077 ${DISK}-part1 /mnt/boot" \
        "pacstrap -K /mnt base linux linux-firmware sudo networkmanager nano man-db dosfstools btrfs-progs grub efibootmgr intel-ucode" \
        "genfstab -U /mnt" \
        "arch-chroot /mnt ln -sf /usr/share/zoneinfo/America/Argentina/Buenos_Aires /etc/localtime" \
        "arch-chroot /mnt locale-gen" \
        "arch-chroot /mnt mkinitcpio -P" \
        "arch-chroot /mnt useradd -m -G wheel -s /bin/bash alice" \
        "arch-chroot /mnt chpasswd -e <<< [stdin redacted]" \
        "arch-chroot /mnt passwd -l root" \
        "arch-chroot /mnt grub-install --target=x86_64-efi --efi-directory=/boot --bootloader-id=GRUB --no-nvram" \
        "efibootmgr --create --disk ${DISK} --part 1 --label Arch\\ Linux --loader \\\\EFI\\\\GRUB\\\\grubx64.efi" \
        "arch-chroot /mnt grub-mkconfig -o /boot/grub/grub.cfg" \
        "umount -R /mnt" \
        "cryptsetup close omi-root"
}

@test "install: ext4 without encryption + systemd-boot" {
    omi::plan::set filesystem ext4
    omi::plan::set encrypt false
    omi::plan::set bootloader systemd-boot

    omi::install::run >/dev/null

    in_order \
        "sgdisk --new=1:0:+1024M --typecode=1:ef00 --change-name=1:EFI --new=2:0:0 --typecode=2:8300 --change-name=2:root ${DISK}" \
        "mkfs.ext4 -F -L root ${DISK}-part2" \
        "mount ${DISK}-part2 /mnt" \
        "pacstrap -K /mnt base linux linux-firmware sudo networkmanager nano man-db dosfstools e2fsprogs intel-ucode" \
        "arch-chroot /mnt bootctl install --variables=no" \
        "efibootmgr --create --disk ${DISK} --part 1 --label Arch\\ Linux --loader \\\\EFI\\\\systemd\\\\systemd-bootx64.efi" \
        "umount -R /mnt"
    run commands
    [[ "$output" != *"cryptsetup"* ]]
    [[ "$output" != *"btrfs"* ]]
    [[ "$output" != *"mkinitcpio.conf.d"* ]]
}

@test "install: boot entries of the partitions it erased are removed, and only those" {
    # shellcheck disable=SC2329 # replace the readers of the disk and the firmware
    omi::install::disk_partuuids() { printf '%s\n' 'a3065c16-8aec-468a-9ab3-6cbb7824326a'; }
    # shellcheck disable=SC2329
    omi::install::efi_entries() {
        printf 'BootOrder: 0002,0003\n'
        printf 'Boot0002* GRUB\tHD(1,GPT,A3065C16-8AEC-468A-9AB3-6CBB7824326A,0x800,0x200000)/\\EFI\\GRUB\\grubx64.efi\n'
        printf '      dp: 04 01 2a 00\n'
        printf 'Boot0003* Other system\tHD(1,GPT,11111111-2222-3333-4444-555555555555,0x800,0x200000)/\\EFI\\GRUB\\grubx64.efi\n'
    }
    omi::plan::set bootloader systemd-boot
    omi::install::run >/dev/null

    in_order \
        "efibootmgr --bootnum 0002 --delete-bootnum" \
        "arch-chroot /mnt bootctl install --variables=no"
    run commands
    [[ "$output" != *"--bootnum 0003"* ]]
}

@test "install: a new disk has no boot entries to remove" {
    # shellcheck disable=SC2329 # replace the readers of the disk and the firmware
    omi::install::disk_partuuids() { :; }
    # shellcheck disable=SC2329
    omi::install::efi_entries() { printf 'Boot0002* GRUB\tHD(1,GPT,a3065c16-8aec-468a-9ab3-6cbb7824326a)\n'; }
    omi::install::run >/dev/null

    run commands
    [[ "$output" != *"--delete-bootnum"* ]]
}

@test "install: written files are shown for review in simulation" {
    omi::plan::set bootloader systemd-boot
    omi::install::run >/dev/null

    grep -qxF '    | KEYMAP=es' "$OMI_TRANSCRIPT"
    grep -qxF '    | LANG=es_AR.UTF-8' "$OMI_TRANSCRIPT"
    grep -qxF '    | es_AR.UTF-8 UTF-8' "$OMI_TRANSCRIPT"
    grep -qxF '    | en_US.UTF-8 UTF-8' "$OMI_TRANSCRIPT"
    grep -qxF '    | 127.0.1.1 testbox.localdomain testbox' "$OMI_TRANSCRIPT"
    grep -qxF '    | %wheel ALL=(ALL:ALL) ALL' "$OMI_TRANSCRIPT"
    grep -qxF '    | HOOKS=(base systemd autodetect microcode modconf kms keyboard sd-vconsole block sd-encrypt filesystems fsck)' "$OMI_TRANSCRIPT"
    grep -qxF '    | options rd.luks.name=SIMULATED-UUID-ata-TEST_SSD_500_S1-part2=omi-root root=/dev/mapper/omi-root rootflags=subvol=@ rw' "$OMI_TRANSCRIPT"
}

@test "install: secrets never reach the transcript or the log" {
    local log="${BATS_TEST_TMPDIR}/om.log"
    om::log::init "$log"
    omi::install::run >/dev/null

    run grep -c -e 'luks-secret-99' -e 'secrethash' "$OMI_TRANSCRIPT" "$log"
    [[ "$output" == *"install-"*".log:0"* ]]
    [[ "$output" == *"om.log:0"* ]]
}

@test "install: progress shows every step" {
    run omi::install::run
    [ "$status" -eq 0 ]
    [ "$(grep -c '^\[[0-9]*/14\]' <<<"$output")" -eq 14 ]
    [[ "$output" == *"[1/14] Checking the system"* ]]
    [[ "$output" == *"[14/14] Finishing"* ]]
}

@test "install: preflight problems are fatal outside simulation" {
    om::exec::set_dry_run false
    # Guarantee the failure even if the tests ever run as root.
    export OM_SYS_EUID=1000

    omi::install::run >/dev/null || true

    [ "$OMI_INSTALL_FAILED_STEP" = "preflight" ]
    grep -qF 'Preflight: not running as root' "$OMI_TRANSCRIPT"
    run grep -c 'wipefs' "$OMI_TRANSCRIPT"
    [ "$output" = "0" ]
}

@test "install: a failing step stops the engine and cleans up" {
    omi::install::step::packages() { printf 'pacstrap failed\n'; return 1; }

    run omi::install::run
    [ "$status" -eq 1 ]

    omi::install::run >/dev/null || true
    [ "$OMI_INSTALL_FAILED_STEP" = "packages" ]
    grep -qF 'Cleaning up after the failure.' "$OMI_TRANSCRIPT"
    grep -qxF '[dry-run] umount -R /mnt' "$OMI_TRANSCRIPT"
    grep -qxF '[dry-run] cryptsetup close omi-root' "$OMI_TRANSCRIPT"
    run grep -c 'Configuring the system' "$OMI_TRANSCRIPT"
    [ "$output" = "0" ]
}

@test "install: real installations require --experimental-install" {
    om::exec::set_dry_run false
    OMI_EXPERIMENTAL_INSTALL=0

    run omi::install::start </dev/null
    [ "$status" -eq 1 ]
    [[ "$output" == *"Real installations are experimental"* ]]
    [[ "$output" == *"--experimental-install"* ]]
    [[ "$output" != *"Erase disk"* ]]
}

@test "install: missing secrets are asked before installing" {
    omi::secrets::clear

    run omi::install::start <<<$'pw1\npw1\nluks-pass-1\nluks-pass-1\nq\n'
    [[ "$output" == *"Password for alice"* ]]
    [[ "$output" == *"Disk encryption passphrase"* ]]
    [[ "$output" == *"Erase disk (simulation: nothing will be erased)"* ]]
}

@test "packages: the list follows the plan and the CPU vendor" {
    local -a pkgs=()
    omi::plan::set filesystem ext4
    omi::plan::set bootloader systemd-boot
    printf 'vendor_id\t: AuthenticAMD\n' >"${BATS_TEST_TMPDIR}/cpuinfo"

    OM_SYS_CPUINFO="${BATS_TEST_TMPDIR}/cpuinfo" omi::packages::collect pkgs

    [ "${pkgs[*]}" = "base linux linux-firmware sudo networkmanager nano man-db dosfstools e2fsprogs amd-ucode" ]
}
