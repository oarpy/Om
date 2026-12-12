#!/usr/bin/env bash
# modules/oms/tui/setup.sh — the setup wizard: choose by category, install it all.
# Requires: Bash >= 4.4, OM shared layer (om::ui::choose), setup/{categories,
#           selection,engine}.sh.
#
# Pages, in order: Welcome -> one page per category (setup/categories/) ->
# Summary -> Install -> Finish. Next and Back are on every page; Back from the
# Welcome page leaves. The summary is the only question: it names every
# package, the AUR ones one by one, and says the install runs --noconfirm.
#
# Public API:
#   oms::tui::setup     0 when the wizard ends (installed or left); 1 on failure

[[ -n "${__OMS_TUI_SETUP_LOADED:-}" ]] && return 0
__OMS_TUI_SETUP_LOADED=1

# oms::tui::_setup_page <category> — shows one category page; 0 next, 1 back.
# ids/labels/hints/selected/locked are passed by name to om::ui::choose (namerefs).
# shellcheck disable=SC2034
oms::tui::_setup_page() {
    local category="$1" id hint mode title subtitle
    local -a ids=() labels=() hints=() selected=() locked=() result=() messages=() items=() aur=()

    oms::setup::items "$category" items
    for id in "${items[@]}"; do
        [[ "$(oms::registry::get "$id" available)" == "true" ]] || oms::selection::installed "$id" || continue
        ids+=("$id")
        labels+=("$(oms::selection::label "$id")")
        hint="$(oms::registry::get "$id" description)"
        oms::selection::aur_of "$id" aur
        (( ${#aur[@]} == 0 )) || hint+=". From the AUR: ${aur[*]}"
        [[ -z "$(oms::registry::get "$id" needs_any)" ]] || hint+=". Needs: $(oms::registry::get "$id" needs_any)"
        hints+=("$hint")
    done
    if (( ${#ids[@]} == 0 )); then
        return 3
    fi
    oms::selection::get "$category" selected
    oms::selection::locked "$category" locked
    mode="$(oms::setup::category_get "$category" mode)"
    title="$(oms::setup::category_get "$category" title)"
    subtitle="$(oms::setup::category_get "$category" description)"
    [[ "$mode" == "single" ]] && subtitle+=" (Space again to choose none)"

    om::ui::choose result "$(oms::tui::_setup_heading "$title")" "$subtitle" "$mode" \
        ids labels hints selected locked || return 1
    oms::selection::apply_page "$category" messages "${result[@]}"
    if (( ${#messages[@]} > 0 )); then
        om::ui::message "$title" "${messages[@]}"
    fi
}

__oms_setup_position=""
oms::tui::_setup_heading() {
    if [[ -n "$__oms_setup_position" ]]; then
        printf '%s  (%s)' "$1" "$__oms_setup_position"
    else
        printf '%s' "$1"
    fi
}

# labels/enabled/hints are passed by name to om::nav::menu (namerefs).
# shellcheck disable=SC2034
oms::tui::_setup_welcome() {
    local choice helper
    local -a labels=("Start" "Leave") enabled=(1 1) hints=() 

    helper="$(oms::aur::helper)"
    hints=("Choose what you want, page by page, and install it all at once" "Back to the menu")
    om::nav::menu choice "OmShell setup" \
        "Installed from the catalog: ${#OMS_SELECTION_INSTALLED[@]}. AUR helper: ${helper:-none}. Items marked [AUR] are built from recipes nobody at OM reviewed." \
        labels enabled hints || return 1
    (( choice == 0 ))
}

oms::tui::_setup_summary() {
    local -a lines=()
    local rc

    oms::setup::prepare lines
    rc=$?
    case "$rc" in
        0)
            om::ui::confirm "Install" "${lines[@]}" "" "Install now?"
            return $?
            ;;
        3)
            om::ui::message "Nothing to do" "${lines[@]}"
            return 3
            ;;
        *)
            om::ui::error "This cannot be installed" "${OMS_SETUP_ERRORS[@]}"
            return 1
            ;;
    esac
}

oms::tui::_setup_install() {
    local -a lines=() all=() n=()
    local id rc

    om::ui::screen_leave
    printf '\nInstalling...\n'
    OMS_SHOW_STAGES=1 oms::setup::install
    rc=$?
    om::ui::screen_enter
    if (( rc != 0 )); then
        om::ui::error "The installation stopped" \
            "It stopped at: ${OMS_SETUP_FAILED_STAGE}." "" "${OMS_APPLY_LOG[@]}" "" \
            "Nothing after that stage ran. You can run the setup again: it only does what is missing." \
            "Log: $(om::log::file)"
        return 1
    fi
    lines=("${OMS_APPLY_LOG[@]}")
    [[ -n "$OMS_APPLY_BACKUPS" ]] && lines+=("" "Replaced files were backed up in:" "$OMS_APPLY_BACKUPS")
    om::exec::is_dry_run && lines+=("" "Simulation: nothing was changed.")
    oms::selection::ids all
    for id in "${all[@]}"; do
        n=()
        oms::component::notes "$id" n
        (( ${#n[@]} == 0 )) || lines+=("" "$(oms::registry::get "$id" name):" "${n[@]}")
    done
    om::ui::message "Setup finished" "${lines[@]}"
}

oms::tui::setup() {
    local -a pages=("welcome")
    local -i index=0 direction=1 rc count
    local category

    om::ui::screen_enter
    oms::selection::detect
    oms::selection::reset
    for category in "${OMS_CATEGORY_IDS[@]}"; do
        pages+=("category:${category}")
    done
    pages+=("summary")
    count=${#pages[@]}

    while (( index < count )); do
        if (( index < 0 )); then
            __oms_setup_position=""
            return 0
        fi
        __oms_setup_position="$(( index + 1 ))/${count}"
        case "${pages[index]}" in
            welcome) oms::tui::_setup_welcome ;;
            category:*) oms::tui::_setup_page "${pages[index]#category:}" ;;
            summary) oms::tui::_setup_summary ;;
        esac
        rc=$?
        if om::ui::input_closed; then
            __oms_setup_position=""
            return 0
        fi
        case "${pages[index]}" in
            summary)
                case "$rc" in
                    0)
                        __oms_setup_position=""
                        oms::tui::_setup_install
                        return $?
                        ;;
                    3)
                        __oms_setup_position=""
                        return 0
                        ;;
                    *)
                        index+=-1
                        direction=-1
                        continue
                        ;;
                esac
                ;;
        esac
        case "$rc" in
            0)
                index+=1
                direction=1
                ;;
            3) index=$(( index + direction )) ;;
            *)
                index+=-1
                direction=-1
                ;;
        esac
    done
    __oms_setup_position=""
}
