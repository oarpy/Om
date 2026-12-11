#!/usr/bin/env bash
# modules/omi/tui/steps/environment.sh — graphical environment profile.
# Step contract: return 0 = next, 1 = back/cancel, 3 = nothing to ask (skip).
#
# Skipped for distributions that define their own environment.

# labels/enabled/hints are passed by name to om::nav::menu (namerefs).
# shellcheck disable=SC2034
omi::step::environment() {
    local distro id choice
    local -a allowed=() ids=() labels=() enabled=() hints=()

    distro="$(omi::plan::get distro)"
    omi::catalog::distro_list "$distro" environments allowed
    (( ${#allowed[@]} > 0 )) || return 3

    for id in "${OMI_ENV_IDS[@]}"; do
        omi::catalog::distro_allows "$distro" environments "$id" || continue
        ids+=("$id")
        labels+=("$(omi::catalog::env "$id" name)")
        if [[ "$(omi::catalog::env "$id" available)" == "true" ]]; then
            enabled+=(1)
            hints+=("$(omi::catalog::env "$id" description)")
        else
            enabled+=(0)
            hints+=("$(omi::catalog::env "$id" unavailable_reason)")
        fi
    done

    om::nav::menu choice "$(omi::wizard::heading "Environment")" "$(omi::wizard::subtitle)" \
        labels enabled hints || return 1
    omi::plan::set environment "${ids[choice]}"
}
