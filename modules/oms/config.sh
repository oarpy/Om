#!/usr/bin/env bash
# modules/oms/config.sh — OMS paths and defaults.
# Requires: Bash >= 4.4.
#
# Test hooks: OMS_COMPONENT_PATHS (colon-separated component directories),
# OMS_BIN_DIR (the "bin" root), OMS_MACHINE (instead of `uname -m`).

[[ -n "${__OMS_CONFIG_LOADED:-}" ]] && return 0
__OMS_CONFIG_LOADED=1

# User settings written by OMS (never by hand-edited defaults).
oms::config::settings_file() {
    printf '%s/om/oms.conf' "${XDG_CONFIG_HOME:-${HOME}/.config}"
}

# Where component configuration files are deployed.
oms::config::config_home() {
    printf '%s' "${XDG_CONFIG_HOME:-${HOME}/.config}"
}

# A path as shown to the user: the home directory becomes "~".
oms::config::display_path() {
    if [[ "$1" == "${HOME}/"* ]]; then
        # shellcheck disable=SC2088 # "~" is display text here, not a path to expand
        printf '~/%s' "${1#"${HOME}/"}"
    else
        printf '%s' "$1"
    fi
}

# Root for backups of files replaced by OMS (one directory per run).
oms::config::backups_dir() {
    printf '%s/om/oms/backups' "${XDG_DATA_HOME:-${HOME}/.local/share}"
}

# Directories scanned for components, in priority order.
oms::config::component_paths() {
    local base="${OMS_DIR}/environments:${OMS_DIR}/packages:${OMS_DIR}/appearance:${OMS_DIR}/apps"
    # The AI subsystem: Engram (ai/engram) and the asset catalogs.
    base+=":${OMS_DIR}/ai:${OMS_DIR}/ai/skills:${OMS_DIR}/ai/agents:${OMS_DIR}/ai/orchestrators"
    printf '%s' "${OMS_COMPONENT_PATHS:-$base}"
}

# Destination roots for component sources (see components/sources.sh).
# Prints nothing and returns 1 for an unknown root.
oms::config::root() {
    case "${1:-}" in
        bin) printf '%s' "${OMS_BIN_DIR:-/usr/local/bin}" ;;
        fonts) printf '%s/fonts' "${XDG_DATA_HOME:-${HOME}/.local/share}" ;;
        src) printf '%s/.local/src' "$HOME" ;;
        *) return 1 ;;
    esac
}

# Machine name used to choose per-architecture downloads.
oms::config::machine() {
    printf '%s' "${OMS_MACHINE:-$(uname -m)}"
}

# What OMS remembers about files it installed from archives (see
# components/sources.sh). Always checked against the file on disk.
oms::config::state_dir() {
    printf '%s/om/oms/state' "${XDG_DATA_HOME:-${HOME}/.local/share}"
}

# Private scratch space for downloads being verified.
oms::config::cache_dir() {
    printf '%s/om/oms' "${XDG_CACHE_HOME:-${HOME}/.cache}"
}
