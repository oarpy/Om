#!/usr/bin/env bash
# modules/oms/setup/aur.sh — AUR packages, built and installed without asking.
# Requires: Bash >= 4.4, OM shared layer (core/lib/packages.sh).
#
# AUR packages are built from recipes (PKGBUILDs) that nobody at OM reviewed,
# and they are installed with --noconfirm. That is a decision of the user and
# the setup wizard says so on its summary page; this file only does it
# carefully:
#   - always as the normal user: paru, yay and makepkg refuse to run as root,
#     so a root run with AUR packages selected is refused before anything
#     is installed (oms::aur::check)
#   - with the helper that is installed (paru, then yay); when there is none,
#     paru-bin is built from the AUR first, also as the user
#   - names are validated, and everything goes through om::exec::run
#
# Public API:
#   oms::aur::check               0 when AUR packages may be installed now
#   oms::aur::helper              prints paru, yay or nothing
#   oms::aur::bootstrap           builds and installs paru-bin
#   oms::aur::stage               installs OMS_INSPECT_AUR_MISSING; 1 on failure

[[ -n "${__OMS_AUR_LOADED:-}" ]] && return 0
__OMS_AUR_LOADED=1

readonly OMS_AUR_BOOTSTRAP_PACKAGE="paru-bin"

oms::aur::helper() {
    om::pkg::aur_helper
}

# Prints the reason when AUR packages cannot be installed; 0 when they can.
oms::aur::check() {
    if om::sys::is_root; then
        printf 'AUR packages are built as your normal user, never as root. Run OMS without sudo.'
        return 1
    fi
    return 0
}

oms::aur::bootstrap() {
    local dir

    om::log::info "aur: no helper found; building ${OMS_AUR_BOOTSTRAP_PACKAGE}"
    OM_PKG_NOCONFIRM=1 om::pkg::install git base-devel || return 1
    dir="$(oms::config::cache_dir)/aur/${OMS_AUR_BOOTSTRAP_PACKAGE}"
    if ! om::exec::is_dry_run; then
        rm -rf -- "$dir"
        mkdir -p -- "$(dirname -- "$dir")" || return 1
    fi
    om::exec::run --passthrough -- git clone --depth 1 \
        "https://aur.archlinux.org/${OMS_AUR_BOOTSTRAP_PACKAGE}.git" "$dir" || return 1
    # The directory is a positional argument, never part of the script text.
    # shellcheck disable=SC2016 # $1 is for the inner bash, on purpose
    om::exec::run --passthrough -- bash -c 'cd "$1" && makepkg -si --noconfirm' _ "$dir"
}

oms::aur::stage() {
    local helper reason package
    local -a cmd=()

    (( ${#OMS_INSPECT_AUR_MISSING[@]} > 0 )) || return 0
    for package in "${OMS_INSPECT_AUR_MISSING[@]}"; do
        if ! om::pkg::valid_name "$package"; then
            om::log::error "aur: refusing invalid package name '${package}'"
            OMS_APPLY_LOG+=("Invalid AUR package name: ${package}")
            return 1
        fi
    done
    if ! reason="$(oms::aur::check)"; then
        OMS_APPLY_LOG+=("$reason")
        return 1
    fi

    helper="$(oms::aur::helper)"
    if [[ -z "$helper" ]]; then
        if ! oms::aur::bootstrap; then
            OMS_APPLY_LOG+=("Could not build ${OMS_AUR_BOOTSTRAP_PACKAGE} to install AUR packages.")
            return 1
        fi
        om::exec::is_dry_run && helper="paru" || helper="$(oms::aur::helper)"
        if [[ -z "$helper" ]]; then
            OMS_APPLY_LOG+=("${OMS_AUR_BOOTSTRAP_PACKAGE} was built but no AUR helper was found.")
            return 1
        fi
        OMS_APPLY_LOG+=("AUR helper built: ${OMS_AUR_BOOTSTRAP_PACKAGE}")
    fi

    cmd=("$helper" -S --needed --noconfirm)
    [[ "$helper" == "paru" ]] && cmd+=(--skipreview)
    cmd+=(-- "${OMS_INSPECT_AUR_MISSING[@]}")
    om::log::info "aur: installing ${OMS_INSPECT_AUR_MISSING[*]} with ${helper}"
    if ! om::exec::run --passthrough -- "${cmd[@]}"; then
        OMS_APPLY_LOG+=("AUR installation failed (${helper}): ${OMS_INSPECT_AUR_MISSING[*]}")
        return 1
    fi
    if om::exec::is_dry_run; then
        OMS_APPLY_LOG+=("AUR packages that would be installed: ${OMS_INSPECT_AUR_MISSING[*]}")
    else
        OMS_APPLY_LOG+=("AUR packages installed: ${OMS_INSPECT_AUR_MISSING[*]}")
    fi
}
