#!/usr/bin/env bash
# core/handoff.sh — a module hands a freshly installed system to OM, still
# mounted, so another module can finish setting it up before it is released.
# Requires: Bash >= 4.4, core/lib/shared.sh, core/registry.sh. The functions
#           that talk to modules (dispatcher) are only called at run time.
#
# Why this lives in Core: OMI installs a system and OMS sets up a desktop, and
# neither may depend on the other. Core is the only part that knows both
# exist, so the optional "install OmShell on the new system" step is
# coordinated here, through a small file contract. OMI never names OMS and OMS
# never names OMI.
#
# The contract (see docs/architecture.md, "Handoff"):
#   - the dispatcher gives every module OM_HANDOFF_FILE, a path inside a
#     private directory that Core creates and removes
#   - a module that leaves an installed system mounted writes that file
#     (key=value, parsed safely, never sourced):
#         handoff_version=1
#         kind=target-system
#         target=/mnt                    where the system is mounted
#         username=alice                 the account created in it
#         volumes=omi-home,omi-root      device-mapper volumes to close
#   - the same module understands `--release FILE`: unmount the target and
#     close the volumes (Core calls it when it is done, whatever happened)
#   - a module that can set up such a system declares target_setup=true in
#     its module.conf; Core runs it inside the new system with
#     `om run <id>` as that user
#
# The new system gets OM installed (Core's own `om install` with a staging
# root), and a sudoers drop-in that lets the new user run sudo without a
# password ONLY while the module runs; it is removed afterwards even when the
# module fails.
#
# Public API:
#   om::handoff::dir_new <var>             private directory; sets <var>
#   om::handoff::dir_remove <dir>
#   om::handoff::read <file> <map_var>     validates the file; 0 when usable
#   om::handoff::setup_module              prints the id of the module that can
#                                          set up a new system, if any
#   om::handoff::process <id> <rc> <file>  everything that happens after the
#                                          module <id> exited with <rc>

[[ -n "${__OM_CORE_HANDOFF_LOADED:-}" ]] && return 0
__OM_CORE_HANDOFF_LOADED=1

readonly OM_HANDOFF_VERSION=1
readonly OM_HANDOFF_SUDOERS="/etc/sudoers.d/99-om-setup"

om::handoff::dir_new() {
    local -n __hd_out="$1"
    local dir

    dir="$(umask 077 && mktemp -d "${TMPDIR:-/tmp}/om-handoff.XXXXXX")" || return 1
    __hd_out="$dir"
}

# Removes a directory made by dir_new; refuses anything else.
om::handoff::dir_remove() {
    local dir="${1:-}"
    [[ "$dir" == */om-handoff.* && -d "$dir" ]] || return 0
    rm -rf -- "$dir"
}

# om::handoff::read <file> <map_var>
#   Fills the associative array with the validated fields. Prints nothing;
#   problems are logged and the function returns 1.
om::handoff::read() {
    local file="$1"
    local -n __hr_out="$2"
    local -A raw=()
    local error="" volume

    __hr_out=()
    if ! om::kv::parse "$file" raw error; then
        om::log::error "handoff: ${error}"
        return 1
    fi
    if [[ "${raw[handoff_version]:-}" != "$OM_HANDOFF_VERSION" ]]; then
        om::log::error "handoff: unsupported handoff_version '${raw[handoff_version]:-}'"
        return 1
    fi
    if [[ "${raw[kind]:-}" != "target-system" ]]; then
        om::log::error "handoff: unknown kind '${raw[kind]:-}'"
        return 1
    fi
    if [[ ! "${raw[target]:-}" =~ ^/[A-Za-z0-9._/@+-]+$ || "${raw[target]}" == *..* ]]; then
        om::log::error "handoff: invalid target '${raw[target]:-}'"
        return 1
    fi
    if [[ ! "${raw[username]:-}" =~ ^[a-z_][a-z0-9_-]{0,31}$ ]]; then
        om::log::error "handoff: invalid username"
        return 1
    fi
    if [[ -n "${raw[volumes]:-}" ]]; then
        volume='[a-z0-9][a-z0-9-]{0,31}'
        if [[ ! "${raw[volumes]}" =~ ^${volume}(,${volume})*$ ]]; then
            om::log::error "handoff: invalid volume list '${raw[volumes]}'"
            return 1
        fi
    fi

    __hr_out[target]="${raw[target]}"
    __hr_out[username]="${raw[username]}"
    __hr_out[volumes]="${raw[volumes]:-}"
}

# The first available module that declares target_setup=true.
om::handoff::setup_module() {
    local id

    for id in "${OM_REGISTRY_IDS[@]}"; do
        if [[ "$(om::registry::get "$id" target_setup)" == "true" \
            && "$(om::registry::get "$id" status)" == "available" ]]; then
            printf '%s' "$id"
            return 0
        fi
    done
    return 1
}

