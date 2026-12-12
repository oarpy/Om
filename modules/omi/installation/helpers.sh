#!/usr/bin/env bash
# modules/omi/installation/helpers.sh — building blocks for installation steps.
# Requires: Bash >= 4.4, OM shared layer, OMI config, plan and disks files.
#
# Every system change goes through om::exec::run, so in simulation the
# commands are printed instead of executed. Read-only probes (blkid,
# mountpoint) run directly; in simulation they return placeholders when the
# devices they would inspect do not exist yet.
#
# Public API:
#   omi::install::chroot <command> [args...]
#   omi::install::write_file <path-in-target> <mode> <content>
#   omi::install::esp_partition / root_partition / root_device
#   omi::install::has_home_disk / home_partition / home_device
#   omi::install::uuid <device>
#   omi::install::wait_for <path>
#   omi::distro::hook <hook> [args...]
#   omi::packages::collect <array_var>

[[ -n "${__OMI_INSTALL_HELPERS_LOADED:-}" ]] && return 0
__OMI_INSTALL_HELPERS_LOADED=1

omi::install::chroot() {
    om::exec::run -- arch-chroot "$OMI_TARGET" "$@"
}

# Writes a file inside the target (parents created) without a shell.
# Contents must never be secret: in simulation they are shown for review.
omi::install::write_file() {
    omi::install::write_live_file "${OMI_TARGET}$1" "$2" "$3"
}

# Same, for a file of the live system (absolute path), e.g. /etc/pacman.conf.
omi::install::write_live_file() {
    local __wf_path="$1" __wf_mode="$2" __wf_content="$3" __wf_line

    om::exec::run --stdin-var __wf_content -- install -D -m "$__wf_mode" /dev/stdin "$__wf_path" \
        || return 1
    if om::exec::is_dry_run; then
        while IFS= read -r __wf_line; do
            printf '    | %s\n' "$__wf_line"
        done <<<"${__wf_content%$'\n'}"
    fi
}

readonly OMI_PACMAN_BLOCK_BEGIN="# BEGIN OMI repositories"
readonly OMI_PACMAN_BLOCK_END="# END OMI repositories"

# omi::pacman::with_repos <pacman.conf text> <repository sections>
#   Prints the configuration with the sections placed right before [core]
#   (repositories listed first take precedence), between OMI markers. A block
#   written earlier is replaced, so running it again is safe.
omi::pacman::with_repos() {
    local conf="$1" block="$2" line inserted=0 skipping=0 after_block=0

    while IFS= read -r line || [[ -n "$line" ]]; do
        if [[ "$line" == "$OMI_PACMAN_BLOCK_BEGIN"* ]]; then
            skipping=1
            continue
        fi
        if (( skipping )); then
            if [[ "$line" == "$OMI_PACMAN_BLOCK_END"* ]]; then
                skipping=0
                after_block=1
            fi
            continue
        fi
        # The blank line that followed an old block belongs to it.
        if (( after_block )); then
            after_block=0
            [[ -z "$line" ]] && continue
        fi
        if (( ! inserted )) && [[ "$line" =~ ^\[core\][[:space:]]*$ ]]; then
            printf '%s\n%s\n%s\n\n' "$OMI_PACMAN_BLOCK_BEGIN" "${block%$'\n'}" "$OMI_PACMAN_BLOCK_END"
            inserted=1
        fi
        printf '%s\n' "$line"
    done <<<"$conf"

    if (( ! inserted )); then
        om::log::error "pacman: no [core] section found"
        return 1
    fi
}

