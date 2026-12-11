#!/usr/bin/env bash
# core/release/archive.sh — the archive of a release.
# Requires: Bash >= 4.4, core/lib/shared.sh, core/release/layout.sh,
#           core/release/manifest.sh; GNU tar and gzip.
#
# An archive is om-<version>.tar.gz and holds one directory, om-<version>/,
# with the paths listed in core/release/contents.list. It contains only
# regular files and directories: an archive with anything else (links,
# devices) or with a member outside that directory is refused before it is
# unpacked, even though its checksum was already verified.
#
# Public API:
#   om::release::archive::contents <tree> <array_var>
#       the paths of contents.list that exist in <tree>
#   om::release::archive::pack <tree> <version> <out> [list] [epoch]
#       <list>: NUL-separated paths relative to <tree> (default: contents)
#       <epoch>: timestamp given to every member, for reproducible archives
#   om::release::archive::check <archive> <version>
#   om::release::archive::unpack <archive> <dir>       into an empty <dir>
#   om::release::archive::check_tree <dir> <version>   <dir> is that release

[[ -n "${__OM_RELEASE_ARCHIVE_LOADED:-}" ]] && return 0
__OM_RELEASE_ARCHIVE_LOADED=1

om::release::archive::contents() {
    local tree="$1"
    local -n __ac_paths="$2"
    local list="${OM_ROOT}/core/release/contents.list" line

    __ac_paths=()
    [[ -r "$list" ]] || {
        om::log::error "release: missing ${list}"
        return 1
    }
    while IFS= read -r line || [[ -n "$line" ]]; do
        line="$(om::kv::trim "$line")"
        [[ -z "$line" || "$line" == \#* ]] && continue
        if ! om::validate::tree_path "$line" || [[ "$line" == */* ]]; then
            om::log::error "release: invalid entry in contents.list: ${line}"
            return 1
        fi
        [[ -e "${tree}/${line}" ]] && __ac_paths+=("$line")
    done <"$list"
    return 0
}

om::release::archive::pack() {
    local tree="$1" version="$2" out="$3" list="${4:-}" epoch="${5:-}"
    local own_list="" rc
    local -a paths=() mtime=()

    om::validate::semver "$version" || return 2
    if [[ -z "$list" ]]; then
        om::release::archive::contents "$tree" paths || return 1
        own_list="${out}.list"
        list="$own_list"
        printf '%s\0' "${paths[@]}" >"$list" || return 1
    fi
    if [[ -n "$epoch" ]]; then
        om::validate::positive_int "$epoch" || return 2
        mtime=(--mtime "@${epoch}")
    fi

    # Normalized owner, permissions and order: the same tree always gives the
    # same archive, whoever builds it.
    tar --create --file - --exclude-vcs --sort=name --hard-dereference \
        --owner=0 --group=0 --numeric-owner --mode='u+rwX,go+rX,go-w' \
        --transform "s,^,om-${version}/," "${mtime[@]}" \
        --directory "$tree" --null --files-from "$list" | gzip -n >"$out"
    rc=$?

    [[ -n "$own_list" ]] && rm -f -- "$own_list"
    if (( rc != 0 )); then
        om::log::error "release: could not create ${out}"
        rm -f -- "$out"
        return 1
    fi
}

om::release::archive::check() {
    local archive="$1" version="$2"
    local top names types name

    om::validate::semver "$version" || return 2
    top="om-${version}"
    names="$(tar --list --gzip --file "$archive" 2>/dev/null)" || {
        om::log::error "release: not a readable archive: ${archive}"
        return 1
    }
    [[ -n "$names" ]] || {
        om::log::error "release: empty archive: ${archive}"
        return 1
    }
    while IFS= read -r name; do
        if [[ "$name" != "$top" && "$name" != "${top}/"* ]] || [[ "/${name}/" == *"/../"* ]]; then
            om::log::error "release: archive member outside ${top}/: ${name}"
            return 1
        fi
    done <<<"$names"

    types="$(tar --list --verbose --gzip --file "$archive" 2>/dev/null | cut -c1 | sort -u | tr -d '\n')" || return 1
    if [[ ! "$types" =~ ^[d-]+$ ]]; then
        om::log::error "release: the archive holds something other than files and directories"
        return 1
    fi
}

om::release::archive::unpack() {
    local archive="$1" dir="$2"

    om::release::run tar --extract --gzip --file "$archive" --directory "$dir" \
        --strip-components=1 --no-same-owner --no-same-permissions || return 1
    # Whatever umask the extraction ran under: readable by everyone,
    # writable by the owner, executable where the archive says so.
    om::release::run chmod -R u=rwX,go=rX -- "$dir"
}

om::release::archive::check_tree() {
    local dir="$1" version="$2" found=""

    [[ -f "${dir}/om" && -x "${dir}/om" && -f "${dir}/core/main.sh" && -r "${dir}/VERSION" ]] || return 1
    IFS= read -r found <"${dir}/VERSION" || true
    [[ "$found" == "$version" ]]
}
