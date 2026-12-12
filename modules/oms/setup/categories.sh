#!/usr/bin/env bash
# modules/oms/setup/categories.sh — the pages of the setup wizard.
# Requires: Bash >= 4.4, OM shared layer, modules/oms/components/registry.sh.
#
# A category is a file setup/categories/<id>.conf (data only):
#   id title description   required
#   order                  position of the page
#   mode                   single (one choice) | multi
#   default                ids chosen when nothing is installed yet (comma list)
# Its items are the components with category=<id>. The id is also the name of
# the command-line flag (--<id> a,b).
#
# Test hook: OMS_CATEGORY_PATHS, the directory to read instead.
#
# Public API:
#   oms::setup::load_categories
#   oms::setup::category_get <id> <field>
#   oms::setup::items <category> <array_var>   component ids, ordered, available or not
#   OMS_CATEGORY_IDS, OMS_CATEGORY_ERRORS

[[ -n "${__OMS_CATEGORIES_LOADED:-}" ]] && return 0
__OMS_CATEGORIES_LOADED=1

declare -ga OMS_CATEGORY_IDS=() OMS_CATEGORY_ERRORS=()
declare -gA OMS_CATEGORIES=()

oms::setup::category_get() {
    printf '%s' "${OMS_CATEGORIES["${1:-}:${2:-}"]:-}"
}

oms::setup::load_categories() {
    local dir conf id field error=""
    local -A entry=()
    local -a found=()

    OMS_CATEGORY_IDS=() OMS_CATEGORY_ERRORS=() OMS_CATEGORIES=()
    dir="${OMS_CATEGORY_PATHS:-${OMS_DIR}/setup/categories}"
    [[ -d "$dir" ]] || return 0
    for conf in "$dir"/*.conf; do
        [[ -f "$conf" ]] || continue
        entry=()
        if ! om::kv::parse "$conf" entry error; then
            OMS_CATEGORY_ERRORS+=("${conf}: ${error}")
            continue
        fi
        id="${entry[id]:-}"
        if [[ ! "$id" =~ ^[a-z][a-z0-9-]*$ || "$id" != "$(basename -- "$conf" .conf)" ]]; then
            OMS_CATEGORY_ERRORS+=("${conf}: id must be lowercase and equal the file name")
            continue
        fi
        if [[ -z "${entry[title]:-}" || -z "${entry[description]:-}" ]] \
            || ! om::validate::positive_int "${entry[order]:-}" \
            || [[ "${entry[mode]:-}" != "single" && "${entry[mode]:-}" != "multi" ]]; then
            OMS_CATEGORY_ERRORS+=("${conf}: needs title, description, a numeric order and mode single|multi")
            continue
        fi
        if [[ -n "${entry[default]:-}" && ! "${entry[default]}" =~ ^[a-z][a-z0-9-]*(,[a-z][a-z0-9-]*)*$ ]]; then
            OMS_CATEGORY_ERRORS+=("${conf}: invalid default")
            continue
        fi
        for field in id title description order mode default; do
            OMS_CATEGORIES["${id}:${field}"]="${entry[$field]:-}"
        done
        found+=("${entry[order]}:${id}")
    done
    while IFS=: read -r _ id; do
        if [[ -n "$id" ]]; then
            OMS_CATEGORY_IDS+=("$id")
        fi
    done < <(printf '%s\n' "${found[@]}" | sort -t: -k1,1n -k2,2)
    return 0
}

oms::setup::items() {
    local category="$1" id
    local -n __it_out="$2"
    local -a rows=()

    __it_out=()
    for id in "${OMS_COMPONENT_IDS[@]}"; do
        [[ "$(oms::registry::get "$id" category)" == "$category" ]] || continue
        rows+=("$(oms::registry::get "$id" order):${id}")
    done
    while IFS=: read -r _ id; do
        if [[ -n "$id" ]]; then
            __it_out+=("$id")
        fi
    done < <(printf '%s\n' "${rows[@]}" | sort -t: -k1,1n -k2,2)
    return 0
}
