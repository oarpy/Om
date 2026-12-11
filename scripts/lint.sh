#!/usr/bin/env bash
# scripts/lint.sh — syntax check (bash -n) and ShellCheck for every shell source.
# Requires: Bash >= 4.4, shellcheck (set OM_LINT_SKIP_SHELLCHECK=1 to skip it).
# Usage: scripts/lint.sh

set -Euo pipefail

root="$(cd -- "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")/.." && pwd -P)" || exit 1
cd -- "$root" || exit 1

mapfile -t files < <(
    printf '%s\n' om
    # modules/oms/shell is a fork of third-party code with its own conventions.
    find bootstrap core modules scripts tests -type f \( -name '*.sh' -o -name '*.bash' -o -name '*.bats' \) \
        -not -path 'modules/oms/shell/*' | sort
)

failed=0
checked=0
for file in "${files[@]}"; do
    # .bats files use bats syntax (@test); bats and shellcheck validate them.
    [[ "$file" == *.bats ]] && continue
    checked=$(( checked + 1 ))
    if ! bash -n -- "$file"; then
        printf 'syntax error: %s\n' "$file" >&2
        failed=1
    fi
done
printf 'bash -n: %d files checked\n' "$checked"

if ! command -v shellcheck >/dev/null 2>&1; then
    if [[ "${OM_LINT_SKIP_SHELLCHECK:-0}" == "1" ]]; then
        printf 'shellcheck: skipped (not installed)\n'
        exit "$failed"
    fi
    printf 'shellcheck: not installed (sudo pacman -S shellcheck)\n' >&2
    exit 1
fi

if shellcheck -x -- "${files[@]}"; then
    printf 'shellcheck: no issues\n'
else
    failed=1
fi

exit "$failed"
