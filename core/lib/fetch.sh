#!/usr/bin/env bash
# core/lib/fetch.sh — verified retrieval of remote content.
# Requires: Bash >= 4.4, core/lib/logging.sh, core/lib/exec.sh; curl,
#           sha256sum and git at run time.
#
# OM never runs or installs remote content it cannot verify. Everything
# fetched through this file is pinned by the caller:
#   - a file by its SHA-256
#   - a git repository by a full 40-character commit id
# Only https URLs are accepted, redirects included. Nothing fetched here is
# executed by this file.
#
# Public API:
#   om::fetch::valid_url <url> / valid_sha256 <hash> / valid_commit <id>
#   om::fetch::sha256 <file>                      prints the file's SHA-256
#   om::fetch::download <url> <sha256> <dest>     dest is removed on mismatch
#   om::fetch::git_head <dir>                     prints HEAD, if a repository
#   om::fetch::git_checkout <url> <commit> <dir>  clone or fetch, then detach
#                                                 at the pinned commit

[[ -n "${__OM_LIB_FETCH_LOADED:-}" ]] && return 0
__OM_LIB_FETCH_LOADED=1

om::fetch::valid_url() {
    [[ "${1:-}" =~ ^https://[A-Za-z0-9.-]+(:[0-9]+)?(/[A-Za-z0-9._~%+@:,=/-]*)?$ ]]
}

om::fetch::valid_sha256() {
    [[ "${1:-}" =~ ^[0-9a-f]{64}$ ]]
}

om::fetch::valid_commit() {
    [[ "${1:-}" =~ ^[0-9a-f]{40}$ ]]
}

om::fetch::sha256() {
    local sum _rest
    read -r sum _rest < <(sha256sum -- "$1" 2>/dev/null) || return 1
    [[ -n "$sum" ]] || return 1
    printf '%s' "$sum"
}

om::fetch::download() {
    local url="$1" expected="$2" dest="$3" actual

    if ! om::fetch::valid_url "$url"; then
        om::log::error "fetch: refusing URL (only plain https URLs are accepted): ${url}"
        return 2
    fi
    if ! om::fetch::valid_sha256 "$expected"; then
        om::log::error "fetch: refusing to download without a valid SHA-256: ${url}"
        return 2
    fi

    om::exec::run -- curl --fail --location --silent --show-error \
        --proto '=https' --proto-redir '=https' --tlsv1.2 \
        --output "$dest" "$url" || {
        rm -f -- "$dest"
        return 1
    }
    om::exec::is_dry_run && return 0

    actual="$(om::fetch::sha256 "$dest")" || actual=""
    if [[ "$actual" != "$expected" ]]; then
        om::log::error "fetch: checksum mismatch for ${url}: expected ${expected}, got ${actual:-nothing}"
        rm -f -- "$dest"
        return 1
    fi
    om::log::info "fetch: verified ${url} (sha256 ${expected})"
}

om::fetch::git_head() {
    [[ -d "$1/.git" ]] || return 1
    git -C "$1" rev-parse --verify --quiet HEAD 2>/dev/null
}

om::fetch::git_checkout() {
    local url="$1" commit="$2" dir="$3" origin head

    if ! om::fetch::valid_url "$url" || ! om::fetch::valid_commit "$commit"; then
        om::log::error "fetch: git sources need an https URL and a full commit id"
        return 2
    fi

    if [[ -e "$dir" ]]; then
        # The configured URL, before any url.<base>.insteadOf rewriting.
        origin="$(git -C "$dir" config --get remote.origin.url 2>/dev/null)" || origin=""
        if [[ "$origin" != "$url" ]]; then
            om::log::error "fetch: ${dir} exists and is not a checkout of ${url}"
            return 1
        fi
        if [[ "$(om::fetch::git_head "$dir")" != "$commit" ]]; then
            om::exec::run -- git -C "$dir" fetch --quiet origin || return 1
        fi
    else
        om::exec::run -- git clone --quiet --no-checkout "$url" "$dir" || return 1
    fi
    om::exec::run -- git -C "$dir" checkout --quiet --detach "$commit" || return 1
    om::exec::is_dry_run && return 0

    head="$(om::fetch::git_head "$dir")" || head=""
    if [[ "$head" != "$commit" ]]; then
        om::log::error "fetch: ${dir} is at ${head:-nothing}, expected ${commit}"
        return 1
    fi
    om::log::info "fetch: ${dir} is at the pinned commit ${commit}"
}
