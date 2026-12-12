#!/usr/bin/env bash
# scripts/build.sh — builds a release of OM.
# Requires: Bash >= 4.4, git, GNU tar, gzip, sha256sum; openssl to sign.
# Usage: scripts/build.sh [--key <file>] [--output <dir>] [--allow-dirty]
#
#   --key <file>     Ed25519 private key that signs the release. Its public
#                    half must be shared/keys/release.pub, and the file must
#                    be kept outside this repository. Without --key the
#                    build is unsigned: it cannot be published.
#   --output <dir>   where to write (default: dist/)
#   --allow-dirty    build from a tree with uncommitted changes
#
# A passphrase-protected key needs its passphrase in OM_RELEASE_KEY_PASSPHRASE
# (it is passed to openssl through the environment, never on its command
# line); without it openssl would ask on the terminal, which CI has not got.
#
# Writes, ready to publish under the release URL (config/defaults.conf):
#   om-<version>.tar.gz   every tracked file of core/release/contents.list
#   release.conf          the manifest: version, archive name and SHA-256
#   release.conf.sig      the manifest's signature (signed builds)
# and, to publish as the installer (https://www.oarpy.com/om):
#   install.sh            bootstrap/install.sh carrying the release key
#                         (signed builds)
# The archive is reproducible: the same commit gives the same bytes.
#
# A release is refused when VERSION is not a version, when CHANGELOG.md has
# no section for it, or when the tree has uncommitted changes.

set -Euo pipefail

root="$(cd -- "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")/.." && pwd -P)" || exit 1
cd -- "$root" || exit 1

readonly OM_ROOT="$root"
export OM_LOG_CONSOLE=1
# shellcheck source=core/lib/shared.sh
source "${OM_ROOT}/core/lib/shared.sh" || exit 1
# shellcheck source=core/release/layout.sh
source "${OM_ROOT}/core/release/layout.sh" || exit 1
# shellcheck source=core/release/manifest.sh
source "${OM_ROOT}/core/release/manifest.sh" || exit 1
# shellcheck source=core/release/archive.sh
source "${OM_ROOT}/core/release/archive.sh" || exit 1
om::log::set_level warn

readonly BOOTSTRAP_SOURCE="${OM_ROOT}/bootstrap/install.sh"
readonly BOOTSTRAP_KEY_LINE="readonly OM_BOOTSTRAP_PUBKEY=''"

fail() {
    printf 'build: error: %s\n' "$*" >&2
    exit 1
}

usage() {
    printf 'Usage: %s [--key <file>] [--output <dir>] [--allow-dirty]\n' "$(basename -- "$0")" >&2
    exit 2
}

# stamp_installer <pubkey> <out> — the installer with the release key in it.
stamp_installer() {
    local pubkey="$1" out="$2" line body
    local -a key_lines=()
    local -i stamped=0

    mapfile -t key_lines <"$pubkey"
    body="${key_lines[1]}"
    while IFS= read -r line || [[ -n "$line" ]]; do
        if [[ "$line" == "$BOOTSTRAP_KEY_LINE" ]]; then
            printf "readonly OM_BOOTSTRAP_PUBKEY='%s'\n" "$body"
            stamped+=1
        else
            printf '%s\n' "$line"
        fi
    done <"$BOOTSTRAP_SOURCE" >"$out"
    (( stamped == 1 )) || fail "${BOOTSTRAP_SOURCE} does not have exactly one release key line"
    chmod 755 -- "$out"
}

