#!/usr/bin/env bash
# modules/omi/tui/steps/keyboard.sh — console keyboard layout.
# Step contract: return 0 = next, 1 = back/cancel, 3 = nothing to ask (skip).
#
# Outside simulation the layout is also loaded in the live console right
# away, so the passwords typed later use the chosen layout.

omi::step::keyboard() {
    local keymap=""

    om::ui::select keymap "$(omi::wizard::heading "Keyboard layout")" \
        "Current: $(omi::plan::get keymap)   $(omi::wizard::subtitle)" OMI_SRC_KEYMAPS \
        "$(omi::plan::get keymap)" || return 1
    omi::plan::set keymap "$keymap"

    if ! om::exec::is_dry_run; then
        om::exec::run -- loadkeys "$keymap" || om::log::warn "could not load keymap ${keymap} in the live console"
    fi
}
