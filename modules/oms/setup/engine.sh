#!/usr/bin/env bash
# modules/oms/setup/engine.sh — installs a whole selection in one go.
# Requires: Bash >= 4.4, OM shared layer, components/{registry,manager}.sh,
#           setup/{categories,selection,aur,services,system-files}.sh.
#
# The chosen items are registered as ONE virtual component that requires all of
# them, and applied with the normal component machinery, so there is a single
# closure and a single pacman call. The stages, in order:
#   packages, AUR packages, downloads and builds, files, system files,
#   services, connections.
# It stops at the first failing stage, names it, and can be run again: every
# stage only does what is missing.
#
# Everything runs without asking (--noconfirm); the wizard has already shown
# the summary and asked once. The sudo password is asked once, up front, and
# kept alive until the end (as the normal user; as root there is none).
#
# Test hook: OMS_SUDO_KEEPALIVE_INTERVAL (seconds, default 50).
#
# Public API:
#   oms::setup::prepare <lines_array>   validates, inspects, builds the summary;
#                                       0 when there is something to install,
#                                       1 when the selection is invalid,
#                                       3 when there is nothing to do
#   oms::setup::install                 0 on success; fills OMS_APPLY_LOG and
#                                       OMS_SETUP_FAILED_STAGE
#   OMS_SETUP_ID, OMS_SETUP_ERRORS

[[ -n "${__OMS_ENGINE_LOADED:-}" ]] && return 0
__OMS_ENGINE_LOADED=1

readonly OMS_SETUP_ID="oms-setup-selection"
declare -ga OMS_SETUP_ERRORS=()
OMS_SETUP_FAILED_STAGE=""
__oms_keepalive_pid=""

oms::setup::_register() {
    local -a pending=()

    oms::selection::pending pending
    oms::registry::register_virtual "$OMS_SETUP_ID" "Setup selection" "${pending[@]}"
}

