#!/usr/bin/env bats
# OMI disks: detection, eligibility, stable identifiers and the layout.
# Uses the fake lsblk and /dev/disk tree from tests/fixtures/omi.

load ../test_helper

setup() {
    om_test_env
    om_load_omi
    omi::disks::probe
}

@test "disks: every lsblk disk is listed in order; partitions and roms are not" {
    [ "${OMI_DISK_PATHS[*]}" = "/dev/sda /dev/sdb /dev/nvme0n1 /dev/sdc /dev/zram0 /dev/vda /dev/sdd /dev/sde" ]
}

@test "disks: metadata is decoded from lsblk pairs" {
    [ "$(omi::disks::get /dev/sda model)" = "TEST SSD 500" ]
    [ "$(omi::disks::get /dev/sda size)" = "500107862016" ]
    [ "$(omi::disks::label /dev/sda)" = "TEST SSD 500  465.7 GiB  sata" ]
    [ "$(omi::disks::get /dev/nvme0n1 children)" = "nvme0n1p1 vfat 1.0 GiB, nvme0n1p2 crypto_LUKS 930.5 GiB, cryptroot btrfs 930.4 GiB" ]
}

@test "disks: stable ids prefer by-id, skip partitions and eui links, fall back to by-path" {
    [ "$(omi::disks::get /dev/sda id)" = "/dev/disk/by-id/ata-TEST_SSD_500_S1" ]
    [ "$(omi::disks::get /dev/nvme0n1 id)" = "/dev/disk/by-id/nvme-TEST_NVME_1TB_S3" ]
    [ "$(omi::disks::get /dev/vda id)" = "/dev/disk/by-path/pci-0000:00:05.0" ]
    [ -z "$(omi::disks::get /dev/sdd id)" ]
    [ "$(omi::disks::find_by_id /dev/disk/by-id/ata-TEST_SSD_500_S1)" = "/dev/sda" ]
    run omi::disks::find_by_id /dev/disk/by-id/missing
    [ "$status" -eq 1 ]
}

@test "disks: only empty, writable, large enough disks with a stable id are eligible" {
    [ "$(omi::disks::get /dev/sda eligible)" = "true" ]
    [ "$(omi::disks::get /dev/vda eligible)" = "true" ]
    for dev in /dev/sdb /dev/nvme0n1 /dev/sdc /dev/zram0 /dev/sdd /dev/sde; do
        [ "$(omi::disks::get "$dev" eligible)" = "false" ]
    done
}

@test "disks: the reason explains every rejection" {
    [ "$(omi::disks::get /dev/sdb in_use)" = "in use (/mnt/data is mounted)" ]
    [ "$(omi::disks::get /dev/nvme0n1 in_use)" = "has an open crypt volume" ]
    [ "$(omi::disks::get /dev/sdc in_use)" = "is the installation medium" ]
    [ "$(omi::disks::get /dev/sdc reason)" = "smaller than 20.0 GiB" ]
    [ "$(omi::disks::get /dev/zram0 reason)" = "compressed RAM device" ]
    [ "$(omi::disks::get /dev/sdd reason)" = "no stable identifier in /dev/disk/by-id or by-path" ]
    [ "$(omi::disks::get /dev/sde reason)" = "read-only device" ]
}

@test "disks: in-use disks are usable only in simulation; hard limits never" {
    omi::disks::usable /dev/sda install
    run omi::disks::usable /dev/sdb install
    [ "$status" -eq 1 ]
    [ "$output" = "in use (/mnt/data is mounted)" ]
    omi::disks::usable /dev/sdb simulate

    run omi::disks::usable /dev/sde simulate
    [ "$status" -eq 1 ]
    run omi::disks::usable /dev/sdc simulate
    [ "$status" -eq 1 ]
}

@test "disks: the installation medium is detected even when it is large enough" {
    OMI_MIN_DISK_BYTES=1 omi::disks::probe
    [ -z "$(omi::disks::get /dev/sdc reason)" ]
    run omi::disks::usable /dev/sdc install
    [ "$status" -eq 1 ]
    [ "$output" = "is the installation medium" ]
}

@test "disks: human sizes use binary units" {
    [ "$(omi::disks::human_size 512)" = "512 B" ]
    [ "$(omi::disks::human_size 1073741824)" = "1.0 GiB" ]
    [ "$(omi::disks::human_size 1000204886016)" = "931.5 GiB" ]
    [ "$(omi::disks::human_size 2199023255552)" = "2.0 TiB" ]
}

