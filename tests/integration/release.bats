#!/usr/bin/env bats
# End-to-end: a release is built and signed, the remote installer puts it
# on a system, and the installed OM updates itself, rolls back and removes
# itself.
#
# The releases come from a copy of this tree with a throwaway key
# (om_release_project). "Published" means served by the curl test double
# from a directory; "the system" is a staging root. Nothing reaches the
# network, the host or the project's real key.

load ../test_helper

setup_file() {
    local BATS_TEST_TMPDIR="${BATS_FILE_TMPDIR}/setup"
    mkdir -p "$BATS_TEST_TMPDIR"
    om_test_env

    om_release_project "$BATS_FILE_TMPDIR"
    export DIST="${BATS_FILE_TMPDIR}/dist" DIST_NEWER="${BATS_FILE_TMPDIR}/dist-newer"
    export DIST_OLDER="${BATS_FILE_TMPDIR}/dist-older"
    VERSION="$(cat "${OM_TEST_PROJECT}/VERSION")"
    export VERSION NEWER="99.0.0" OLDER="0.0.1"

    "${OM_TEST_PROJECT}/scripts/build.sh" --key "$OM_TEST_KEY" --output "$DIST" >/dev/null
    om_release_build "$NEWER" "$DIST_NEWER" >/dev/null
    om_release_build "$OLDER" "$DIST_OLDER" >/dev/null
}

setup() {
    om_test_env
    export TMPDIR="${BATS_TEST_TMPDIR}/tmp"
    export OM_INSTALL_ROOT="${BATS_TEST_TMPDIR}/root"
    mkdir -p "$TMPDIR" "$OM_INSTALL_ROOT"
    PREFIX="${OM_INSTALL_ROOT}/opt/om"
    INSTALLED="${OM_INSTALL_ROOT}/usr/bin/om"
    LOG="${XDG_DATA_HOME}/om/logs/om.log"
}

# publish <dist> — what the release URL serves from now on.
publish() {
    export OM_TEST_DOWNLOADS="$1"
}

# published_copy <dist> — a copy to tamper with; published.
published_copy() {
    cp -r "$1" "${BATS_TEST_TMPDIR}/served"
    publish "${BATS_TEST_TMPDIR}/served"
}

# Installs the current release the way a user does: with the installer.
install_current() {
    publish "$DIST"
    bash "${DIST}/install.sh" --no-launch
}

sign_with() {
    openssl pkeyutl -sign -inkey "$1" -rawin -in "${OM_TEST_DOWNLOADS}/release.conf" \
        -out "${OM_TEST_DOWNLOADS}/release.conf.sig"
}

# --- building ----------------------------------------------------------------

@test "build: a signed release is an archive, its manifest, a signature and the installer" {
    [ "$(ls "$DIST")" = "$(printf '%s\n' install.sh "om-${VERSION}.tar.gz" release.conf release.conf.sig)" ]
    [ "$(cat "${DIST}/release.conf")" = "$(printf 'format=1\nversion=%s\narchive=om-%s.tar.gz\nsha256=%s' \
        "$VERSION" "$VERSION" "$(sha256sum "${DIST}/om-${VERSION}.tar.gz" | cut -d' ' -f1)")" ]
    openssl pkeyutl -verify -pubin -inkey "${OM_TEST_PROJECT}/shared/keys/release.pub" -rawin \
        -in "${DIST}/release.conf" -sigfile "${DIST}/release.conf.sig"

    # The installer is the source file plus the key, and nothing else.
    run diff "${OM_TEST_ROOT}/bootstrap/install.sh" "${DIST}/install.sh"
    [ "$status" -eq 1 ]
    [ "$(grep -c '^[<>]' <<<"$output")" -eq 2 ]
    [[ "$output" == *"> readonly OM_BOOTSTRAP_PUBKEY='$(sed -n 2p "${OM_TEST_PROJECT}/shared/keys/release.pub")'"* ]]
}

