#!/usr/bin/env bash
# scripts/shell-check.sh — verifies the forks OM ships: the Oms shell
# (modules/oms/shell) and omctl (modules/oms/omctl).
# Requires: Bash >= 4.4, go; optional: qmllint (qt6-declarative), jq.
# Usage: scripts/shell-check.sh
#
# Runs, without starting anything or touching your desktop or configuration:
#   1. go build, go vet and go test of the shell's backend and of omctl
#   2. QML syntax (qmllint), if available
#   3. JSON syntax (jq), if available
# Go fetches the third-party modules on first use and verifies them against
# go.sum. Go runs with a scrubbed environment and a temporary HOME, so no
# test can reach your session bus, your compositor or your settings.

set -Euo pipefail

root="$(cd -- "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")/.." && pwd -P)" || exit 1
shell_dir="${root}/modules/oms/shell"
omctl_dir="${root}/modules/oms/omctl"

command -v go >/dev/null 2>&1 || { printf 'shell-check: go not found (sudo pacman -S go)\n' >&2; exit 1; }

work="$(mktemp -d)" || exit 1
trap 'chmod -R u+w -- "$work" 2>/dev/null; rm -rf -- "$work"' EXIT
mkdir -p "${work}/home/run"

# The module and build caches stay where Go already keeps them.
gopath="$(go env GOPATH)"
gocache="$(go env GOCACHE)"

# Go commands run with a scrubbed environment: no session bus, no Wayland or
# X display, no compositor socket. Upstream has tests that change the real
# desktop (colour scheme, tray name) when they can reach it.
isolated=(env -i PATH="$PATH" LANG=C.UTF-8 HOME="${work}/home"
    XDG_CONFIG_HOME="${work}/home/.config" XDG_DATA_HOME="${work}/home/.local/share"
    XDG_CACHE_HOME="${work}/home/.cache" XDG_STATE_HOME="${work}/home/.local/state"
    XDG_RUNTIME_DIR="${work}/home/run" GOPATH="$gopath" GOCACHE="$gocache")

failed=0
step() {
    local name="$1"
    shift
    if "$@" >"${work}/step.log" 2>&1; then
        printf 'ok    %s\n' "$name"
    else
        printf 'FAIL  %s\n' "$name"
        tail -n 30 "${work}/step.log"
        failed=1
    fi
}

step "oms:   go build ./cmd/oms" "${isolated[@]}" go -C "${shell_dir}/backend" build -trimpath -o "${work}/oms" ./cmd/oms
step "oms:   go vet ./..." "${isolated[@]}" go -C "${shell_dir}/backend" vet ./...
step "oms:   go test ./..." "${isolated[@]}" go -C "${shell_dir}/backend" test ./...
step "omctl: go build ." "${isolated[@]}" go -C "$omctl_dir" build -trimpath -o "${work}/omctl" .
step "omctl: go vet ./..." "${isolated[@]}" go -C "$omctl_dir" vet ./...
step "omctl: go test ./..." "${isolated[@]}" go -C "$omctl_dir" test ./...

qmllint_bin="$(command -v qmllint || true)"
[[ -n "$qmllint_bin" || ! -x /usr/lib/qt6/bin/qmllint ]] || qmllint_bin=/usr/lib/qt6/bin/qmllint
if [[ -n "$qmllint_bin" ]]; then
    # shellcheck disable=SC2329 # invoked through step
    qml_syntax() {
        local file bad=0
        while IFS= read -r -d '' file; do
            if "$qmllint_bin" "$file" 2>&1 | grep -qiE 'syntax error|failed to parse|expected token'; then
                printf 'syntax error: %s\n' "$file"
                bad=1
            fi
        done < <(find "$shell_dir" -name '*.qml' -print0)
        return "$bad"
    }
    step "QML syntax ($(find "$shell_dir" -name '*.qml' | wc -l) files)" qml_syntax
else
    printf 'skip  QML syntax (qmllint not found)\n'
fi

if command -v jq >/dev/null 2>&1; then
    # shellcheck disable=SC2329 # invoked through step
    json_syntax() {
        local file bad=0
        while IFS= read -r -d '' file; do
            jq empty "$file" || { printf 'invalid JSON: %s\n' "$file"; bad=1; }
        done < <(find "$shell_dir" -name '*.json' -print0)
        return "$bad"
    }
    step "JSON syntax" json_syntax
else
    printf 'skip  JSON syntax (jq not found)\n'
fi

exit "$failed"
