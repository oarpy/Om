#!/usr/bin/env bash
# modules/oms/config.sh — OMS paths and defaults.
# Requires: Bash >= 4.4.
#
# Test hooks: OMS_COMPONENT_PATHS (colon-separated component directories).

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

# Root for backups of files replaced by OMS (one directory per run).
oms::config::backups_dir() {
    printf '%s/om/oms/backups' "${XDG_DATA_HOME:-${HOME}/.local/share}"
}

# Directories scanned for components, in priority order.
oms::config::component_paths() {
    printf '%s' "${OMS_COMPONENT_PATHS:-${OMS_DIR}/environments:${OMS_DIR}/packages}"
}
