#!/usr/bin/env bash
# modules/oms/components/sources.sh — pinned, verified sources of a component.
# Requires: Bash >= 4.4, OM shared layer (om::fetch, om::exec, om::kv),
#           modules/oms/config.sh, modules/oms/components/registry.sh;
#           bsdtar (libarchive) to unpack archives.
#
# Some software has no package in the official repositories. A component may
# then declare sources, always pinned (never "latest"):
#
#   <id>/git/<name>.conf         a git repository at an exact commit
#       url=https://...          commit=<40 hex>
#       root=src                 dest=<relative path under the root>
#
#   <id>/downloads/<name>.conf   a file verified by its SHA-256
#       type=file | archive | archive-file
#       url=https://...          sha256=<64 hex>
#         or per machine (uname -m): url_x86_64=, sha256_x86_64=, ...
#       root=bin | fonts | src   dest=<relative path under the root>
#       mode=0755                (file, archive-file; default 0644)
#       members=<glob>[,<glob>]  (archive: files to install, flattened, in
#                                dest; archive-file: the first match is
#                                installed AS dest, e.g. a binary in a tarball)
#
#   <id>/builds/<name>.conf      a program built from sources in this module
#       type=go                  (the only kind for now)
#       source=<path relative to the OMS module>   package=./cmd/<name> (or .)
#       root=bin                 dest=<relative path under the root>
#       mode=0755
#       version_file=<path relative to the OMS module>   (optional)
#       version_var=main.version                          (optional)
#         stamps the first line of version_file into that Go variable
#     Built with `go build`; Go fetches third-party modules itself and
#     verifies them against the go.sum that ships with the sources.
#
# Optional in all: label=<text shown to the user>.
#
# Roots (see config.sh): bin = /usr/local/bin (written with sudo when needed),
# fonts = ~/.local/share/fonts, src = ~/.local/src.
#
# A source is "applied" when what is on disk matches the pin:
#   git           the checkout's HEAD
#   file          the installed file's SHA-256
#   archive       the archive's SHA-256 recorded in <dest>/.om-source
#   archive-file  a record in the state directory holding the archive's
#                 SHA-256 and the SHA-256 of the file installed from it; the
#                 file on disk must still have that checksum
#   go build      the same kind of record, where the pin is a checksum of the
#                 whole source tree: changing a source makes it pending
# Nothing fetched here is executed by OMS.
#
# Public API:
#   oms::sources::reset
#   oms::sources::collect <component_id>   adds its sources to OMS_SRC_KEYS
#   oms::sources::get <key> <field>        kind label url pin dest error ...
#   oms::sources::is_applied <key>
#   oms::sources::apply <key>

[[ -n "${__OMS_SOURCES_LOADED:-}" ]] && return 0
__OMS_SOURCES_LOADED=1

declare -gA OMS_SRC=()
declare -ga OMS_SRC_KEYS=()

readonly OMS_SOURCE_MARKER=".om-source"

oms::sources::reset() {
    OMS_SRC=()
    OMS_SRC_KEYS=()
}

oms::sources::get() {
    printf '%s' "${OMS_SRC["${1:-}:${2:-}"]:-}"
}

# Stores a problem that blocks the component (bad manifest, unsupported
# machine) instead of failing silently.
oms::sources::_block() {
    OMS_SRC["$1:error"]="$2"
    om::log::warn "sources: $1: $2"
}