# om::handoff::_prepare <target> <username> — OM and the temporary sudo rule.
om::handoff::_prepare() {
    local target="$1" username="$2" rule

    if ! om::validate::command_exists arch-chroot; then
        om::log::error "handoff: arch-chroot not found (it is part of arch-install-scripts)"
        return 1
    fi
    if ! om::exec::is_dry_run && [[ ! -f "${target}/etc/os-release" ]]; then
        om::log::error "handoff: ${target} does not hold an installed system"
        return 1
    fi

    # OM itself goes into the new system: the module runs from there, and the
    # user keeps `om` after the first boot.
    # --passthrough: its progress belongs on the terminal, not in the log.
    om::exec::run --passthrough -- env "OM_INSTALL_ROOT=${target}" "${OM_ROOT}/om" install || return 1

    # shellcheck disable=SC2034 # passed by name to om::exec::run --stdin-var
    rule="${username} ALL=(ALL:ALL) NOPASSWD: ALL"$'\n'
    om::exec::run --stdin-var rule -- install -D -m 0440 /dev/stdin "${target}${OM_HANDOFF_SUDOERS}" || return 1
    om::exec::run -- arch-chroot "$target" visudo -cf "$OM_HANDOFF_SUDOERS"
}

# Removes the temporary sudo rule. Safe to call when it was never written.
om::handoff::_cleanup() {
    local target="$1"

    om::exec::run -- rm -f -- "${target}${OM_HANDOFF_SUDOERS}" \
        || om::log::error "handoff: could not remove ${target}${OM_HANDOFF_SUDOERS}; delete it by hand"
}

# om::handoff::_setup <module id> <target> <username> — runs the module
# inside the new system, as the new user, on the normal terminal.
om::handoff::_setup() {
    local module="$1" target="$2" username="$3" rc=0 args command

    om::handoff::_prepare "$target" "$username" || rc=$?
    if (( rc == 0 )); then
        # The module may ask for an argument (OMS: its setup wizard). The registry
        # only keeps one safe word, so it can go into the fixed command line.
        args="$(om::registry::get "$module" target_setup_args)"
        command="exec /usr/bin/om run ${module}${args:+ ${args}}"
        om::log::info "handoff: running ${module} in ${target} as ${username}"
        # The command is a fixed string; nothing from the handoff file reaches
        # the shell that runuser starts. --passthrough: the module is
        # interactive, so it gets the terminal. Without it everything it draws
        # goes to the log file and the user is left at an empty screen.
        om::exec::run --passthrough -- arch-chroot "$target" runuser -l "$username" -c "$command" || rc=$?
    fi
    om::handoff::_cleanup "$target"
    return "$rc"
}

# om::handoff::_release <module id> <file> — asks the module that mounted the
# system to unmount it again.
om::handoff::_release() {
    local id="$1" file="$2"

    om::dispatcher::run "$id" --release "$file"
}

om::handoff::process() {
    local id="$1" rc="$2" file="$3"
    local -A handoff=()
    local setup name

    [[ -s "$file" ]] || return 0
    om::ui::screen_enter

    if ! om::handoff::read "$file" handoff; then
        om::ui::error "Handoff" "The ${id} module left a handoff file OM cannot use." \
            "" "Details are in the log: $(om::log::file)"
        om::ui::screen_leave
        return 1
    fi

    if (( rc == 0 )); then
        setup="$(om::handoff::setup_module)" || setup=""
        if [[ -n "$setup" ]]; then
            name="$(om::registry::get "$setup" name)"
            if om::ui::confirm "Install ${name} on the new system" \
                "The new system is mounted at ${handoff[target]}." "" \
                "OM can set up ${name} inside it now, as ${handoff[username]}, so it is ready at the first boot." \
                "OM is installed there too. During this step ${handoff[username]} can run sudo without a" \
                "password; that permission is removed when it ends."; then
                om::ui::screen_leave
                if ! om::handoff::_setup "$setup" "${handoff[target]}" "${handoff[username]}"; then
                    om::ui::screen_enter
                    om::ui::error "${name}" "${name} could not be set up on the new system." \
                        "The system itself is installed and will boot." "" \
                        "After the first boot you can run: om run ${setup}" \
                        "Details are in the log: $(om::log::file)"
                fi
            fi
        fi
    fi

    om::ui::screen_leave
    if ! om::handoff::_release "$id" "$file"; then
        om::ui::screen_enter
        om::ui::error "Release" "The new system could not be unmounted cleanly." "" \
            "Unmount it by hand before restarting:" "umount -R ${handoff[target]}"
        om::ui::screen_leave
        return 1
    fi

    if (( rc == 0 )) && om::ui::confirm "Restart" "Remove the installation medium, then restart the computer now?"; then
        om::exec::run -- systemctl reboot || true
    fi
    return 0
}
