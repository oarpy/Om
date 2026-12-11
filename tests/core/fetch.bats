#!/usr/bin/env bats
# core/lib/fetch.sh — verified downloads and pinned git checkouts.
# curl is a test double; git is real but redirected to a local repository.

# URLs with shell syntax are single-quoted on purpose: they must be rejected.
# shellcheck disable=SC2016

load ../test_helper

setup() {
    om_test_env
    om_load_core
    om::log::init "${BATS_TEST_TMPDIR}/om.log"
    export OM_TEST_DOWNLOADS="${BATS_TEST_TMPDIR}/served"
    export OM_TEST_CURL_LOG="${BATS_TEST_TMPDIR}/curl.log"
    mkdir -p "$OM_TEST_DOWNLOADS"
    printf 'release payload\n' >"${OM_TEST_DOWNLOADS}/tool-1.0"
    SUM="$(sha256sum "${OM_TEST_DOWNLOADS}/tool-1.0" | cut -d' ' -f1)"
    DEST="${BATS_TEST_TMPDIR}/out/tool"
    mkdir -p "${BATS_TEST_TMPDIR}/out"
}

# Creates a local repository with two commits and makes git resolve
# https://example.invalid/demo.git to it.
make_repo() {
    REPO="${BATS_TEST_TMPDIR}/upstream"
    export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.invalid
    export GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.invalid
    git init --quiet "$REPO"
    printf 'one\n' >"${REPO}/file" && git -C "$REPO" add file && git -C "$REPO" commit --quiet -m one
    FIRST="$(git -C "$REPO" rev-parse HEAD)"
    printf 'two\n' >"${REPO}/file" && git -C "$REPO" commit --quiet -am two
    SECOND="$(git -C "$REPO" rev-parse HEAD)"
    export GIT_CONFIG_COUNT=1
    export GIT_CONFIG_KEY_0="url.file://${REPO}.insteadOf"
    export GIT_CONFIG_VALUE_0="https://example.invalid/demo.git"
    URL="https://example.invalid/demo.git"
}

@test "fetch: URL, checksum and commit validation" {
    om::fetch::valid_url "https://github.com/owner/repo/releases/download/1.4.2/tool-linux-amd64"
    for bad in "http://example.invalid/x" "file:///etc/passwd" "https://example.invalid/a b" \
        "https://example.invalid/x;rm" 'https://example.invalid/$(id)' "ftp://example.invalid/x" ""; do
        run om::fetch::valid_url "$bad"
        [ "$status" -eq 1 ]
    done
    om::fetch::valid_sha256 "$SUM"
    run om::fetch::valid_sha256 "${SUM:0:63}"
    [ "$status" -eq 1 ]
    run om::fetch::valid_sha256 "${SUM^^}"
    [ "$status" -eq 1 ]
    om::fetch::valid_commit "0123456789abcdef0123456789abcdef01234567"
    run om::fetch::valid_commit "main"
    [ "$status" -eq 1 ]
    run om::fetch::valid_commit "0123456"
    [ "$status" -eq 1 ]
}

@test "fetch: a download with the right checksum is kept" {
    om::fetch::download "https://example.invalid/releases/tool-1.0" "$SUM" "$DEST"

    [ "$(cat "$DEST")" = "release payload" ]
    grep -q -- "--proto =https --proto-redir =https --tlsv1.2" "$OM_TEST_CURL_LOG"
    grep -qF "fetch: verified https://example.invalid/releases/tool-1.0" "${BATS_TEST_TMPDIR}/om.log"
}

@test "fetch: a checksum mismatch deletes the file and fails" {
    local wrong="${SUM/[0-9a-f]/0}"
    [[ "$wrong" != "$SUM" ]] || wrong="${SUM/[0-9a-f]/1}"

    run om::fetch::download "https://example.invalid/releases/tool-1.0" "$wrong" "$DEST"
    [ "$status" -eq 1 ]
    [ ! -e "$DEST" ]
    grep -qF "checksum mismatch" "${BATS_TEST_TMPDIR}/om.log"
}

@test "fetch: refuses to download without https or without a checksum" {
    run om::fetch::download "http://example.invalid/tool-1.0" "$SUM" "$DEST"
    [ "$status" -eq 2 ]
    run om::fetch::download "https://example.invalid/tool-1.0" "" "$DEST"
    [ "$status" -eq 2 ]
    [ ! -e "$OM_TEST_CURL_LOG" ]
}

@test "fetch: a failed download leaves nothing behind; dry-run fetches nothing" {
    run om::fetch::download "https://example.invalid/missing-file" "$SUM" "$DEST"
    [ "$status" -eq 1 ]
    [ ! -e "$DEST" ]

    : >"$OM_TEST_CURL_LOG"
    om::exec::set_dry_run true
    run om::fetch::download "https://example.invalid/releases/tool-1.0" "$SUM" "$DEST"
    [ "$status" -eq 0 ]
    [[ "$output" == "[dry-run] curl "* ]]
    [ ! -s "$OM_TEST_CURL_LOG" ]
    [ ! -e "$DEST" ]
}

@test "fetch: git checkout lands on the pinned commit, not the branch tip" {
    make_repo
    local dir="${BATS_TEST_TMPDIR}/checkout"

    om::fetch::git_checkout "$URL" "$FIRST" "$dir"

    [ "$(om::fetch::git_head "$dir")" = "$FIRST" ]
    [ "$(cat "${dir}/file")" = "one" ]

    om::fetch::git_checkout "$URL" "$SECOND" "$dir"
    [ "$(om::fetch::git_head "$dir")" = "$SECOND" ]
    [ "$(cat "${dir}/file")" = "two" ]
}

