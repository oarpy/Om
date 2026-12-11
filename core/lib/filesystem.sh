#!/usr/bin/env bash
# core/lib/filesystem.sh — safe file deployment shared by Core and modules.
# Requires: Bash >= 4.4, core/lib/logging.sh, core/lib/exec.sh.
#
# Writes go through om::exec::run (dry-run aware, logged, no shell). A file
# that would be overwritten is first copied to a backup directory; deploying
# an identical file does nothing, so every operation can be repeated.
#
# Public API:
#   om::fs::same <a> <b>                       same contents
#   om::fs::deploy <source> <dest> <backup_root> [mode]
#       prints "unchanged", "created" or "updated"; when updating, the old
#       file is saved as <backup_root><dest>
#   om::fs::restore <dest> <backup_root>       put a backed-up file back

[[ -n "${__OM_LIB_FILESYSTEM_LOADED:-}" ]] && return 0
__OM_LIB_FILESYSTEM_LOADED=1

om::fs::same() {
    [[ -f "$1" && -f "$2" ]] && cmp -s -- "$1" "$2"
}

om::fs::deploy() {
    local source="$1" dest="$2" backup_root="$3" mode="${4:-0644}"

    if [[ ! -f "$source" ]]; then
        om::log::error "fs: source file not found: ${source}"
        return 1
    fi
    if [[ "$dest" != /* || "$backup_root" != /* ]]; then
        om::log::error "fs: destination and backup root must be absolute paths"
        return 2
    fi

    if om::fs::same "$source" "$dest"; then
        printf 'unchanged'
        return 0
    fi

    if [[ -e "$dest" ]]; then
        om::exec::run -- install -D -m 0600 "$dest" "${backup_root}${dest}" >&2 || return 1
        om::exec::run -- install -D -m "$mode" "$source" "$dest" >&2 || return 1
        printf 'updated'
    else
        om::exec::run -- install -D -m "$mode" "$source" "$dest" >&2 || return 1
        printf 'created'
    fi
}

om::fs::restore() {
    local dest="$1" backup_root="$2"

    if [[ ! -f "${backup_root}${dest}" ]]; then
        om::log::error "fs: no backup of ${dest} in ${backup_root}"
        return 1
    fi
    om::exec::run -- install -D -m 0644 "${backup_root}${dest}" "$dest"
}
