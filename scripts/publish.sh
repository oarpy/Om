#!/usr/bin/env bash
# scripts/publish.sh — publishes a signed build to the release site.
# Requires: Bash >= 4.4, curl, openssl, cmp; the files that
#           `scripts/build.sh --key <file>` writes into dist/.
# Usage: scripts/publish.sh [--dist <dir>] [--dry-run]
#
#   --dist <dir>   the build to publish (default: dist/)
#   --dry-run      run every check and print what would be uploaded;
#                  uploads nothing and needs no credentials
#
# Environment (see docs/development.md, "Publishing from GitHub"):
#   OM_FTP_USER, OM_FTP_PASSWORD   the hosting plan's FTP account
#   OM_FTP_HOST                    default ftp.dondominio.com (its certificate
#                                  is valid for that name only)
#   OM_FTP_DIR                     default /public/om/
#
# What it does, in this order, stopping at the first problem:
#   1. the build is complete, signed, and its signature verifies with the
#      release key in shared/keys/release.pub
#   2. the version is newer than the one published at release_url (a release
#      is never replaced or rolled back from here)
#   3. uploads, with TLS required: the archive first, so the manifest never
#      names an archive that is not there yet; then the signature, the
#      manifest and the installer
#   4. downloads release.conf and the installer from the site and compares
#      them with the build
# The password reaches curl through a private temporary netrc file, never
# through the command line or the log.

set -Euo pipefail

root="$(cd -- "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")/.." && pwd -P)" || exit 1
cd -- "$root" || exit 1

readonly OM_ROOT="$root"
# shellcheck source=core/lib/shared.sh
source "${OM_ROOT}/core/lib/shared.sh" || exit 1
# shellcheck source=core/release/layout.sh
source "${OM_ROOT}/core/release/layout.sh" || exit 1
# shellcheck source=core/release/manifest.sh
source "${OM_ROOT}/core/release/manifest.sh" || exit 1
om::log::set_level warn

fail() {
    printf 'publish: error: %s\n' "$*" >&2
    exit 1
}

usage() {
    printf 'Usage: %s [--dist <dir>] [--dry-run]\n' "$(basename -- "$0")" >&2
    exit 2
}

