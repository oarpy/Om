#!/usr/bin/env bats
# core/release — the layout of an installed OM, release manifests and
# archives, installing, rolling back and uninstalling. Everything happens
# below a staging root (OM_INSTALL_ROOT): the host is never touched, and
# nothing here needs privileges.

load ../test_helper

setup() {
    om_test_env
    om_load_core
    om::config::load
    om::log::init "${BATS_TEST_TMPDIR}/om.log"
    export TMPDIR="${BATS_TEST_TMPDIR}/tmp"
    export OM_INSTALL_ROOT="${BATS_TEST_TMPDIR}/root"
    mkdir -p "$TMPDIR" "$OM_INSTALL_ROOT"
    om::release::layout::init
    OM="${OM_TEST_ROOT}/om"
    PREFIX="${OM_INSTALL_ROOT}/opt/om"
}

# make_tree <version> — a small tree that passes for that release of OM.
make_tree() {
    local version="$1" tree="${BATS_TEST_TMPDIR}/tree-$1"

    mkdir -p "${tree}/core"
    printf '#!/usr/bin/env bash\nprintf "om %s\\n"\n' "$version" >"${tree}/om"
    chmod 755 "${tree}/om"
    printf '# core\n' >"${tree}/core/main.sh"
    printf '%s\n' "$version" >"${tree}/VERSION"
    printf '%s' "$tree"
}

install_version() {
    om::release::install_tree "$(make_tree "$1")"
}

@test "release: versions are compared number by number" {
    om::release::version_newer 0.7.1 0.7.0
    om::release::version_newer 0.10.0 0.9.9
    om::release::version_newer 1.0.0 0.99.99

    local pair a b
    for pair in "0.7.0 0.7.0" "0.7.0 0.7.1" "0.9.9 0.10.0" "1.0 0.9.0" "newest 0.1.0"; do
        read -r a b <<<"$pair"
        run om::release::version_newer "$a" "$b"
        [ "$status" -eq 1 ]
    done
}

@test "release: a manifest is valid only when every field is" {
    local file="${BATS_TEST_TMPDIR}/release.conf" sum
    local -A manifest=()
    sum="$(printf 'archive' | sha256sum | cut -d' ' -f1)"

    om::release::manifest::write "$file" 1.2.3 "$sum"
    om::release::manifest::read "$file" manifest
    [ "${manifest[version]}" = "1.2.3" ]
    [ "${manifest[archive]}" = "om-1.2.3.tar.gz" ]
    [ "${manifest[sha256]}" = "$sum" ]

    local broken
    for broken in \
        "format=2|version=1.2.3|archive=om-1.2.3.tar.gz|sha256=${sum}" \
        "format=1|version=1.2|archive=om-1.2.tar.gz|sha256=${sum}" \
        "format=1|version=1.2.3|archive=om-1.2.4.tar.gz|sha256=${sum}" \
        "format=1|version=1.2.3|archive=../om-1.2.3.tar.gz|sha256=${sum}" \
        "format=1|version=1.2.3|archive=om-1.2.3.tar.gz|sha256=${sum:0:60}" \
        "format=1|version=1.2.3|archive=om-1.2.3.tar.gz" \
        "this is not a manifest"; do
        printf '%s\n' "${broken//|/$'\n'}" >"$file"
        run om::release::manifest::read "$file" manifest
        [ "$status" -eq 1 ]
    done
}

@test "release: an archive holds the release contents under one directory" {
    local tree archive="${BATS_TEST_TMPDIR}/om-1.0.0.tar.gz"
    tree="$(make_tree 1.0.0)"
    mkdir -p "${tree}/tests" "${tree}/.git" "${tree}/core/.git"
    printf 'x\n' >"${tree}/tests/a.bats"
    printf 'x\n' >"${tree}/core/.git/HEAD"

    om::release::archive::pack "$tree" 1.0.0 "$archive"
    om::release::archive::check "$archive" 1.0.0

    run tar -tzf "$archive"
    [[ "$output" == *"om-1.0.0/om"* ]]
    [[ "$output" == *"om-1.0.0/core/main.sh"* ]]
    [[ "$output" == *"om-1.0.0/VERSION"* ]]
    [[ "$output" != *"tests"* ]]
    [[ "$output" != *".git"* ]]
    [ ! -e "${archive}.list" ]
}

