#!/usr/bin/env bash
# core/release/commands.sh — what the user sees of OM's own life cycle.
# Requires: Bash >= 4.4, core/lib/shared.sh, core/config.sh,
#           core/release/{layout,manifest,archive,install,update}.sh.
#
# The command line (om install | update | rollback | uninstall) and the
# "Update OM" entry of the main menu. Decisions and messages live here;
# the files above do the work.
#
# Public API:
#   om::release::command <name> [options]   returns the process exit code
#   om::release::menu_update                the main menu's "Update OM"

[[ -n "${__OM_RELEASE_COMMANDS_LOADED:-}" ]] && return 0
__OM_RELEASE_COMMANDS_LOADED=1

om::release::_sudo_note() {
    om::release::needs_sudo || return 0
    printf 'Changing %s needs administrator rights: sudo will ask for your password.\n' "$OM_RELEASE_PREFIX"
}

om::release::_not_installed_copy() {
    om::error::print "this copy of OM runs from ${OM_ROOT} and was not installed from a release;" \
        "update it the way you got it"
}

om::release::cmd_install() {
    local active

    if om::release::runs_installed_copy; then
        printf 'OM %s is already installed in %s.\n' "$OM_VERSION" "$OM_RELEASE_PREFIX"
        return "$OM_EXIT_OK"
    fi
    if [[ "$(om::release::bin_state)" == "foreign" ]]; then
        om::error::print "${OM_RELEASE_BIN} exists and does not belong to OM; move it away and try again"
        return "$OM_EXIT_ERROR"
    fi

    active="$(om::release::active_version)" || active=""
    printf 'Installing OM %s into %s' "$OM_VERSION" "$OM_RELEASE_PREFIX"
    [[ -n "$active" ]] && printf ' (installed: %s)' "$active"
    printf '\n'
    om::release::_sudo_note

    if ! om::release::install_tree "$OM_ROOT"; then
        om::error::print "the installation failed; details are in $(om::log::file)"
        return "$OM_EXIT_ERROR"
    fi
    om::exec::is_dry_run && return "$OM_EXIT_OK"
    printf 'OM %s is installed. Start it with: om\n' "$OM_VERSION"
    return "$OM_EXIT_OK"
}

om::release::cmd_update() {
    local check_only="$1" assume_yes="$2"
    local -A manifest=()

    if ! om::release::runs_installed_copy; then
        om::release::_not_installed_copy
        return "$OM_EXIT_INCOMPATIBLE"
    fi

    printf 'Looking for a newer OM at %s\n' "$(om::release::update::url)"
    if ! om::release::update::latest manifest; then
        om::error::print "could not get a verified release; details are in $(om::log::file)"
        return "$OM_EXIT_ERROR"
    fi
    if ! om::release::version_newer "${manifest[version]}" "$OM_VERSION"; then
        printf 'OM %s is up to date.\n' "$OM_VERSION"
        return "$OM_EXIT_OK"
    fi
    printf 'OM %s is available (installed: %s).\n' "${manifest[version]}" "$OM_VERSION"
    (( check_only )) && return "$OM_EXIT_OK"

    if (( ! assume_yes )) && ! om::ui::confirm "Update OM" \
        "Installed: ${OM_VERSION}" "Available: ${manifest[version]}" "" \
        "OM ${OM_VERSION} stays installed: 'om rollback' returns to it."; then
        printf 'Nothing was changed.\n'
        return "$OM_EXIT_OK"
    fi

    om::release::_sudo_note
    if ! om::release::update::apply "${manifest[version]}" "${manifest[sha256]}"; then
        om::error::print "the update failed; OM ${OM_VERSION} is still the installed version." \
            "Details are in $(om::log::file)"
        return "$OM_EXIT_ERROR"
    fi
    printf 'OM was updated to %s. Start om again to use it.\n' "${manifest[version]}"
    return "$OM_EXIT_OK"
}

om::release::cmd_rollback() {
    local assume_yes="$1" active previous

    if ! active="$(om::release::active_version)"; then
        om::error::print "OM is not installed in ${OM_RELEASE_PREFIX}"
        return "$OM_EXIT_INCOMPATIBLE"
    fi
    if ! previous="$(om::release::previous_version)"; then
        om::error::print "there is no previous release to return to (installed: ${active})"
        return "$OM_EXIT_ERROR"
    fi

    if (( ! assume_yes )) && ! om::ui::confirm "Return to the previous OM" \
        "Installed: ${active}" "Previous: ${previous}" "" \
        "OM ${active} stays installed: 'om rollback' again returns to it."; then
        printf 'Nothing was changed.\n'
        return "$OM_EXIT_OK"
    fi

    om::release::_sudo_note
    if ! om::release::rollback; then
        om::error::print "could not return to OM ${previous}; details are in $(om::log::file)"
        return "$OM_EXIT_ERROR"
    fi
    printf 'OM %s is the installed version again. Start om again to use it.\n' "$previous"
    return "$OM_EXIT_OK"
}

