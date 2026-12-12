#!/usr/bin/env bash
# scripts/check-packages.sh — checks that every package OMI and OMS install
# exists in the official Arch repositories (core, extra, multilib).
# Packages listed only by distributions with their own repositories
# (distro.conf: pacstrap_keyring=host, e.g. CachyOS) cannot be checked here
# and are reported as UNCHECKED without failing.
# Requires: Bash >= 4.4, pacman with synced databases (read-only queries);
#           curl and jq for --online.
# Usage: scripts/check-packages.sh [--online]
#   --online   for packages the local databases do not know (stale sync, or
#              a mirror that lags behind), ask archlinux.org's package search.
#              Only the package name is sent.
#
# Sources: modules/omi/distros/*/packages/*.list, the values of
# modules/omi/distros/*/packages/extras.conf,
# modules/omi/environments/*/packages.list and
# modules/oms/*/*/packages/*.list (environments, package sets, appearance, the
# setup catalog in apps/). The packages/aur.list files are AUR packages: they
# are not looked up in the official repositories; with --online each one is
# checked against the AUR (aur.archlinux.org/rpc), otherwise it is UNCHECKED.

set -Euo pipefail

online=0
case "${1:-}" in
    "") ;;
    --online) online=1 ;;
    *)
        printf 'Usage: %s [--online]\n' "$(basename -- "$0")" >&2
        exit 2
        ;;
esac

root="$(cd -- "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")/.." && pwd -P)" || exit 1
omi="${root}/modules/omi"

if ! command -v pacman >/dev/null 2>&1; then
    printf 'check-packages: pacman not found; run this on an Arch-based system\n' >&2
    exit 2
fi

declare -A seen=() official_required=() aur_seen=()
packages=()
aur_packages=()

# add <name> <official:0|1>
add() {
    local name="$1" official="$2"
    [[ -n "$name" ]] || return 0
    if [[ -z "${seen[$name]:-}" ]]; then
        seen["$name"]=1
        packages+=("$name")
        official_required["$name"]=0
    fi
    (( official )) && official_required["$name"]=1
    return 0
}

# Whether the packages of a list must come from the official repositories.
official_for() {
    local file="$1" distro_dir
    case "$file" in
        "${omi}"/distros/*)
            distro_dir="${file%/packages/*}"
            if grep -qx 'pacstrap_keyring=host' "${distro_dir}/distro.conf" 2>/dev/null; then
                printf '0'
                return
            fi
            ;;
    esac
    printf '1'
}

for list in "${omi}"/distros/*/packages/*.list "${omi}"/environments/*/packages.list \
    "${root}"/modules/oms/*/*/packages/*.list; do
    [[ -f "$list" ]] || continue
    official="$(official_for "$list")"
    list_name="$(basename -- "$list")"
    while IFS= read -r line || [[ -n "$line" ]]; do
        line="${line%%#*}"
        line="${line//[[:space:]]/}"
        [[ -n "$line" ]] || continue
        if [[ "$list_name" == "aur.list" ]]; then
            if [[ -z "${aur_seen[$line]:-}" ]]; then
                aur_seen["$line"]=1
                aur_packages+=("$line")
            fi
        else
            add "$line" "$official"
        fi
    done <"$list"
done

for extras in "${omi}"/distros/*/packages/extras.conf; do
    [[ -f "$extras" ]] || continue
    official="$(official_for "$extras")"
    while IFS='=' read -r key value || [[ -n "$key" ]]; do
        [[ -z "$key" || "$key" == \#* ]] && continue
        IFS=',' read -r -a names <<<"$value"
        for name in "${names[@]}"; do
            add "${name//[[:space:]]/}" "$official"
        done
    done <"$extras"
done

# Prints the official repository of a package according to archlinux.org.
online_repo() {
    curl -fsS --max-time 15 --get --data-urlencode "name=$1" \
        'https://archlinux.org/packages/search/json/' 2>/dev/null \
        | jq -r '[.results[] | select(.repo == "core" or .repo == "extra" or .repo == "multilib")][0].repo // empty' 2>/dev/null
}

# 0 when the AUR has a package with that name.
aur_has() {
    curl -fsS --max-time 20 --get --data-urlencode 'arg[]='"$1" \
        'https://aur.archlinux.org/rpc/v5/info' 2>/dev/null \
        | jq -e '.resultcount > 0' >/dev/null 2>&1
}

if (( online )) && ! { command -v curl >/dev/null 2>&1 && command -v jq >/dev/null 2>&1; }; then
    printf 'check-packages: --online needs curl and jq\n' >&2
    exit 2
fi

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
    if [[ -z "$official" && "$online" == "1" && "${official_required[$name]}" == "1" ]]; then
        official="$(online_repo "$name")"
        [[ -z "$official" ]] || official+=" (archlinux.org; not in the local databases)"
    fi
    if [[ -n "$official" ]]; then
        printf 'ok       %-24s %s\n' "$name" "$official"
    elif [[ "${official_required[$name]}" == "0" ]]; then
        printf 'UNCHECKED %-23s distribution repository (%s)\n' "$name" "${repos[*]:-not configured here}"
    elif (( ${#repos[@]} == 0 )); then
        printf 'MISSING  %s\n' "$name"
        failed=1
    else
        printf 'NOT OFFICIAL  %-19s %s\n' "$name" "${repos[*]}"
        failed=1
    fi
done

for name in "${aur_packages[@]}"; do
    if (( ! online )); then
        printf 'UNCHECKED %-23s AUR (use --online)\n' "$name"
    elif aur_has "$name"; then
        printf 'ok       %-24s AUR\n' "$name"
    else
        printf 'MISSING  %-24s not in the AUR\n' "$name"
        failed=1
    fi
done

printf '%d packages checked, %d from the AUR\n' "${#packages[@]}" "${#aur_packages[@]}"
exit "$failed"
