#!/usr/bin/env bash
# core/environment.sh — snapshot of the host environment for OM Core.
# Requires: Bash >= 4.4, core/lib/shared.sh.
#
# Detection is read-only. Test hooks:
#   OM_OS_RELEASE        alternative os-release file
#   OM_LIVE_ISO_MARKER   alternative live-ISO marker directory (default /run/archiso)
#
# Keys in OM_ENV:
#   distro_id, distro_like, distro_name, is_live_iso, is_root, bash_version
#
# Public API:
#   om::env::detect
#   om::env::get <key>

[[ -n "${__OM_CORE_ENVIRONMENT_LOADED:-}" ]] && return 0
__OM_CORE_ENVIRONMENT_LOADED=1

declare -gA OM_ENV=()

om::env::detect() {
    local os_release="${OM_OS_RELEASE:-/etc/os-release}"
    local -A release=()

    OM_ENV=()

    if [[ ! -r "$os_release" && -z "${OM_OS_RELEASE:-}" ]]; then
        os_release="/usr/lib/os-release"
    fi
    if ! om::kv::parse "$os_release" release; then
        om::log::warn "could not read os-release from ${os_release}"
        release=()
    fi

    OM_ENV[distro_id]="${release[ID]:-unknown}"
    OM_ENV[distro_like]="${release[ID_LIKE]:-}"
    OM_ENV[distro_name]="${release[PRETTY_NAME]:-${release[NAME]:-unknown}}"

    if [[ -d "${OM_LIVE_ISO_MARKER:-/run/archiso}" ]]; then
        OM_ENV[is_live_iso]="true"
    else
        OM_ENV[is_live_iso]="false"
    fi

    if (( EUID == 0 )); then
        OM_ENV[is_root]="true"
    else
        OM_ENV[is_root]="false"
    fi

    OM_ENV[bash_version]="${BASH_VERSINFO[0]}.${BASH_VERSINFO[1]}.${BASH_VERSINFO[2]}"

    om::log::debug "environment: distro=${OM_ENV[distro_id]} live_iso=${OM_ENV[is_live_iso]} root=${OM_ENV[is_root]} bash=${OM_ENV[bash_version]}"
}

om::env::get() {
    printf '%s' "${OM_ENV[${1:-}]:-}"
}