@test "build: the archive holds the release contents and no development files" {
    run tar -tzf "${DIST}/om-${VERSION}.tar.gz"
    [ "$status" -eq 0 ]
    [ "$(cut -d/ -f1 <<<"$output" | sort -u)" = "om-${VERSION}" ]
    [ "$(cut -d/ -f2 <<<"$output" | LC_ALL=C sort -u | tr '\n' ' ')" = "CHANGELOG.md README.md VERSION config core docs modules om shared " ]
    [[ "$output" == *"om-${VERSION}/shared/keys/release.pub"* ]]
    [[ "$output" == *"om-${VERSION}/modules/oms/shell/LICENSE"* ]]
    [[ "$output" == *"om-${VERSION}/modules/oms/shell/NOTICE"* ]]
    [[ "$output" == *"om-${VERSION}/modules/oms/omctl/NOTICE"* ]]
}

@test "build: the same commit gives the same archive" {
    # The test project is at the commit DIST_OLDER was built from.
    run "${OM_TEST_PROJECT}/scripts/build.sh" --output "${BATS_TEST_TMPDIR}/again"
    [ "$status" -eq 0 ]
    [[ "$output" == *"Unsigned build: it cannot be published."* ]]
    [ "$(ls "${BATS_TEST_TMPDIR}/again")" = "$(printf '%s\n' "om-${OLDER}.tar.gz" release.conf)" ]
    cmp "${BATS_TEST_TMPDIR}/again/om-${OLDER}.tar.gz" "${DIST_OLDER}/om-${OLDER}.tar.gz"
}

@test "build: refuses a dirty tree, an undocumented version and a wrong key" {
    local project="${BATS_TEST_TMPDIR}/project" out="${BATS_TEST_TMPDIR}/out" other="${BATS_TEST_TMPDIR}/other.key"
    cp -r "$OM_TEST_PROJECT" "$project"
    openssl genpkey -algorithm ed25519 -out "$other" 2>/dev/null

    # A key that is not the private half of the project's public key.
    run "${project}/scripts/build.sh" --key "$other" --output "$out"
    [ "$status" -eq 1 ]
    [[ "$output" == *"the signing key is not the private half of"* ]]
    [ ! -e "${out}/release.conf.sig" ]
    [ ! -e "${out}/install.sh" ]

    # A signing key kept inside the repository.
    cp "$OM_TEST_KEY" "${project}/release.key"
    run "${project}/scripts/build.sh" --key "${project}/release.key" --output "$out" --allow-dirty
    [ "$status" -eq 1 ]
    [[ "$output" == *"the signing key must be kept outside the repository"* ]]
    rm "${project}/release.key"

    # Uncommitted changes.
    printf '# change\n' >>"${project}/core/main.sh"
    run "${project}/scripts/build.sh" --output "$out"
    [ "$status" -eq 1 ]
    [[ "$output" == *"the tree has uncommitted changes"* ]]
    run "${project}/scripts/build.sh" --output "$out" --allow-dirty
    [ "$status" -eq 0 ]
    git -C "$project" checkout --quiet -- core/main.sh

    # A version the changelog does not describe.
    printf '7.7.7\n' >"${project}/VERSION"
    run "${project}/scripts/build.sh" --output "$out" --allow-dirty
    [ "$status" -eq 1 ]
    [[ "$output" == *"CHANGELOG.md has no section for 7.7.7"* ]]
    printf 'next\n' >"${project}/VERSION"
    run "${project}/scripts/build.sh" --output "$out" --allow-dirty
    [ "$status" -eq 1 ]
    [[ "$output" == *"VERSION does not hold"* ]]
}

