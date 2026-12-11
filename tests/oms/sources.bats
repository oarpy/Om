#!/usr/bin/env bats
# OMS pinned sources: git checkouts and verified downloads of a component.
# curl, pacman and sudo are test doubles; git is real but redirected to a
# local repository. The fixture component is built per test, because its
# manifests carry the checksums of files created here.

# Each @test runs in its own subshell, so exported test variables are local
# to it on purpose; some globals are read by the code under test.
# shellcheck disable=SC2030,SC2031,SC2034

load ../test_helper

setup() {
    om_test_env
    export OM_TEST_DOWNLOADS="${BATS_TEST_TMPDIR}/served"
    export OM_TEST_CURL_LOG="${BATS_TEST_TMPDIR}/curl.log"
    export OM_TEST_PACMAN_LOG="${BATS_TEST_TMPDIR}/pacman.log"
    export OMS_BIN_DIR="${BATS_TEST_TMPDIR}/bin"
    export OMS_MACHINE="x86_64"
    mkdir -p "$OM_TEST_DOWNLOADS" "$OMS_BIN_DIR"

    # A release binary and a font archive to be "downloaded".
    printf '#!/bin/sh\necho demo tool\n' >"${OM_TEST_DOWNLOADS}/demo-tool-amd64"
    TOOL_SUM="$(sha256sum "${OM_TEST_DOWNLOADS}/demo-tool-amd64" | cut -d' ' -f1)"
    mkdir -p "${BATS_TEST_TMPDIR}/pack/pack-1.0/fonts" "${BATS_TEST_TMPDIR}/pack/pack-1.0/docs"
    printf 'font A\n' >"${BATS_TEST_TMPDIR}/pack/pack-1.0/fonts/A.ttf"
    printf 'font B\n' >"${BATS_TEST_TMPDIR}/pack/pack-1.0/fonts/B.ttf"
    printf 'readme\n' >"${BATS_TEST_TMPDIR}/pack/pack-1.0/docs/README"
    bsdtar -c --format zip -f "${OM_TEST_DOWNLOADS}/pack-1.0.zip" -C "${BATS_TEST_TMPDIR}/pack" pack-1.0
    PACK_SUM="$(sha256sum "${OM_TEST_DOWNLOADS}/pack-1.0.zip" | cut -d' ' -f1)"

    # An upstream repository with two commits.
    REPO="${BATS_TEST_TMPDIR}/upstream"
    export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.invalid
    export GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.invalid
    git init --quiet "$REPO"
    printf 'v1\n' >"${REPO}/shell.qml" && git -C "$REPO" add shell.qml && git -C "$REPO" commit --quiet -m one
    COMMIT="$(git -C "$REPO" rev-parse HEAD)"
    printf 'v2\n' >"${REPO}/shell.qml" && git -C "$REPO" commit --quiet -am two
    export GIT_CONFIG_COUNT=1
    export GIT_CONFIG_KEY_0="url.file://${REPO}.insteadOf"
    export GIT_CONFIG_VALUE_0="https://example.invalid/demo.git"

    # The component that pins them.
    COMP="${BATS_TEST_TMPDIR}/components/pinned"
    mkdir -p "${COMP}/git" "${COMP}/downloads"
    printf 'id=pinned\ntype=component\nname=Pinned\ndescription=Fixture with pinned sources\norder=1\navailable=true\n' >"${COMP}/component.conf"
    printf 'label=Demo shell (git)\nurl=https://example.invalid/demo.git\ncommit=%s\nroot=src\ndest=demo\n' "$COMMIT" >"${COMP}/git/shell.conf"
    printf 'label=demo-tool 1.0\ntype=file\nroot=bin\ndest=demo-tool\nmode=0755\nurl_x86_64=https://example.invalid/dl/demo-tool-amd64\nsha256_x86_64=%s\n' "$TOOL_SUM" >"${COMP}/downloads/tool.conf"
    printf 'label=Demo fonts\ntype=archive\nroot=fonts\ndest=om/demo\nurl=https://example.invalid/dl/pack-1.0.zip\nsha256=%s\nmembers=pack-1.0/fonts/*.ttf\n' "$PACK_SUM" >"${COMP}/downloads/fonts.conf"

    om_load_oms
    export OMS_COMPONENT_PATHS="${BATS_TEST_TMPDIR}/components"
    oms::registry::load
    om::log::init "${BATS_TEST_TMPDIR}/om.log"
    FONTS="${XDG_DATA_HOME}/fonts/om/demo"
    SRC="${HOME}/.local/src/demo"
}

