#!/usr/bin/env bats
# OMI keyboard layout for graphical sessions (XKB from the console keymap).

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

@test "keyboard: the console keymap is translated with systemd's table" {
    local -A xkb=()
    omi::keyboard::xkb es xkb
    [ "${xkb[layout]}" = "es" ]
    [ "${xkb[model]}" = "pc105" ]
    [ "${xkb[variant]}" = "" ]
    [ "${xkb[options]}" = "terminate:ctrl_alt_bksp" ]

    xkb=()
    omi::keyboard::xkb la-latin1 xkb
    [ "${xkb[layout]}" = "latam" ]

    xkb=()
    omi::keyboard::xkb dvorak xkb
    [ "${xkb[layout]}" = "us" ]
    [ "${xkb[variant]}" = "dvorak" ]
}

@test "keyboard: an unknown keymap or a missing table has no layout" {
    local -A xkb=()
    run omi::keyboard::xkb no-such-keymap xkb
    [ "$status" -eq 1 ]
    OMI_KBD_MODEL_MAP=/nonexistent run omi::keyboard::xkb es xkb
    [ "$status" -eq 1 ]
}

@test "keyboard: the Xorg file is what systemd-localed writes" {
    local -A xkb=([layout]=us [model]=pc105 [variant]=dvorak [options]=terminate:ctrl_alt_bksp)
    run omi::keyboard::xorg_conf xkb
    [ "$status" -eq 0 ]
    [[ "$output" == *'Section "InputClass"'* ]]
    [[ "$output" == *'Identifier "system-keyboard"'* ]]
    [[ "$output" == *'MatchIsKeyboard "on"'* ]]
    [[ "$output" == *'Option "XkbLayout" "us"'* ]]
    [[ "$output" == *'Option "XkbModel" "pc105"'* ]]
    [[ "$output" == *'Option "XkbVariant" "dvorak"'* ]]
    [[ "$output" == *'Option "XkbOptions" "terminate:ctrl_alt_bksp"'* ]]
    [[ "$output" == *'EndSection' ]]

    xkb=([layout]=es [model]=pc105 [variant]="" [options]="")
    run omi::keyboard::xorg_conf xkb
    [[ "$output" != *"XkbVariant"* ]]
    [[ "$output" != *"XkbOptions"* ]]
}

@test "keyboard: the Sway file sets the same layout for every keyboard" {
    local -A xkb=([layout]=us [model]=pc105 [variant]=dvorak [options]=terminate:ctrl_alt_bksp)
    run omi::keyboard::sway_conf xkb
    [[ "$output" == *"input type:keyboard {"* ]]
    [[ "$output" == *"    xkb_layout us"* ]]
    [[ "$output" == *"    xkb_model pc105"* ]]
    [[ "$output" == *"    xkb_variant dvorak"* ]]
    [[ "$output" != *"terminate"* ]]
}

@test "install: every installation gets the Xorg keyboard file" {
    omi::plan::set environment minimal
    omi::install::run >/dev/null

    grep -qF '[dry-run] install -D -m 0644 /dev/stdin /mnt/etc/X11/xorg.conf.d/00-keyboard.conf' "$OMI_TRANSCRIPT"
    grep -qxF '    |         Option "XkbLayout" "es"' "$OMI_TRANSCRIPT"
    run grep -c 'sway/config.d' "$OMI_TRANSCRIPT"
    [ "$output" = "0" ]
}

@test "install: the tiling profile also gets the Sway keyboard file" {
    omi::plan::set environment tiling
    omi::install::run >/dev/null

    grep -qF '[dry-run] install -D -m 0644 /dev/stdin /mnt/etc/sway/config.d/10-omi-keyboard.conf' "$OMI_TRANSCRIPT"
    grep -qxF '    |     xkb_layout es' "$OMI_TRANSCRIPT"
}

@test "install: an unknown keymap does not stop the installation" {
    omi::plan::set keymap no-such-keymap
    omi::plan::set environment tiling
    omi::install::run >/dev/null
    grep -qF "No graphical keyboard layout is known for no-such-keymap" "$OMI_TRANSCRIPT"
    run grep -c -e 'xorg.conf.d' -e 'sway/config.d' "$OMI_TRANSCRIPT"
    [ "$output" = "0" ]
}

@test "catalog: tiling asks for the Sway keyboard file; other values are rejected" {
    [ "$(omi::catalog::env tiling keyboard)" = "sway" ]
    [ "$(omi::catalog::env desktop keyboard)" = "" ]

    local dir="${BATS_TEST_TMPDIR}/omi"
    mkdir -p "$dir/environments/odd" "$dir/distros"
    printf 'id=odd\nname=Odd\ndescription=x\norder=1\navailable=true\nkeyboard=gnome\n' \
        >"$dir/environments/odd/environment.conf"
    omi::catalog::load "$dir"
    [[ " ${OMI_ENV_IDS[*]} " != *" odd "* ]]
    [[ "${OMI_CATALOG_ERRORS[*]}" == *"keyboard"* ]]
}