@test "build: this tree is ready to release, and its installer points at its release URL" {
    grep -q -F "## [$(cat "${OM_TEST_ROOT}/VERSION")]" "${OM_TEST_ROOT}/CHANGELOG.md"
    grep -q -x "release_url=$(sed -n "s/^readonly OM_BOOTSTRAP_URL='\(.*\)'$/\1/p" "${OM_TEST_ROOT}/bootstrap/install.sh")" \
        "${OM_TEST_ROOT}/config/defaults.conf"
    grep -q -x "readonly OM_BOOTSTRAP_FORMAT=$(sed -n 's/^readonly OM_RELEASE_FORMAT=//p' \
        "${OM_TEST_ROOT}/core/release/manifest.sh")" "${OM_TEST_ROOT}/bootstrap/install.sh"
    # The installer's own key line is empty: only a build fills it in.
    grep -q -x "readonly OM_BOOTSTRAP_PUBKEY=''" "${OM_TEST_ROOT}/bootstrap/install.sh"
}

# --- the remote installer ----------------------------------------------------

@test "installer: installs the published release and nothing is left behind" {
    run install_current
    [ "$status" -eq 0 ]
    [[ "$output" == *"om-install: downloading OM ${VERSION}"* ]]
    [[ "$output" == *"OM ${VERSION} is installed. Start it with: om"* ]]

    run "$INSTALLED" --version
    [ "$output" = "om ${VERSION}" ]
    run "$INSTALLED" list
    [[ "$output" == *"OmInstaller"*"available"* ]]
    [[ "$output" == *"OmShell"*"available"* ]]
    [ "$(readlink "${PREFIX}/current")" = "releases/${VERSION}" ]
    [ -d "${OM_INSTALL_ROOT}/etc/om" ]
    [ -z "$(ls -A "$TMPDIR")" ]
}

@test "installer: the source copy, without a release key, refuses to run" {
    publish "$DIST"
    run bash "${OM_TEST_ROOT}/bootstrap/install.sh" --no-launch
    [ "$status" -eq 1 ]
    [[ "$output" == *"carries no release key"* ]]
    [ -z "$(ls -A "$OM_INSTALL_ROOT")" ]
}

@test "installer: a manifest that the release key did not sign installs nothing" {
    local intruder="${BATS_TEST_TMPDIR}/intruder.key"
    openssl genpkey -algorithm ed25519 -out "$intruder" 2>/dev/null

    # Signed by another key.
    published_copy "$DIST"
    sign_with "$intruder"
    run bash "${DIST}/install.sh" --no-launch
    [ "$status" -eq 1 ]
    [[ "$output" == *"is not signed by OM's release key; nothing was installed"* ]]

    # Changed after it was signed.
    cp "${DIST}/release.conf.sig" "${OM_TEST_DOWNLOADS}/release.conf.sig"
    sed -i "s/^version=.*/version=${NEWER}/" "${OM_TEST_DOWNLOADS}/release.conf"
    run bash "${DIST}/install.sh" --no-launch
    [ "$status" -eq 1 ]
    [[ "$output" == *"is not signed by OM's release key"* ]]

    # No signature at all.
    rm "${OM_TEST_DOWNLOADS}/release.conf.sig"
    run bash "${DIST}/install.sh" --no-launch
    [ "$status" -eq 1 ]

    [ -z "$(ls -A "$OM_INSTALL_ROOT")" ]
    [ -z "$(ls -A "$TMPDIR")" ]
}

@test "installer: an archive that is not the signed one installs nothing" {
    published_copy "$DIST"
    printf 'tampered' >>"${OM_TEST_DOWNLOADS}/om-${VERSION}.tar.gz"

    run bash "${DIST}/install.sh" --no-launch
    [ "$status" -eq 1 ]
    [[ "$output" == *"does not have the published checksum; nothing was installed"* ]]
    [ -z "$(ls -A "$OM_INSTALL_ROOT")" ]
    [ -z "$(ls -A "$TMPDIR")" ]
}

@test "installer: accepts only its own options" {
    run bash "${DIST}/install.sh" --help
    [ "$status" -eq 0 ]
    [[ "$output" == *"--no-launch"* ]]
    run bash "${DIST}/install.sh" --prefix /somewhere
    [ "$status" -eq 1 ]
    [[ "$output" == *"unknown option '--prefix'"* ]]
}