# The release URL of config/defaults.conf: where `om update` looks.
release_url() {
    local -A defaults=()
    local error=""

    om::kv::parse "${OM_ROOT}/config/defaults.conf" defaults error || fail "config/defaults.conf: ${error}"
    [[ "${defaults[release_url]:-}" == https://* ]] || fail "release_url must be an https address"
    printf '%s' "${defaults[release_url]%/}"
}

dist="${OM_ROOT}/dist" dry_run=0
while (( $# > 0 )); do
    case "$1" in
        --dist)
            (( $# >= 2 )) || usage
            dist="$2"
            shift 2
            ;;
        --dry-run)
            dry_run=1
            shift
            ;;
        *) usage ;;
    esac
done

for tool in curl openssl cmp; do
    command -v "$tool" >/dev/null 2>&1 || fail "${tool} is required"
done
[[ -d "$dist" ]] || fail "${dist} is not a directory"
dist="$(cd -- "$dist" && pwd -P)"

host="${OM_FTP_HOST:-ftp.dondominio.com}"
ftp_dir="${OM_FTP_DIR:-/public/om/}"
[[ "$host" =~ ^[A-Za-z0-9.-]+$ ]] || fail "OM_FTP_HOST is not a host name"
[[ "$ftp_dir" =~ ^/[A-Za-z0-9._/-]*/$ ]] || fail "OM_FTP_DIR must be an absolute directory ending in /"
if (( ! dry_run )); then
    [[ -n "${OM_FTP_USER:-}" && -n "${OM_FTP_PASSWORD:-}" ]] || fail "OM_FTP_USER and OM_FTP_PASSWORD are required"
    [[ "$OM_FTP_USER$OM_FTP_PASSWORD" != *[[:space:]]* ]] || fail "the FTP user and password must not contain spaces"
fi

# --- 1. the build ------------------------------------------------------------
declare -A manifest=()
manifest_file="${dist}/${OM_RELEASE_MANIFEST_NAME}"
[[ -f "$manifest_file" ]] || fail "${manifest_file} not found: run scripts/build.sh --key <file> first"
om::release::manifest::read "$manifest_file" manifest || fail "${manifest_file} is not a valid manifest (see the log)"
version="${manifest[version]}"
archive="${dist}/${manifest[archive]}"
signature="${manifest_file}.sig"
installer="${dist}/install.sh"

for file in "$archive" "$signature" "$installer"; do
    [[ -f "$file" ]] || fail "${file} not found: the build is incomplete or unsigned"
done
[[ "$(om::fetch::sha256 "$archive")" == "${manifest[sha256]}" ]] || fail "the archive does not match its manifest"
grep -q -F "readonly OM_BOOTSTRAP_PUBKEY=''" "$installer" && fail "the installer carries no release key: the build is unsigned"
om::fetch::verify_signature "$manifest_file" "$signature" "$(om::release::pubkey)" \
    || fail "the manifest signature does not verify with shared/keys/release.pub"
[[ "$(cat "${OM_ROOT}/VERSION")" == "$version" ]] || fail "the build is OM ${version}, but this tree is $(cat "${OM_ROOT}/VERSION")"
printf 'Build OM %s: complete, signed, signature verified.\n' "$version"

# --- 2. newer than what is published -----------------------------------------
url="$(release_url)"
work="$(mktemp -d)" || fail "cannot create a temporary directory"
netrc=""
trap 'rm -rf -- "$work"' EXIT
published="${work}/published.conf"
if curl --fail --silent --show-error --proto '=https' --max-time 60 --output "$published" "${url}/${OM_RELEASE_MANIFEST_NAME}" 2>"${work}/curl.err"; then
    declare -A current=()
    om::release::manifest::read "$published" current || fail "the published manifest is not valid; look at ${url}/${OM_RELEASE_MANIFEST_NAME}"
    om::release::version_newer "$version" "${current[version]}" \
        || fail "OM ${version} is not newer than the published ${current[version]}"
    printf 'Published: OM %s. This release is newer.\n' "${current[version]}"
elif grep -q 'error: 404' "${work}/curl.err"; then
    printf 'Nothing is published at %s yet.\n' "$url"
else
    fail "cannot read the published manifest: $(cat "${work}/curl.err")"
fi

# --- 3. upload ---------------------------------------------------------------
order=("${manifest[archive]}" "${OM_RELEASE_MANIFEST_NAME}.sig" "$OM_RELEASE_MANIFEST_NAME" "install.sh")
if (( dry_run )); then
    printf 'Dry run. It would upload to ftp://%s%s, in this order:\n' "$host" "$ftp_dir"
    printf '  %s\n' "${order[@]}"
    exit 0
fi

netrc="${work}/netrc"
(umask 077 && printf 'machine %s login %s password %s\n' "$host" "$OM_FTP_USER" "$OM_FTP_PASSWORD" >"$netrc") \
    || fail "cannot write the credentials file"
for name in "${order[@]}"; do
    printf 'Uploading %s\n' "$name"
    curl --fail --silent --show-error --ssl-reqd --netrc-file "$netrc" --max-time 600 \
        -T "${dist}/${name}" "ftp://${host}${ftp_dir}" || fail "the upload of ${name} failed"
done

# --- 4. what the site serves -------------------------------------------------
curl --fail --silent --show-error --proto '=https' --max-time 60 --output "${work}/live.conf" \
    "${url}/${OM_RELEASE_MANIFEST_NAME}" || fail "cannot read the manifest back from ${url}"
cmp -s -- "${work}/live.conf" "$manifest_file" || fail "the site serves a different release.conf than the one uploaded"
curl --fail --silent --show-error --location --proto '=https' --max-time 60 --output "${work}/live-install.sh" \
    "$url" || fail "cannot read the installer back from ${url}"
cmp -s -- "${work}/live-install.sh" "$installer" || fail "the site serves a different installer than the one uploaded"
printf 'OM %s is published at %s and the site serves it.\n' "$version" "$url"
