#!/usr/bin/env bash
# core/release/install.sh — installs, activates and removes releases.
# Requires: Bash >= 4.4, core/lib/shared.sh, core/release/layout.sh,
#           core/release/manifest.sh, core/release/archive.sh.
#
# Every change to the layout goes through om::release::run, so it is logged,
# honours dry-run and uses sudo only when needed. A release is unpacked next
# to the others and becomes active by renaming one symbolic link, so `om`
# always resolves to a complete release, and the release it replaced stays
# installed for om::release::rollback.
#
# Nothing here removes a path it cannot recognize as its own: release
# directories are removed one by one, by name, and the directories that
# hold them only when they are empty.
#
# Public API:
#   om::release::install_archive <archive> <version>   unpack, activate, prune
#   om::release::install_tree <tree>                   the same, from a tree
#   om::release::rollback                              swap current/previous
#   om::release::uninstall [purge]                     purge: also /etc/om and
#                                                      /var/lib/om

[[ -n "${__OM_RELEASE_INSTALL_LOADED:-}" ]] && return 0
__OM_RELEASE_INSTALL_LOADED=1

# A release directory, or what an interrupted installation left of one.
om::release::_is_release_path() {
    local path="$1" name version

    [[ "$(dirname -- "$path")" == "$OM_RELEASE_RELEASES" ]] || return 1
    name="$(basename -- "$path")"
    version="${name#.incoming-}"
    version="${version#.outgoing-}"
    om::validate::semver "$version"
}

# Removes a release directory. Refuses anything else.
om::release::_discard() {
    local path="$1"

    if ! om::release::_is_release_path "$path"; then
        om::log::error "release: refusing to remove ${path}"
        return 1
    fi
    [[ -e "$path" || -L "$path" ]] || return 0
    om::release::run rm -rf --one-file-system -- "$path"
}

om::release::_ensure_dir() {
    [[ -d "$1" ]] && return 0
    om::release::run install -d -m 755 -- "$1"
}

# om::release::_point <current|previous> <version> — atomically.
om::release::_point() {
    local name="$1" version="$2"
    local link="${OM_RELEASE_PREFIX}/${name}" staged="${OM_RELEASE_PREFIX}/.${name}.new"

    om::release::run ln -sfn -- "releases/${version}" "$staged" || return 1
    om::release::run mv -T -- "$staged" "$link"
}

om::release::_link_bin() {
    case "$(om::release::bin_state)" in
        ours) return 0 ;;
        absent)
            om::release::_ensure_dir "$(dirname -- "$OM_RELEASE_BIN")" || return 1
            om::release::run ln -s -- "$OM_RELEASE_BIN_TARGET" "$OM_RELEASE_BIN"
            ;;
        *) return 1 ;;
    esac
}

# om::release::_prune <keep...> — removes every other installed release.
om::release::_prune() {
    local version keep kept

    while IFS= read -r version; do
        kept=0
        for keep in "$@"; do
            [[ "$version" == "$keep" ]] && kept=1
        done
        (( kept )) && continue
        om::release::_discard "${OM_RELEASE_RELEASES}/${version}" || return 1
    done < <(om::release::installed_versions)
    return 0
}

