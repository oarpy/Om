#!/usr/bin/env bash
# modules/omi/tui/steps/distro.sh — choose the distribution to install.
# Step contract: return 0 = next, 1 = back/cancel, 3 = nothing to ask (skip).

# labels/enabled/hints are passed by name to om::nav::menu (namerefs).
# shellcheck disable=SC2034
omi::step::distro() {
    local id choice
    local -a ids=() labels=() enabled=() hints=()

    for id in "${OMI_DISTRO_IDS[@]}"; do
        ids+=("$id")
        labels+=("$(omi::catalog::distro "$id" name)")
        if [[ "$(omi::catalog::distro "$id" available)" == "true" ]]; then
            enabled+=(1)
            hints+=("$(omi::catalog::distro "$id" description)")
        else
            enabled+=(0)
            hints+=("$(omi::catalog::distro "$id" unavailable_reason)")
        fi
    done

    om::nav::menu choice "$(omi::wizard::heading "Distribution")" "$(omi::wizard::subtitle)" \
        labels enabled hints || return 1
    omi::plan::apply_distro "${ids[choice]}"
}
