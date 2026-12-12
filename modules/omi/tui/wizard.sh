#!/usr/bin/env bash
# modules/omi/tui/wizard.sh — drives the installation wizard steps.
# Requires: Bash >= 4.4, OM shared layer, the OMI plan files and tui/steps/*.
#
# Each step is a function omi::step::<name> that returns:
#   0  value chosen          -> next step
#   1  back / cancelled      -> previous step (before the first: ask to exit)
#   3  nothing to ask        -> keep moving in the current direction
#
# Public API:
#   omi::wizard::run              all steps in order; 0 done, 1 cancelled
#   omi::wizard::edit <step>      a single step (from the summary)
#   omi::wizard::heading <title>  title with "step N of M" while in the wizard
#   omi::wizard::subtitle         mode banner (simulation / installation)
#   OMI_WIZARD_STEPS, OMI_STEP_TITLES

[[ -n "${__OMI_WIZARD_LOADED:-}" ]] && return 0
__OMI_WIZARD_LOADED=1

readonly -a OMI_WIZARD_STEPS=(distro keyboard locale timezone hostname user environment bootloader disk home sizes storage)
declare -grA OMI_STEP_TITLES=(
    [distro]="Distribution"
    [keyboard]="Keyboard layout"
    [locale]="Language"
    [timezone]="Time zone"
    [hostname]="Host name"
    [user]="User account"
    [environment]="Environment"
    [bootloader]="Boot loader"
    [disk]="Disk"
    [home]="Home disk"
    [sizes]="Partition sizes"
    [storage]="Storage"
)

__omi_wizard_position=""

omi::wizard::heading() {
    if [[ -n "$__omi_wizard_position" ]]; then
        printf '%s - step %s of %s' "$1" "$__omi_wizard_position" "${#OMI_WIZARD_STEPS[@]}"
    else
        printf '%s' "$1"
    fi
}

omi::wizard::subtitle() {
    if om::exec::is_dry_run; then
        printf 'SIMULATION - nothing will be changed'
    else
        printf 'Installation mode'
    fi
}

# Asks whether to leave OMI. End of input counts as yes (nothing to wait for).
omi::wizard::confirm_exit() {
    om::ui::input_closed && return 0
    om::ui::confirm "Exit OmInstaller" "Leave the installer? Your answers will be lost unless you saved the plan."
}

omi::wizard::run() {
    local -i index=0 direction=1 rc count=${#OMI_WIZARD_STEPS[@]}
    local step

    while (( index < count )); do
        if (( index < 0 )); then
            if omi::wizard::confirm_exit; then
                __omi_wizard_position=""
                return 1
            fi
            index=0
            direction=1
            continue
        fi

        step="${OMI_WIZARD_STEPS[index]}"
        __omi_wizard_position=$(( index + 1 ))
        om::log::debug "wizard: step ${step}"
        "omi::step::${step}"
        rc=$?

        case "$rc" in
            0)
                index+=1
                direction=1
                ;;
            3) index=$(( index + direction )) ;;
            1)
                if om::ui::input_closed; then
                    __omi_wizard_position=""
                    return 1
                fi
                index+=-1
                direction=-1
                ;;
            *)
                __omi_wizard_position=""
                om::log::error "wizard: step ${step} failed (${rc})"
                return 1
                ;;
        esac
    done

    __omi_wizard_position=""
    return 0
}

omi::wizard::edit() {
    local step="$1" rc

    __omi_wizard_position=""
    "omi::step::${step}"
    rc=$?
    if (( rc == 3 )); then
        if [[ "$step" == "home" ]]; then
            om::ui::message "${OMI_STEP_TITLES[$step]}" "There is no other disk to keep /home on."
        elif [[ "$step" == "sizes" ]]; then
            om::ui::message "${OMI_STEP_TITLES[$step]}" "Choose a disk first."
        else
            om::ui::message "${OMI_STEP_TITLES[$step]}" \
                "There is nothing to choose here for $(omi::catalog::distro "$(omi::plan::get distro)" name)."
        fi
    fi
    return 0
}
