#!/usr/bin/env bash
# modules/omi/config.sh — OMI defaults and data sources.
# Requires: Bash >= 4.4.
#
# Plan defaults are the values the wizard starts from. Data sources point at
# files of the running (live) system; tests redirect them with the
# environment variables shown.

# These values are consumed by the other OMI files.
# shellcheck disable=SC2034

[[ -n "${__OMI_CONFIG_LOADED:-}" ]] && return 0
__OMI_CONFIG_LOADED=1

# Plan format version written to and required in plan files.
readonly OMI_PLAN_VERSION=1

# Default plan values (the distro default comes from the catalog).
declare -grA OMI_DEFAULTS=(
    [keymap]="us"
    [locale]="en_US.UTF-8"
    [timezone]="UTC"
    [hostname]="om"
    [username]=""
    [environment]="minimal"
)

# Read-only data sources.
OMI_KEYMAPS_DIR="${OMI_KEYMAPS_DIR:-/usr/share/kbd/keymaps}"
OMI_LOCALES_FILE="${OMI_LOCALES_FILE:-/usr/share/i18n/SUPPORTED}"
OMI_ZONE_TAB="${OMI_ZONE_TAB:-/usr/share/zoneinfo/zone1970.tab}"

# Where "Save plan" proposes to write by default.
omi::config::default_plan_path() {
    printf '%s/om/omi/plan.conf' "${XDG_DATA_HOME:-${HOME}/.local/share}"
}
