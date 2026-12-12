#!/usr/bin/env bash
# modules/omi/installation/handoff.sh — leaving the installed system to OM Core.
# Requires: Bash >= 4.4, OM shared layer, OMI config, plan and installation
#           helpers.
#
# When OM Core launched OMI it gives it OM_HANDOFF_FILE. After a real
# installation OMI then keeps the new system mounted and describes it in that
# file, so OM can offer extra setup inside it (core/handoff.sh). OMI does not
# know what that setup is; it only keeps its side of the contract:
#   - write the file (omi::handoff::write, called by the finalize step)
#   - unmount and close everything when asked (`omi --release FILE`)
# Standalone, or in simulation, nothing changes: OMI unmounts on its own.
#
# Public API:
#   omi::handoff::wanted           true when OM asked for a handoff and the
#                                  installation is real
#   omi::handoff::write            describes the mounted system in OM_HANDOFF_FILE
#   omi::handoff::release <file>   unmount the target, close the volumes
#   OMI_HANDOFF_WRITTEN            1 once the file was written

[[ -n "${__OMI_INSTALL_HANDOFF_LOADED:-}" ]] && return 0
__OMI_INSTALL_HANDOFF_LOADED=1

OMI_HANDOFF_WRITTEN=0

omi::handoff::wanted() {
    [[ -n "${OM_HANDOFF_FILE:-}" ]] && ! om::exec::is_dry_run
}

# Volumes opened by the installation, in the order they must be closed.
omi::handoff::volumes() {
    local -a volumes=()

    if [[ "$(omi::plan::get encrypt)" == "true" ]]; then
        omi::install::has_home_disk && volumes+=("$OMI_LUKS_HOME_NAME")
        volumes+=("$OMI_LUKS_NAME")
    fi
    local IFS=,
    printf '%s' "${volumes[*]}"
}

omi::handoff::write() {
    local content

    content="handoff_version=1"$'\n'
    content+="kind=target-system"$'\n'
    content+="target=${OMI_TARGET}"$'\n'
    content+="username=$(omi::plan::get username)"$'\n'
    content+="volumes=$(omi::handoff::volumes)"$'\n'
    omi::install::write_live_file "$OM_HANDOFF_FILE" 0600 "$content" || return 1
    # shellcheck disable=SC2034 # read by tui/install.sh
    OMI_HANDOFF_WRITTEN=1
    om::log::info "handoff: ${OMI_TARGET} left mounted for OM"
}

# omi::handoff::release <file> — the other half of the contract.
omi::handoff::release() {
    local file="$1" target volume rc=0
    local -A entries=()
    local error=""
    local -a volumes=()

    if ! om::kv::parse "$file" entries error; then
        om::error::print "cannot read the handoff file: ${error}"
        return "$OM_EXIT_USAGE"
    fi
    target="${entries[target]:-}"
    if [[ ! "$target" =~ ^/[A-Za-z0-9._/@+-]+$ || "$target" == *..* ]]; then
        om::error::print "the handoff file has no valid target"
        return "$OM_EXIT_USAGE"
    fi
    if [[ -n "${entries[volumes]:-}" ]]; then
        IFS=, read -r -a volumes <<<"${entries[volumes]}"
        for volume in "${volumes[@]}"; do
            if [[ ! "$volume" =~ ^omi-[a-z]+$ ]]; then
                om::error::print "the handoff file names an unexpected volume: ${volume}"
                return "$OM_EXIT_USAGE"
            fi
        done
    fi

    if om::exec::is_dry_run || mountpoint -q -- "$target" 2>/dev/null; then
        om::exec::run -- umount -R "$target" || rc=1
    fi
    for volume in "${volumes[@]}"; do
        if om::exec::is_dry_run || [[ -e "/dev/mapper/${volume}" ]]; then
            om::exec::run -- cryptsetup close "$volume" || rc=1
        fi
    done
    (( rc == 0 )) || return "$OM_EXIT_ERROR"
    om::log::info "handoff: ${target} released"
    return "$OM_EXIT_OK"
}
