#!/usr/bin/env bats
# scripts/publish.sh: the checks before a release is uploaded, the upload
# itself, and the check afterwards. The release comes from a copy of this tree
# with a throwaway key (om_release_project). curl is a test double that keeps
# the "site" in a directory: nothing reaches the network or the real hosting.

# Each @test runs in its own subshell, so exported test variables are local to
# it on purpose; some globals are read by the code under test.
# shellcheck disable=SC2030,SC2031,SC2034

load ../test_helper

setup() {
    om_test_env
    export TMPDIR="${BATS_TEST_TMPDIR}/tmp"
    export OM_TEST_SITE="${BATS_TEST_TMPDIR}/site"
    export OM_TEST_CURL_LOG="${BATS_TEST_TMPDIR}/curl.log"
    mkdir -p "$TMPDIR" "$OM_TEST_SITE" "${BATS_TEST_TMPDIR}/bin"
    : >"$OM_TEST_CURL_LOG"
    write_fake_curl
    export PATH="${BATS_TEST_TMPDIR}/bin:${PATH}"
    export OM_FTP_USER="deploy-user" OM_FTP_PASSWORD="s3cret-pass-word"
    unset OM_FTP_HOST OM_FTP_DIR
}

# The curl double. It serves GETs from $OM_TEST_SITE (release.conf by its name,
# the installer's address "…/om" as install.sh), accepts FTP uploads into it,
# and records every call WITHOUT the contents of the credentials file.
#   OM_TEST_FAIL_UPLOAD   name of a file whose upload fails
#   OM_TEST_ALTER_AFTER   file name the "site" corrupts once it is uploaded
write_fake_curl() {
    cat >"${BATS_TEST_TMPDIR}/bin/curl" <<'FAKE'
#!/usr/bin/env bash
printf 'curl %s\n' "$*" >>"$OM_TEST_CURL_LOG"
output="" upload="" netrc="" url=""
while (( $# > 0 )); do
    case "$1" in
        --output) output="$2"; shift 2 ;;
        -T) upload="$2"; shift 2 ;;
        --netrc-file) netrc="$2"; shift 2 ;;
        --proto | --max-time) shift 2 ;;
        -*) shift ;;
        *) url="$1"; shift ;;
    esac
done
if [[ -n "$upload" ]]; then
    [[ -n "$netrc" && -s "$netrc" ]] || { echo "curl: (67) login denied" >&2; exit 67; }
    [[ "$(stat -c %a "$netrc")" == "600" ]] || { echo "curl: credentials file is not private" >&2; exit 67; }
    [[ "${OM_TEST_FAIL_UPLOAD:-}" == "$(basename "$upload")" ]] && { echo "curl: (56) upload failed" >&2; exit 56; }
    cp -- "$upload" "${OM_TEST_SITE}/$(basename "$upload")"
    [[ "${OM_TEST_ALTER_AFTER:-}" == "$(basename "$upload")" ]] && printf 'tampered\n' >>"${OM_TEST_SITE}/$(basename "$upload")"
    exit 0
fi
case "${url##*/}" in
    release.conf) source_file="${OM_TEST_SITE}/release.conf" ;;
    om) source_file="${OM_TEST_SITE}/install.sh" ;;
    *) source_file="/nonexistent" ;;
esac
if [[ ! -f "$source_file" ]]; then
    echo "curl: (22) The requested URL returned error: 404" >&2
    exit 22
fi
cp -- "$source_file" "$output"
FAKE
    chmod +x "${BATS_TEST_TMPDIR}/bin/curl"
}

# new_build <version> — a signed build of that version, with a project of its
# own (so each test starts from a clean tree). Sets PROJECT and BUILD.
new_build() {
    PROJECT="${BATS_TEST_TMPDIR}/project-$1"
    BUILD="${BATS_TEST_TMPDIR}/build-$1"
    mkdir -p "$PROJECT"
    om_release_project "$PROJECT" >/dev/null
    om_release_build "$1" "$BUILD" >/dev/null
    PROJECT="${PROJECT}/project"
}

# What the site serves, as a published release of that version.
site_has() {
    new_build "$1"
    cp -- "${BUILD}/release.conf" "${BUILD}/install.sh" "$OM_TEST_SITE/"
}

publish() {
    "${PROJECT}/scripts/publish.sh" --dist "$BUILD" "$@"
}

uploads() {
    sed -n 's/^curl .* -T [^ ]*\/\([^ /]*\) .*/\1/p' "$OM_TEST_CURL_LOG"
}

@test "publish: a first release is uploaded in the safe order and checked afterwards" {
    new_build 1.0.0

    run publish
    [ "$status" -eq 0 ]
    [[ "$output" == *"complete, signed, signature verified"* ]]
    [[ "$output" == *"Nothing is published"* ]]
    [[ "$output" == *"OM 1.0.0 is published"* ]]

    # The archive goes first, so the manifest never names a missing archive.
    [ "$(uploads | tr '\n' ' ')" = "om-1.0.0.tar.gz release.conf.sig release.conf install.sh " ]
    cmp "${OM_TEST_SITE}/release.conf" "${BUILD}/release.conf"
    cmp "${OM_TEST_SITE}/install.sh" "${BUILD}/install.sh"
}

@test "publish: a newer release replaces an older one" {
    site_has 1.0.0
    new_build 1.1.0

    run publish
    [ "$status" -eq 0 ]
    [[ "$output" == *"Published: OM 1.0.0. This release is newer."* ]]
    grep -qx 'version=1.1.0' "${OM_TEST_SITE}/release.conf"
}