@test "release: the same tree and timestamp give the same archive" {
    local tree first="${BATS_TEST_TMPDIR}/a.tar.gz" second="${BATS_TEST_TMPDIR}/b.tar.gz"
    tree="$(make_tree 1.0.0)"

    om::release::archive::pack "$tree" 1.0.0 "$first" "" 1700000000
    touch "${tree}/om" "${tree}/core"
    chmod 700 "${tree}/core"
    om::release::archive::pack "$tree" 1.0.0 "$second" "" 1700000000

    [ "$(om::fetch::sha256 "$first")" = "$(om::fetch::sha256 "$second")" ]
}

@test "release: an archive with links or members outside its directory is refused" {
    local tree archive="${BATS_TEST_TMPDIR}/om-1.0.0.tar.gz"
    tree="$(make_tree 1.0.0)"
    om::release::archive::pack "$tree" 1.0.0 "$archive"

    # Named for another version.
    run om::release::archive::check "$archive" 1.0.1
    [ "$status" -eq 1 ]

    # A symbolic link among the files.
    ln -s /etc/passwd "${tree}/core/link"
    om::release::archive::pack "$tree" 1.0.0 "$archive"
    run om::release::archive::check "$archive" 1.0.0
    [ "$status" -eq 1 ]
    grep -q "something other than files and directories" "${BATS_TEST_TMPDIR}/om.log"
    rm "${tree}/core/link"

    # A member that climbs out of the directory.
    tar -czPf "$archive" -C "$tree" --transform 's,^,om-1.0.0/../,' VERSION
    [[ "$(tar -tzPf "$archive")" == "om-1.0.0/../VERSION" ]]
    run om::release::archive::check "$archive" 1.0.0
    [ "$status" -eq 1 ]

    # A member next to the directory.
    tar -czf "$archive" -C "$tree" --transform 's,^,elsewhere/,' VERSION
    run om::release::archive::check "$archive" 1.0.0
    [ "$status" -eq 1 ]

    printf 'not an archive\n' >"$archive"
    run om::release::archive::check "$archive" 1.0.0
    [ "$status" -eq 1 ]
}

@test "release: installing a tree creates the layout" {
    install_version 1.0.0

    [ "$(om::release::active_version)" = "1.0.0" ]
    [ "$(readlink "${PREFIX}/current")" = "releases/1.0.0" ]
    [ "$(readlink "${OM_INSTALL_ROOT}/usr/bin/om")" = "../../opt/om/current/om" ]
    [ "$(om::release::bin_state)" = "ours" ]
    [ -d "${OM_INSTALL_ROOT}/etc/om" ]
    [ ! -e "${OM_INSTALL_ROOT}/var/lib/om" ]
    run om::release::previous_version
    [ "$status" -eq 1 ]

    run "${OM_INSTALL_ROOT}/usr/bin/om"
    [ "$output" = "om 1.0.0" ]

    # Nothing is left in the scratch directory.
    [ -z "$(ls -A "$TMPDIR")" ]
}

@test "release: installed files are readable by everyone whatever the umask" {
    (
        umask 077
        install_version 1.0.0
    )
    [ "$(stat -c %a "${PREFIX}/releases")" = "755" ]
    [ "$(stat -c %a "${PREFIX}/releases/1.0.0")" = "755" ]
    [ "$(stat -c %a "${PREFIX}/releases/1.0.0/core")" = "755" ]
    [ "$(stat -c %a "${PREFIX}/releases/1.0.0/om")" = "755" ]
    [ "$(stat -c %a "${PREFIX}/releases/1.0.0/VERSION")" = "644" ]
    [ "$(stat -c %a "${OM_INSTALL_ROOT}/etc/om")" = "755" ]
}