@test "sources: nothing in place at first" {
    oms::component::inspect pinned

    [ "${#OMS_SRC_KEYS[@]}" -eq 3 ]
    [ "${#OMS_INSPECT_FETCH_PENDING[@]}" -eq 3 ]
    [ "${#OMS_INSPECT_BLOCKERS[@]}" -eq 0 ]
    [ "$OMS_INSPECT_STATE" = "absent" ]
    [ "$(oms::sources::get pinned/download/tool label)" = "demo-tool 1.0" ]
    [ "$(oms::sources::get pinned/download/tool dest)" = "${OMS_BIN_DIR}/demo-tool" ]
    [ "$(oms::sources::get pinned/git/shell dest)" = "$SRC" ]
}

@test "sources: apply fetches, verifies and installs everything" {
    oms::component::apply pinned 0

    [ "$(cat "${SRC}/shell.qml")" = "v1" ]
    [ "$(git -C "$SRC" rev-parse HEAD)" = "$COMMIT" ]
    [ "$(stat -c %a "${OMS_BIN_DIR}/demo-tool")" = "755" ]
    [ "$(sha256sum "${OMS_BIN_DIR}/demo-tool" | cut -d' ' -f1)" = "$TOOL_SUM" ]
    [ "$(cat "${FONTS}/A.ttf")" = "font A" ]
    [ -f "${FONTS}/B.ttf" ]
    [ ! -e "${FONTS}/README" ]
    [ "$(cat "${FONTS}/.om-source")" = "$PACK_SUM" ]
    [[ "${OMS_APPLY_LOG[*]}" == *"Verified and installed: demo-tool 1.0 -> ${OMS_BIN_DIR}/demo-tool"* ]]
    [ "$(find "${XDG_CACHE_HOME:-${HOME}/.cache}/om/oms" -mindepth 1 | wc -l)" -eq 0 ]

    oms::component::inspect pinned
    [ "$OMS_INSPECT_STATE" = "applied" ]
}

@test "sources: applying again downloads nothing" {
    oms::component::apply pinned 0
    : >"$OM_TEST_CURL_LOG"

    oms::component::apply pinned 0

    [ ! -s "$OM_TEST_CURL_LOG" ]
}

@test "sources: a tampered download is rejected and nothing is installed" {
    printf 'malicious\n' >"${OM_TEST_DOWNLOADS}/demo-tool-amd64"

    run oms::component::apply pinned 0
    [ "$status" -eq 1 ]
    [ ! -e "${OMS_BIN_DIR}/demo-tool" ]
    grep -qF "checksum mismatch" "${BATS_TEST_TMPDIR}/om.log"
    [ "$(find "${HOME}/.cache/om/oms" -mindepth 1 2>/dev/null | wc -l)" -eq 0 ]
}

@test "sources: an installed file that no longer matches its pin is pending again" {
    oms::component::apply pinned 0
    printf 'changed\n' >"${OMS_BIN_DIR}/demo-tool"

    oms::component::inspect pinned
    [ "$OMS_INSPECT_STATE" = "partial" ]
    [ "${OMS_INSPECT_FETCH_PENDING[*]}" = "pinned/download/tool" ]
}

@test "sources: a machine without a download blocks the component" {
    export OMS_MACHINE="riscv64"

    oms::component::inspect pinned
    [[ "${OMS_INSPECT_BLOCKERS[*]}" == *"tool: no download for this machine (riscv64)"* ]]

    run oms::component::apply pinned 0
    [ "$status" -eq 1 ]
    [ ! -e "$SRC" ]
    [ ! -e "$OM_TEST_CURL_LOG" ]
}

@test "sources: unsafe manifests are blockers" {
    printf 'url=http://example.invalid/demo.git\ncommit=%s\nroot=src\ndest=demo\n' "$COMMIT" >"${COMP}/git/shell.conf"
    printf 'type=file\nroot=etc\ndest=x\nurl=https://example.invalid/x\nsha256=%s\n' "$TOOL_SUM" >"${COMP}/downloads/tool.conf"
    printf 'type=archive\nroot=fonts\ndest=om/demo\nurl=https://example.invalid/dl/pack-1.0.zip\nsha256=%s\nmembers=../../etc/*\n' "$PACK_SUM" >"${COMP}/downloads/fonts.conf"
    printf 'type=file\nroot=bin\ndest=../escape\nurl=https://example.invalid/x\nsha256=%s\n' "$TOOL_SUM" >"${COMP}/downloads/escape.conf"
    printf 'type=file\nroot=bin\ndest=nosum\nurl=https://example.invalid/x\n' >"${COMP}/downloads/nosum.conf"

    oms::component::inspect pinned

    [ "${#OMS_INSPECT_BLOCKERS[@]}" -eq 5 ]
    [[ "${OMS_INSPECT_BLOCKERS[*]}" == *"shell: needs an https url and a full commit id"* ]]
    [[ "${OMS_INSPECT_BLOCKERS[*]}" == *"tool: invalid root or dest"* ]]
    [[ "${OMS_INSPECT_BLOCKERS[*]}" == *"fonts: archive needs valid members patterns"* ]]
    [[ "${OMS_INSPECT_BLOCKERS[*]}" == *"escape: invalid root or dest"* ]]
    [[ "${OMS_INSPECT_BLOCKERS[*]}" == *"nosum: needs an https url and a SHA-256"* ]]
}

