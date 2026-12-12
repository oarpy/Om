#!/usr/bin/env bash
# modules/oms/setup/system-files.sh — files a component installs OUTSIDE the
# user's home: the tree <component>/system/ is installed at the same path
# below / (for example system/etc/sddm.conf.d/10-oms.conf -> /etc/sddm.conf.d/).
# Requires: Bash >= 4.4, OM shared layer, modules/oms/config.sh.
#
# They need privileges, so they are written with `sudo install` (as root, with
# plain `install`). A file that would be replaced is first copied to the
# backup directory. Mode: 0755 below usr/local/bin, 0644 everywhere else.
#
# Test hook: OMS_SYSTEM_ROOT, a prefix for every destination (never set in
# normal use).
#
# Public API:
#   oms::system::collect <component_id>   adds its files to OMS_INSPECT_SYSTEM
#   oms::system::pending                  fills OMS_INSPECT_SYSTEM_PENDING
#   oms::system::stage <backup_root>      installs what is pending; 1 on failure

[[ -n "${__OMS_SYSTEM_FILES_LOADED:-}" ]] && return 0
__OMS_SYSTEM_FILES_LOADED=1

declare -ga OMS_INSPECT_SYSTEM=() OMS_INSPECT_SYSTEM_PENDING=()
declare -gA OMS_INSPECT_SYSTEM_SRC=()

oms::system::collect() {
    local dir file relative dest

    dir="$(oms::registry::get "$1" dir)/system"
    [[ -d "$dir" ]] || return 0
    while IFS= read -r -d '' file; do
        relative="${file#"${dir}/"}"
        if ! om::validate::relative_path "$relative"; then
            om::log::error "system files: unsafe path '${relative}' in $1"
            return 1
        fi
        dest="/${relative}"
        [[ -n "${OMS_INSPECT_SYSTEM_SRC[$dest]:-}" ]] || OMS_INSPECT_SYSTEM+=("$dest")
        OMS_INSPECT_SYSTEM_SRC["$dest"]="$file"
    done < <(find "$dir" -type f -print0 | sort -z)
}

oms::system::_real() {
    printf '%s%s' "${OMS_SYSTEM_ROOT:-}" "$1"
}

oms::system::_mode() {
    case "$1" in
        /usr/local/bin/*) printf '0755' ;;
        *) printf '0644' ;;
    esac
}

oms::system::pending() {
    local dest

    OMS_INSPECT_SYSTEM_PENDING=()
    for dest in "${OMS_INSPECT_SYSTEM[@]}"; do
        om::fs::same "${OMS_INSPECT_SYSTEM_SRC[$dest]}" "$(oms::system::_real "$dest")" \
            || OMS_INSPECT_SYSTEM_PENDING+=("$dest")
    done
}

# OMS_APPLY_BACKUPS is read by the TUI files.
# shellcheck disable=SC2034
oms::system::stage() {
    local backup_root="$1" dest real
    local -a prefix=()

    oms::system::pending
    if (( ${#OMS_INSPECT_SYSTEM_PENDING[@]} == 0 )); then
        (( ${#OMS_INSPECT_SYSTEM[@]} == 0 )) || OMS_APPLY_LOG+=("System files: already up to date")
        return 0
    fi
    om::sys::is_root || prefix=(sudo)

    for dest in "${OMS_INSPECT_SYSTEM_PENDING[@]}"; do
        real="$(oms::system::_real "$dest")"
        if [[ -e "$real" ]]; then
            om::exec::run -- install -D -m 0600 "$real" "${backup_root}${dest}" || {
                OMS_APPLY_LOG+=("Could not back up ${dest}")
                return 1
            }
            OMS_APPLY_BACKUPS="$backup_root"
        fi
        om::exec::run --passthrough -- "${prefix[@]}" install -D -m "$(oms::system::_mode "$dest")" \
            "${OMS_INSPECT_SYSTEM_SRC[$dest]}" "$real" || {
            OMS_APPLY_LOG+=("Could not install ${dest}")
            return 1
        }
    done
    OMS_APPLY_LOG+=("System files installed: ${#OMS_INSPECT_SYSTEM_PENDING[@]}")
}