@test "release: a newer release keeps the one before it, and only that one" {
    install_version 1.0.0
    install_version 1.1.0
    [ "$(om::release::active_version)" = "1.1.0" ]
    [ "$(om::release::previous_version)" = "1.0.0" ]

    install_version 1.2.0
    [ "$(om::release::active_version)" = "1.2.0" ]
    [ "$(om::release::previous_version)" = "1.1.0" ]
    [ "$(om::release::installed_versions)" = $'1.1.0\n1.2.0' ]
    [ "$(ls -A "${PREFIX}")" = $'current\nprevious\nreleases' ]
}

@test "release: installing the same version again replaces it in place" {
    local tree
    install_version 1.0.0
    install_version 1.1.0
    printf 'stale\n' >"${PREFIX}/releases/1.1.0/stale"

    tree="$(make_tree 1.1.0)"
    printf 'new\n' >"${tree}/core/new.sh"
    om::release::install_tree "$tree"

    [ -f "${PREFIX}/releases/1.1.0/core/new.sh" ]
    [ ! -e "${PREFIX}/releases/1.1.0/stale" ]
    [ "$(om::release::active_version)" = "1.1.0" ]
    [ "$(om::release::previous_version)" = "1.0.0" ]
    [ "$(ls -A "${PREFIX}/releases")" = $'1.0.0\n1.1.0' ]
}

@test "release: what an interrupted installation left behind is cleaned up" {
    mkdir -p "${PREFIX}/releases/.incoming-1.0.0/junk" "${PREFIX}/releases/.outgoing-1.0.0"
    ln -s releases/0.0.0 "${PREFIX}/.current.new"

    install_version 1.0.0

    [ "$(ls -A "${PREFIX}/releases")" = "1.0.0" ]
    [ ! -e "${PREFIX}/releases/1.0.0/junk" ]
    [ "$(ls -A "${PREFIX}")" = $'current\nreleases' ]
}

@test "release: an installation never replaces a foreign /usr/bin/om" {
    mkdir -p "${OM_INSTALL_ROOT}/usr/bin"
    printf 'someone else\n' >"${OM_INSTALL_ROOT}/usr/bin/om"

    run install_version 1.0.0
    [ "$status" -eq 1 ]
    [ "$(cat "${OM_INSTALL_ROOT}/usr/bin/om")" = "someone else" ]
    [ ! -e "$PREFIX" ]
    grep -q "does not belong to OM; nothing was changed" "${BATS_TEST_TMPDIR}/om.log"

    # The same for a link that points somewhere else.
    rm "${OM_INSTALL_ROOT}/usr/bin/om"
    ln -s /usr/bin/true "${OM_INSTALL_ROOT}/usr/bin/om"
    [ "$(om::release::bin_state)" = "foreign" ]
}

@test "release: a tree that is not the announced release is not activated" {
    local tree
    install_version 1.0.0
    tree="$(make_tree 1.1.0)"
    rm "${tree}/core/main.sh"

    run om::release::install_tree "$tree"
    [ "$status" -eq 1 ]
    [ "$(om::release::active_version)" = "1.0.0" ]
    [ "$(ls -A "${PREFIX}/releases")" = "1.0.0" ]

    printf 'nonsense\n' >"${tree}/VERSION"
    run om::release::install_tree "$tree"
    [ "$status" -eq 1 ]
}

@test "release: rollback swaps the active and the previous release" {
    install_version 1.0.0
    install_version 1.1.0

    om::release::rollback
    [ "$(om::release::active_version)" = "1.0.0" ]
    [ "$(om::release::previous_version)" = "1.1.0" ]
    run "${OM_INSTALL_ROOT}/usr/bin/om"
    [ "$output" = "om 1.0.0" ]

    om::release::rollback
    [ "$(om::release::active_version)" = "1.1.0" ]
    [ "$(om::release::previous_version)" = "1.0.0" ]
}

@test "release: rollback needs a previous release that is complete" {
    run om::release::rollback
    [ "$status" -eq 1 ]

    install_version 1.0.0
    run om::release::rollback
    [ "$status" -eq 1 ]
    grep -q "no previous release" "${BATS_TEST_TMPDIR}/om.log"

    install_version 1.1.0
    rm "${PREFIX}/releases/1.0.0/om"
    run om::release::rollback
    [ "$status" -eq 1 ]
    [ "$(om::release::active_version)" = "1.1.0" ]
}