om::release::cmd_uninstall() {
    local purge="$1" assume_yes="$2"
    local config_home="${XDG_CONFIG_HOME:-${HOME}/.config}/om"
    local data_home="${XDG_DATA_HOME:-${HOME}/.local/share}/om"
    local -a lines=()

    if [[ ! -d "$OM_RELEASE_PREFIX" && "$(om::release::bin_state)" != "ours" ]]; then
        printf 'OM is not installed in %s.\n' "$OM_RELEASE_PREFIX"
        return "$OM_EXIT_OK"
    fi

    lines=("This removes OM from this system:" "  ${OM_RELEASE_PREFIX}" "  ${OM_RELEASE_BIN}")
    if [[ -n "$purge" ]]; then
        lines+=("  ${OM_RELEASE_ETC}" "  ${OM_RELEASE_STATE}")
    else
        lines+=("" "Kept: ${OM_RELEASE_ETC} (remove it too with --purge)")
    fi
    lines+=("Kept: your own settings and data in ${config_home} and ${data_home}"
        "Kept: everything OM installed or configured on this system"
        "      (packages, desktop components, AI assets)")

    if (( ! assume_yes )) && ! om::ui::confirm "Uninstall OM" "${lines[@]}"; then
        printf 'Nothing was changed.\n'
        return "$OM_EXIT_OK"
    fi

    om::release::_sudo_note
    if ! om::release::uninstall "$purge"; then
        om::error::print "the uninstallation did not finish; details are in $(om::log::file)"
        return "$OM_EXIT_ERROR"
    fi
    om::exec::is_dry_run && return "$OM_EXIT_OK"
    printf 'OM was uninstalled.\n'
    return "$OM_EXIT_OK"
}

om::release::command() {
    local command="$1"
    shift
    local allowed option
    local -i check_only=0 assume_yes=0 dry_run=0
    local purge=""

    case "$command" in
        install) allowed=" --dry-run " ;;
        update) allowed=" --check --yes " ;;
        rollback) allowed=" --yes " ;;
        uninstall) allowed=" --purge --yes --dry-run " ;;
        *) return "$OM_EXIT_USAGE" ;;
    esac
    for option in "$@"; do
        if [[ "$option" != --* || "$allowed" != *" ${option} "* ]]; then
            om::error::print "'${command}' does not accept '${option}' (see: om help)"
            return "$OM_EXIT_USAGE"
        fi
        case "$option" in
            --check) check_only=1 ;;
            --yes) assume_yes=1 ;;
            --dry-run) dry_run=1 ;;
            --purge) purge="purge" ;;
        esac
    done

    if ! om::release::layout::init; then
        om::error::print "OM_INSTALL_ROOT is not a directory: ${OM_INSTALL_ROOT:-}"
        return "$OM_EXIT_ERROR"
    fi
    (( dry_run )) && om::exec::set_dry_run true

    case "$command" in
        install) om::release::cmd_install ;;
        update) om::release::cmd_update "$check_only" "$assume_yes" ;;
        rollback) om::release::cmd_rollback "$assume_yes" ;;
        uninstall) om::release::cmd_uninstall "$purge" "$assume_yes" ;;
    esac
}

# The main menu's "Update OM": the same steps as `om update`, as dialogs.
# After a successful update the new release takes over this process.
om::release::menu_update() {
    local -A manifest=()

    if ! om::release::layout::init || ! om::release::runs_installed_copy; then
        om::ui::message "Update OM" \
            "This copy of OM runs from ${OM_ROOT}" \
            "and was not installed from a release: update it the way you got it." \
            "" \
            "Installed version: ${OM_VERSION}"
        return 0
    fi

    om::ui::screen_leave
    printf 'Looking for a newer OM at %s\n' "$(om::release::update::url)"
    if ! om::release::update::latest manifest; then
        om::ui::screen_enter
        om::ui::error "Update OM" "Could not get a verified release." \
            "" "Installed version: ${OM_VERSION}" "Details were written to the log:" "$(om::log::file)"
        return 0
    fi
    om::ui::screen_enter

    if ! om::release::version_newer "${manifest[version]}" "$OM_VERSION"; then
        om::ui::message "Update OM" "OM is up to date." "" "Installed version: ${OM_VERSION}"
        return 0
    fi
    om::ui::confirm "Update OM" \
        "Installed: ${OM_VERSION}" "Available: ${manifest[version]}" "" \
        "OM ${OM_VERSION} stays installed: 'om rollback' returns to it." || return 0

    om::ui::screen_leave
    om::release::_sudo_note
    if ! om::release::update::apply "${manifest[version]}" "${manifest[sha256]}"; then
        om::ui::screen_enter
        om::ui::error "Update OM" "The update failed. OM ${OM_VERSION} is still the installed version." \
            "" "Details were written to the log:" "$(om::log::file)"
        return 0
    fi

    printf 'OM was updated to %s. Starting it...\n' "${manifest[version]}"
    om::log::info "updated to ${manifest[version]}; handing over to the new release"
    om::ui::restore
    exec "${OM_RELEASE_PREFIX}/current/om"
}