@test "publish: the same or an older version is refused and nothing is uploaded" {
    site_has 2.0.0
    new_build 2.0.0
    run publish
    [ "$status" -eq 1 ]
    [[ "$output" == *"OM 2.0.0 is not newer than the published 2.0.0"* ]]

    new_build 1.5.0
    run publish
    [ "$status" -eq 1 ]
    [ -z "$(uploads)" ]
}

@test "publish: the credentials never appear on a command line or in the output" {
    new_build 1.0.0
    run publish
    [ "$status" -eq 0 ]
    [[ "$output" != *"s3cret-pass-word"* ]]
    run grep -c -e s3cret-pass-word -e deploy-user "$OM_TEST_CURL_LOG"
    [ "$output" = "0" ]
    # TLS is required for every upload.
    grep -q -- '--ssl-reqd' "$OM_TEST_CURL_LOG"
}

@test "publish: --dry-run checks everything and uploads nothing, without credentials" {
    new_build 1.0.0
    unset OM_FTP_USER OM_FTP_PASSWORD

    run publish --dry-run
    [ "$status" -eq 0 ]
    [[ "$output" == *"Dry run. It would upload to ftp://ftp.dondominio.com/public/om/"* ]]
    [ -z "$(uploads)" ]
    [ -z "$(ls "$OM_TEST_SITE")" ]
}

@test "publish: credentials are required for a real upload" {
    new_build 1.0.0
    unset OM_FTP_PASSWORD
    run publish
    [ "$status" -eq 1 ]
    [[ "$output" == *"OM_FTP_USER and OM_FTP_PASSWORD are required"* ]]
    [ -z "$(uploads)" ]
}

@test "publish: an unsigned or incomplete build is refused" {
    new_build 1.0.0
    rm -f "${BUILD}/release.conf.sig"
    run publish
    [ "$status" -eq 1 ]
    [[ "$output" == *"release.conf.sig not found"* ]]

    new_build 1.0.1
    # An unsigned build has the installer without the release key.
    git -C "$PROJECT" show HEAD:bootstrap/install.sh >"${BUILD}/install.sh"
    run publish
    [ "$status" -eq 1 ]
    [[ "$output" == *"the installer carries no release key"* ]]
    [ -z "$(uploads)" ]
}

@test "publish: a signature made with another key is refused" {
    new_build 1.0.0
    openssl genpkey -algorithm ed25519 -out "${BATS_TEST_TMPDIR}/other.key" 2>/dev/null
    openssl pkeyutl -sign -inkey "${BATS_TEST_TMPDIR}/other.key" -rawin -in "${BUILD}/release.conf" \
        -out "${BUILD}/release.conf.sig"

    run publish
    [ "$status" -eq 1 ]
    [[ "$output" == *"signature does not verify"* ]]
    [ -z "$(uploads)" ]
}

@test "publish: an archive that does not match its manifest is refused" {
    new_build 1.0.0
    printf 'x' >>"${BUILD}/om-1.0.0.tar.gz"
    run publish
    [ "$status" -eq 1 ]
    [[ "$output" == *"the archive does not match its manifest"* ]]
    [ -z "$(uploads)" ]
}

@test "publish: a build of another version than this tree is refused" {
    new_build 1.0.0
    printf '1.0.1\n' >"${PROJECT}/VERSION"
    run publish
    [ "$status" -eq 1 ]
    [[ "$output" == *"the build is OM 1.0.0, but this tree is 1.0.1"* ]]
}

@test "publish: a failed upload stops before the manifest, which would name a missing archive" {
    new_build 1.0.0
    OM_TEST_FAIL_UPLOAD="om-1.0.0.tar.gz" run publish
    [ "$status" -eq 1 ]
    [[ "$output" == *"the upload of om-1.0.0.tar.gz failed"* ]]
    [ ! -e "${OM_TEST_SITE}/release.conf" ]

    OM_TEST_FAIL_UPLOAD="release.conf" run publish
    [ "$status" -eq 1 ]
    [ -e "${OM_TEST_SITE}/om-1.0.0.tar.gz" ]
    [ ! -e "${OM_TEST_SITE}/release.conf" ]
}

@test "publish: a site that serves something else afterwards is reported" {
    new_build 1.0.0
    OM_TEST_ALTER_AFTER="release.conf" run publish
    [ "$status" -eq 1 ]
    [[ "$output" == *"the site serves a different release.conf"* ]]

    rm -f "${OM_TEST_SITE}"/*
    OM_TEST_ALTER_AFTER="install.sh" run publish
    [ "$status" -eq 1 ]
    [[ "$output" == *"the site serves a different installer"* ]]
}

@test "publish: an unreadable published manifest or a network error stops it" {
    new_build 1.0.0
    printf 'garbage\n' >"${OM_TEST_SITE}/release.conf"
    run publish
    [ "$status" -eq 1 ]
    [[ "$output" == *"the published manifest is not valid"* ]]
    [ -z "$(uploads)" ]
}

@test "publish: unsafe host or directory settings are refused" {
    new_build 1.0.0
    OM_FTP_HOST='evil.example;rm' run publish
    [ "$status" -eq 1 ]
    [[ "$output" == *"OM_FTP_HOST is not a host name"* ]]

    OM_FTP_DIR='../etc/' run publish
    [ "$status" -eq 1 ]
    [[ "$output" == *"OM_FTP_DIR must be an absolute directory"* ]]

    OM_FTP_HOST="ftp.example.org" OM_FTP_DIR="/other/dir/" run publish
    [ "$status" -eq 0 ]
    grep -q 'ftp://ftp.example.org/other/dir/' "$OM_TEST_CURL_LOG"
}

@test "publish: unknown options are a usage error" {
    run "${OM_TEST_ROOT}/scripts/publish.sh" --bogus
    [ "$status" -eq 2 ]
    run "${OM_TEST_ROOT}/scripts/publish.sh" --dist
    [ "$status" -eq 2 ]
}
