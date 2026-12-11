#!/usr/bin/env bash
# modules/omi/tui/steps/user.sh — the administrator account.
# Step contract: return 0 = next, 1 = back/cancel, 3 = nothing to ask (skip).
#
# The user joins the `wheel` group (sudo); root stays locked. The password
# is hashed immediately and kept only in memory (plan/secrets.sh).

omi::step::user() {
    local name="" password="" hash=""

    om::ui::input name "$(omi::wizard::heading "User account")" "User name" \
        "$(omi::plan::get username)" omi::validate::username \
        "Use lowercase letters, digits, '-' or '_' (max 32, starting with a letter or '_'), not a system account" \
        || return 1

    om::ui::password password "$(omi::wizard::heading "User account")" "Password for ${name}" \
        omi::validate::password "The password cannot be empty" || return 1

    if ! omi::secrets::hash_password "$password" hash; then
        password=""
        om::ui::error "User account" "The password could not be processed (is openssl installed?)."
        return 1
    fi
    password=""

    omi::plan::set username "$name"
    omi::secrets::set user_password_hash "$hash"
}
