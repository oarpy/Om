#!/usr/bin/env bash
# modules/oms/setup/selection.sh — what the user chose in the setup wizard.
# Requires: Bash >= 4.4, OM shared layer, components/registry.sh, categories.sh.
#
# A selection is, for every category, the ids chosen in it. Items that are
# already installed are chosen and LOCKED: uninstalling is not part of the
# wizard. Rules that span categories live here, not in the pages:
#   - conflicts=<ids>   cannot be chosen together
#   - needs_any=<ids>   at least one must be installed or chosen
#   - an AUR package cannot be installed as root
#
# Public API:
#   oms::selection::detect                   which items are installed (cache)
#   oms::selection::installed <id>           0 when installed
#   oms::selection::reset [--no-defaults]    installed items + the defaults
#   oms::selection::get <category> <array>   / set <category> <ids...>
#   oms::selection::locked <category> <array>
#   oms::selection::apply_page <category> <messages_array> <ids...>
#                                            sets a page's choice, dropping what
#                                            it conflicts with elsewhere
#   oms::selection::ids <array>              every chosen id, in page order
#   oms::selection::pending <array>          chosen ids that still need work
#   oms::selection::aur_of <id> <array>      AUR packages of an item and its requirements
#   oms::selection::validate <errors_array>  0 when it can be installed
#   oms::selection::save <file> / load <file> <errors_array>
#   oms::selection::label <id>               "Name  [AUR]"

[[ -n "${__OMS_SELECTION_LOADED:-}" ]] && return 0
__OMS_SELECTION_LOADED=1

declare -gA OMS_SELECTION=() OMS_SELECTION_INSTALLED=()
readonly OMS_SELECTION_VERSION=1

