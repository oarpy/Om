#!/usr/bin/env bash
# scripts/test.sh — runs the bats test suites.
# Requires: Bash >= 4.4, bats-core >= 1.5.
# Usage: scripts/test.sh [suite-or-file...]   (default: every suite in tests/)

set -Euo pipefail

root="$(cd -- "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")/.." && pwd -P)" || exit 1
cd -- "$root" || exit 1

if ! command -v bats >/dev/null 2>&1; then
    printf 'bats: not installed (sudo pacman -S bats)\n' >&2
    exit 1
fi

if (( $# == 0 )); then
    set -- tests/core tests/omi tests/oms tests/integration
fi

exec bats --recursive "$@"
