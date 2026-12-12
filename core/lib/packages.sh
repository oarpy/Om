#!/usr/bin/env bash
# core/lib/packages.sh — package manager abstraction shared by Core and modules.
# Requires: Bash >= 4.4, core/lib/logging.sh, core/lib/validation.sh,
#           core/lib/exec.sh.
#
# Phase 3 supports pacman (Arch Linux and derivatives). Queries are
# read-only and run directly; installation goes through om::exec::run (so it
# honours dry-run) and uses sudo when not running as root.
#
# AUR helpers (yay, paru) are only DETECTED here. Building AUR packages runs
# recipes nobody at OM reviewed; OMS does it, as the normal user and only for
# items the user chose (modules/oms/setup/aur.sh).
#
# Public API:
#   om::pkg::backend                     prints pacman, or nothing
#   om::pkg::valid_name <name>
#   om::pkg::read_list <file> <array_var>   append names from a package list
#                                        (one per line, # comments); a missing
#                                        file is an empty list
#   om::pkg::is_installed <name>         true when installed (or provided)
#   om::pkg::missing <array_var> <names...>   names not satisfied locally
#   om::pkg::available <name>            present in the sync databases
#   om::pkg::install <names...>          sudo pacman -S --needed (interactive; with
#                                        OM_PKG_NOCONFIRM=1 it adds --noconfirm)
#   om::pkg::aur_helper                  prints yay, paru or nothing

[[ -n "${__OM_LIB_PACKAGES_LOADED:-}" ]] && return 0
__OM_LIB_PACKAGES_LOADED=1

om::pkg::backend() {
    if om::validate::command_exists pacman; then
        printf 'pacman'
    fi
}

om::pkg::valid_name() {
    [[ "${1:-}" =~ ^[a-z0-9@_+][a-z0-9@._+-]*$ ]]
}

om::pkg::read_list() {
    local __rl_file="$1" __rl_line
    local -n __rl_out="$2"

    [[ -r "$__rl_file" ]] || return 0
    while IFS= read -r __rl_line || [[ -n "$__rl_line" ]]; do
        __rl_line="${__rl_line%%#*}"
        __rl_line="$(om::kv::trim "$__rl_line")"
        [[ -n "$__rl_line" ]] || continue
        if ! om::pkg::valid_name "$__rl_line"; then
            om::log::error "packages: invalid package name '${__rl_line}' in ${__rl_file}"
            return 1
        fi
        __rl_out+=("$__rl_line")
    done <"$__rl_file"
}

om::pkg::is_installed() {
    om::pkg::valid_name "${1:-}" || return 1
    # pacman -T exits 127 for unsatisfied names; normalize to 1.
    pacman -T -- "$1" >/dev/null 2>&1 || return 1
}

# Fills the array with the names pacman cannot satisfy from installed
# packages (`pacman -T` also honours "provides").
om::pkg::missing() {
    local -n __pm_out="$1"
    shift
    local name
    local -a valid=()

    __pm_out=()
    for name in "$@"; do
        if ! om::pkg::valid_name "$name"; then
            om::log::warn "packages: invalid package name '${name}'"
            continue
        fi
        valid+=("$name")
    done
    (( ${#valid[@]} > 0 )) || return 0
    mapfile -t __pm_out < <(pacman -T -- "${valid[@]}" 2>/dev/null)
    return 0
}

om::pkg::available() {
    om::pkg::valid_name "${1:-}" || return 1
    pacman -Si -- "$1" >/dev/null 2>&1
}

om::pkg::install() {
    local name
    local -a cmd=()

    (( $# > 0 )) || return 0
    for name in "$@"; do
        if ! om::pkg::valid_name "$name"; then
            om::log::error "packages: refusing invalid package name '${name}'"
            return 2
        fi
    done
    if [[ -z "$(om::pkg::backend)" ]]; then
        om::log::error "packages: no supported package manager found"
        return 3
    fi

    om::sys::is_root || cmd=(sudo)
    cmd+=(pacman -S --needed)
    [[ "${OM_PKG_NOCONFIRM:-0}" == "1" ]] && cmd+=(--noconfirm)
    cmd+=(-- "$@")
    om::exec::run --passthrough -- "${cmd[@]}"
}

om::pkg::aur_helper() {
    local helper
    for helper in paru yay; do
        if om::validate::command_exists "$helper"; then
            printf '%s' "$helper"
            return 0
        fi
    done
}
