#!/usr/bin/env bash
# modules/omi/plan/validate.sh — rules for every plan value.
# Requires: Bash >= 4.4, OM shared layer, modules/omi/catalog.sh,
#           modules/omi/plan/sources.sh.
#
# Field validators take the value as $1 and return 0 when valid, so they can
# be passed to om::ui::input. omi::plan::validate checks a whole plan,
# including the relations between fields.

[[ -n "${__OMI_VALIDATE_LOADED:-}" ]] && return 0
__OMI_VALIDATE_LOADED=1

# Accounts created by the base system or common packages.
readonly -a OMI_RESERVED_USERNAMES=(
    root bin daemon mail ftp http nobody dbus uuidd dhcpcd git avahi polkitd
    rtkit tss colord sddm gdm greeter alpm brltty cups usbmux geoclue
)

# RFC 1123 host name label, lowercase.
omi::validate::hostname() {
    [[ "${1:-}" =~ ^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?$ ]]
}

omi::validate::username() {
    local name="${1:-}" reserved
    [[ "$name" =~ ^[a-z_][a-z0-9_-]{0,31}$ ]] || return 1
    [[ "$name" != systemd-* ]] || return 1
    for reserved in "${OMI_RESERVED_USERNAMES[@]}"; do
        [[ "$name" != "$reserved" ]] || return 1
    done
}

# Passwords: any non-empty single line.
omi::validate::password() {
    [[ -n "${1:-}" && "$1" != *$'\n'* ]]
}

omi::validate::keymap() {
    [[ "${1:-}" =~ ^[A-Za-z0-9_.+-]+$ ]] && omi::sources::contains OMI_SRC_KEYMAPS "$1"
}

omi::validate::locale() {
    [[ "${1:-}" =~ ^[A-Za-z0-9_.@-]+$ ]] && omi::sources::contains OMI_SRC_LOCALES "$1"
}

omi::validate::timezone() {
    [[ "${1:-}" =~ ^[A-Za-z0-9_+/-]+$ ]] && omi::sources::contains OMI_SRC_TIMEZONES "$1"
}

# omi::plan::validate <errors_array_var> — validates OMI_PLAN; 0 when clean.
omi::plan::validate() {
    local -n __pv_errors="$1"
    local distro environment bootloader
    local -a allowed=()

    __pv_errors=()

    distro="$(omi::plan::get distro)"
    if [[ -z "$(omi::catalog::distro "$distro" id)" ]]; then
        __pv_errors+=("distro: unknown distribution '${distro}'")
    elif [[ "$(omi::catalog::distro "$distro" available)" != "true" ]]; then
        __pv_errors+=("distro: ${distro} is not available ($(omi::catalog::distro "$distro" unavailable_reason))")
    fi

    omi::validate::keymap "$(omi::plan::get keymap)" \
        || __pv_errors+=("keymap: '$(omi::plan::get keymap)' is not a known console keymap")
    omi::validate::locale "$(omi::plan::get locale)" \
        || __pv_errors+=("locale: '$(omi::plan::get locale)' is not a supported UTF-8 locale")
    omi::validate::timezone "$(omi::plan::get timezone)" \
        || __pv_errors+=("timezone: '$(omi::plan::get timezone)' is not a known time zone")
    omi::validate::hostname "$(omi::plan::get hostname)" \
        || __pv_errors+=("hostname: '$(omi::plan::get hostname)' is not a valid host name")
    omi::validate::username "$(omi::plan::get username)" \
        || __pv_errors+=("username: '$(omi::plan::get username)' is not a valid user name")

    # Environment and bootloader depend on the distribution.
    if [[ -n "$(omi::catalog::distro "$distro" id)" ]]; then
        environment="$(omi::plan::get environment)"
        omi::catalog::distro_list "$distro" environments allowed
        if (( ${#allowed[@]} == 0 )); then
            [[ -z "$environment" ]] \
                || __pv_errors+=("environment: ${distro} defines its own environment; leave it empty")
        elif ! omi::catalog::distro_allows "$distro" environments "$environment"; then
            __pv_errors+=("environment: '${environment}' is not offered for ${distro}")
        fi

        bootloader="$(omi::plan::get bootloader)"
        omi::catalog::distro_allows "$distro" bootloaders "$bootloader" \
            || __pv_errors+=("bootloader: '${bootloader}' is not offered for ${distro}")
    fi

    (( ${#__pv_errors[@]} == 0 ))
}