# omi::pacman::with_architecture <pacman.conf text> <architectures>
#   Prints the configuration with the Architecture option of [options] set to
#   <architectures> (e.g. "x86_64 x86_64_v3"). The first Architecture line of
#   [options], commented or not, is replaced; without one, the option is added
#   right after [options]. Other sections are left as they are.
omi::pacman::with_architecture() {
    local conf="$1" architectures="$2" line section="" set=0 has_options=0 has_option=0
    local section_rx='^\[([^]]+)\][[:space:]]*$'
    local option_rx='^[[:space:]]*#?[[:space:]]*Architecture[[:space:]]*='

    while IFS= read -r line || [[ -n "$line" ]]; do
        if [[ "$line" =~ $section_rx ]]; then
            section="${BASH_REMATCH[1]}"
        elif [[ "$section" == "options" && "$line" =~ $option_rx ]]; then
            has_option=1
        fi
    done <<<"$conf"

    section=""
    while IFS= read -r line || [[ -n "$line" ]]; do
        if [[ "$line" =~ $section_rx ]]; then
            section="${BASH_REMATCH[1]}"
            printf '%s\n' "$line"
            if [[ "$section" == "options" ]]; then
                has_options=1
                if (( ! has_option && ! set )); then
                    printf 'Architecture = %s\n' "$architectures"
                    set=1
                fi
            fi
            continue
        fi
        if [[ "$section" == "options" && "$line" =~ $option_rx ]] && (( ! set )); then
            printf 'Architecture = %s\n' "$architectures"
            set=1
            continue
        fi
        printf '%s\n' "$line"
    done <<<"$conf"

    if (( ! has_options )); then
        om::log::error "pacman: no [options] section found"
        return 1
    fi
}

omi::install::esp_partition() {
    omi::layout::partition "$(omi::plan::get disk)" 1
}

omi::install::root_partition() {
    omi::layout::partition "$(omi::plan::get disk)" 2
}

# The block device holding the root file system.
omi::install::root_device() {
    if [[ "$(omi::plan::get encrypt)" == "true" ]]; then
        printf '/dev/mapper/%s' "$OMI_LUKS_NAME"
    else
        omi::install::root_partition
    fi
}

# True when /home goes to its own disk.
omi::install::has_home_disk() {
    [[ -n "$(omi::plan::get home_disk)" ]]
}

# The single partition of the /home disk.
omi::install::home_partition() {
    omi::layout::partition "$(omi::plan::get home_disk)" 1
}

# The block device holding the /home file system.
omi::install::home_device() {
    if [[ "$(omi::plan::get encrypt)" == "true" ]]; then
        printf '/dev/mapper/%s' "$OMI_LUKS_HOME_NAME"
    else
        omi::install::home_partition
    fi
}

omi::install::uuid() {
    local dev="$1" uuid=""
    if om::exec::is_dry_run; then
        printf 'SIMULATED-UUID-%s' "$(basename -- "$dev")"
        return 0
    fi
    uuid="$(blkid -s UUID -o value -- "$dev" 2>/dev/null)" || true
    if [[ -z "$uuid" ]]; then
        om::log::error "install: no UUID found for ${dev}"
        return 1
    fi
    printf '%s' "$uuid"
}

# Waits up to ~10 s for a device node or link to appear (udev).
omi::install::wait_for() {
    local path="$1"
    local -i tries=0

    om::exec::is_dry_run && return 0
    while [[ ! -e "$path" ]]; do
        if (( tries >= 20 )); then
            om::log::error "install: ${path} did not appear"
            return 1
        fi
        udevadm settle --timeout=2 >/dev/null 2>&1 || true
        sleep 0.5
        tries+=1
    done
}

omi::distro::hook() {
    local hook="$1"
    shift
    local fn
    fn="omi::distro::$(omi::plan::get distro)::${hook}"
    if declare -F -- "$fn" >/dev/null; then
        "$fn" "$@"
    else
        printf 'No %s step for %s.\n' "$hook" "$(omi::plan::get distro)"
    fi
}

# Everything pacstrap installs, derived from the plan.
omi::packages::collect() {
    local -n __pc_out="$1"
    local distro_dir
    distro_dir="${OMI_DIR}/distros/$(omi::plan::get distro)"
    local -A extras=()
    local -a items=()
    local key item vendor bootloader error=""

    __pc_out=()
    om::pkg::read_list "${distro_dir}/packages/base.list" __pc_out || return 1
    om::kv::parse "${distro_dir}/packages/extras.conf" extras error || {
        om::log::error "packages: ${error}"
        return 1
    }

    vendor="$(om::sys::cpu_vendor)"
    bootloader="$(omi::plan::get bootloader)"
    for key in esp "fs_$(omi::plan::get filesystem)" "boot_${bootloader//-/_}" "ucode_${vendor}"; do
        omi::catalog::split "${extras[$key]:-}" items
        for item in "${items[@]}"; do
            __pc_out+=("$item")
        done
    done
    om::pkg::read_list "${OMI_DIR}/environments/$(omi::plan::get environment)/packages.list" __pc_out
}
