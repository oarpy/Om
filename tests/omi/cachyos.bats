#!/usr/bin/env bats
# OMI CachyOS adapter: CPU level, repositories and the simulated install.

# Literal crypt hashes are single-quoted on purpose; globals are read by the code under test.
# shellcheck disable=SC2016,SC2034

load ../test_helper

DISK="/dev/disk/by-id/ata-TEST_SSD_500_S1"

setup() {
    om_test_env
    om_load_omi
    om::exec::set_dry_run true
    local -a errors=()
    omi::plan::load "${OM_FIXTURES}/omi/valid-plan.conf" errors
    omi::plan::apply_distro cachyos
    omi::secrets::set user_password_hash '$6$salt$hash'
    omi::secrets::set luks_passphrase 'luks-secret-99'
}

@test "catalog: kernel and keyring mode per distribution" {
    [ "$(omi::catalog::distro archlinux kernel)" = "linux" ]
    [ "$(omi::catalog::distro archlinux pacstrap_keyring)" = "fresh" ]
    [ "$(omi::catalog::distro cachyos kernel)" = "linux-cachyos" ]
    [ "$(omi::catalog::distro cachyos pacstrap_keyring)" = "host" ]
    [ "$(omi::catalog::distro cachyos default_filesystem)" = "btrfs" ]
}

@test "cachyos: CPU level comes from the loader; v4 needs AVX-512" {
    local avx="${BATS_TEST_TMPDIR}/cpuinfo-avx512"
    printf 'vendor_id\t: AuthenticAMD\nflags\t\t: fpu sse2 avx2 avx512f\n' >"$avx"

    [ "$(OMI_TEST_LEVELS='v3 v2' omi::distro::cachyos::cpu_level)" = "v3" ]
    [ "$(OMI_TEST_LEVELS='v4 v3 v2' OM_SYS_CPUINFO="$avx" omi::distro::cachyos::cpu_level)" = "v4" ]
    # Reports v4 but has no AVX-512 (fixture cpuinfo has no flags line).
    [ "$(OMI_TEST_LEVELS='v4 v3 v2' omi::distro::cachyos::cpu_level)" = "v3" ]
    [ "$(OMI_TEST_LEVELS='v2' omi::distro::cachyos::cpu_level)" = "x86-64" ]
    [ "$(OMI_LDSO=/nonexistent omi::distro::cachyos::cpu_level)" = "x86-64" ]
}

@test "cachyos: repository sections for each level" {
    run omi::distro::cachyos::repo_block v3
    [ "${lines[0]}" = "[cachyos-v3]" ]
    [ "${lines[1]}" = "Include = /etc/pacman.d/cachyos-v3-mirrorlist" ]
    [ "${lines[2]}" = "[cachyos-core-v3]" ]
    [ "${lines[4]}" = "[cachyos-extra-v3]" ]
    [ "${lines[6]}" = "[cachyos]" ]
    [ "${lines[7]}" = "Include = /etc/pacman.d/cachyos-mirrorlist" ]

    run omi::distro::cachyos::repo_block x86-64
    [ "$output" = $'[cachyos]\nInclude = /etc/pacman.d/cachyos-mirrorlist' ]
}

@test "pacman: repositories go right before [core], and re-applying replaces them" {
    local conf once twice
    conf="$(<"${OM_FIXTURES}/omi/pacman.conf")"

    once="$(omi::pacman::with_repos "$conf" $'[test]\nServer = https://example.invalid')"
    twice="$(omi::pacman::with_repos "$once" $'[test]\nServer = https://example.invalid')"

    [ "$once" = "$twice" ]
    [ "$(grep -c '^\[test\]' <<<"$twice")" -eq 1 ]
    run grep -n -e '^\[test\]' -e '^\[core\]' -e '^\[options\]' <<<"$once"
    [ "${lines[0]#*:}" = "[options]" ]
    [ "${lines[1]#*:}" = "[test]" ]
    [ "${lines[2]#*:}" = "[core]" ]
}

@test "pacman: a configuration without [core] is rejected" {
    run omi::pacman::with_repos $'[options]\nArchitecture = auto' '[test]'
    [ "$status" -eq 1 ]
}

@test "cachyos: pacman architectures for each level" {
    [ "$(omi::distro::cachyos::architectures v4)" = "x86_64 x86_64_v3 x86_64_v4" ]
    [ "$(omi::distro::cachyos::architectures v3)" = "x86_64 x86_64_v3" ]
    [ "$(omi::distro::cachyos::architectures x86-64)" = "auto" ]
}

@test "pacman: the Architecture option of [options] is replaced, and re-applying keeps one" {
    local conf once twice
    conf="$(<"${OM_FIXTURES}/omi/pacman.conf")"

    once="$(omi::pacman::with_architecture "$conf" "x86_64 x86_64_v3")"
    twice="$(omi::pacman::with_architecture "$once" "x86_64 x86_64_v3")"

    [ "$once" = "$twice" ]
    [ "$(grep -c '^Architecture' <<<"$once")" -eq 1 ]
    grep -qx 'Architecture = x86_64 x86_64_v3' <<<"$once"
    grep -qx 'SigLevel = Required DatabaseOptional' <<<"$once"
    grep -qx '\[core\]' <<<"$once"
}