@test "release: only release directories are ever removed" {
    install_version 1.0.0
    mkdir -p "${PREFIX}/releases/notes" "${OM_INSTALL_ROOT}/srv/1.0.0"

    local path
    for path in "${PREFIX}/releases/notes" "${OM_INSTALL_ROOT}/srv/1.0.0" "${PREFIX}/releases" \
        "$PREFIX" "${PREFIX}/releases/../releases/1.0.0/.." "$OM_INSTALL_ROOT"; do
        run om::release::_discard "$path"
        [ "$status" -eq 1 ]
    done
    [ -d "${PREFIX}/releases/notes" ]
    [ -d "${OM_INSTALL_ROOT}/srv/1.0.0" ]
    [ -x "${PREFIX}/releases/1.0.0/om" ]
}

@test "release: uninstall removes OM and leaves what is not its own" {
    install_version 1.0.0
    install_version 1.1.0
    printf 'log_level=warn\n' >"${OM_INSTALL_ROOT}/etc/om/om.conf"
    printf 'mine\n' >"${PREFIX}/notes.txt"
    mkdir -p "${XDG_CONFIG_HOME}/om"
    printf 'color=never\n' >"${XDG_CONFIG_HOME}/om/om.conf"

    om::release::uninstall

    [ ! -e "${OM_INSTALL_ROOT}/usr/bin/om" ]
    [ ! -L "${OM_INSTALL_ROOT}/usr/bin/om" ]
    [ "$(ls -A "$PREFIX")" = "notes.txt" ]
    [ -f "${OM_INSTALL_ROOT}/etc/om/om.conf" ]
    [ -f "${XDG_CONFIG_HOME}/om/om.conf" ]
    grep -q "${PREFIX} is not empty; left in place" "${BATS_TEST_TMPDIR}/om.log"
}

@test "release: uninstall leaves a foreign /usr/bin/om alone" {
    install_version 1.0.0
    rm "${OM_INSTALL_ROOT}/usr/bin/om"
    printf 'someone else\n' >"${OM_INSTALL_ROOT}/usr/bin/om"

    om::release::uninstall

    [ "$(cat "${OM_INSTALL_ROOT}/usr/bin/om")" = "someone else" ]
    [ ! -e "$PREFIX" ]
}

@test "release: uninstall with purge also removes system configuration and state" {
    install_version 1.0.0
    printf 'log_level=warn\n' >"${OM_INSTALL_ROOT}/etc/om/om.conf"
    mkdir -p "${OM_INSTALL_ROOT}/var/lib/om" "${XDG_CONFIG_HOME}/om"

    om::release::uninstall purge

    [ ! -e "$PREFIX" ]
    [ ! -e "${OM_INSTALL_ROOT}/etc/om" ]
    [ ! -e "${OM_INSTALL_ROOT}/var/lib/om" ]
    [ -d "${OM_INSTALL_ROOT}/etc" ]
    [ -d "${XDG_CONFIG_HOME}/om" ]
}

# --- the command line --------------------------------------------------------

@test "release: om install puts this tree on the system, once" {
    local version
    version="$(cat "${OM_TEST_ROOT}/VERSION")"

    run "$OM" install
    [ "$status" -eq 0 ]
    [[ "$output" == *"OM ${version} is installed. Start it with: om"* ]]
    [[ "$output" != *"sudo"* ]]

    run "${OM_INSTALL_ROOT}/usr/bin/om" --version
    [ "$output" = "om ${version}" ]
    run "${OM_INSTALL_ROOT}/usr/bin/om" list
    [[ "$output" == *"OmInstaller"*"available"* ]]
    [ ! -e "${PREFIX}/releases/${version}/tests" ]
    [ ! -e "${PREFIX}/releases/${version}/scripts" ]
    [ ! -e "${PREFIX}/releases/${version}/.git" ]

    run "${OM_INSTALL_ROOT}/usr/bin/om" install
    [ "$status" -eq 0 ]
    [[ "$output" == "OM ${version} is already installed in ${PREFIX}." ]]
}