# The summary page, as lines. Needs oms::component::inspect of the selection.
oms::setup::_summary() {
    local -n __ss_out="$1"
    local category id name package joined
    local -a list=() names=()

    __ss_out=()
    for category in "${OMS_CATEGORY_IDS[@]}"; do
        oms::selection::get "$category" list
        (( ${#list[@]} > 0 )) || continue
        names=()
        for id in "${list[@]}"; do
            name="$(oms::registry::get "$id" name)"
            oms::selection::installed "$id" && name+=" (installed)"
            names+=("$name")
        done
        printf -v joined '%s, ' "${names[@]}"
        __ss_out+=("$(printf '%-14s %s' "$(oms::setup::category_get "$category" title):" "${joined%, }")")
    done
    __ss_out+=("")
    __ss_out+=("Packages from the repositories: ${#OMS_INSPECT_REQUIRED_MISSING[@]}")
    if (( ${#OMS_INSPECT_AUR_MISSING[@]} > 0 )); then
        __ss_out+=("Packages from the AUR: ${#OMS_INSPECT_AUR_MISSING[@]}, built from recipes nobody at OM reviewed:")
        for package in "${OMS_INSPECT_AUR_MISSING[@]}"; do
            __ss_out+=("    ${package}")
        done
        if [[ -z "$(oms::aur::helper)" ]]; then
            __ss_out+=("    (there is no AUR helper: ${OMS_AUR_BOOTSTRAP_PACKAGE} is built from the AUR first)")
        fi
    fi
    if [[ -n "$OMS_INSPECT_LOGIN_MANAGER" ]]; then
        name="$OMS_INSPECT_LOGIN_MANAGER will be enabled as the login manager"
        id="$(oms::services::current_login_manager)"
        if [[ -n "$id" && "$id" != "$OMS_INSPECT_LOGIN_MANAGER" ]]; then
            name+=" (${id} is disabled, not removed)"
        fi
        __ss_out+=("$name")
    fi
    if (( ${#OMS_INSPECT_SERVICES[@]} > 0 )); then
        __ss_out+=("Services enabled: ${OMS_INSPECT_SERVICES[*]}")
    fi
    if (( ${#OMS_INSPECT_FILES_UPDATE[@]} + ${#OMS_INSPECT_SYSTEM_PENDING[@]} > 0 )); then
        __ss_out+=("Files created or replaced: $(( ${#OMS_INSPECT_FILES_CREATE[@]} + ${#OMS_INSPECT_FILES_UPDATE[@]} + ${#OMS_INSPECT_SYSTEM_PENDING[@]} )) (a replaced file is backed up first)")
    fi
    __ss_out+=("")
    __ss_out+=("Everything is installed with --noconfirm: nothing else will be asked.")
}

oms::setup::prepare() {
    local -n __sp_lines="$1"
    local -a pending=()

    OMS_SETUP_ERRORS=()
    __sp_lines=()
    if ! oms::selection::validate OMS_SETUP_ERRORS; then
        return 1
    fi
    oms::selection::pending pending
    if (( ${#pending[@]} == 0 )); then
        __sp_lines=("Everything you chose is already installed. There is nothing to do.")
        return 3
    fi
    oms::setup::_register
    if [[ "$(oms::registry::get "$OMS_SETUP_ID" available)" != "true" ]]; then
        OMS_SETUP_ERRORS+=("The selection cannot be installed: $(oms::registry::get "$OMS_SETUP_ID" unavailable_reason)")
        return 1
    fi
    if ! oms::component::inspect "$OMS_SETUP_ID"; then
        OMS_SETUP_ERRORS+=("The selection could not be inspected; see the log.")
        return 1
    fi
    if (( ${#OMS_INSPECT_BLOCKERS[@]} > 0 )); then
        OMS_SETUP_ERRORS+=("${OMS_INSPECT_BLOCKERS[@]}")
        return 1
    fi
    if (( ${#OMS_INSPECT_UNAVAILABLE[@]} > 0 )); then
        OMS_SETUP_ERRORS+=("Your repositories do not offer: ${OMS_INSPECT_UNAVAILABLE[*]}" \
            "Update the system (sudo pacman -Syu) and try again; a mirror may also lag behind.")
        return 1
    fi
    oms::setup::_summary __sp_lines
}

oms::setup::_keepalive_start() {
    om::exec::is_dry_run && return 0
    om::sys::is_root && return 0
    # The password is asked here, once, on the normal terminal.
    if ! sudo -v; then
        return 1
    fi
    (
        while sleep "${OMS_SUDO_KEEPALIVE_INTERVAL:-50}"; do
            sudo -n true 2>/dev/null || exit 0
        done
    ) &
    __oms_keepalive_pid=$!
}

oms::setup::_keepalive_stop() {
    if [[ -n "$__oms_keepalive_pid" ]]; then
        kill "$__oms_keepalive_pid" 2>/dev/null || true
        wait "$__oms_keepalive_pid" 2>/dev/null || true
        __oms_keepalive_pid=""
    fi
}

# Remembers the chosen terminal, for oms-terminal and the keybinding.
oms::setup::_remember_terminal() {
    local -a list=()

    oms::selection::get terminal list
    (( ${#list[@]} > 0 )) || return 0
    if oms::settings::set terminal "${list[0]}" && ! om::exec::is_dry_run; then
        oms::settings::save || OMS_APPLY_LOG+=("The terminal could not be saved in the settings.")
    fi
}

oms::setup::install() {
    local rc=0

    OMS_SETUP_FAILED_STAGE=""
    if ! oms::setup::_keepalive_start; then
        OMS_APPLY_LOG=("The sudo password was not accepted.")
        OMS_SETUP_FAILED_STAGE="sudo"
        return 1
    fi
    om::log::info "setup: installing $(oms::registry::get "$OMS_SETUP_ID" requires)"
    OM_PKG_NOCONFIRM=1 oms::component::apply "$OMS_SETUP_ID" 0 || rc=$?
    oms::setup::_keepalive_stop
    if (( rc != 0 )); then
        OMS_SETUP_FAILED_STAGE="${OMS_APPLY_STAGE:-unknown}"
        om::log::error "setup: failed at ${OMS_SETUP_FAILED_STAGE}"
        return 1
    fi
    oms::setup::_remember_terminal
    om::log::info "setup: finished"
}
