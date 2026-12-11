#!/usr/bin/env bash
# core/release/manifest.sh — the description of a published release.
# Requires: Bash >= 4.4, core/lib/shared.sh.
#
# A release is three files published side by side:
#   release.conf        this manifest
#   release.conf.sig    its detached Ed25519 signature
#   om-<version>.tar.gz the archive the manifest names
#
# The manifest is `key=value`, parsed and never executed:
#   format=1
#   version=<MAJOR.MINOR.PATCH>
#   archive=om-<version>.tar.gz
#   sha256=<SHA-256 of the archive>
# Only the manifest is signed; the archive is trusted through its SHA-256.
# The public key is part of OM (shared/keys/release.pub), so an installed
# OM accepts only releases signed by the key it was installed with.
#
# Public API:
#   om::release::archive_name <version>
#   om::release::pubkey                       path of this OM's release key
#   om::release::version_newer <a> <b>        true when a is newer than b
#   om::release::manifest::read <file> <assoc_var>    1 when not valid
#   om::release::manifest::write <file> <version> <sha256>

[[ -n "${__OM_RELEASE_MANIFEST_LOADED:-}" ]] && return 0
__OM_RELEASE_MANIFEST_LOADED=1

readonly OM_RELEASE_FORMAT=1
# shellcheck disable=SC2034 # read by core/release/update.sh and scripts/build.sh
readonly OM_RELEASE_MANIFEST_NAME="release.conf"

om::release::archive_name() {
    om::validate::semver "${1:-}" || return 1
    printf 'om-%s.tar.gz' "$1"
}

om::release::pubkey() {
    printf '%s/shared/keys/release.pub' "$OM_ROOT"
}

om::release::version_newer() {
    local -a a=() b=()
    local -i i

    if ! om::validate::semver "${1:-}" || ! om::validate::semver "${2:-}"; then
        return 1
    fi
    IFS=. read -r -a a <<<"$1"
    IFS=. read -r -a b <<<"$2"
    for i in 0 1 2; do
        (( 10#${a[i]} > 10#${b[i]} )) && return 0
        (( 10#${a[i]} < 10#${b[i]} )) && return 1
    done
    return 1
}

om::release::manifest::read() {
    local file="$1"
    local -n __mr_manifest="$2"
    local error=""

    __mr_manifest=()
    if ! om::kv::parse "$file" __mr_manifest error; then
        om::log::error "release: invalid manifest: ${error}"
        return 1
    fi
    if [[ "${__mr_manifest[format]:-}" != "$OM_RELEASE_FORMAT" ]]; then
        om::log::error "release: unsupported manifest format '${__mr_manifest[format]:-}'"
        return 1
    fi
    if ! om::validate::semver "${__mr_manifest[version]:-}"; then
        om::log::error "release: the manifest has no valid version"
        return 1
    fi
    if [[ "${__mr_manifest[archive]:-}" != "$(om::release::archive_name "${__mr_manifest[version]}")" ]]; then
        om::log::error "release: the manifest names an unexpected archive"
        return 1
    fi
    if ! om::fetch::valid_sha256 "${__mr_manifest[sha256]:-}"; then
        om::log::error "release: the manifest has no valid SHA-256"
        return 1
    fi
}

om::release::manifest::write() {
    local file="$1" version="$2" sha256="$3" archive

    archive="$(om::release::archive_name "$version")" || return 1
    om::fetch::valid_sha256 "$sha256" || return 1
    printf 'format=%s\nversion=%s\narchive=%s\nsha256=%s\n' \
        "$OM_RELEASE_FORMAT" "$version" "$archive" "$sha256" >"$file"
}