@test "sources: an archive without the expected files fails" {
    sed -i 's|^members=.*|members=pack-1.0/missing/*.ttf|' "${COMP}/downloads/fonts.conf"

    run oms::component::apply pinned 0
    [ "$status" -eq 1 ]
    [ ! -e "$FONTS" ]
}

@test "sources: dry-run fetches and writes nothing" {
    om::exec::set_dry_run true
    run oms::component::apply pinned 0
    [ "$status" -eq 0 ]
    [ ! -e "$SRC" ]
    [ ! -e "${OMS_BIN_DIR}/demo-tool" ]
    [ ! -e "$FONTS" ]
    [ ! -s "$OM_TEST_CURL_LOG" ]
}

@test "sources: sudo is used only when the destination is not writable" {
    : >"$OM_TEST_PACMAN_LOG"
    oms::component::apply pinned 0
    run grep -c '^sudo install' "$OM_TEST_PACMAN_LOG"
    [ "$output" = "0" ]

    rm -f "${OMS_BIN_DIR}/demo-tool"
    chmod 555 "$OMS_BIN_DIR"
    oms::component::apply pinned 0 || true
    chmod 755 "$OMS_BIN_DIR"
    grep -q "^sudo install -D -m 0755 .* ${OMS_BIN_DIR}/demo-tool" "$OM_TEST_PACMAN_LOG"
}

@test "sources: the entry point shows pinned downloads and applies them" {
    # 2 Components -> 1 Pinned -> 2 Details -> 1 Apply -> y -> 3 Back -> 2 Back -> 3 Exit
    run "${OM_TEST_ROOT}/modules/oms/main.sh" <<<$'3\n1\n2\n1\ny\n3\n2\n5\n'
    [ "$status" -eq 0 ]
    [[ "$output" == *"Pinned downloads (verified by checksum or commit): Demo shell (git), Demo fonts, demo-tool 1.0"* ]]
    [[ "$output" == *"[Pinned applied]"* ]]
    [[ "$output" == *"Verified and installed: Demo fonts"* ]]
    [ -x "${OMS_BIN_DIR}/demo-tool" ]
}

@test "sources: a binary inside a verified archive is installed as a file" {
    mkdir -p "${BATS_TEST_TMPDIR}/rel"
    printf '#!/bin/sh\necho memory tool\n' >"${BATS_TEST_TMPDIR}/rel/memtool"
    printf 'license\n' >"${BATS_TEST_TMPDIR}/rel/LICENSE"
    bsdtar -c -z -f "${OM_TEST_DOWNLOADS}/memtool_1.0_linux_amd64.tar.gz" -C "${BATS_TEST_TMPDIR}/rel" memtool LICENSE
    local sum
    sum="$(sha256sum "${OM_TEST_DOWNLOADS}/memtool_1.0_linux_amd64.tar.gz" | cut -d' ' -f1)"
    rm -f "${COMP}"/git/*.conf "${COMP}"/downloads/*.conf
    printf 'label=memtool 1.0\ntype=archive-file\nroot=bin\ndest=memtool\nmode=0755\nmembers=memtool,*/memtool\nurl=https://example.invalid/dl/memtool_1.0_linux_amd64.tar.gz\nsha256=%s\n' "$sum" >"${COMP}/downloads/memtool.conf"

    oms::component::apply pinned 0

    [ "$(stat -c %a "${OMS_BIN_DIR}/memtool")" = "755" ]
    [ "$("${OMS_BIN_DIR}/memtool")" = "memory tool" ]
    [ ! -e "${OMS_BIN_DIR}/LICENSE" ]
    [ ! -e "${OMS_BIN_DIR}/.om-source" ]
    grep -qx "archive_sha256=${sum}" "${XDG_DATA_HOME}/om/oms/state/sources/pinned.memtool.conf"
    oms::component::inspect pinned
    [ "$OMS_INSPECT_STATE" = "applied" ]

    # A modified binary, or a new pin, makes it pending again.
    printf 'tampered\n' >"${OMS_BIN_DIR}/memtool"
    oms::component::inspect pinned
    [ "${OMS_INSPECT_FETCH_PENDING[*]}" = "pinned/download/memtool" ]
}
