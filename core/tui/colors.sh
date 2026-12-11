#!/usr/bin/env bash
# core/tui/colors.sh — color palette shared by every OM interface.
# Requires: Bash >= 4.4.
#
# Uses plain ANSI SGR sequences supported by the Linux console (live ISO) and
# by modern terminal emulators. Honors NO_COLOR (https://no-color.org).
#
# Public API:
#   om::color::init <auto|always|never>   define (or blank) the OM_C_* variables

# The OM_C_* variables are consumed by the other TUI files and by modules.
# shellcheck disable=SC2034

[[ -n "${__OM_TUI_COLORS_LOADED:-}" ]] && return 0
__OM_TUI_COLORS_LOADED=1

OM_C_RESET=""
OM_C_BOLD=""
OM_C_DIM=""
OM_C_ACCENT=""
OM_C_TITLE=""
OM_C_SELECTED=""
OM_C_MUTED=""
OM_C_OK=""
OM_C_WARN=""
OM_C_ERROR=""

om::color::enabled_for() {
    case "${1:-auto}" in
        always) return 0 ;;
        never) return 1 ;;
        *)
            [[ -z "${NO_COLOR:-}" && "${TERM:-dumb}" != "dumb" && -t 1 ]]
            ;;
    esac
}

om::color::init() {
    local mode="${1:-auto}"

    if om::color::enabled_for "$mode"; then
        OM_C_RESET=$'\e[0m'
        OM_C_BOLD=$'\e[1m'
        OM_C_DIM=$'\e[2m'
        OM_C_ACCENT=$'\e[36m'
        OM_C_TITLE=$'\e[1;36m'
        OM_C_SELECTED=$'\e[1;30;46m'
        OM_C_MUTED=$'\e[90m'
        OM_C_OK=$'\e[32m'
        OM_C_WARN=$'\e[33m'
        OM_C_ERROR=$'\e[1;31m'
    else
        OM_C_RESET=""
        OM_C_BOLD=""
        OM_C_DIM=""
        OM_C_ACCENT=""
        OM_C_TITLE=""
        OM_C_SELECTED=""
        OM_C_MUTED=""
        OM_C_OK=""
        OM_C_WARN=""
        OM_C_ERROR=""
    fi
}
