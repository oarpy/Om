#!/usr/bin/env bash
# core/lib/system.sh — read-only host detection shared by Core and modules.
# Requires: Bash >= 4.4, core/lib/kvfile.sh.
#
# Nothing here changes the system or contacts the network. Every probe reads
# a file or directory that tests can redirect:
#   OM_OS_RELEASE        os-release file        (default /etc/os-release)
#   OM_LIVE_ISO_MARKER   live ISO marker dir    (default /run/archiso)
#   OM_SYS_EFI_DIR       UEFI firmware dir      (default /sys/firmware/efi)
#   OM_SYS_CPUINFO       cpuinfo file           (default /proc/cpuinfo)
#   OM_SYS_ROUTE_FILE    IPv4 routing table     (default /proc/net/route)
#   OM_SYS_EUID          effective user id      (default $EUID)
#
# Public API:
#   om::sys::read_os_release <assoc_var>   returns 1 when unreadable
#   om::sys::is_root
#   om::sys::is_live_iso
#   om::sys::is_uefi
#   om::sys::cpu_vendor                    prints intel | amd | unknown
#   om::sys::has_default_route             a default IPv4 route exists

[[ -n "${__OM_LIB_SYSTEM_LOADED:-}" ]] && return 0
__OM_LIB_SYSTEM_LOADED=1

om::sys::read_os_release() {
    local file="${OM_OS_RELEASE:-/etc/os-release}"

    if [[ -z "${OM_OS_RELEASE:-}" && ! -r "$file" ]]; then
        file="/usr/lib/os-release"
    fi
    om::kv::parse "$file" "$1"
}

om::sys::is_root() {
    (( ${OM_SYS_EUID:-$EUID} == 0 ))
}

om::sys::is_live_iso() {
    [[ -d "${OM_LIVE_ISO_MARKER:-/run/archiso}" ]]
}

om::sys::is_uefi() {
    [[ -d "${OM_SYS_EFI_DIR:-/sys/firmware/efi}" ]]
}

om::sys::cpu_vendor() {
    local file="${OM_SYS_CPUINFO:-/proc/cpuinfo}" key value

    if [[ -r "$file" ]]; then
        while IFS=: read -r key value; do
            [[ "$(om::kv::trim "$key")" == "vendor_id" ]] || continue
            case "$(om::kv::trim "$value")" in
                GenuineIntel) printf 'intel' ;;
                AuthenticAMD) printf 'amd' ;;
                *) printf 'unknown' ;;
            esac
            return 0
        done <"$file"
    fi
    printf 'unknown'
}

om::sys::has_default_route() {
    local file="${OM_SYS_ROUTE_FILE:-/proc/net/route}"
    local iface destination _rest

    [[ -r "$file" ]] || return 1
    while read -r iface destination _rest; do
        [[ "$iface" == "Iface" ]] && continue
        [[ "$destination" == "00000000" ]] && return 0
    done <"$file"
    return 1
}