# --- updating ----------------------------------------------------------------

@test "update: reports a newer release, and that there is none" {
    install_current >/dev/null

    run "$INSTALLED" update --check
    [ "$status" -eq 0 ]
    [[ "$output" == *"OM ${VERSION} is up to date."* ]]

    publish "$DIST_NEWER"
    run "$INSTALLED" update --check
    [ "$status" -eq 0 ]
    [[ "$output" == *"OM ${NEWER} is available (installed: ${VERSION})."* ]]
    [ "$(readlink "${PREFIX}/current")" = "releases/${VERSION}" ]
}

@test "update: installs the newer release and keeps the old one for rollback" {
    install_current >/dev/null
    publish "$DIST_NEWER"

    run "$INSTALLED" update <<<'n'
    [ "$status" -eq 0 ]
    [[ "$output" == *"[Update OM]"* ]]
    [[ "$output" == *"Nothing was changed."* ]]
    [ "$(readlink "${PREFIX}/current")" = "releases/${VERSION}" ]

    run "$INSTALLED" update <<<'y'
    [ "$status" -eq 0 ]
    [[ "$output" == *"OM was updated to ${NEWER}."* ]]
    [ "$("$INSTALLED" --version)" = "om ${NEWER}" ]
    [ "$(readlink "${PREFIX}/previous")" = "releases/${VERSION}" ]
    grep -q "fetch: verified the signature of https://www.oarpy.com/om/release.conf" "$LOG"
    grep -q "fetch: verified https://www.oarpy.com/om/om-${NEWER}.tar.gz" "$LOG"
    [ -z "$(ls -A "$TMPDIR")" ]

    run "$INSTALLED" update --yes
    [ "$status" -eq 0 ]
    [[ "$output" == *"OM ${NEWER} is up to date."* ]]

    run "$INSTALLED" rollback <<<'y'
    [ "$status" -eq 0 ]
    [[ "$output" == *"OM ${VERSION} is the installed version again."* ]]
    [ "$("$INSTALLED" --version)" = "om ${VERSION}" ]
    [ "$(readlink "${PREFIX}/previous")" = "releases/${NEWER}" ]
}

@test "update: an older release is never installed" {
    install_current >/dev/null
    publish "$DIST_OLDER"

    run "$INSTALLED" update --yes
    [ "$status" -eq 0 ]
    [[ "$output" == *"OM ${VERSION} is up to date."* ]]
    [ "$("$INSTALLED" --version)" = "om ${VERSION}" ]
    [ "$(ls "${PREFIX}/releases")" = "$VERSION" ]
}

@test "update: a release the key did not sign, or a changed archive, is refused" {
    local intruder="${BATS_TEST_TMPDIR}/intruder.key"
    openssl genpkey -algorithm ed25519 -out "$intruder" 2>/dev/null
    install_current >/dev/null

    published_copy "$DIST_NEWER"
    sign_with "$intruder"
    run "$INSTALLED" update --yes
    [ "$status" -eq 1 ]
    [[ "$output" == *"could not get a verified release"* ]]
    grep -q "signature verification failed" "$LOG"

    cp "${DIST_NEWER}/release.conf.sig" "${OM_TEST_DOWNLOADS}/release.conf.sig"
    printf 'tampered' >>"${OM_TEST_DOWNLOADS}/om-${NEWER}.tar.gz"
    run "$INSTALLED" update --yes
    [ "$status" -eq 1 ]
    [[ "$output" == *"the update failed; OM ${VERSION} is still the installed version."* ]]
    grep -q "checksum mismatch" "$LOG"

    [ "$("$INSTALLED" --version)" = "om ${VERSION}" ]
    [ "$(ls -A "${PREFIX}/releases")" = "$VERSION" ]
    [ -z "$(ls -A "$TMPDIR")" ]
}

