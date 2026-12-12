#!/usr/bin/env bash
# modules/omi/tui/summary.sh — review the plan, edit any step, save it.
# Requires: Bash >= 4.4, OM shared layer, OMI plan files, tui/wizard.sh.
#
# Public API:
#   omi::summary::run    loops until the user leaves; returns 0

[[ -n "${__OMI_SUMMARY_LOADED:-}" ]] && return 0
__OMI_SUMMARY_LOADED=1


# Human-readable value of a plan field.
omi::summary::value() {
    local field="$1" value
    [[ "$field" == "keyboard" ]] && field="keymap"
    [[ "$field" == "home" ]] && field="home_disk"
    value="$(omi::plan::get "$field")"

    case "$field" in
        distro) omi::catalog::distro "$value" name ;;
        environment)
            if [[ -z "$value" ]]; then
                printf 'Defined by %s' "$(omi::catalog::distro "$(omi::plan::get distro)" name)"
            else
                omi::catalog::env "$value" name
            fi
            ;;
        user)
            value="$(omi::plan::get username)"
            if omi::secrets::has user_password_hash; then
                printf '%s (password set)' "${value:-?}"
            else
                printf '%s (password not set)' "${value:-?}"
            fi
            ;;
        disk)
            local dev
            if dev="$(omi::disks::find_by_id "$value")"; then
                printf '%s (erased)' "$(omi::disks::label "$dev")"
            else
                printf '%s' "${value:-not selected}"
            fi
            ;;
        sizes)
            local root_text="the rest of the disk" home_text="the whole disk"
            [[ -n "$(omi::plan::get root_size)" ]] && root_text="$(omi::plan::get root_size) GiB"
            [[ -n "$(omi::plan::get home_size)" ]] && home_text="$(omi::plan::get home_size) GiB"
            if [[ -z "$(omi::plan::get root_size)" && -z "$(omi::plan::get home_size)" ]]; then
                printf 'All the space'
            elif [[ -n "$(omi::plan::get home_disk)" ]]; then
                printf 'Root %s, /home %s' "$root_text" "$home_text"
            else
                printf 'Root %s' "$root_text"
            fi
            ;;
        home_disk)
            local home_dev
            if [[ -z "$value" ]]; then
                printf 'On the system disk'
            elif home_dev="$(omi::disks::find_by_id "$value")"; then
                printf '%s (erased, mounted at /home)' "$(omi::disks::label "$home_dev")"
            else
                printf '%s' "$value"
            fi
            ;;
        storage)
            value="$(omi::plan::get filesystem)"
            if [[ "$(omi::plan::get encrypt)" == "true" ]]; then
                if omi::secrets::has luks_passphrase; then
                    printf '%s, encrypted (LUKS2)' "$value"
                else
                    printf '%s, encrypted (passphrase not set)' "$value"
                fi
            else
                printf '%s, not encrypted' "$value"
            fi
            ;;
        *) printf '%s' "$value" ;;
    esac
}

omi::summary::valid_plan_path() {
    [[ "${1:-}" == /* && "$1" != */ && "$1" =~ ^[A-Za-z0-9._/@+-]+$ ]]
}

omi::summary::save() {
    local path=""

    om::ui::input path "Save plan" "File (absolute path)" "$(omi::config::default_plan_path)" \
        omi::summary::valid_plan_path "Enter an absolute file path (letters, digits, . _ - / @ +)" \
        || return 0

    if omi::plan::save "$path"; then
        om::ui::message "Save plan" "Plan saved to ${path}" \
            "It contains no passwords; you will be asked for them when installing."
    else
        om::ui::error "Save plan" "The plan could not be saved to ${path}." "See the log for details."
    fi
}

# labels/enabled/hints are passed by name to om::nav::menu (namerefs).
# shellcheck disable=SC2034
omi::summary::run() {
    local step choice exit_label="Exit"
    local -a actions=() labels=() enabled=() hints=()
    local -i index

    [[ "${OM_LAUNCHED_BY:-}" == "om" ]] && exit_label="Exit (back to OM)"

    while true; do
        actions=()
        labels=()
        enabled=()
        hints=()

        for step in "${OMI_WIZARD_STEPS[@]}"; do
            actions+=("edit:${step}")
            labels+=("$(printf '%-16s %s' "${OMI_STEP_TITLES[$step]}" "$(omi::summary::value "$step")")")
            enabled+=(1)
            hints+=("Change the ${OMI_STEP_TITLES[$step],,}")
        done
        actions+=("save" "install" "exit")
        enabled+=(1 1 1)
        if om::exec::is_dry_run; then
            labels+=("Save plan to a file" "Install (simulation)" "$exit_label")
            hints+=("Write the plan (without passwords) to reuse it with --plan" \
                "Rehearse every installation step; nothing is changed" "Leave the installer")
        else
            labels+=("Save plan to a file" "Install" "$exit_label")
            hints+=("Write the plan (without passwords) to reuse it with --plan" \
                "Erase the disk(s) and install" "Leave the installer")
        fi

        if ! om::nav::menu choice "Installation summary" "$(omi::wizard::subtitle)" labels enabled hints; then
            if omi::wizard::confirm_exit; then
                return 0
            fi
            continue
        fi

        index=$choice
        case "${actions[index]}" in
            edit:*) omi::wizard::edit "${actions[index]#edit:}" ;;
            save) omi::summary::save ;;
            install)
                if omi::install::start; then
                    return 0
                fi
                ;;
            exit)
                if omi::wizard::confirm_exit; then
                    return 0
                fi
                ;;
            *) ;;
        esac
    done
}
