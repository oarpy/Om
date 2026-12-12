#!/usr/bin/env bats
# OMI environment profiles: Minimal, Desktop (KDE Plasma) and Tiling (Sway).

# Literal crypt hashes are single-quoted on purpose; globals are read by the code under test.
# shellcheck disable=SC2016,SC2034

load ../test_helper

setup() {
    om_test_env
    om_load_omi
    om::exec::set_dry_run true
    local -a errors=()
    omi::plan::load "${OM_FIXTURES}/omi/valid-plan.conf" errors
    omi::secrets::set user_password_hash '$6$salt$hash'
    omi::secrets::set luks_passphrase 'luks-secret-99'
}

@test "environments: every profile is available with its services" {
    local id
    for id in minimal desktop tiling; do
        [ "$(omi::catalog::env "$id" available)" = "true" ]
    done
    [ -z "$(omi::catalog::env minimal services)" ]
    [ "$(omi::catalog::env desktop services)" = "plasmalogin.service" ]
    [ "$(omi::catalog::env tiling services)" = "greetd.service" ]
}

@test "environments: an unavailable profile is rejected by validation" {
    local -a errors=()
    OMI_ENVS["tiling:available"]="false"
    OMI_ENVS["tiling:unavailable_reason"]="testing"
    omi::plan::set environment tiling

    omi::plan::validate errors || true
    [[ "${errors[*]}" == *"environment: tiling is not available (testing)"* ]]
}

@test "packages: Desktop adds stock KDE Plasma, audio and fonts" {
    local -a pkgs=()
    omi::plan::set environment desktop
    omi::packages::collect pkgs

    [[ " ${pkgs[*]} " == *" plasma-meta konsole dolphin pipewire pipewire-pulse pipewire-alsa wireplumber noto-fonts noto-fonts-emoji xdg-user-dirs "* ]]
    [[ " ${pkgs[*]} " == *" base linux "* ]]
}

@test "packages: Tiling adds Sway, greetd with tuigreet, audio and fonts" {
    local -a pkgs=()
    omi::plan::set environment tiling
    omi::packages::collect pkgs

    [[ " ${pkgs[*]} " == *" sway swaybg swayidle swaylock foot wmenu xdg-desktop-portal-wlr polkit greetd greetd-tuigreet "* ]]
    [[ " ${pkgs[*]} " == *" pipewire "* ]]
}

@test "packages: Minimal adds nothing" {
    local -a pkgs=()
    omi::plan::set environment minimal
    omi::packages::collect pkgs

    [ "${pkgs[*]}" = "base linux linux-firmware sudo networkmanager nano man-db dosfstools btrfs-progs grub efibootmgr intel-ucode" ]
}

@test "install: Desktop enables the Plasma login manager" {
    omi::plan::set environment desktop
    omi::install::run >/dev/null

    grep -qF '[dry-run] arch-chroot /mnt systemctl enable plasmalogin.service' "$OMI_TRANSCRIPT"
    grep -qF 'plasma-meta' "$OMI_TRANSCRIPT"
}

@test "install: Tiling writes the greetd configuration and enables greetd" {
    omi::plan::set environment tiling
    omi::install::run >/dev/null

    grep -qxF '[dry-run] install -D -m 0644 /dev/stdin /mnt/etc/greetd/config.toml <<< [stdin redacted]' "$OMI_TRANSCRIPT"
    grep -qxF '    | command = "tuigreet --time --remember --asterisks --cmd sway"' "$OMI_TRANSCRIPT"
    grep -qxF '    | user = "greeter"' "$OMI_TRANSCRIPT"
    grep -qF '[dry-run] arch-chroot /mnt systemctl enable greetd.service' "$OMI_TRANSCRIPT"
}

@test "install: Minimal enables no environment service" {
    omi::install::run >/dev/null
    grep -qF 'No services to enable for this environment.' "$OMI_TRANSCRIPT"
}

@test "omi: the environment step offers all three profiles" {
    run "${OM_TEST_ROOT}/modules/omi/main.sh" --export-plan "${BATS_TEST_TMPDIR}/plan.conf" \
        <<<$'1\n\n\n\n\nalice\npw\npw\n3\n1\n1\n1\n1\n1\n1\n'
    [ "$status" -eq 0 ]
    [[ "$output" == *"2) Desktop (KDE Plasma) - Wayland desktop environment with stock KDE Plasma"* ]]
    [[ "$output" == *"3) Tiling (Sway) - Wayland tiling window manager with stock Sway"* ]]
    [[ "$output" != *"unavailable: coming in phase 2.5"* ]]
    grep -qx 'environment=tiling' "${BATS_TEST_TMPDIR}/plan.conf"
}