@test "pacman: a commented or missing Architecture option is set inside [options]" {
    run omi::pacman::with_architecture $'[options]\n#Architecture = auto\n\n[core]\nInclude = x' "x86_64 x86_64_v4"
    [ "$status" -eq 0 ]
    [ "${lines[1]}" = "Architecture = x86_64 x86_64_v4" ]
    [[ "$output" != *"#Architecture"* ]]

    run omi::pacman::with_architecture $'[options]\nSigLevel = Required\n\n[core]\nArchitecture = keep' "x86_64 x86_64_v3"
    [ "$status" -eq 0 ]
    run grep -n '^Architecture' <<<"$output"
    [ "${lines[0]#*:}" = "Architecture = x86_64 x86_64_v3" ]
    [ "${lines[1]#*:}" = "Architecture = keep" ]
    [ "${lines[0]%%:*}" -lt 4 ]
}

@test "pacman: a configuration without [options] is rejected" {
    run omi::pacman::with_architecture $'[core]\nInclude = x' "x86_64"
    [ "$status" -eq 1 ]
}

@test "install: CachyOS sets up its repositories before pacstrap" {
    omi::install::run >/dev/null

    local conf="${OM_FIXTURES}/omi/pacman.conf"
    commands() { sed -n 's/^\[dry-run\] //p' "$OMI_TRANSCRIPT"; }
    run commands
    [[ "$output" == *"pacman-key --recv-keys F3B607488DB35A47 --keyserver keyserver.ubuntu.com"* ]]
    [[ "$output" == *"pacman-key --lsign-key F3B607488DB35A47"* ]]
    [[ "$output" == *"install -D -m 0644 /dev/stdin ${conf} <<< [stdin redacted]"* ]]
    [[ "$output" == *"pacman -Sy --noconfirm --needed cachyos-keyring cachyos-mirrorlist cachyos-v3-mirrorlist cachyos-v4-mirrorlist"* ]]
    [[ "$output" == *"pacstrap /mnt base linux-cachyos linux-firmware sudo networkmanager nano man-db cachyos-keyring cachyos-mirrorlist cachyos-v3-mirrorlist cachyos-v4-mirrorlist cachyos-settings dosfstools btrfs-progs"* ]]
    [[ "$output" != *"pacstrap -K"* ]]
    [[ "$output" == *"arch-chroot /mnt pacman-key --populate archlinux cachyos"* ]]

    # Bootstrap block first, then the level-specific block (both shown).
    grep -qxF '    | Server = https://mirror.cachyos.org/repo/$arch/$repo' "$OMI_TRANSCRIPT"
    grep -qxF '    | [cachyos-v3]' "$OMI_TRANSCRIPT"
    grep -qxF '    | Include = /etc/pacman.d/cachyos-v3-mirrorlist' "$OMI_TRANSCRIPT"
    # Arch's pacman (live system and pacstrap) must accept x86_64_v3 packages.
    grep -qxF '    | Architecture = x86_64 x86_64_v3' "$OMI_TRANSCRIPT"
}

@test "install: CachyOS boot entry uses the CachyOS kernel" {
    omi::plan::set bootloader systemd-boot
    omi::install::run >/dev/null

    grep -qxF '    | title   CachyOS' "$OMI_TRANSCRIPT"
    grep -qxF '    | linux   /vmlinuz-linux-cachyos' "$OMI_TRANSCRIPT"
    grep -qxF '    | initrd  /initramfs-linux-cachyos.img' "$OMI_TRANSCRIPT"
}

@test "install: simulation never modifies the live pacman.conf" {
    local before
    before="$(sha256sum "${OM_FIXTURES}/omi/pacman.conf")"
    omi::install::run >/dev/null
    [ "$(sha256sum "${OM_FIXTURES}/omi/pacman.conf")" = "$before" ]
}

@test "install: Arch still uses a fresh keyring and the stock kernel" {
    omi::plan::apply_distro archlinux
    omi::plan::set bootloader systemd-boot
    omi::install::run >/dev/null

    grep -qF '[dry-run] pacstrap -K /mnt base linux ' "$OMI_TRANSCRIPT"
    grep -qxF '    | linux   /vmlinuz-linux' "$OMI_TRANSCRIPT"
    run grep -c 'pacman-key --recv-keys' "$OMI_TRANSCRIPT"
    [ "$output" = "0" ]
}

@test "omi: CachyOS can be chosen in the wizard and defaults to btrfs" {
    run "${OM_TEST_ROOT}/modules/omi/main.sh" --export-plan "${BATS_TEST_TMPDIR}/plan.conf" \
        <<<$'2\n\n\n\n\nalice\npw\npw\n1\n1\n1\n1\n1\n2\n1\n'
    [ "$status" -eq 0 ]
    [[ "$output" == *"2) CachyOS - Arch-based distribution with optimized repositories and kernels"* ]]
    grep -qx 'distro=cachyos' "${BATS_TEST_TMPDIR}/plan.conf"
    grep -qx 'filesystem=btrfs' "${BATS_TEST_TMPDIR}/plan.conf"
}