key="" output="${OM_ROOT}/dist" allow_dirty=0
while (( $# > 0 )); do
    case "$1" in
        --key)
            (( $# >= 2 )) || usage
            key="$2"
            shift 2
            ;;
        --output)
            (( $# >= 2 )) || usage
            output="$2"
            shift 2
            ;;
        --allow-dirty)
            allow_dirty=1
            shift
            ;;
        *) usage ;;
    esac
done

for tool in git tar gzip sha256sum; do
    command -v "$tool" >/dev/null 2>&1 || fail "${tool} is required"
done
git rev-parse --is-inside-work-tree >/dev/null 2>&1 || fail "releases are built from a git checkout"

version=""
[[ -r VERSION ]] && IFS= read -r version <VERSION
om::validate::semver "$version" || fail "VERSION does not hold a MAJOR.MINOR.PATCH version"
grep -q -F -- "## [${version}]" CHANGELOG.md || fail "CHANGELOG.md has no section for ${version}"
if (( ! allow_dirty )) && [[ -n "$(git status --porcelain)" ]]; then
    fail "the tree has uncommitted changes; commit them or pass --allow-dirty"
fi

pubkey="$(om::release::pubkey)"
if [[ -n "$key" ]]; then
    command -v openssl >/dev/null 2>&1 || fail "openssl is required to sign"
    [[ -r "$key" ]] || fail "cannot read the signing key: ${key}"
    key="$(readlink -f -- "$key")"
    [[ "$key" != "${OM_ROOT}/"* ]] || fail "the signing key must be kept outside the repository"
    om::fetch::valid_pubkey "$pubkey" || fail "${pubkey} is not an Ed25519 public key"
    [[ -z "$(git ls-files --others --exclude-standard -- "$pubkey")" ]] \
        || fail "${pubkey} is not committed, so the release would not carry it"
fi

mkdir -p -- "$output" || fail "cannot create ${output}"
output="$(cd -- "$output" && pwd -P)"
archive="${output}/$(om::release::archive_name "$version")"
manifest="${output}/${OM_RELEASE_MANIFEST_NAME}"
rm -f -- "$archive" "$manifest" "${manifest}.sig" "${output}/install.sh"

# Tracked files only (and, with --allow-dirty, new ones not yet committed).
declare -a contents=()
om::release::archive::contents "$OM_ROOT" contents || fail "cannot read the list of release contents"
list="$(mktemp "${output}/.files.XXXXXXXX")" || fail "cannot write in ${output}"
trap 'rm -f -- "$list"' EXIT
while IFS= read -r -d '' file; do
    [[ -f "$file" ]] && printf '%s\0' "$file"
done < <(git ls-files -z --cached --others --exclude-standard -- "${contents[@]}") >"$list"
[[ -s "$list" ]] || fail "there is nothing to release"

epoch="${SOURCE_DATE_EPOCH:-$(git log -1 --format=%ct)}"
om::release::archive::pack "$OM_ROOT" "$version" "$archive" "$list" "$epoch" || fail "could not create the archive"
om::release::archive::check "$archive" "$version" || fail "the archive is not a valid release"
om::release::manifest::write "$manifest" "$version" "$(om::fetch::sha256 "$archive")" \
    || fail "could not write the manifest"

printf 'OM %s\n' "$version"
printf '  %s\n' "$archive" "$manifest"
if [[ -z "$key" ]]; then
    printf 'Unsigned build: it cannot be published. Sign it with --key <file>.\n'
    exit 0
fi

passin=()
[[ -n "${OM_RELEASE_KEY_PASSPHRASE:-}" ]] && passin=(-passin env:OM_RELEASE_KEY_PASSPHRASE)
openssl pkeyutl -sign -inkey "$key" "${passin[@]}" -rawin -in "$manifest" -out "${manifest}.sig" </dev/null \
    || fail "could not sign the manifest (a protected key needs OM_RELEASE_KEY_PASSPHRASE)"
if ! om::fetch::verify_signature "$manifest" "${manifest}.sig" "$pubkey"; then
    rm -f -- "${manifest}.sig"
    fail "the signing key is not the private half of ${pubkey}"
fi
stamp_installer "$pubkey" "${output}/install.sh"
printf '  %s\n' "${manifest}.sig" "${output}/install.sh"
printf 'Signed with the key of %s\n' "$pubkey"