oms::selection::detect() {
    local id

    OMS_SELECTION_INSTALLED=()
    for id in "${OMS_COMPONENT_IDS[@]}"; do
        [[ -n "$(oms::registry::get "$id" category)" ]] || continue
        [[ "$(oms::registry::get "$id" available)" == "true" ]] || continue
        # A component with nothing to install (an AI asset when no agent is
        # installed yet) is "applied" without being anywhere: it is not installed.
        if oms::component::inspect "$id" && [[ "$OMS_INSPECT_STATE" == "applied" ]] \
            && (( ${#OMS_INSPECT_REQUIRED[@]} + ${#OMS_INSPECT_AUR[@]} + ${#OMS_INSPECT_FILES[@]} \
                + ${#OMS_INSPECT_SYSTEM[@]} + ${#OMS_SRC_KEYS[@]} > 0 )); then
            OMS_SELECTION_INSTALLED["$id"]=1
        fi
    done
}

oms::selection::installed() {
    [[ -n "${OMS_SELECTION_INSTALLED[${1:-}]:-}" ]]
}

oms::selection::get() {
    local -n __sg_out="$2"
    __sg_out=()
    read -r -a __sg_out <<<"${OMS_SELECTION[${1:-}]:-}"
}

oms::selection::set() {
    local category="$1"
    shift
    OMS_SELECTION["$category"]="$*"
}

oms::selection::locked() {
    local category="$1" id
    local -n __sl_out="$2"
    local -a items=()

    __sl_out=()
    oms::setup::items "$category" items
    for id in "${items[@]}"; do
        if oms::selection::installed "$id"; then
            __sl_out+=("$id")
        fi
    done
    return 0
}

oms::selection::_has() {
    local id="$1" category chosen
    local -a list=()

    for category in "${OMS_CATEGORY_IDS[@]}"; do
        oms::selection::get "$category" list
        for chosen in "${list[@]}"; do
            [[ "$chosen" == "$id" ]] && return 0
        done
    done
    return 1
}

# True when at least one of the comma separated ids is chosen or installed.
oms::selection::_needs_met() {
    local id
    local -a wanted=()

    IFS=, read -r -a wanted <<<"$1"
    (( ${#wanted[@]} == 0 )) && return 0
    for id in "${wanted[@]}"; do
        if oms::selection::_has "$id" || oms::selection::installed "$id"; then
            return 0
        fi
    done
    return 1
}

oms::selection::reset() {
    local category id no_defaults="${1:-}"
    local -a defaults=() items=() kept=() locked=()

    OMS_SELECTION=()
    for category in "${OMS_CATEGORY_IDS[@]}"; do
        oms::selection::locked "$category" locked
        oms::selection::set "$category" "${locked[@]}"
    done
    # Without defaults (the command line) only what is installed is chosen.
    [[ "$no_defaults" == "--no-defaults" ]] && return 0
    # Defaults only where the category has nothing yet, and only for items that
    # exist, are available and do not conflict with what is chosen.
    for category in "${OMS_CATEGORY_IDS[@]}"; do
        oms::selection::get "$category" kept
        (( ${#kept[@]} == 0 )) || continue
        IFS=, read -r -a defaults <<<"$(oms::setup::category_get "$category" default)"
        for id in "${defaults[@]}"; do
            [[ -n "$id" ]] || continue
            oms::registry::has "$id" || continue
            [[ "$(oms::registry::get "$id" category)" == "$category" ]] || continue
            [[ "$(oms::registry::get "$id" available)" == "true" ]] || continue
            oms::selection::get "$category" kept
            if [[ "$(oms::setup::category_get "$category" mode)" == "single" ]] && (( ${#kept[@]} > 0 )); then
                continue
            fi
            oms::selection::set "$category" "${kept[@]}" "$id"
        done
    done
    # A default that needs something that is not there is not a default.
    for category in "${OMS_CATEGORY_IDS[@]}"; do
        oms::selection::get "$category" items
        kept=()
        for id in "${items[@]}"; do
            if oms::selection::installed "$id" \
                || oms::selection::_needs_met "$(oms::registry::get "$id" needs_any)"; then
                kept+=("$id")
            fi
        done
        oms::selection::set "$category" "${kept[@]}"
    done
}

oms::selection::apply_page() {
    local category="$1"
    local -n __ap_messages="$2"
    shift 2
    local other id victim
    local -a list=() conflicts=() kept=()

    __ap_messages=()
    oms::selection::set "$category" "$@"
    for id in "$@"; do
        IFS=, read -r -a conflicts <<<"$(oms::registry::get "$id" conflicts)"
        for victim in "${conflicts[@]}"; do
            [[ -n "$victim" ]] || continue
            for other in "${OMS_CATEGORY_IDS[@]}"; do
                oms::selection::get "$other" list
                kept=()
                local removed=0 candidate
                for candidate in "${list[@]}"; do
                    if [[ "$candidate" == "$victim" ]] && ! oms::selection::installed "$candidate"; then
                        removed=1
                    else
                        kept+=("$candidate")
                    fi
                done
                if (( removed )); then
                    oms::selection::set "$other" "${kept[@]}"
                    __ap_messages+=("$(oms::registry::get "$victim" name) was unselected: it conflicts with $(oms::registry::get "$id" name).")
                fi
            done
        done
    done
}

oms::selection::ids() {
    local -n __si_out="$1"
    local category id
    local -a list=()

    __si_out=()
    for category in "${OMS_CATEGORY_IDS[@]}"; do
        oms::selection::get "$category" list
        for id in "${list[@]}"; do
            __si_out+=("$id")
        done
    done
}

oms::selection::pending() {
    local -n __sp_out="$1"
    local id
    local -a all=()

    __sp_out=()
    oms::selection::ids all
    for id in "${all[@]}"; do
        if ! oms::selection::installed "$id"; then
            __sp_out+=("$id")
        fi
    done
    return 0
}

oms::selection::aur_of() {
    local id="$1" member
    local -n __ao_out="$2"
    local -a members=() list=()

    __ao_out=()
    oms::component::closure "$id" members
    for member in "${members[@]}"; do
        list=()
        om::pkg::read_list "$(oms::registry::get "$member" dir)/packages/aur.list" list || true
        oms::component::_merge __ao_out "${list[@]}"
    done
}

oms::selection::label() {
    local id="$1" name
    local -a aur=()

    name="$(oms::registry::get "$id" name)"
    oms::selection::aur_of "$id" aur
    if (( ${#aur[@]} > 0 )); then
        printf '%s  [AUR]' "$name"
    else
        printf '%s' "$name"
    fi
    oms::selection::installed "$id" && printf '  (installed)'
    return 0
}

oms::selection::validate() {
    local -n __sv_errors="$1"
    local category id other mode reason
    local -a list=() conflicts=() aur=() pending=()

    __sv_errors=()
    for category in "${OMS_CATEGORY_IDS[@]}"; do
        oms::selection::get "$category" list
        mode="$(oms::setup::category_get "$category" mode)"
        if [[ "$mode" == "single" ]] && (( ${#list[@]} > 1 )); then
            __sv_errors+=("${category}: only one can be chosen (${list[*]})")
        fi
        for id in "${list[@]}"; do
            if ! oms::registry::has "$id" || [[ "$(oms::registry::get "$id" category)" != "$category" ]]; then
                __sv_errors+=("${category}: '${id}' is not an item of this category")
                continue
            fi
            if [[ "$(oms::registry::get "$id" available)" != "true" ]] && ! oms::selection::installed "$id"; then
                __sv_errors+=("${category}: $(oms::registry::get "$id" name) is not available ($(oms::registry::get "$id" unavailable_reason))")
            fi
            IFS=, read -r -a conflicts <<<"$(oms::registry::get "$id" conflicts)"
            for other in "${conflicts[@]}"; do
                [[ -n "$other" ]] || continue
                if oms::selection::_has "$other"; then
                    __sv_errors+=("$(oms::registry::get "$id" name) cannot be used together with $(oms::registry::get "$other" name)")
                fi
            done
            if ! oms::selection::_needs_met "$(oms::registry::get "$id" needs_any)"; then
                __sv_errors+=("$(oms::registry::get "$id" name) needs one of: $(oms::registry::get "$id" needs_any) (installed or chosen)")
            fi
        done
    done

    oms::selection::pending pending
    for id in "${pending[@]}"; do
        oms::selection::aur_of "$id" aur
        if (( ${#aur[@]} > 0 )) && reason="$(oms::aur::check)"; then
            :
        elif (( ${#aur[@]} > 0 )); then
            __sv_errors+=("$(oms::registry::get "$id" name): ${reason}")
        fi
    done
    (( ${#__sv_errors[@]} == 0 ))
}

oms::selection::save() {
    local file="$1" dir tmp category

    if [[ -z "$file" || "$file" != /* || "$file" == *$'\n'* ]]; then
        om::log::error "selection: refusing to save to '${file}' (absolute path required)"
        return 1
    fi
    dir="$(dirname -- "$file")"
    (umask 077 && mkdir -p -- "$dir") 2>/dev/null || return 1
    tmp="$(umask 077 && mktemp -- "${dir}/.selection.XXXXXX")" || return 1
    {
        printf '# OMS setup selection. Load it with: om run oms setup --selection %s\n' "$file"
        printf 'selection_version=%s\n' "$OMS_SELECTION_VERSION"
        for category in "${OMS_CATEGORY_IDS[@]}"; do
            printf '%s=%s\n' "$category" "$(oms::selection::_csv "$category")"
        done
    } >"$tmp"
    if ! chmod 600 -- "$tmp" || ! mv -f -- "$tmp" "$file"; then
        rm -f -- "$tmp"
        return 1
    fi
}

oms::selection::_csv() {
    local -a list=()
    local IFS=,
    oms::selection::get "$1" list
    printf '%s' "${list[*]}"
}

# oms::selection::load <file> <errors_array> — replaces the selection with the
# file's (installed items stay chosen). Unknown keys and ids are errors.
oms::selection::load() {
    local file="$1" key category error=""
    local -n __ld_errors="$2"
    local -A entries=()
    local -a ids=() locked=()

    __ld_errors=()
    if ! om::kv::parse "$file" entries error; then
        __ld_errors+=("$error")
        return 1
    fi
    if [[ "${entries[selection_version]:-}" != "$OMS_SELECTION_VERSION" ]]; then
        __ld_errors+=("selection_version must be ${OMS_SELECTION_VERSION}")
    fi
    for key in "${!entries[@]}"; do
        [[ "$key" == "selection_version" ]] && continue
        if [[ -z "$(oms::setup::category_get "$key" id)" ]]; then
            __ld_errors+=("unknown category '${key}'")
        fi
    done
    (( ${#__ld_errors[@]} == 0 )) || return 1

    OMS_SELECTION=()
    for category in "${OMS_CATEGORY_IDS[@]}"; do
        IFS=, read -r -a ids <<<"${entries[$category]:-}"
        oms::selection::locked "$category" locked
        oms::component::_merge ids "${locked[@]}"
        oms::selection::set "$category" "${ids[@]}"
    done
    oms::selection::validate __ld_errors
}