@test "update: a copy without a release key cannot update itself" {
    install_current >/dev/null
    rm "${PREFIX}/releases/${VERSION}/shared/keys/release.pub"
    publish "$DIST_NEWER"

    run "$INSTALLED" update --yes
    [ "$status" -eq 1 ]
    grep -q "has no release key" "$LOG"
    [ "$("$INSTALLED" --version)" = "om ${VERSION}" ]
}

@test "update: the release URL can be changed, and the key still decides" {
    install_current >/dev/null
    publish "$DIST_NEWER"
    export OM_TEST_CURL_LOG="${BATS_TEST_TMPDIR}/curl.log"

    OM_RELEASE_URL="https://mirror.example.invalid/om" run "$INSTALLED" update --check
    [ "$status" -eq 0 ]
    [[ "$output" == *"Looking for a newer OM at https://mirror.example.invalid/om"* ]]
    grep -q "https://mirror.example.invalid/om/release.conf.sig" "$OM_TEST_CURL_LOG"
}

@test "update: from the menu, the new release takes over" {
    install_current >/dev/null
    publish "$DIST_NEWER"

    # 3 Update OM, y confirm; then the new OM's menu: 4 Exit.
    run "$INSTALLED" <<<$'3\ny\n4'
    [ "$status" -eq 0 ]
    [[ "$output" == *"Available: ${NEWER}"* ]]
    [[ "$output" == *"OM was updated to ${NEWER}. Starting it..."* ]]
    [ "$(grep -c -F '== OM ECOSYSTEM ==' <<<"$output")" -eq 2 ]
    [ "$("$INSTALLED" --version)" = "om ${NEWER}" ]
    grep -q "OM ${NEWER} starting" "$LOG"
}

@test "update: from the menu, being up to date or offline is only a message" {
    install_current >/dev/null

    run "$INSTALLED" <<<$'3\n4'
    [ "$status" -eq 0 ]
    [[ "$output" == *"OM is up to date."* ]]

    publish "${BATS_TEST_TMPDIR}/nothing-published"
    run "$INSTALLED" <<<$'3\n4'
    [ "$status" -eq 0 ]
    [[ "$output" == *"Could not get a verified release."* ]]
    [ "$(grep -c -F '== OM ECOSYSTEM ==' <<<"$output")" -eq 2 ]
}

@test "build: a protected key signs with its passphrase from the environment, never a prompt" {
    local base="${BATS_TEST_TMPDIR}/protected" key
    key="${base}/protected.key"
    mkdir -p "$base"
    om_release_project "$base" >/dev/null
    openssl genpkey -algorithm ed25519 -aes-256-cbc -pass pass:correct-horse -out "$key" 2>/dev/null
    openssl pkey -in "$key" -passin pass:correct-horse -pubout -out "${OM_TEST_PROJECT}/shared/keys/release.pub"
    git -C "$OM_TEST_PROJECT" add --all
    git -C "$OM_TEST_PROJECT" commit --quiet -m "protected release key"

    # Without the passphrase it fails at once (no terminal to ask on).
    run "${OM_TEST_PROJECT}/scripts/build.sh" --key "$key" --output "${base}/out" </dev/null
    [ "$status" -eq 1 ]
    [[ "$output" == *"OM_RELEASE_KEY_PASSPHRASE"* ]]

    OM_RELEASE_KEY_PASSPHRASE="wrong" run "${OM_TEST_PROJECT}/scripts/build.sh" --key "$key" --output "${base}/out" </dev/null
    [ "$status" -eq 1 ]

    OM_RELEASE_KEY_PASSPHRASE="correct-horse" run "${OM_TEST_PROJECT}/scripts/build.sh" --key "$key" --output "${base}/out" </dev/null
    [ "$status" -eq 0 ]
    [[ "$output" == *"Signed with the key of"* ]]
    [ -s "${base}/out/release.conf.sig" ]
    # The passphrase is never on a command line.
    [[ "$output" != *"correct-horse"* ]]
}
