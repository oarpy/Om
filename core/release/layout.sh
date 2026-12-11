#!/usr/bin/env bash
# core/release/layout.sh — where an installed OM lives, and what is there.
# Requires: Bash >= 4.4, core/lib/shared.sh.
#
# Layout, below an optional staging root:
#   <root>/opt/om/releases/<version>/              one directory per release
#   <root>/opt/om/current  -> releases/<version>   the release `om` runs
#   <root>/opt/om/previous -> releases/<version>   the one before it
#   <root>/usr/bin/om      -> ../../opt/om/current/om
#   <root>/etc/om/         system-wide configuration; never overwritten
#   <root>/var/lib/om/     system state; nothing is stored there yet
#
# The state of an installation is read from this layout: there is no
# install database that could disagree with it.
#
# OM_INSTALL_ROOT is the staging root (packaging, tests): an existing
# directory. With it nothing needs privileges. Without it, the commands that
# change the layout run through sudo, unless OM already runs as root.
#
# Public API:
#   om::release::layout::init          sets the OM_RELEASE_* paths; 1 when
#                                      OM_INSTALL_ROOT is not a directory
#   om::release::run <command...>      om::exec::run, through sudo if needed
#   om::release::needs_sudo
#   om::release::version_dir <version> prints the directory of a release
#   om::release::active_version        prints the version `current` points to
#   om::release::previous_version      prints the version `previous` points to
#   om::release::installed_versions    prints every installed version
#   om::release::runs_installed_copy   this OM is the active installed release
#   om::release::bin_state             prints absent | ours | foreign
#   om::release::workdir_new <var> / workdir_remove <dir>   scratch directory

[[ -n "${__OM_RELEASE_LAYOUT_LOADED:-}" ]] && return 0
__OM_RELEASE_LAYOUT_LOADED=1

# Target of <root>/usr/bin/om. Relative, so a staged tree works wherever it
# is mounted.
readonly OM_RELEASE_BIN_TARGET="../../opt/om/current/om"

OM_RELEASE_PREFIX=""
OM_RELEASE_RELEASES=""
OM_RELEASE_BIN=""
OM_RELEASE_ETC=""
OM_RELEASE_STATE=""

om::release::layout::init() {
    local root="${OM_INSTALL_ROOT:-}"

    if [[ -n "$root" ]]; then
        root="$(cd -- "$root" 2>/dev/null && pwd -P)" || {
            om::log::error "release: OM_INSTALL_ROOT is not a directory: ${OM_INSTALL_ROOT}"
            return 1
        }
        [[ "$root" == "/" ]] && root=""
    fi

    OM_RELEASE_PREFIX="${root}/opt/om"
    OM_RELEASE_RELEASES="${OM_RELEASE_PREFIX}/releases"
    OM_RELEASE_BIN="${root}/usr/bin/om"
    # shellcheck disable=SC2034 # read by core/release/install.sh and commands.sh
    OM_RELEASE_ETC="${root}/etc/om"
    # shellcheck disable=SC2034 # read by core/release/install.sh and commands.sh
    OM_RELEASE_STATE="${root}/var/lib/om"
}

om::release::needs_sudo() {
    [[ -z "${OM_INSTALL_ROOT:-}" ]] && ! om::sys::is_root
}

om::release::run() {
    local -a prefix=()

    om::release::needs_sudo && prefix=(sudo)
    om::exec::run --passthrough -- "${prefix[@]}" "$@"
}

om::release::version_dir() {
    om::validate::semver "${1:-}" || return 1
    printf '%s/%s' "$OM_RELEASE_RELEASES" "$1"
}

# om::release::_link_version <name> — the version a layout link points to.
# Fails unless the link is exactly `releases/<version>` and that release exists.
om::release::_link_version() {
    local link="${OM_RELEASE_PREFIX}/$1" target version

    [[ -L "$link" ]] || return 1
    target="$(readlink -- "$link")" || return 1
    version="${target#releases/}"
    [[ "$target" == "releases/${version}" ]] || return 1
    om::validate::semver "$version" || return 1
    [[ -d "${OM_RELEASE_RELEASES}/${version}" ]] || return 1
    printf '%s' "$version"
}

om::release::active_version() {
    om::release::_link_version current
}

om::release::previous_version() {
    om::release::_link_version previous
}

om::release::installed_versions() {
    local dir name

    for dir in "$OM_RELEASE_RELEASES"/*/; do
        [[ -d "$dir" ]] || continue
        name="$(basename -- "$dir")"
        om::validate::semver "$name" && printf '%s\n' "$name"
    done
    return 0
}

om::release::runs_installed_copy() {
    local active dir

    active="$(om::release::active_version)" || return 1
    # OM_ROOT is a physical path; /opt may be reached through a link.
    dir="$(cd -- "${OM_RELEASE_RELEASES}/${active}" 2>/dev/null && pwd -P)" || return 1
    [[ "${OM_ROOT:-}" == "$dir" ]]
}

om::release::bin_state() {
    if [[ ! -e "$OM_RELEASE_BIN" && ! -L "$OM_RELEASE_BIN" ]]; then
        printf 'absent'
    elif [[ -L "$OM_RELEASE_BIN" && "$(readlink -- "$OM_RELEASE_BIN")" == "$OM_RELEASE_BIN_TARGET" ]]; then
        printf 'ours'
    else
        printf 'foreign'
    fi
}

# om::release::workdir_new <var> — a private scratch directory.
om::release::workdir_new() {
    local -n __wn_dir="$1"

    __wn_dir="$(mktemp -d "${TMPDIR:-/tmp}/om-release.XXXXXXXX")" || {
        om::log::error "release: cannot create a temporary directory"
        return 1
    }
}

# Removes a directory made by workdir_new, and nothing else.
om::release::workdir_remove() {
    local dir="${1:-}"

    [[ -n "$dir" && -d "$dir" && "$dir" == "${TMPDIR:-/tmp}/om-release."* ]] || return 0
    rm -rf --one-file-system -- "$dir"
}
