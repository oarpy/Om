#!/usr/bin/env bash
# modules/oms/setup/cli.sh — `om run oms setup`, with or without the wizard.
# Requires: Bash >= 4.4, OM shared layer, setup/{categories,selection,engine}.sh,
#           tui/setup.sh.
#
#   om run oms setup                       the wizard (TUI)
#   om run oms setup --list                categories and their items
#   om run oms setup --<category> a,b ...  choose without the wizard; one flag per
#                                          category, an id list or "none"
#   --selection FILE / --export-selection FILE    load / save a selection
#   --yes                                  do not ask for the confirmation
#   --dry-run (global)                     show what would happen
#
# With category flags (or --selection) only what you name is chosen, plus what
# is already installed: no defaults. The summary is shown, and unless --yes it
# asks once. Exit codes: 0 done, 1 the installation failed, 2 usage (unknown
# category or item, conflicts, rules not met), 130 input ended.
#
# Public API:
#   oms::cli::setup [args...]

[[ -n "${__OMS_CLI_SETUP_LOADED:-}" ]] && return 0
__OMS_CLI_SETUP_LOADED=1

oms::cli::setup_usage() {
    local category
    printf 'Usage: om run oms setup [options]\n\n'
    printf 'Without options it opens the setup wizard.\n\n'
    printf 'Options:\n'
    for category in "${OMS_CATEGORY_IDS[@]}"; do
        printf '  --%-10s <ids>   %s (%s)\n' "$category" "$(oms::setup::category_get "$category" title)" \
            "$(oms::setup::category_get "$category" mode)"
    done
    printf '  --list              list categories and items\n'
    printf '  --selection FILE    load a selection saved with --export-selection\n'
    printf '  --export-selection FILE   save the selection and stop\n'
    printf '  --yes               install without asking for the confirmation\n'
    printf '  --dry-run           show what would be done, change nothing\n'
}

oms::cli::setup_list() {
    local category id
    local -a items=()

    for category in "${OMS_CATEGORY_IDS[@]}"; do
        printf '%s  (%s)  %s\n' "$category" "$(oms::setup::category_get "$category" mode)" \
            "$(oms::setup::category_get "$category" description)"
        oms::setup::items "$category" items
        for id in "${items[@]}"; do
            printf '    %-22s %s\n' "$id" "$(oms::selection::label "$id")"
        done
    done
}

oms::cli::setup() {
    local arg category value file="" export_file="" yes=0 any=0 list=0 rc
    local -A given=()
    local -a ids=() lines=() errors=()

    while (( $# > 0 )); do
        arg="$1"
        case "$arg" in
            -h | --help)
                oms::cli::setup_usage
                return "$OM_EXIT_OK"
                ;;
            --list) list=1; shift ;;
            --yes | -y) yes=1; shift ;;
            --selection | --export-selection)
                if (( $# < 2 )) || [[ -z "$2" ]]; then
                    om::error::print "${arg} needs a file argument"
                    return "$OM_EXIT_USAGE"
                fi
                if [[ "$arg" == "--selection" ]]; then file="$2"; else export_file="$2"; fi
                any=1
                shift 2
                ;;
            --*)
                category="${arg#--}"
                if [[ -z "$(oms::setup::category_get "$category" id)" ]]; then
                    om::error::print "unknown option: '${arg}' (see: om run oms setup --help)"
                    return "$OM_EXIT_USAGE"
                fi
                if (( $# < 2 )); then
                    om::error::print "${arg} needs an id list (or 'none')"
                    return "$OM_EXIT_USAGE"
                fi
                given["$category"]="$2"
                any=1
                shift 2
                ;;
            *)
                om::error::print "unknown argument: '${arg}' (see: om run oms setup --help)"
                return "$OM_EXIT_USAGE"
                ;;
        esac
    done

    oms::selection::detect
    if (( list )); then
        oms::cli::setup_list
        return "$OM_EXIT_OK"
    fi
    if (( ! any && ! yes )); then
        oms::tui::setup
        return "$OM_EXIT_OK"
    fi

    oms::selection::reset --no-defaults
    if [[ -n "$file" ]] && ! oms::selection::load "$file" errors; then
        om::error::print "the selection in ${file} cannot be used:" "${errors[@]}"
        return "$OM_EXIT_USAGE"
    fi
    for category in "${!given[@]}"; do
        value="${given[$category]}"
        ids=()
        [[ "$value" == "none" ]] || IFS=, read -r -a ids <<<"$value"
        for arg in "${ids[@]}"; do
            if [[ ! "$arg" =~ ^[a-z][a-z0-9-]*$ ]] || ! oms::registry::has "$arg" \
                || [[ "$(oms::registry::get "$arg" category)" != "$category" ]]; then
                om::error::print "'${arg}' is not an item of --${category} (see: om run oms setup --list)"
                return "$OM_EXIT_USAGE"
            fi
        done
        local -a locked=()
        oms::selection::locked "$category" locked
        oms::component::_merge ids "${locked[@]}"
        oms::selection::set "$category" "${ids[@]}"
    done

    if [[ -n "$export_file" ]]; then
        if ! oms::selection::save "$export_file"; then
            om::error::print "the selection could not be saved in ${export_file}"
            return "$OM_EXIT_USAGE"
        fi
        printf 'Selection saved in %s\n' "$export_file"
        return "$OM_EXIT_OK"
    fi

    oms::setup::prepare lines
    rc=$?
    case "$rc" in
        0) ;;
        3)
            printf '%s\n' "${lines[@]}"
            return "$OM_EXIT_OK"
            ;;
        *)
            om::error::print "this selection cannot be installed:" "${OMS_SETUP_ERRORS[@]}"
            return "$OM_EXIT_USAGE"
            ;;
    esac
    printf '%s\n' "${lines[@]}"
    if (( ! yes )); then
        if ! om::ui::confirm "Install" "Install this now?"; then
            om::ui::input_closed && return "$OM_EXIT_CANCELLED"
            printf 'Nothing was changed.\n'
            return "$OM_EXIT_OK"
        fi
    fi
    OMS_SHOW_STAGES=1 oms::setup::install
    rc=$?
    if (( rc != 0 )); then
        printf '%s\n' "${OMS_APPLY_LOG[@]}" >&2
        om::error::print "the installation stopped at: ${OMS_SETUP_FAILED_STAGE}; details are in $(om::log::file)"
        return "$OM_EXIT_ERROR"
    fi
    printf '%s\n' "${OMS_APPLY_LOG[@]}"
    return "$OM_EXIT_OK"
}
