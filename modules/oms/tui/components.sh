#!/usr/bin/env bash
# modules/oms/tui/components.sh — browse, inspect and apply components.
# Requires: Bash >= 4.4, OM shared layer, OMS registry/manager/detect/settings.
#
# Public API:
#   oms::tui::browse <type> <title>   list the components of a type
#   oms::tui::component <id>          one component: details and actions

[[ -n "${__OMS_TUI_COMPONENTS_LOADED:-}" ]] && return 0
__OMS_TUI_COMPONENTS_LOADED=1

# One-line summary of the last inspection.
oms::tui::state_text() {
    case "$OMS_INSPECT_STATE" in
        applied) printf 'Up to date' ;;
        partial) printf 'Partially applied' ;;
        *) printf 'Not applied' ;;
    esac
}

# oms::tui::detail_lines <array_var> <id> — describes the last inspection
# of <id>.
oms::tui::detail_lines() {
    local -n __dl_out="$1"
    local __dl_id="$2" __dl_member __dl_names=""
    local -a __dl_members=()
    local -i required=${#OMS_INSPECT_REQUIRED[@]} optional=${#OMS_INSPECT_OPTIONAL[@]}
    local -i files=${#OMS_INSPECT_FILES[@]} pending

    __dl_out=()
    oms::component::closure "$__dl_id" __dl_members
    for __dl_member in "${__dl_members[@]}"; do
        [[ "$__dl_member" == "$__dl_id" ]] && continue
        __dl_names+="${__dl_names:+, }$(oms::registry::get "$__dl_member" name)"
    done
    [[ -z "$__dl_names" ]] || __dl_out+=("Includes: ${__dl_names}")
    if (( required == 0 )); then
        __dl_out+=("Required packages: none")
    elif (( ${#OMS_INSPECT_REQUIRED_MISSING[@]} == 0 )); then
        __dl_out+=("Required packages: all ${required} installed")
    else
        __dl_out+=("Required packages: missing ${OMS_INSPECT_REQUIRED_MISSING[*]}")
    fi
    if (( ${#OMS_INSPECT_UNAVAILABLE[@]} > 0 )); then
        __dl_out+=("Not in your repositories: ${OMS_INSPECT_UNAVAILABLE[*]}"
            "  Update the system (sudo pacman -Syu); a mirror may also lag behind.")
    fi
    if (( optional > 0 )); then
        if (( ${#OMS_INSPECT_OPTIONAL_MISSING[@]} == 0 )); then
            __dl_out+=("Optional packages: all ${optional} installed")
        else
            __dl_out+=("Optional packages: not installed ${OMS_INSPECT_OPTIONAL_MISSING[*]}")
        fi
    fi
    if (( ${#OMS_SRC_KEYS[@]} > 0 )); then
        local __dl_key __dl_pending=""
        for __dl_key in "${OMS_INSPECT_FETCH_PENDING[@]}"; do
            __dl_pending+="${__dl_pending:+, }$(oms::sources::get "$__dl_key" label)"
        done
        if [[ -z "$__dl_pending" ]]; then
            __dl_out+=("Pinned downloads: all ${#OMS_SRC_KEYS[@]} in place")
        else
            __dl_out+=("Pinned downloads (verified by checksum or commit): ${__dl_pending}")
        fi
    fi
    if (( ${#OMS_INSPECT_BLOCKERS[@]} > 0 )); then
        __dl_out+=("Cannot be applied here: ${OMS_INSPECT_BLOCKERS[*]}")
    fi
    if (( files == 0 )); then
        __dl_out+=("Configuration: none; the programs keep their own defaults")
    else
        pending=$(( ${#OMS_INSPECT_FILES_CREATE[@]} + ${#OMS_INSPECT_FILES_UPDATE[@]} ))
        __dl_out+=("Configuration: ${files} files, $(( files - pending )) up to date")
        local __dl_file __dl_list=""
        if (( ${#OMS_INSPECT_FILES_CREATE[@]} > OMS_FILE_LIST_LIMIT )); then
            __dl_out+=("  To create: ${#OMS_INSPECT_FILES_CREATE[@]} files")
        else
            for __dl_file in "${OMS_INSPECT_FILES_CREATE[@]}"; do
                __dl_list+="${__dl_list:+ }$(oms::config::display_path "$__dl_file")"
            done
            [[ -z "$__dl_list" ]] || __dl_out+=("  To create: ${__dl_list}")
        fi
        __dl_list=""
        if (( ${#OMS_INSPECT_FILES_UPDATE[@]} > OMS_FILE_LIST_LIMIT )); then
            __dl_out+=("  To replace (backups are kept): ${#OMS_INSPECT_FILES_UPDATE[@]} files")
        else
            for __dl_file in "${OMS_INSPECT_FILES_UPDATE[@]}"; do
                __dl_list+="${__dl_list:+ }$(oms::config::display_path "$__dl_file")"
            done
            [[ -z "$__dl_list" ]] || __dl_out+=("  To replace (a backup is kept): ${__dl_list}")
        fi
    fi
    return 0
}

oms::tui::apply() {
    local id="$1" name with_optional=0 rc
    local -a lines=() notes=()

    name="$(oms::registry::get "$id" name)"
    oms::component::inspect "$id" || return 1

    if (( ${#OMS_INSPECT_BLOCKERS[@]} > 0 )); then
        om::ui::error "${name}" "${name} cannot be applied on this system:" "${OMS_INSPECT_BLOCKERS[@]}"
        return 1
    fi
    if (( ${#OMS_INSPECT_UNAVAILABLE[@]} > 0 )); then
        om::ui::error "${name}" \
            "Your repositories do not offer: ${OMS_INSPECT_UNAVAILABLE[*]}" "" \
            "Update the system (sudo pacman -Syu) and try again. A mirror may also lag behind the official repositories."
        return 1
    fi

    if (( ${#OMS_INSPECT_OPTIONAL_MISSING[@]} > 0 )); then
        if om::ui::confirm "${name}: optional packages" \
            "Also install the optional packages?" "" "${OMS_INSPECT_OPTIONAL_MISSING[*]}"; then
            with_optional=1
        fi
        om::ui::input_closed && return 1
    fi

    oms::tui::detail_lines lines "$id"
    if ! om::ui::confirm "Apply ${name}" "${lines[@]}" "" \
        "Packages and files under /usr/local are installed with sudo; it will ask for your password."; then
        return 1
    fi

    # pacman and sudo need the normal terminal.
    om::ui::screen_leave
    oms::component::apply "$id" "$with_optional"
    rc=$?
    om::ui::screen_enter

    if (( rc != 0 )); then
        om::ui::error "${name}" "${name} could not be applied." "${OMS_APPLY_LOG[@]}"
        return 1
    fi
    lines=("${OMS_APPLY_LOG[@]}")
    [[ -n "$OMS_APPLY_BACKUPS" ]] && lines+=("" "Replaced files were backed up in:" "$OMS_APPLY_BACKUPS")
    om::exec::is_dry_run && lines+=("" "Simulation: nothing was changed.")
    oms::component::notes "$id" notes
    (( ${#notes[@]} == 0 )) || lines+=("" "Next steps:" "${notes[@]}")
    om::ui::message "${name} applied" "${lines[@]}"
}

oms::tui::select_environment() {
    local id="$1"
    if oms::settings::set environment "$id" && oms::settings::save; then
        om::ui::message "Environment" "OMS now manages $(oms::registry::get "$id" name)." \
            "" "Saved in $(oms::config::settings_file)"
    else
        om::ui::error "Environment" "The setting could not be saved." "See the log for details."
    fi
}

# labels/enabled/hints are passed by name to om::nav::menu (namerefs).
# shellcheck disable=SC2034
oms::tui::component() {
    local id="$1" name type choice
    local -a actions=() labels=() enabled=() hints=() lines=() notes=()

    name="$(oms::registry::get "$id" name)"
    type="$(oms::registry::get "$id" type)"

    while true; do
        oms::component::inspect "$id" || return 1
        actions=(apply) labels=("Apply") enabled=(1)
        hints=("Install missing packages and configuration")
        if [[ "$OMS_INSPECT_STATE" == "applied" && ${#OMS_INSPECT_OPTIONAL_MISSING[@]} -eq 0 ]]; then
            enabled=(0)
            hints=("already up to date")
        fi
        if [[ "$type" == "environment" ]]; then
            actions+=(select)
            labels+=("Manage with OMS")
            if [[ "$(oms::settings::get environment)" == "$id" ]]; then
                enabled+=(0)
                hints+=("already the environment OMS manages")
            else
                enabled+=(1)
                hints+=("Remember this as the environment OMS manages")
            fi
        fi
        actions+=(details back)
        labels+=("Details" "Back")
        enabled+=(1 1)
        hints+=("Packages and configuration files of this component" "Return to the list")

        om::nav::menu choice "${name^^}" "$(oms::tui::state_text) - $(oms::status::subtitle)" \
            labels enabled hints || return 0
        case "${actions[choice]}" in
            apply) oms::tui::apply "$id" || true ;;
            select) oms::tui::select_environment "$id" ;;
            details)
                oms::tui::detail_lines lines "$id"
                oms::component::notes "$id" notes
                (( ${#notes[@]} == 0 )) || lines+=("" "Notes:" "${notes[@]}")
                om::ui::message "${name}" "$(oms::registry::get "$id" description)" "" "${lines[@]}"
                ;;
            *) return 0 ;;
        esac
        om::ui::input_closed && return 0
    done
}

# shellcheck disable=SC2034
oms::tui::browse() {
    local type="$1" title="$2" id label choice
    local -a ids=() labels=() enabled=() hints=() tags=()

    while true; do
        oms::registry::ids "$type" ids
        labels=() enabled=() hints=()
        for id in "${ids[@]}"; do
            label="$(oms::registry::get "$id" name)"
            tags=()
            if [[ "$type" == "environment" ]]; then
                oms::detect::is_running "$id" && tags+=("running")
                oms::detect::is_installed "$id" && tags+=("installed")
                [[ "$(oms::settings::get environment)" == "$id" ]] && tags+=("managed")
            fi
            (( ${#tags[@]} > 0 )) && label+="  [$(IFS=,; printf '%s' "${tags[*]}")]"
            labels+=("$label")
            if [[ "$(oms::registry::get "$id" available)" == "true" ]]; then
                enabled+=(1)
                hints+=("$(oms::registry::get "$id" description)")
            else
                enabled+=(0)
                hints+=("$(oms::registry::get "$id" unavailable_reason)")
            fi
        done
        labels+=("Back")
        enabled+=(1)
        hints+=("Return to the OmShell menu")

        om::nav::menu choice "$title" "$(oms::status::subtitle)" labels enabled hints || return 0
        (( choice < ${#ids[@]} )) || return 0
        oms::tui::component "${ids[choice]}"
        om::ui::input_closed && return 0
    done
}
