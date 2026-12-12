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
    [disk]=""
    [home_disk]=""
    [root_size]=""
    [home_size]=""
    [encrypt]="false"
)

# Read-only data sources.
OMI_KEYMAPS_DIR="${OMI_KEYMAPS_DIR:-/usr/share/kbd/keymaps}"
OMI_LOCALES_FILE="${OMI_LOCALES_FILE:-/usr/share/i18n/SUPPORTED}"
OMI_ZONE_TAB="${OMI_ZONE_TAB:-/usr/share/zoneinfo/zone1970.tab}"

# Smallest disk OMI accepts as installation target (20 GiB).
OMI_MIN_DISK_BYTES="${OMI_MIN_DISK_BYTES:-21474836480}"

# Smallest partitions OMI accepts when the user chooses a size, in GiB.
OMI_MIN_ROOT_GIB="${OMI_MIN_ROOT_GIB:-10}"
OMI_MIN_HOME_GIB="${OMI_MIN_HOME_GIB:-1}"

# Mount point of the system being installed.
OMI_TARGET="${OMI_TARGET:-/mnt}"

# Device-mapper name of the encrypted root.
readonly OMI_LUKS_NAME="omi-root"

# Device-mapper name of the encrypted /home while installing, and the name the
# installed system uses for it (/etc/crypttab).
readonly OMI_LUKS_HOME_NAME="omi-home"
readonly OMI_LUKS_HOME_CRYPTTAB_NAME="home"

# Key file of the encrypted /home, on the (encrypted) root file system.
readonly OMI_LUKS_HOME_KEYFILE="/etc/cryptsetup-keys.d/home.key"

# Directory for installation transcripts (one file per run).
omi::config::transcript_dir() {
    printf '%s/om/omi' "${XDG_DATA_HOME:-${HOME}/.local/share}"
}

# Where "Save plan" proposes to write by default.
omi::config::default_plan_path() {
    printf '%s/om/omi/plan.conf' "${XDG_DATA_HOME:-${HOME}/.local/share}"
}
