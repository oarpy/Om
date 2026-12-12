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

# Disk encryption passphrases: at least 8 characters, single line.
omi::validate::passphrase() {
    omi::validate::password "${1:-}" && (( ${#1} >= 8 ))
}

# A partition size in whole GiB: digits only, no leading zero. Range checks
# against the disk are made by omi::plan::validate.
omi::validate::size_gib() {
    [[ "${1:-}" =~ ^[1-9][0-9]{0,5}$ ]]
}

# omi::validate::size_in_range <value> — used by the wizard, which sets
# OMI_SIZE_MIN and OMI_SIZE_MAX (GiB) for the partition it is asking about.
omi::validate::size_in_range() {
    omi::validate::size_gib "${1:-}" && (( $1 >= OMI_SIZE_MIN && $1 <= OMI_SIZE_MAX ))
}

# Stable disk link as stored in the plan.
omi::validate::disk_id() {
    [[ "${1:-}" =~ ^/dev/disk/by-(id|path)/[A-Za-z0-9._:+@-]+$ ]]
}

# Mode for disk checks: simulation accepts disks that are only "in use".
omi::validate::disk_mode() {
    if om::exec::is_dry_run; then
        printf 'simulate'
    else
        printf 'install'
    fi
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
        elif [[ "$(omi::catalog::env "$environment" available)" != "true" ]]; then
            __pv_errors+=("environment: ${environment} is not available ($(omi::catalog::env "$environment" unavailable_reason))")
        fi

        bootloader="$(omi::plan::get bootloader)"
        omi::catalog::distro_allows "$distro" bootloaders "$bootloader" \
            || __pv_errors+=("bootloader: '${bootloader}' is not offered for ${distro}")

        omi::catalog::distro_allows "$distro" filesystems "$(omi::plan::get filesystem)" \
            || __pv_errors+=("filesystem: '$(omi::plan::get filesystem)' is not offered for ${distro}")
    fi

    om::validate::bool "$(omi::plan::get encrypt)" \
        || __pv_errors+=("encrypt: must be true or false")

    local disk dev reason
    disk="$(omi::plan::get disk)"
    if ! omi::validate::disk_id "$disk"; then
        __pv_errors+=("disk: '${disk}' is not a /dev/disk/by-id or by-path link")
    else
        (( ${#OMI_DISK_PATHS[@]} > 0 )) || omi::disks::probe || true
        if ! dev="$(omi::disks::find_by_id "$disk")"; then
            __pv_errors+=("disk: ${disk} is not present on this system")
        elif ! reason="$(omi::disks::usable "$dev" "$(omi::validate::disk_mode)")"; then
            __pv_errors+=("disk: ${disk} cannot be used: ${reason}")
        fi
    fi

    omi::plan::_validate_home_disk __pv_errors
    omi::plan::_validate_sizes __pv_errors

    (( ${#__pv_errors[@]} == 0 ))
}

# omi::plan::_validate_home_disk <errors_array_var> — appends the problems of
# the optional second disk (/home). An empty home_disk means "same disk".
omi::plan::_validate_home_disk() {
    local -n __vh_errors="$1"
    local home disk dev reason

    home="$(omi::plan::get home_disk)"
    [[ -n "$home" ]] || return 0
    disk="$(omi::plan::get disk)"

    if ! omi::validate::disk_id "$home"; then
        __vh_errors+=("home_disk: '${home}' is not a /dev/disk/by-id or by-path link")
        return 0
    fi
    if [[ "$home" == "$disk" ]]; then
        __vh_errors+=("home_disk: it is the same disk as the system disk; leave it empty to keep /home there")
        return 0
    fi

    (( ${#OMI_DISK_PATHS[@]} > 0 )) || omi::disks::probe || true
    if ! dev="$(omi::disks::find_by_id "$home")"; then
        __vh_errors+=("home_disk: ${home} is not present on this system")
        return 0
    fi
    if ! reason="$(omi::disks::usable "$dev" "$(omi::validate::disk_mode)")"; then
        __vh_errors+=("home_disk: ${home} cannot be used: ${reason}")
    fi
}

# omi::plan::_validate_sizes <errors_array_var> — root_size and home_size must
# be whole GiB that fit on their disks. Disks that are missing are reported by
# the disk checks, so they are not repeated here.
omi::plan::_validate_sizes() {
    local -n __vs_errors="$1"
    local size dev max

    size="$(omi::plan::get root_size)"
    if [[ -n "$size" ]]; then
        if ! omi::validate::size_gib "$size"; then
            __vs_errors+=("root_size: '${size}' is not a whole number of GiB")
        elif dev="$(omi::disks::find_by_id "$(omi::plan::get disk)")"; then
            max="$(omi::layout::max_root_gib "$dev")"
            if (( size < OMI_MIN_ROOT_GIB )); then
                __vs_errors+=("root_size: ${size} GiB is too small (at least ${OMI_MIN_ROOT_GIB} GiB)")
            elif (( size > max )); then
                __vs_errors+=("root_size: ${size} GiB does not fit on the system disk (at most ${max} GiB)")
            fi
        fi
    fi

    size="$(omi::plan::get home_size)"
    if [[ -n "$size" ]]; then
        if [[ -z "$(omi::plan::get home_disk)" ]]; then
            __vs_errors+=("home_size: there is no separate home disk to size")
        elif ! omi::validate::size_gib "$size"; then
            __vs_errors+=("home_size: '${size}' is not a whole number of GiB")
        elif dev="$(omi::disks::find_by_id "$(omi::plan::get home_disk)")"; then
            max="$(omi::layout::max_home_gib "$dev")"
            if (( size < OMI_MIN_HOME_GIB )); then
                __vs_errors+=("home_size: ${size} GiB is too small (at least ${OMI_MIN_HOME_GIB} GiB)")
            elif (( size > max )); then
                __vs_errors+=("home_size: ${size} GiB does not fit on the home disk (at most ${max} GiB)")
            fi
        fi
    fi
}
