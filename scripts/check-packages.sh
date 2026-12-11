#!/usr/bin/env bash
# scripts/check-packages.sh — checks that every package OMI installs exists
# in the official Arch repositories (core, extra, multilib).
# Requires: Bash >= 4.4, pacman with synced databases (read-only queries).
# Usage: scripts/check-packages.sh
#
# Sources: modules/omi/distros/*/packages/*.list, the values of
# modules/omi/distros/*/packages/extras.conf and
# modules/omi/environments/*/packages.list.

set -Euo pipefail

root="$(cd -- "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")/.." && pwd -P)" || exit 1
omi="${root}/modules/omi"

if ! command -v pacman >/dev/null 2>&1; then
    printf 'check-packages: pacman not found; run this on an Arch-based system\n' >&2
    exit 2
fi

declare -A seen=()
packages=()

add() {
    local name="$1"
    [[ -n "$name" && -z "${seen[$name]:-}" ]] || return 0
    seen["$name"]=1
    packages+=("$name")
}

for list in "${omi}"/distros/*/packages/*.list "${omi}"/environments/*/packages.list; do
    [[ -f "$list" ]] || continue
    while IFS= read -r line || [[ -n "$line" ]]; do
        line="${line%%#*}"
        line="${line//[[:space:]]/}"
        add "$line"
    done <"$list"
done

for extras in "${omi}"/distros/*/packages/extras.conf; do
    [[ -f "$extras" ]] || continue
    while IFS='=' read -r key value || [[ -n "$key" ]]; do
        [[ -z "$key" || "$key" == \#* ]] && continue
        IFS=',' read -r -a names <<<"$value"
        for name in "${names[@]}"; do
            add "${name//[[:space:]]/}"
        done
    done <"$extras"
done

failed=0
for name in "${packages[@]}"; do
    # A package may be offered by several repositories (e.g. a local repo
    # listed before extra); it passes if any of them is official.
    mapfile -t repos < <(pacman -Si -- "$name" 2>/dev/null | sed -n 's/^Repository *: //p')
    official=""
    for repo in "${repos[@]}"; do
        case "$repo" in
            core | extra | multilib) official="$repo" ;;
        esac
    done
    if [[ -n "$official" ]]; then
        printf 'ok       %-24s %s\n' "$name" "$official"
    elif (( ${#repos[@]} == 0 )); then
        printf 'MISSING  %s\n' "$name"
        failed=1
    else
        printf 'NOT OFFICIAL  %-19s %s\n' "$name" "${repos[*]}"
        failed=1
    fi
done

printf '%d packages checked\n' "${#packages[@]}"
exit "$failed"
