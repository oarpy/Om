#!/usr/bin/env bash
# modules/omi/installation/keyboard.sh — keyboard layout of graphical sessions.
#
# Graphical sessions do not read the console keymap (vconsole.conf). OMI
# translates it to an XKB layout with systemd's kbd-model-map, the table that
# `localectl set-keymap` uses, and writes:
#   - /etc/X11/xorg.conf.d/00-keyboard.conf, the file systemd-localed writes
#     and reads (Xorg, and the login managers and desktops that ask localed)
#   - for environments with keyboard=sway, a Sway include with the same layout
#
# Test hook: OMI_KBD_MODEL_MAP (path of the table).

readonly OMI_XORG_KEYBOARD_FILE="/etc/X11/xorg.conf.d/00-keyboard.conf"
readonly OMI_SWAY_KEYBOARD_FILE="/etc/sway/config.d/10-omi-keyboard.conf"

# The new system's table; in simulation the target does not exist, so the
# live system's is used.
omi::keyboard::_map_file() {
    local target_map="${OMI_TARGET}/usr/share/systemd/kbd-model-map"

    if [[ -n "${OMI_KBD_MODEL_MAP:-}" ]]; then
        printf '%s' "$OMI_KBD_MODEL_MAP"
    elif [[ -r "$target_map" ]]; then
        printf '%s' "$target_map"
    else
        printf '%s' /usr/share/systemd/kbd-model-map
    fi
}

# omi::keyboard::xkb <keymap> <assoc_var>
#   Fills layout, model, variant and options ("" when the table says "-").
#   Returns 1 when the keymap is not in the table or the table is missing.
omi::keyboard::xkb() {
    local keymap="$1" file console layout model variant options _rest
    local -n __kx_out="$2"

    file="$(omi::keyboard::_map_file)"
    [[ -r "$file" ]] || return 1
    while read -r console layout model variant options _rest; do
        [[ -z "$console" || "$console" == \#* || "$console" != "$keymap" ]] && continue
        [[ "$variant" == "-" ]] && variant=""
        [[ "$options" == "-" ]] && options=""
        __kx_out=([layout]="$layout" [model]="$model" [variant]="$variant" [options]="$options")
        return 0
    done <"$file"
    return 1
}

# omi::keyboard::xorg_conf <assoc_var> — prints the Xorg InputClass file.
omi::keyboard::xorg_conf() {
    local -n __kc_xkb="$1"

    printf '# Keyboard layout chosen in OMI, in the format systemd-localed writes.\n'
    printf '# Change it with: localectl set-x11-keymap <layout>\n'
    printf 'Section "InputClass"\n'
    printf '        Identifier "system-keyboard"\n'
    printf '        MatchIsKeyboard "on"\n'
    printf '        Option "XkbLayout" "%s"\n' "${__kc_xkb[layout]}"
    [[ -n "${__kc_xkb[model]:-}" ]] && printf '        Option "XkbModel" "%s"\n' "${__kc_xkb[model]}"
    [[ -n "${__kc_xkb[variant]:-}" ]] && printf '        Option "XkbVariant" "%s"\n' "${__kc_xkb[variant]}"
    [[ -n "${__kc_xkb[options]:-}" ]] && printf '        Option "XkbOptions" "%s"\n' "${__kc_xkb[options]}"
    printf 'EndSection\n'
}

# omi::keyboard::sway_conf <assoc_var> — prints a Sway include for every keyboard.
# XKB options are left out: the table's are for Xorg (terminate the server).
omi::keyboard::sway_conf() {
    local -n __ks_xkb="$1"

    printf '# Keyboard layout chosen in OMI.\n'
    printf 'input type:keyboard {\n'
    printf '    xkb_layout %s\n' "${__ks_xkb[layout]}"
    [[ -n "${__ks_xkb[model]:-}" ]] && printf '    xkb_model %s\n' "${__ks_xkb[model]}"
    [[ -n "${__ks_xkb[variant]:-}" ]] && printf '    xkb_variant %s\n' "${__ks_xkb[variant]}"
    printf '}\n'
}

# omi::install::keyboard — writes the files for the plan's keymap and
# environment. An unknown keymap only leaves graphical sessions on their default.
omi::install::keyboard() {
    local keymap environment
    # shellcheck disable=SC2034 # filled and read through namerefs
    local -A xkb=()

    keymap="$(omi::plan::get keymap)"
    environment="$(omi::plan::get environment)"
    if ! omi::keyboard::xkb "$keymap" xkb; then
        printf 'No graphical keyboard layout is known for %s: graphical sessions will use their default.\n' "$keymap"
        om::log::warn "keyboard: no XKB layout for keymap ${keymap}"
        return 0
    fi

    omi::install::write_file "$OMI_XORG_KEYBOARD_FILE" 0644 "$(omi::keyboard::xorg_conf xkb)"$'\n' || return 1
    case "$(omi::catalog::env "$environment" keyboard)" in
        sway)
            omi::install::write_file "$OMI_SWAY_KEYBOARD_FILE" 0644 "$(omi::keyboard::sway_conf xkb)"$'\n' || return 1
            ;;
    esac
}