oms::sources::_valid_members() {
    local pattern
    local -a patterns=()
    IFS=',' read -r -a patterns <<<"$1"
    (( ${#patterns[@]} > 0 )) || return 1
    for pattern in "${patterns[@]}"; do
        [[ "$pattern" =~ ^[A-Za-z0-9._*/-]+$ && "$pattern" != /* && "/${pattern}/" != *"/../"* ]] || return 1
    done
}

# oms::sources::_load <component> <kind:git|download> <file>
oms::sources::_load() {
    local component="$1" kind="$2" file="$3" name key root machine error="" field
    local -A entry=()

    name="$(basename -- "$file" .conf)"
    key="${component}/${kind}/${name}"
    OMS_SRC_KEYS+=("$key")
    OMS_SRC["${key}:component"]="$component"
    OMS_SRC["${key}:name"]="$name"
    OMS_SRC["${key}:error"]=""

    if ! om::kv::parse "$file" entry error; then
        oms::sources::_block "$key" "invalid manifest: ${error}"
        return 0
    fi
    OMS_SRC["${key}:label"]="${entry[label]:-$name}"

    root="$(oms::config::root "${entry[root]:-}")" || root=""
    if [[ -z "$root" ]] || ! om::validate::relative_path "${entry[dest]:-}"; then
        oms::sources::_block "$key" "invalid root or dest"
        return 0
    fi
    OMS_SRC["${key}:root"]="${entry[root]}"
    OMS_SRC["${key}:dest"]="${root}/${entry[dest]}"

    if [[ "$kind" == "git" ]]; then
        OMS_SRC["${key}:kind"]="git"
        OMS_SRC["${key}:url"]="${entry[url]:-}"
        OMS_SRC["${key}:pin"]="${entry[commit]:-}"
        if ! om::fetch::valid_url "${entry[url]:-}" || ! om::fetch::valid_commit "${entry[commit]:-}"; then
            oms::sources::_block "$key" "needs an https url and a full commit id"
        fi
        return 0
    fi

    case "${entry[type]:-}" in
        file | archive | archive-file) OMS_SRC["${key}:kind"]="${entry[type]}" ;;
        *)
            oms::sources::_block "$key" "type must be file, archive or archive-file"
            return 0
            ;;
    esac

    machine="$(oms::config::machine)"
    for field in url sha256; do
        OMS_SRC["${key}:${field}"]="${entry["${field}_${machine}"]:-${entry[$field]:-}}"
    done
    OMS_SRC["${key}:pin"]="${OMS_SRC["${key}:sha256"]}"
    if [[ -z "${OMS_SRC["${key}:url"]}" ]]; then
        oms::sources::_block "$key" "no download for this machine (${machine})"
        return 0
    fi
    if ! om::fetch::valid_url "${OMS_SRC["${key}:url"]}" || ! om::fetch::valid_sha256 "${OMS_SRC["${key}:sha256"]}"; then
        oms::sources::_block "$key" "needs an https url and a SHA-256"
        return 0
    fi

    OMS_SRC["${key}:mode"]="${entry[mode]:-0644}"
    [[ "${OMS_SRC["${key}:mode"]}" =~ ^0[0-7]{3}$ ]] || oms::sources::_block "$key" "invalid mode"
    OMS_SRC["${key}:members"]="${entry[members]:-}"
    if [[ "${entry[type]}" == archive* ]] && ! oms::sources::_valid_members "${entry[members]:-}"; then
        oms::sources::_block "$key" "archive needs valid members patterns"
    fi
    return 0
}

# Checksum of a directory: every file's SHA-256, in a stable order.
oms::sources::_tree_sha256() {
    local sum _rest
    read -r sum _rest < <(
        cd -- "$1" && find . -type f -print0 | LC_ALL=C sort -z | xargs -0 sha256sum 2>/dev/null | sha256sum
    ) || return 1
    printf '%s' "$sum"
}

# oms::sources::_load_build <component> <file>
oms::sources::_load_build() {
    local component="$1" file="$2" name key root error=""
    local -A entry=()

    name="$(basename -- "$file" .conf)"
    key="${component}/build/${name}"
    OMS_SRC_KEYS+=("$key")
    OMS_SRC["${key}:component"]="$component"
    OMS_SRC["${key}:name"]="$name"
    OMS_SRC["${key}:error"]=""
    OMS_SRC["${key}:kind"]="go-build"

    if ! om::kv::parse "$file" entry error; then
        oms::sources::_block "$key" "invalid manifest: ${error}"
        return 0
    fi
    OMS_SRC["${key}:label"]="${entry[label]:-$name}"
    root="$(oms::config::root "${entry[root]:-}")" || root=""
    if [[ "${entry[type]:-}" != "go" || -z "$root" ]] || ! om::validate::relative_path "${entry[dest]:-}" \
        || ! om::validate::relative_path "${entry[source]:-}" || [[ ! -f "${OMS_DIR}/${entry[source]}/go.mod" ]] \
        || [[ ! "${entry[package]:-}" =~ ^\.(/[A-Za-z0-9._/-]+)?$ || "${entry[package]}" == *..* ]]; then
        oms::sources::_block "$key" "invalid build (type, source, package, root or dest)"
        return 0
    fi
    OMS_SRC["${key}:root"]="${entry[root]}"
    OMS_SRC["${key}:dest"]="${root}/${entry[dest]}"
    OMS_SRC["${key}:source"]="${OMS_DIR}/${entry[source]}"
    OMS_SRC["${key}:package"]="${entry[package]}"
    OMS_SRC["${key}:mode"]="${entry[mode]:-0755}"
    [[ "${OMS_SRC["${key}:mode"]}" =~ ^0[0-7]{3}$ ]] || oms::sources::_block "$key" "invalid mode"
    OMS_SRC["${key}:ldflags"]=""
    if [[ -n "${entry[version_file]:-}" || -n "${entry[version_var]:-}" ]]; then
        local __lb_version=""
        if om::validate::relative_path "${entry[version_file]:-}" && [[ -r "${OMS_DIR}/${entry[version_file]}" ]]; then
            IFS= read -r __lb_version <"${OMS_DIR}/${entry[version_file]}" || true
        fi
        if [[ ! "$__lb_version" =~ ^[A-Za-z0-9._+-]+$ || ! "${entry[version_var]:-}" =~ ^[A-Za-z_][A-Za-z0-9_./]*$ ]]; then
            oms::sources::_block "$key" "invalid version_file or version_var"
            return 0
        fi
        OMS_SRC["${key}:ldflags"]="-X ${entry[version_var]}=${__lb_version}"
    fi
    OMS_SRC["${key}:url"]="built from $(oms::config::display_path "${OMS_DIR}/${entry[source]}")"
    OMS_SRC["${key}:pin"]="$(oms::sources::_tree_sha256 "${OMS_DIR}/${entry[source]}")"
    return 0
}

oms::sources::collect() {
    local component="$1" dir file

    dir="$(oms::registry::get "$component" dir)"
    for file in "${dir}"/builds/*.conf; do
        [[ -f "$file" ]] && oms::sources::_load_build "$component" "$file"
    done
    for file in "${dir}"/git/*.conf; do
        [[ -f "$file" ]] && oms::sources::_load "$component" git "$file"
    done
    for file in "${dir}"/downloads/*.conf; do
        [[ -f "$file" ]] && oms::sources::_load "$component" download "$file"
    done
    return 0
}

# Record of a file installed from an archive.
oms::sources::_state_file() {
    printf '%s/sources/%s.%s.conf' "$(oms::config::state_dir)" \
        "$(oms::sources::get "$1" component)" "$(oms::sources::get "$1" name)"
}

oms::sources::is_applied() {
    local key="$1" dest pin marker=""
    local -A record=()
    dest="$(oms::sources::get "$key" dest)"
    pin="$(oms::sources::get "$key" pin)"
    [[ -n "$dest" && -n "$pin" ]] || return 1

    case "$(oms::sources::get "$key" kind)" in
        git) [[ "$(om::fetch::git_head "$dest")" == "$pin" ]] ;;
        file) [[ -f "$dest" && "$(om::fetch::sha256 "$dest")" == "$pin" ]] ;;
        archive)
            [[ -r "${dest}/${OMS_SOURCE_MARKER}" ]] || return 1
            IFS= read -r marker <"${dest}/${OMS_SOURCE_MARKER}" || true
            [[ "$marker" == "$pin" ]]
            ;;
        archive-file | go-build)
            [[ -f "$dest" ]] || return 1
            om::kv::parse "$(oms::sources::_state_file "$key")" record || return 1
            [[ "${record[archive_sha256]:-}" == "$pin" \
                && "$(om::fetch::sha256 "$dest")" == "${record[file_sha256]:-}" ]]
            ;;
        *) return 1 ;;
    esac
}

# True when writing in <dir> (or creating it) needs root.
oms::sources::_needs_sudo() {
    local dir="$1"
    om::sys::is_root && return 1
    while [[ ! -e "$dir" && "$dir" != "/" ]]; do
        dir="$(dirname -- "$dir")"
    done
    [[ ! -w "$dir" ]]
}

# oms::sources::_install <mode> <source> <dest>
oms::sources::_install() {
    local mode="$1" source="$2" dest="$3"
    if oms::sources::_needs_sudo "$(dirname -- "$dest")"; then
        om::exec::run --passthrough -- sudo install -D -m "$mode" "$source" "$dest"
    else
        om::exec::run -- install -D -m "$mode" "$source" "$dest"
    fi
}

oms::sources::_apply_archive() {
    local key="$1" payload="$2" work="$3" dest pin pattern file
    local -a patterns=() matches=() found=()
    # shellcheck disable=SC2034 # written through om::kv::write
    local -A record=()

    dest="$(oms::sources::get "$key" dest)"
    pin="$(oms::sources::get "$key" pin)"
    if ! om::validate::command_exists bsdtar; then
        om::log::error "sources: bsdtar is required to unpack ${key}"
        return 1
    fi
    mkdir -p -- "${work}/unpacked" || return 1
    om::exec::run -- bsdtar -x -f "$payload" -C "${work}/unpacked" || return 1

    IFS=',' read -r -a patterns <<<"$(oms::sources::get "$key" members)"
    for pattern in "${patterns[@]}"; do
        mapfile -t matches < <(cd -- "${work}/unpacked" && compgen -G "$pattern" | LC_ALL=C sort)
        for file in "${matches[@]}"; do
            [[ -f "${work}/unpacked/${file}" && ! -L "${work}/unpacked/${file}" ]] && found+=("$file")
        done
    done
    if (( ${#found[@]} == 0 )); then
        om::log::error "sources: ${key}: the archive has none of the expected files"
        return 1
    fi

    if [[ "$(oms::sources::get "$key" kind)" == "archive-file" ]]; then
        oms::sources::_install "$(oms::sources::get "$key" mode)" "${work}/unpacked/${found[0]}" "$dest" || return 1
        record=([archive_sha256]="$pin" [file_sha256]="$(om::fetch::sha256 "${work}/unpacked/${found[0]}")")
        om::kv::write "$(oms::sources::_state_file "$key")" record \
            "Installed by OMS from a verified archive. Do not edit." || return 1
        return 0
    fi

    for file in "${found[@]}"; do
        oms::sources::_install 0644 "${work}/unpacked/${file}" "${dest}/$(basename -- "$file")" || return 1
    done
    printf '%s\n' "$pin" >"${work}/marker" || return 1
    oms::sources::_install 0644 "${work}/marker" "${dest}/${OMS_SOURCE_MARKER}" || return 1

    if [[ "$(oms::sources::get "$key" root)" == "fonts" ]] && om::validate::command_exists fc-cache; then
        om::exec::run -- fc-cache -f "$dest" || om::log::warn "sources: fc-cache failed for ${dest}"
    fi
    return 0
}

# Builds a Go program from the module's sources and installs it.
oms::sources::_apply_build() {
    local key="$1" dest pin source work rc=0
    local -a flags=(-trimpath)
    # shellcheck disable=SC2034 # written through om::kv::write
    local -A record=()

    dest="$(oms::sources::get "$key" dest)"
    pin="$(oms::sources::get "$key" pin)"
    source="$(oms::sources::get "$key" source)"
    [[ -z "$(oms::sources::get "$key" ldflags)" ]] || flags+=(-ldflags "$(oms::sources::get "$key" ldflags)")

    if om::exec::is_dry_run; then
        om::exec::run -- go -C "$source" build "${flags[@]}" -o "(temporary file)" "$(oms::sources::get "$key" package)"
        printf '[dry-run] install the result as %s\n' "$dest"
        return 0
    fi
    if ! om::validate::command_exists go; then
        om::log::error "sources: go is required to build ${key}"
        return 1
    fi

    (umask 077 && mkdir -p -- "$(oms::config::cache_dir)") || return 1
    work="$(umask 077 && mktemp -d -- "$(oms::config::cache_dir)/build.XXXXXX")" || return 1
    if om::exec::run -- go -C "$source" build "${flags[@]}" -o "${work}/program" "$(oms::sources::get "$key" package)" \
        && [[ -s "${work}/program" ]]; then
        if oms::sources::_install "$(oms::sources::get "$key" mode)" "${work}/program" "$dest"; then
            record=([archive_sha256]="$pin" [file_sha256]="$(om::fetch::sha256 "${work}/program")")
            om::kv::write "$(oms::sources::_state_file "$key")" record \
                "Built by OMS from the sources in the OM repository. Do not edit." || rc=1
        else
            rc=1
        fi
    else
        om::log::error "sources: building ${key} failed; see the log for the compiler output"
        rc=1
    fi
    rm -rf -- "$work"
    return "$rc"
}

oms::sources::apply() {
    local key="$1" kind dest url pin work rc=0

    if [[ -n "$(oms::sources::get "$key" error)" ]]; then
        om::log::error "sources: ${key}: $(oms::sources::get "$key" error)"
        return 1
    fi
    kind="$(oms::sources::get "$key" kind)"
    dest="$(oms::sources::get "$key" dest)"
    url="$(oms::sources::get "$key" url)"
    pin="$(oms::sources::get "$key" pin)"

    if [[ "$kind" == "go-build" ]]; then
        oms::sources::_apply_build "$key"
        return
    fi
    if [[ "$kind" == "git" ]]; then
        om::exec::run -- install -d -m 0755 "$(dirname -- "$dest")" || return 1
        om::fetch::git_checkout "$url" "$pin" "$dest"
        return
    fi

    if om::exec::is_dry_run; then
        om::fetch::download "$url" "$pin" "(temporary file)"
        printf '[dry-run] verify sha256 %s and install into %s\n' "$pin" "$dest"
        return 0
    fi

    (umask 077 && mkdir -p -- "$(oms::config::cache_dir)") || return 1
    work="$(umask 077 && mktemp -d -- "$(oms::config::cache_dir)/fetch.XXXXXX")" || return 1
    if om::fetch::download "$url" "$pin" "${work}/payload"; then
        if [[ "$kind" == "file" ]]; then
            oms::sources::_install "$(oms::sources::get "$key" mode)" "${work}/payload" "$dest" || rc=1
        else
            oms::sources::_apply_archive "$key" "${work}/payload" "$work" || rc=1
        fi
    else
        rc=1
    fi
    rm -rf -- "$work"
    return "$rc"
}
