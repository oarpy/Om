#!/usr/bin/env bash
# modules/omi/installation/base.sh — repositories, packages and fstab.

omi::install::step::repositories() {
    omi::distro::hook configure_repos
}

omi::install::step::packages() {
    local -a packages=()

    omi::packages::collect packages || return 1
    if [[ "$(omi::catalog::distro "$(omi::plan::get distro)" pacstrap_keyring)" == "host" ]]; then
        # Copies the live keyring, which holds the extra repository key.
        om::exec::run -- pacstrap "$OMI_TARGET" "${packages[@]}"
    else
        om::exec::run -- pacstrap -K "$OMI_TARGET" "${packages[@]}"
    fi
}

omi::install::step::fstab() {
    local fstab=""

    if om::exec::is_dry_run; then
        om::exec::run -- genfstab -U "$OMI_TARGET"
        fstab="# (simulation) genfstab output"
    else
        # genfstab only reads the current mounts.
        fstab="$(genfstab -U "$OMI_TARGET")" || return 1
        [[ -n "$fstab" ]] || { om::log::error "fstab: genfstab produced nothing"; return 1; }
    fi
    omi::install::write_file /etc/fstab 0644 "${fstab}"$'\n'
}