@test "disks: probe fails cleanly without lsblk" {
    PATH="/nonexistent" run omi::disks::probe
    [ "$status" -eq 1 ]
}

@test "layout: partitions are addressed through the stable id" {
    [ "$(omi::layout::partition /dev/disk/by-id/ata-X 2)" = "/dev/disk/by-id/ata-X-part2" ]
}

@test "layout: ext4 without encryption" {
    local -a lines=()
    omi::plan::reset
    omi::plan::set disk /dev/disk/by-id/ata-TEST_SSD_500_S1

    omi::layout::describe lines

    [ "${lines[0]}" = "GPT partition table on TEST SSD 500  465.7 GiB  sata - the whole disk is erased" ]
    [ "${lines[1]}" = "Partition 1: EFI system, 1.0 GiB, FAT32, mounted at /boot" ]
    [ "${lines[2]}" = "Partition 2: about 464.7 GiB, ext4, mounted at /" ]
    [ "${#lines[@]}" -eq 3 ]
}

@test "layout: btrfs inside LUKS lists the subvolumes" {
    local -a lines=()
    omi::plan::reset
    omi::plan::set disk /dev/disk/by-id/ata-TEST_SSD_500_S1
    omi::plan::set filesystem btrfs
    omi::plan::set encrypt true

    omi::layout::describe lines

    [ "${lines[2]}" = "Partition 2: about 464.7 GiB, LUKS2 encrypted, btrfs inside, mounted at /" ]
    [ "${lines[3]}" = "Btrfs subvolumes: @ (/), @home (/home), @log (/var/log), @pkg (/var/cache/pacman/pkg), @snapshots (/.snapshots)" ]
}

@test "plan: disk validation depends on the mode" {
    local -a errors=()
    omi::plan::load "${OM_FIXTURES}/omi/valid-plan.conf" errors

    omi::plan::set disk /dev/disk/by-id/ata-TEST_HDD_250_S2
    omi::plan::validate errors || true
    [[ "${errors[*]}" == *"disk: /dev/disk/by-id/ata-TEST_HDD_250_S2 cannot be used: in use (/mnt/data is mounted)"* ]]

    om::exec::set_dry_run true
    omi::plan::validate errors

    omi::plan::set disk /dev/disk/by-id/ata-GONE
    omi::plan::validate errors || true
    [[ "${errors[*]}" == *"is not present on this system"* ]]

    omi::plan::set disk /dev/sda
    omi::plan::validate errors || true
    [[ "${errors[*]}" == *"is not a /dev/disk/by-id or by-path link"* ]]
}

erase_setup() {
    # shellcheck source=modules/omi/tui/confirm-erase.sh
    source "${OMI_DIR}/tui/confirm-erase.sh"
    omi::plan::load "${OM_FIXTURES}/omi/valid-plan.conf" errors
}

@test "confirm erase: shows identity, contents and layout; exact text confirms" {
    local -a errors=()
    erase_setup

    run omi::confirm::erase <<<'ERASE sda'
    [ "$status" -eq 0 ]
    [[ "$output" == *"Disk:     TEST SSD 500  465.7 GiB  sata"* ]]
    [[ "$output" == *"ID:       /dev/disk/by-id/ata-TEST_SSD_500_S1"* ]]
    [[ "$output" == *"Serial:   S1"* ]]
    [[ "$output" == *"Contents: empty"* ]]
    [[ "$output" == *"ALL DATA ON THIS DISK WILL BE PERMANENTLY ERASED."* ]]
    [[ "$output" == *"LUKS2 encrypted, btrfs inside"* ]]
    [[ "$output" == *"Type 'ERASE sda' to confirm"* ]]
}

@test "confirm erase: anything else cancels" {
    local -a errors=()
    erase_setup

    for answer in 'erase sda' 'ERASE' 'ERASE sdb' 'yes' ''; do
        run omi::confirm::erase <<<"$answer"
        [ "$status" -eq 1 ]
    done
}

@test "confirm erase: refuses a disk that became unusable" {
    local -a errors=()
    erase_setup
    omi::plan::set disk /dev/disk/by-id/ata-TEST_HDD_250_S2

    run omi::confirm::erase <<<'ERASE sdb'
    [ "$status" -eq 1 ]
    [[ "$output" == *"cannot be used: in use (/mnt/data is mounted)"* ]]
    [[ "$output" != *"Type 'ERASE"* ]]
}
