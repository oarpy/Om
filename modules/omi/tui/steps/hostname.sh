#!/usr/bin/env bash
# modules/omi/tui/steps/hostname.sh — network name of the new system.
# Step contract: return 0 = next, 1 = back/cancel, 3 = nothing to ask (skip).

omi::step::hostname() {
    local name=""

    om::ui::input name "$(omi::wizard::heading "Host name")" "Host name" \
        "$(omi::plan::get hostname)" omi::validate::hostname \
        "Use lowercase letters, digits and '-' (1-63 characters, not starting or ending with '-')" \
        || return 1
    omi::plan::set hostname "$name"
}
