#!/usr/bin/env bash
# modules/omi/plan/model.sh — the installation plan: values, defaults, files.
# Requires: Bash >= 4.4, OM shared layer, modules/omi/config.sh,
#           modules/omi/catalog.sh.
#
# The plan is the only contract between the wizard and the installation
# engine. It holds no secrets: passwords are kept in memory, as hashes, by
# the wizard (see tui/steps/user.sh).
#
# Plan file format (key=value, parsed with om::kv::parse, never sourced):
#   plan_version=1
#   distro=archlinux
#   keymap=us
#   locale=en_US.UTF-8
#   timezone=UTC
#   hostname=om
#   username=alice
#   environment=minimal
#   bootloader=systemd-boot
#   disk=/dev/disk/by-id/ata-...    (stable link; the WHOLE disk is erased)
#   home_disk=                      (empty = /home on the system disk; otherwise
#                                    a second stable link, WHOLE disk erased,
#                                    one partition mounted at /home)
#   root_size=                      (GiB; empty = the rest of the system disk)
#   home_size=                      (GiB; empty = the whole home disk)
#   filesystem=ext4                 (ext4 | btrfs; also used for /home)
#   encrypt=false                   (true = LUKS2 for both disks; the
#                                    passphrase is never stored)
#
# Public API:
#   omi::plan::reset                        defaults for the default distro
#   omi::plan::get <field> / set <field> <value>
#   omi::plan::apply_distro <id>            set distro and fix dependent fields
#   omi::plan::save <file>                  atomic write, mode 600
#   omi::plan::load <file> <errors_var>     parse + validate; 0 when usable
#   OMI_PLAN_FIELDS

[[ -n "${__OMI_PLAN_MODEL_LOADED:-}" ]] && return 0
__OMI_PLAN_MODEL_LOADED=1

declare -gA OMI_PLAN=()
readonly -a OMI_PLAN_FIELDS=(distro keymap locale timezone hostname username environment bootloader
    disk home_disk root_size home_size filesystem encrypt)

omi::plan::get() {
    printf '%s' "${OMI_PLAN[${1:-}]:-}"
}

omi::plan::set() {
    OMI_PLAN["$1"]="$2"
}

# Sets the distribution and makes environment/bootloader valid for it.
omi::plan::apply_distro() {
    local distro="$1" current
    local -a environments=()

    omi::plan::set distro "$distro"

    omi::catalog::distro_list "$distro" environments environments
    current="$(omi::plan::get environment)"
    if (( ${#environments[@]} == 0 )); then
        omi::plan::set environment ""
    elif ! omi::catalog::distro_allows "$distro" environments "$current"; then
        if omi::catalog::distro_allows "$distro" environments "${OMI_DEFAULTS[environment]}"; then
            omi::plan::set environment "${OMI_DEFAULTS[environment]}"
        else
            omi::plan::set environment "${environments[0]}"
        fi
    fi

    current="$(omi::plan::get bootloader)"
    if ! omi::catalog::distro_allows "$distro" bootloaders "$current"; then
        omi::plan::set bootloader "$(omi::catalog::distro "$distro" default_bootloader)"
    fi

    current="$(omi::plan::get filesystem)"
    if ! omi::catalog::distro_allows "$distro" filesystems "$current"; then
        omi::plan::set filesystem "$(omi::catalog::distro "$distro" default_filesystem)"
    fi
}

omi::plan::reset() {
    local field distro

    OMI_PLAN=()
    for field in "${OMI_PLAN_FIELDS[@]}"; do
        OMI_PLAN["$field"]="${OMI_DEFAULTS[$field]:-}"
    done
    if distro="$(omi::catalog::default_distro)"; then
        omi::plan::apply_distro "$distro"
    fi
}

omi::plan::save() {
    local file="$1" dir tmp field

    if [[ -z "$file" || "$file" != /* || "$file" == *$'\n'* ]]; then
        om::log::error "plan: refusing to save to '${file}' (absolute path required)"
        return 1
    fi
    dir="$(dirname -- "$file")"
    if ! (umask 077 && mkdir -p -- "$dir") 2>/dev/null; then
        om::log::error "plan: cannot create directory ${dir}"
        return 1
    fi
    tmp="$(umask 077 && mktemp -- "${dir}/.plan.XXXXXX")" || {
        om::log::error "plan: cannot write in ${dir}"
        return 1
    }

    {
        printf '# OMI installation plan. Contains no passwords.\n'
        printf '# Install with: omi --plan %s\n' "$file"
        printf 'plan_version=%s\n' "$OMI_PLAN_VERSION"
        for field in "${OMI_PLAN_FIELDS[@]}"; do
            printf '%s=%s\n' "$field" "$(omi::plan::get "$field")"
        done
    } >"$tmp" && chmod 600 -- "$tmp" && mv -f -- "$tmp" "$file"
    local rc=$?
    if (( rc != 0 )); then
        rm -f -- "$tmp"
        om::log::error "plan: failed to write ${file}"
        return 1
    fi
    om::log::info "plan saved to ${file}"
}

omi::plan::load() {
    local file="$1"
    local -n __pl_errors="$2"
    local -A entries=()
    local key error="" field known

    __pl_errors=()
    if ! om::kv::parse "$file" entries error; then
        __pl_errors+=("${error}")
        return 1
    fi

    if [[ "${entries[plan_version]:-}" != "$OMI_PLAN_VERSION" ]]; then
        __pl_errors+=("plan_version must be ${OMI_PLAN_VERSION}")
    fi
    for key in "${!entries[@]}"; do
        [[ "$key" == "plan_version" ]] && continue
        known=0
        for field in "${OMI_PLAN_FIELDS[@]}"; do
            [[ "$key" == "$field" ]] && known=1
        done
        (( known )) || __pl_errors+=("unknown key '${key}'")
    done
    (( ${#__pl_errors[@]} == 0 )) || return 1

    OMI_PLAN=()
    for field in "${OMI_PLAN_FIELDS[@]}"; do
        OMI_PLAN["$field"]="${entries[$field]:-}"
    done

    local -a __pl_found=()
    omi::plan::validate __pl_found
    __pl_errors=("${__pl_found[@]}")
    (( ${#__pl_errors[@]} == 0 ))
}
