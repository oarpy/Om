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
#   om::fs::managed_block <file> <id> <content> <backup_root>
#       keeps one block of text, between "# BEGIN <id>" and "# END <id>"
#       lines, in a file that may hold other things (a profile, a config).
#       Inserts it at the end or replaces the previous one; nothing outside
#       the block is touched. Prints "unchanged", "created" or "updated"; an
#       existing file is saved as <backup_root><file> before it changes.
#   om::fs::remove_block <file> <id> <backup_root>
#       removes that block and nothing else; prints "removed" or "unchanged"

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

om::fs::managed_block() {
    local file="$1" id="$2" content="$3" backup_root="$4"
    local begin="# BEGIN ${id}" end="# END ${id}"
    local original="" kept="" line skipping=0 updated mode result="created"

    if [[ "$file" != /* || "$backup_root" != /* ]]; then
        om::log::error "fs: the file and the backup root must be absolute paths"
        return 2
    fi
    if [[ ! "$id" =~ ^[A-Za-z0-9][A-Za-z0-9\ ._-]*$ ]]; then
        om::log::error "fs: invalid block id '${id}'"
        return 2
    fi
    if [[ "$content" == *"$end"* || "$content" == *"$begin"* ]]; then
        om::log::error "fs: the block content must not contain its own markers"
        return 2
    fi

    if [[ -e "$file" ]]; then
        if [[ ! -f "$file" || ! -r "$file" ]]; then
            om::log::error "fs: cannot read ${file}"
            return 1
        fi
        original="$(cat -- "$file"; printf x)" || return 1
        original="${original%x}"
        result="updated"
    fi

    while IFS= read -r line || [[ -n "$line" ]]; do
        if (( skipping )); then
            [[ "$line" == "$end" ]] && skipping=0
            continue
        fi
        if [[ "$line" == "$begin" ]]; then
            skipping=1
            continue
        fi
        kept+="${line}"$'\n'
    done < <(printf '%s' "$original")
    # A file that did not exist, or was empty, must not start with a blank line.
    [[ -z "$original" ]] && kept=""
    # Separate the block from what came before it.
    if [[ -n "$kept" && "$kept" != *$'\n\n' ]]; then
        kept+=$'\n'
    fi

    updated="${kept}${begin}"$'\n'"${content%$'\n'}"$'\n'"${end}"$'\n'
    if [[ "$updated" == "$original" ]]; then
        printf 'unchanged'
        return 0
    fi

    if [[ -e "$file" ]]; then
        om::exec::run -- install -D -m 0600 "$file" "${backup_root}${file}" >&2 || return 1
        mode="$(stat -c %a -- "$file")" || return 1
    else
        mode="0644"
    fi
    om::exec::run --stdin-var updated -- install -D -m "$mode" /dev/stdin "$file" >&2 || return 1
    printf '%s' "$result"
}

om::fs::remove_block() {
    local file="$1" id="$2" backup_root="$3"
    local begin="# BEGIN ${id}" end="# END ${id}"
    local original="" kept="" line skipping=0 found=0 mode

    if [[ "$file" != /* || "$backup_root" != /* ]]; then
        om::log::error "fs: the file and the backup root must be absolute paths"
        return 2
    fi
    if [[ ! "$id" =~ ^[A-Za-z0-9][A-Za-z0-9\ ._-]*$ ]]; then
        om::log::error "fs: invalid block id '${id}'"
        return 2
    fi
    if [[ ! -f "$file" ]]; then
        printf 'unchanged'
        return 0
    fi
    original="$(cat -- "$file"; printf x)" || return 1
    original="${original%x}"

    while IFS= read -r line || [[ -n "$line" ]]; do
        if (( skipping )); then
            [[ "$line" == "$end" ]] && skipping=0
            continue
        fi
        if [[ "$line" == "$begin" ]]; then
            skipping=1
            found=1
            continue
        fi
        kept+="${line}"$'\n'
    done < <(printf '%s' "$original")
    if (( ! found )); then
        printf 'unchanged'
        return 0
    fi
    # The blank line that separated the block from what came before goes too.
    while [[ "$kept" == *$'\n\n' ]]; do
        kept="${kept%$'\n'}"
    done

    om::exec::run -- install -D -m 0600 "$file" "${backup_root}${file}" >&2 || return 1
    mode="$(stat -c %a -- "$file")" || return 1
    om::exec::run --stdin-var kept -- install -D -m "$mode" /dev/stdin "$file" >&2 || return 1
    printf 'removed'
}