@test "fetch: git checkout fails for unknown commits and foreign directories" {
    make_repo
    local dir="${BATS_TEST_TMPDIR}/checkout" other="${BATS_TEST_TMPDIR}/other"

    run om::fetch::git_checkout "$URL" "0123456789abcdef0123456789abcdef01234567" "$dir"
    [ "$status" -eq 1 ]

    mkdir -p "$other"
    run om::fetch::git_checkout "$URL" "$FIRST" "$other"
    [ "$status" -eq 1 ]
    [[ "$(cat "${BATS_TEST_TMPDIR}/om.log")" == *"exists and is not a checkout of"* ]]

    run om::fetch::git_checkout "$URL" "main" "${BATS_TEST_TMPDIR}/x"
    [ "$status" -eq 2 ]
    run om::fetch::git_checkout "git@example.invalid:demo.git" "$FIRST" "${BATS_TEST_TMPDIR}/x"
    [ "$status" -eq 2 ]
}

# --- signatures --------------------------------------------------------------

# Creates an Ed25519 key pair and a signed file to serve.
make_signed() {
    KEY="${BATS_TEST_TMPDIR}/signing.key"
    PUB="${BATS_TEST_TMPDIR}/signing.pub"
    openssl genpkey -algorithm ed25519 -out "$KEY" 2>/dev/null
    openssl pkey -in "$KEY" -pubout -out "$PUB"
    printf 'version=1.0.0\n' >"${OM_TEST_DOWNLOADS}/manifest"
    openssl pkeyutl -sign -inkey "$KEY" -rawin -in "${OM_TEST_DOWNLOADS}/manifest" \
        -out "${OM_TEST_DOWNLOADS}/manifest.sig"
}

@test "fetch: only an Ed25519 public key is accepted as a key" {
    make_signed
    om::fetch::valid_pubkey "$PUB"

    local other="${BATS_TEST_TMPDIR}/other.pub"
    openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:2048 2>/dev/null \
        | openssl pkey -pubout -out "$other"
    run om::fetch::valid_pubkey "$other"
    [ "$status" -eq 1 ]

    { cat "$PUB"; printf 'extra\n'; } >"$other"
    run om::fetch::valid_pubkey "$other"
    [ "$status" -eq 1 ]
    run om::fetch::valid_pubkey "$KEY"
    [ "$status" -eq 1 ]
    run om::fetch::valid_pubkey "${BATS_TEST_TMPDIR}/missing"
    [ "$status" -eq 1 ]
}

@test "fetch: a signature verifies the exact bytes that were signed" {
    make_signed
    om::fetch::verify_signature "${OM_TEST_DOWNLOADS}/manifest" "${OM_TEST_DOWNLOADS}/manifest.sig" "$PUB"

    printf 'version=9.9.9\n' >"${OM_TEST_DOWNLOADS}/manifest"
    run om::fetch::verify_signature "${OM_TEST_DOWNLOADS}/manifest" "${OM_TEST_DOWNLOADS}/manifest.sig" "$PUB"
    [ "$status" -eq 1 ]
    run om::fetch::verify_signature "${OM_TEST_DOWNLOADS}/manifest" "${OM_TEST_DOWNLOADS}/manifest.sig" "$KEY"
    [ "$status" -eq 2 ]
}

@test "fetch: a signed download is kept only when its signature verifies" {
    make_signed
    om::fetch::download_signed "https://example.invalid/releases/manifest" "$PUB" "$DEST"
    [ "$(cat "$DEST")" = "version=1.0.0" ]
    [ ! -e "${DEST}.sig" ]
    grep -q "verified the signature of https://example.invalid/releases/manifest" "${BATS_TEST_TMPDIR}/om.log"

    # Signed by someone else.
    local key="${BATS_TEST_TMPDIR}/intruder.key"
    openssl genpkey -algorithm ed25519 -out "$key" 2>/dev/null
    openssl pkeyutl -sign -inkey "$key" -rawin -in "${OM_TEST_DOWNLOADS}/manifest" \
        -out "${OM_TEST_DOWNLOADS}/manifest.sig"
    rm -f "$DEST"
    run om::fetch::download_signed "https://example.invalid/releases/manifest" "$PUB" "$DEST"
    [ "$status" -eq 1 ]
    [ ! -e "$DEST" ]
    [ ! -e "${DEST}.sig" ]

    # No signature published.
    rm -f "${OM_TEST_DOWNLOADS}/manifest.sig"
    run om::fetch::download_signed "https://example.invalid/releases/manifest" "$PUB" "$DEST"
    [ "$status" -eq 1 ]
    [ ! -e "$DEST" ]
}

@test "fetch: a signed download needs an https URL and a key before anything is fetched" {
    make_signed
    run om::fetch::download_signed "http://example.invalid/manifest" "$PUB" "$DEST"
    [ "$status" -eq 2 ]
    run om::fetch::download_signed "https://example.invalid/manifest" "${BATS_TEST_TMPDIR}/missing.pub" "$DEST"
    [ "$status" -eq 2 ]
    [ ! -s "$OM_TEST_CURL_LOG" ]
}