om::release::install_archive() {
    local archive="$1" version="$2"
    local target incoming outgoing active previous

    om::validate::semver "$version" || return 2
    om::release::archive::check "$archive" "$version" || return 1
    if [[ "$(om::release::bin_state)" == "foreign" ]]; then
        om::log::error "release: ${OM_RELEASE_BIN} exists and does not belong to OM; nothing was changed"
        return 1
    fi

    target="${OM_RELEASE_RELEASES}/${version}"
    incoming="${OM_RELEASE_RELEASES}/.incoming-${version}"
    outgoing="${OM_RELEASE_RELEASES}/.outgoing-${version}"
    active="$(om::release::active_version)" || active=""
    # The release to keep for rollback once this one is active.
    if [[ -n "$active" && "$active" != "$version" ]]; then
        previous="$active"
    else
        previous="$(om::release::previous_version)" || previous=""
    fi

    om::release::_ensure_dir "$OM_RELEASE_PREFIX" || return 1
    om::release::_ensure_dir "$OM_RELEASE_RELEASES" || return 1
    om::release::_ensure_dir "$OM_RELEASE_ETC" || return 1

    om::release::_discard "$incoming" || return 1
    om::release::_discard "$outgoing" || return 1
    om::release::run install -d -m 755 -- "$incoming" || return 1
    if ! om::release::archive::unpack "$archive" "$incoming"; then
        om::release::_discard "$incoming"
        return 1
    fi
    if ! om::exec::is_dry_run && ! om::release::archive::check_tree "$incoming" "$version"; then
        om::log::error "release: the archive does not hold OM ${version}"
        om::release::_discard "$incoming"
        return 1
    fi

    if [[ -e "$target" ]]; then
        om::release::run mv -T -- "$target" "$outgoing" || return 1
    fi
    if ! om::release::run mv -T -- "$incoming" "$target"; then
        [[ -e "$outgoing" ]] && om::release::run mv -T -- "$outgoing" "$target"
        return 1
    fi
    om::release::_discard "$outgoing" || return 1

    if [[ -n "$previous" ]]; then
        om::release::_point previous "$previous" || return 1
    fi
    om::release::_point current "$version" || return 1
    om::release::_link_bin || return 1
    om::release::_prune "$version" "$previous"
}

om::release::install_tree() {
    local tree="$1" version="" work="" rc

    [[ -r "${tree}/VERSION" ]] && IFS= read -r version <"${tree}/VERSION"
    if ! om::validate::semver "$version"; then
        om::log::error "release: ${tree} has no valid VERSION file"
        return 1
    fi

    om::release::workdir_new work || return 1
    om::release::archive::pack "$tree" "$version" "${work}/$(om::release::archive_name "$version")" \
        && om::release::install_archive "${work}/$(om::release::archive_name "$version")" "$version"
    rc=$?
    om::release::workdir_remove "$work"
    return "$rc"
}

om::release::rollback() {
    local active previous

    active="$(om::release::active_version)" || {
        om::log::error "release: OM is not installed in ${OM_RELEASE_PREFIX}"
        return 1
    }
    previous="$(om::release::previous_version)" || {
        om::log::error "release: there is no previous release to return to"
        return 1
    }
    if ! om::release::archive::check_tree "${OM_RELEASE_RELEASES}/${previous}" "$previous"; then
        om::log::error "release: the previous release (${previous}) is incomplete"
        return 1
    fi
    om::release::_point current "$previous" || return 1
    om::release::_point previous "$active"
}

# Removes a directory if nothing is left in it; otherwise leaves it alone.
om::release::_remove_if_empty() {
    local dir="$1"

    [[ -d "$dir" ]] || return 0
    if ! om::exec::is_dry_run && [[ -n "$(ls -A -- "$dir" 2>/dev/null)" ]]; then
        om::log::warn "release: ${dir} is not empty; left in place"
        return 0
    fi
    om::release::run rmdir -- "$dir"
}

om::release::uninstall() {
    local purge="${1:-}" name path

    if [[ "$(om::release::bin_state)" == "ours" ]]; then
        om::release::run rm -f -- "$OM_RELEASE_BIN" || return 1
    fi
    for name in current previous .current.new .previous.new; do
        path="${OM_RELEASE_PREFIX}/${name}"
        [[ -L "$path" ]] || continue
        om::release::run rm -f -- "$path" || return 1
    done
    for path in "$OM_RELEASE_RELEASES"/* "$OM_RELEASE_RELEASES"/.incoming-* "$OM_RELEASE_RELEASES"/.outgoing-*; do
        om::release::_is_release_path "$path" || continue
        om::release::_discard "$path" || return 1
    done
    om::release::_remove_if_empty "$OM_RELEASE_RELEASES" || return 1
    om::release::_remove_if_empty "$OM_RELEASE_PREFIX" || return 1

    [[ "$purge" == "purge" ]] || return 0
    for path in "$OM_RELEASE_ETC" "$OM_RELEASE_STATE"; do
        [[ "$path" == */etc/om || "$path" == */var/lib/om ]] || return 1
        [[ -d "$path" ]] || continue
        om::release::run rm -rf --one-file-system -- "$path" || return 1
    done
}
