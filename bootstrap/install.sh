#!/usr/bin/env bash
# bootstrap/install.sh — installs OM on this system.
#
#   curl -fsSL https://install.oarpy.com/om | bash
#
# Requires: Bash >= 4.4, curl, openssl, GNU tar, gzip, sha256sum, mktemp.
#
# This script only brings a verified release to the machine; OM installs
# itself. It
#   1. checks the system and the commands it needs
#   2. downloads the release manifest and verifies its Ed25519 signature
#      with the key below
#   3. downloads the archive the manifest names and verifies its SHA-256
#   4. unpacks it in a temporary directory and runs `om install` from there
#   5. starts OM, when run from a terminal
# Nothing downloaded is unpacked or run before it is verified.
#
# Options (curl ... | bash -s -- <options>):
#   --no-launch   do not start OM after installing it
#   --help        show this text
#
# The published copy of this file is written by scripts/build.sh, which
# fills in the release key. A copy without the key refuses to run.

set -Euo pipefail

readonly OM_BOOTSTRAP_URL='https://install.oarpy.com/releases/om'
readonly OM_BOOTSTRAP_PUBKEY=''
readonly OM_BOOTSTRAP_FORMAT=1

om_bootstrap_work=""

say() {
    printf 'om-install: %s\n' "$*"
}

fail() {
    printf 'om-install: error: %s\n' "$*" >&2
    exit 1
}

usage() {
    cat <<'USAGE'
Installs OM: curl -fsSL https://install.oarpy.com/om | bash

Options (curl ... | bash -s -- <options>):
  --no-launch   do not start OM after installing it
  --help        show this text
USAGE
}

cleanup() {
    [[ -n "$om_bootstrap_work" && -d "$om_bootstrap_work" ]] || return 0
    rm -rf --one-file-system -- "$om_bootstrap_work"
}

check_system() {
    local command missing="" line distro=""

    [[ "$(uname -s)" == "Linux" ]] || fail "OM runs on Linux"
    if (( BASH_VERSINFO[0] < 4 || (BASH_VERSINFO[0] == 4 && BASH_VERSINFO[1] < 4) )); then
        fail "Bash 4.4 or newer is required"
    fi
    for command in curl openssl tar gzip sha256sum mktemp readlink; do
        command -v "$command" >/dev/null 2>&1 || missing+=" ${command}"
    done
    [[ -z "$missing" ]] || fail "these commands are needed and were not found:${missing}"

    if [[ -r /etc/os-release ]]; then
        while IFS= read -r line; do
            [[ "$line" == ID=* || "$line" == ID_LIKE=* ]] && distro+=" ${line#*=} "
        done </etc/os-release
        distro="${distro//\"/ }"
    fi
    if [[ "$distro" != *" arch "* ]]; then
        say "note: OM is made for Arch Linux-based systems; on this one its modules may not be available"
    fi
}

# fetch <url> <dest> [max_bytes] — https only, redirects included.
fetch() {
    local -a limit=()

    [[ -n "${3:-}" ]] && limit=(--max-filesize "$3")
    curl --fail --location --silent --show-error \
        --proto '=https' --proto-redir '=https' --tlsv1.2 \
        "${limit[@]}" --output "$2" "$1"
}

write_pubkey() {
    if [[ ! "$OM_BOOTSTRAP_PUBKEY" =~ ^MCowBQYDK2VwAyEA[A-Za-z0-9+/]{43}=$ ]]; then
        fail "this copy of the installer carries no release key; use the published one: https://install.oarpy.com/om"
    fi
    printf -- '-----BEGIN PUBLIC KEY-----\n%s\n-----END PUBLIC KEY-----\n' "$OM_BOOTSTRAP_PUBKEY" >"$1"
}

