#!/usr/bin/env bash
# modules/omi/tui/steps/timezone.sh — system time zone.
# Step contract: return 0 = next, 1 = back/cancel, 3 = nothing to ask (skip).

omi::step::timezone() {
    local zone=""

    om::ui::select zone "$(omi::wizard::heading "Time zone")" \
        "Current: $(omi::plan::get timezone)   $(omi::wizard::subtitle)" OMI_SRC_TIMEZONES \
        "$(omi::plan::get timezone)" || return 1
    omi::plan::set timezone "$zone"
}
