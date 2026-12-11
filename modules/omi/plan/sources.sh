#!/usr/bin/env bash
# modules/omi/plan/sources.sh — valid choices read from the running system.
# Requires: Bash >= 4.4, OM shared layer, modules/omi/config.sh.
#
# Lists are loaded once and cached:
#   OMI_SRC_KEYMAPS    console keymaps    (*.map.gz under OMI_KEYMAPS_DIR)
#   OMI_SRC_LOCALES    UTF-8 locales      (OMI_LOCALES_FILE, glibc SUPPORTED)
#   OMI_SRC_TIMEZONES  canonical zones    (OMI_ZONE_TAB, zone1970.tab) + UTC
#
# Public API:
#   omi::sources::load                 returns 1 if any source is unusable
#   omi::sources::contains <array_var> <value>
#   OMI_SOURCES_ERRORS

[[ -n "${__OMI_SOURCES_LOADED:-}" ]] && return 0
__OMI_SOURCES_LOADED=1

declare -ga OMI_SRC_KEYMAPS=()
declare -ga OMI_SRC_LOCALES=()
declare -ga OMI_SRC_TIMEZONES=()
declare -ga OMI_SOURCES_ERRORS=()

omi::sources::_keymaps() {
    local file
    [[ -d "$OMI_KEYMAPS_DIR" ]] || return 1
    mapfile -t OMI_SRC_KEYMAPS < <(
        find "$OMI_KEYMAPS_DIR" -type f -name '*.map.gz' -printf '%f\n' 2>/dev/null \
            | while IFS= read -r file; do printf '%s\n' "${file%.map.gz}"; done \
            | sort -u
    )
    (( ${#OMI_SRC_KEYMAPS[@]} > 0 ))
}

omi::sources::_locales() {
    local name charset _rest
    [[ -r "$OMI_LOCALES_FILE" ]] || return 1
    OMI_SRC_LOCALES=()
    while read -r name charset _rest; do
        [[ -n "$name" && "$name" != \#* && "$charset" == "UTF-8" ]] || continue
        OMI_SRC_LOCALES+=("$name")
    done <"$OMI_LOCALES_FILE"
    (( ${#OMI_SRC_LOCALES[@]} > 0 ))
}

omi::sources::_timezones() {
    local codes coords zone _rest
    [[ -r "$OMI_ZONE_TAB" ]] || return 1
    mapfile -t OMI_SRC_TIMEZONES < <(
        {
            printf 'UTC\n'
            while IFS=$'\t' read -r codes coords zone _rest; do
                [[ -n "$codes" && "$codes" != \#* && -n "$zone" ]] || continue
                : "$coords"
                printf '%s\n' "$zone"
            done <"$OMI_ZONE_TAB"
        } | sort -u
    )
    (( ${#OMI_SRC_TIMEZONES[@]} > 1 ))
}

omi::sources::load() {
    OMI_SOURCES_ERRORS=()
    omi::sources::_keymaps || OMI_SOURCES_ERRORS+=("no keymaps found in ${OMI_KEYMAPS_DIR}")
    omi::sources::_locales || OMI_SOURCES_ERRORS+=("no UTF-8 locales found in ${OMI_LOCALES_FILE}")
    omi::sources::_timezones || OMI_SOURCES_ERRORS+=("no time zones found in ${OMI_ZONE_TAB}")
    om::log::debug "sources: ${#OMI_SRC_KEYMAPS[@]} keymaps, ${#OMI_SRC_LOCALES[@]} locales, ${#OMI_SRC_TIMEZONES[@]} time zones"
    (( ${#OMI_SOURCES_ERRORS[@]} == 0 ))
}

omi::sources::contains() {
    local -n __sc_list="$1"
    local item
    for item in "${__sc_list[@]}"; do
        [[ "$item" == "$2" ]] && return 0
    done
    return 1
}
