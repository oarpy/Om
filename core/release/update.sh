#!/usr/bin/env bash
# core/release/update.sh — finds and installs a newer release of OM.
# Requires: Bash >= 4.4, core/lib/shared.sh, core/config.sh,
#           core/release/{layout,manifest,archive,install}.sh; curl, openssl.
#
# Releases are read from the `release_url` setting. What is published there
# is accepted only if its manifest is signed by this OM's release key
# (shared/keys/release.pub) and its archive has the SHA-256 the manifest
# gives. A copy of OM without that key cannot update itself.
#
# Public API:
#   om::release::update::url                  the configured release URL
#   om::release::update::latest <assoc_var>   the verified published manifest
#   om::release::update::apply <version> <sha256>   download, verify, install

[[ -n "${__OM_RELEASE_UPDATE_LOADED:-}" ]] && return 0
__OM_RELEASE_UPDATE_LOADED=1

om::release::update::url() {
    om::config::get release_url
}

om::release::update::latest() {
    local __ul_name="$1"
    local url pubkey work="" rc

    url="$(om::release::update::url)"
    pubkey="$(om::release::pubkey)"
    if ! om::fetch::valid_pubkey "$pubkey"; then
        om::log::error "release: this copy of OM has no release key (${pubkey}); it cannot verify updates"
        return 1
    fi

    om::release::workdir_new work || return 1
    om::fetch::download_signed "${url}/${OM_RELEASE_MANIFEST_NAME}" "$pubkey" "${work}/manifest" \
        && om::release::manifest::read "${work}/manifest" "$__ul_name"
    rc=$?
    om::release::workdir_remove "$work"
    return "$rc"
}

om::release::update::apply() {
    local version="$1" sha256="$2"
    local url archive work="" rc

    url="$(om::release::update::url)"
    archive="$(om::release::archive_name "$version")" || return 2

    om::release::workdir_new work || return 1
    om::fetch::download "${url}/${archive}" "$sha256" "${work}/${archive}" \
        && om::release::install_archive "${work}/${archive}" "$version"
    rc=$?
    om::release::workdir_remove "$work"
    return "$rc"
}
