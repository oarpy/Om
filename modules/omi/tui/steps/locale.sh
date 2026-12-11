#!/usr/bin/env bash
# modules/omi/tui/steps/locale.sh — system language (UTF-8 locale).
# Step contract: return 0 = next, 1 = back/cancel, 3 = nothing to ask (skip).

omi::step::locale() {
    local locale=""

    om::ui::select locale "$(omi::wizard::heading "Language")" \
        "Current: $(omi::plan::get locale)   $(omi::wizard::subtitle)" OMI_SRC_LOCALES \
        "$(omi::plan::get locale)" || return 1
    omi::plan::set locale "$locale"
}
