#!/usr/bin/env bash
# core/environment.sh — snapshot of the host environment for OM Core.
# Requires: Bash >= 4.4, core/lib/shared.sh.
#
# Detection itself lives in the shared layer (core/lib/system.sh) so modules
# can use it too; this file only records the snapshot Core needs (registry
# compatibility checks, logging). Test hooks are documented in system.sh.
#
# Keys in OM_ENV:
#   distro_id, distro_like, distro_name, is_live_iso, is_root, is_uefi,
#   cpu_vendor, bash_version
#
# Public API:
#   om::env::detect
#   om::env::get <key>

[[ -n "${__OM_CORE_ENVIRONMENT_LOADED:-}" ]] && return 0
__OM_CORE_ENVIRONMENT_LOADED=1

declare -gA OM_ENV=()

om::env::_bool() {
    if "$@"; then
        printf 'true'
    else
        printf 'false'
    fi
}

om::env::detect() {
    local -A release=()

    OM_ENV=()

    if ! om::sys::read_os_release release; then
        om::log::warn "could not read os-release"
        release=()
    fi

    OM_ENV[distro_id]="${release[ID]:-unknown}"
    OM_ENV[distro_like]="${release[ID_LIKE]:-}"
    OM_ENV[distro_name]="${release[PRETTY_NAME]:-${release[NAME]:-unknown}}"
    OM_ENV[is_live_iso]="$(om::env::_bool om::sys::is_live_iso)"
    OM_ENV[is_root]="$(om::env::_bool om::sys::is_root)"
    OM_ENV[is_uefi]="$(om::env::_bool om::sys::is_uefi)"
    OM_ENV[cpu_vendor]="$(om::sys::cpu_vendor)"
    OM_ENV[bash_version]="${BASH_VERSINFO[0]}.${BASH_VERSINFO[1]}.${BASH_VERSINFO[2]}"

    om::log::debug "environment: distro=${OM_ENV[distro_id]} live_iso=${OM_ENV[is_live_iso]}" \
        "root=${OM_ENV[is_root]} uefi=${OM_ENV[is_uefi]} cpu=${OM_ENV[cpu_vendor]} bash=${OM_ENV[bash_version]}"
}

om::env::get() {
    printf '%s' "${OM_ENV[${1:-}]:-}"
}