@test "release: a dry run shows the commands and changes nothing" {
    run "$OM" install --dry-run
    [ "$status" -eq 0 ]
    [[ "$output" == *"[dry-run] tar --extract"* ]]
    [[ "$output" == *"[dry-run] ln -s -- ../../opt/om/current/om ${OM_INSTALL_ROOT}/usr/bin/om"* ]]
    [ -z "$(ls -A "$OM_INSTALL_ROOT")" ]

    "$OM" install >/dev/null
    run "$OM" uninstall --dry-run --yes
    [ "$status" -eq 0 ]
    [[ "$output" == *"[dry-run] rm -f -- ${OM_INSTALL_ROOT}/usr/bin/om"* ]]
    [[ "$output" != *"OM was uninstalled"* ]]
    [ -x "${OM_INSTALL_ROOT}/usr/bin/om" ]
}

@test "release: without a staging root the layout is changed through sudo, unless root" {
    unset OM_INSTALL_ROOT
    run "$OM" install --dry-run
    [ "$status" -eq 0 ]
    [[ "$output" == *"sudo will ask for your password"* ]]
    [[ "$output" == *"[dry-run] sudo tar --extract"*"--directory /opt/om/releases/.incoming-"* ]]
    [[ "$output" == *"[dry-run] sudo mv -T -- /opt/om/.current.new /opt/om/current"* ]]

    OM_SYS_EUID=0 run "$OM" install --dry-run
    [ "$status" -eq 0 ]
    [[ "$output" == *"[dry-run] tar --extract"* ]]
    [[ "$output" != *"sudo"* ]]
}

@test "release: om uninstall asks first and says what it keeps" {
    "$OM" install >/dev/null

    run "$OM" uninstall <<<'n'
    [ "$status" -eq 0 ]
    [[ "$output" == *"[Uninstall OM]"* ]]
    [[ "$output" == *"Kept: ${OM_INSTALL_ROOT}/etc/om (remove it too with --purge)"* ]]
    [[ "$output" == *"Kept: your own settings and data in ${XDG_CONFIG_HOME}/om"* ]]
    [[ "$output" == *"Nothing was changed."* ]]
    [ -x "${OM_INSTALL_ROOT}/usr/bin/om" ]

    # The installed copy removes itself.
    run "${OM_INSTALL_ROOT}/usr/bin/om" uninstall --purge <<<'y'
    [ "$status" -eq 0 ]
    [[ "$output" == *"OM was uninstalled."* ]]
    [ ! -e "$PREFIX" ]
    [ ! -e "${OM_INSTALL_ROOT}/etc/om" ]

    run "$OM" uninstall --yes
    [ "$status" -eq 0 ]
    [[ "$output" == "OM is not installed in ${PREFIX}." ]]
}

@test "release: update and rollback need an installed OM" {
    run "$OM" update --check
    [ "$status" -eq 3 ]
    [[ "$output" == *"was not installed from a release"* ]]

    run "$OM" rollback --yes
    [ "$status" -eq 3 ]
    [[ "$output" == *"OM is not installed in ${PREFIX}"* ]]

    "$OM" install >/dev/null
    run "${OM_INSTALL_ROOT}/usr/bin/om" rollback --yes
    [ "$status" -eq 1 ]
    [[ "$output" == *"there is no previous release to return to"* ]]
}

@test "release: commands accept only their own options" {
    local arguments
    for arguments in "install --yes" "update --purge" "rollback now" "uninstall --check" "update check"; do
        # shellcheck disable=SC2086 # the words are separate arguments
        run "$OM" $arguments
        [ "$status" -eq 2 ]
        [[ "$output" == *"does not accept"* ]]
    done
    [ -z "$(ls -A "$OM_INSTALL_ROOT")" ]
}

@test "release: a staging root must be an existing directory" {
    OM_INSTALL_ROOT="${BATS_TEST_TMPDIR}/missing" run "$OM" install --dry-run
    [ "$status" -eq 1 ]
    [[ "$output" == *"OM_INSTALL_ROOT is not a directory"* ]]
}
