#!/usr/bin/env bash
# modules/omi/tui/install.sh — the Install action of the summary.
# Requires: Bash >= 4.4, OM shared layer, OMI plan/disks/installation files.
#
# Order of the gates, each of which can stop the installation:
#   1. missing secrets are asked (plans loaded from a file have none)
#   2. the plan is validated again in the current mode
#   3. installation mode only: --experimental-install must have been given
#      (the engine has not been validated on a real machine or VM yet)
#   4. typed ERASE confirmation (omi::confirm::erase)
# Then the engine runs and the result is shown.
#
# Public API:
#   omi::install::start   0 = installed (installation mode), 1 = not done
#   OMI_EXPERIMENTAL_INSTALL (0|1), set by main.sh

[[ -n "${__OMI_TUI_INSTALL_LOADED:-}" ]] && return 0
__OMI_TUI_INSTALL_LOADED=1

OMI_EXPERIMENTAL_INSTALL="${OMI_EXPERIMENTAL_INSTALL:-0}"

omi::install::ask_missing_secrets() {
    local password="" hash=""

    if ! omi::secrets::has user_password_hash; then
        om::ui::password password "Install" "Password for $(omi::plan::get username)" \
            omi::validate::password "The password cannot be empty" || return 1
        if ! omi::secrets::hash_password "$password" hash; then
            password=""
            om::ui::error "Install" "The password could not be processed (is openssl installed?)."
            return 1
        fi
        password=""
        omi::secrets::set user_password_hash "$hash"
    fi

    if [[ "$(omi::plan::get encrypt)" == "true" ]] && ! omi::secrets::has luks_passphrase; then
        om::ui::password password "Install" "Disk encryption passphrase" \
            omi::validate::passphrase "Use at least 8 characters" || return 1
        omi::secrets::set luks_passphrase "$password"
        password=""
    fi
}

omi::install::show_result() {
    local rc="$1"

    if (( rc != 0 )); then
        om::ui::error "Installation failed" \
            "The installation stopped at: ${OMI_INSTALL_TITLES[$OMI_INSTALL_FAILED_STEP]:-$OMI_INSTALL_FAILED_STEP}." \
            "The disk(s) may have been partially written. Mounts and encrypted volumes were closed." \
            "" "Full transcript: ${OMI_TRANSCRIPT:-not available}"
        return 1
    fi

    if om::exec::is_dry_run; then
        om::ui::message "Simulation complete" \
            "All ${#OMI_INSTALL_STEPS[@]} steps ran in simulation. Nothing was changed." \
            "" "The commands an installation would run are in:" "${OMI_TRANSCRIPT}"
        return 1
    fi

    if (( OMI_HANDOFF_WRITTEN )); then
        # OM Core continues with the mounted system and asks about the restart.
        om::ui::message "Installation complete" \
            "$(omi::catalog::distro "$(omi::plan::get distro)" name) was installed on $(omi::plan::get disk)." \
            "" "The new system is still mounted. OM continues from here." \
            "Transcript: ${OMI_TRANSCRIPT} (also copied to /var/log/omi/install.log)"
        return 0
    fi

    local -a where=("$(omi::catalog::distro "$(omi::plan::get distro)" name) was installed on $(omi::plan::get disk).")
    if [[ -n "$(omi::plan::get home_disk)" ]]; then
        where+=("/home is on $(omi::plan::get home_disk).")
    fi
    om::ui::message "Installation complete" \
        "${where[@]}" \
        "" "Remove the installation medium before restarting." \
        "Transcript: ${OMI_TRANSCRIPT} (also copied to /var/log/omi/install.log)"
    if om::ui::confirm "Restart" "Restart the computer now?"; then
        om::exec::run -- systemctl reboot || true
    fi
    return 0
}

omi::install::start() {
    local -a errors=()
    local rc

    omi::install::ask_missing_secrets || return 1

    omi::disks::probe || true
    if ! omi::plan::validate errors; then
        om::ui::error "Install" "The plan cannot be installed:" "${errors[@]}"
        return 1
    fi

    if ! om::exec::is_dry_run && [[ "$OMI_EXPERIMENTAL_INSTALL" != "1" ]]; then
        om::ui::error "Install" \
            "Real installations are experimental: the installation engine has not been validated on a real machine or virtual machine yet." \
            "" "To accept the risk, start OMI again with --experimental-install."
        om::log::warn "install refused: --experimental-install not given"
        return 1
    fi

    omi::confirm::erase || return 1

    omi::install::run
    rc=$?
    omi::install::show_result "$rc"
}