# read_manifest <file> <version_var> <sha256_var> — the manifest is data: it
# is read line by line and every value is checked.
read_manifest() {
    local -n __rm_version="$2" __rm_sha256="$3"
    local key value format="" archive=""

    __rm_version=""
    __rm_sha256=""
    while IFS='=' read -r key value || [[ -n "$key" ]]; do
        case "$key" in
            format) format="$value" ;;
            version) __rm_version="$value" ;;
            archive) archive="$value" ;;
            sha256) __rm_sha256="$value" ;;
            *) ;;
        esac
    done <"$1"

    [[ "$format" == "$OM_BOOTSTRAP_FORMAT" ]] \
        || fail "this installer does not understand the published release; get the current installer"
    [[ "$__rm_version" =~ ^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$ ]] \
        || fail "the release manifest has no valid version"
    [[ "$archive" == "om-${__rm_version}.tar.gz" ]] || fail "the release manifest names an unexpected archive"
    [[ "$__rm_sha256" =~ ^[0-9a-f]{64}$ ]] || fail "the release manifest has no valid SHA-256"
}

# check_archive <archive> <version> — only files and directories, all below
# om-<version>/.
check_archive() {
    local top="om-$2" names types name

    names="$(tar --list --gzip --file "$1" 2>/dev/null)" || fail "the release archive cannot be read"
    [[ -n "$names" ]] || fail "the release archive is empty"
    while IFS= read -r name; do
        if [[ "$name" != "$top" && "$name" != "${top}/"* ]] || [[ "/${name}/" == *"/../"* ]]; then
            fail "the release archive has a member outside ${top}/"
        fi
    done <<<"$names"
    types="$(tar --list --verbose --gzip --file "$1" 2>/dev/null | cut -c1 | sort -u | tr -d '\n')" \
        || fail "the release archive cannot be read"
    [[ "$types" =~ ^[d-]+$ ]] || fail "the release archive holds something other than files and directories"
}

main() {
    local launch=1 option version="" sha256="" actual="" _rest archive tree installed

    for option in "$@"; do
        case "$option" in
            --no-launch) launch=0 ;;
            --help | -h)
                usage
                return 0
                ;;
            *) fail "unknown option '${option}' (see --help)" ;;
        esac
    done

    check_system
    om_bootstrap_work="$(mktemp -d "${TMPDIR:-/tmp}/om-install.XXXXXXXX")" \
        || fail "cannot create a temporary directory"
    trap cleanup EXIT
    write_pubkey "${om_bootstrap_work}/release.pub"

    say "reading ${OM_BOOTSTRAP_URL}/release.conf"
    fetch "${OM_BOOTSTRAP_URL}/release.conf" "${om_bootstrap_work}/release.conf" 65536 \
        || fail "could not download the release manifest"
    fetch "${OM_BOOTSTRAP_URL}/release.conf.sig" "${om_bootstrap_work}/release.conf.sig" 1024 \
        || fail "could not download the signature of the release manifest"
    openssl pkeyutl -verify -pubin -inkey "${om_bootstrap_work}/release.pub" -rawin \
        -in "${om_bootstrap_work}/release.conf" -sigfile "${om_bootstrap_work}/release.conf.sig" \
        >/dev/null 2>&1 \
        || fail "the release manifest is not signed by OM's release key; nothing was installed"
    read_manifest "${om_bootstrap_work}/release.conf" version sha256

    archive="${om_bootstrap_work}/om-${version}.tar.gz"
    say "downloading OM ${version}"
    fetch "${OM_BOOTSTRAP_URL}/om-${version}.tar.gz" "$archive" || fail "could not download OM ${version}"
    read -r actual _rest < <(sha256sum -- "$archive") || true
    [[ "$actual" == "$sha256" ]] || fail "OM ${version} does not have the published checksum; nothing was installed"
    check_archive "$archive" "$version"

    tree="${om_bootstrap_work}/tree"
    mkdir -- "$tree"
    tar --extract --gzip --file "$archive" --directory "$tree" --strip-components=1 --no-same-owner \
        || fail "could not unpack OM ${version}"
    [[ -f "${tree}/om" ]] || fail "the release archive does not hold OM"

    say "installing OM ${version}"
    bash "${tree}/om" install </dev/null || fail "the installation failed"

    cleanup
    trap - EXIT
    installed="${OM_INSTALL_ROOT:-}/usr/bin/om"
    if (( launch )) && [[ -t 1 && -r /dev/tty && -x "$installed" ]]; then
        exec "$installed" </dev/tty
    fi
}

# Everything above is definitions: an interrupted download runs nothing.
main "$@"
