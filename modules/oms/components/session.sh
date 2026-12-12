#!/usr/bin/env bash
# modules/oms/components/session.sh — what happens after a desktop component
# is applied, so nothing has to be typed by hand.
# Requires: Bash >= 4.4, OM shared layer, modules/oms/config.sh, settings.sh,
#           components/registry.sh.
#
# After an environment (Umbriel, Niri, Hyprland) or the Oms shell is applied:
#
#   1. Connection. The Oms shell is connected to every compositor it supports
#      that is installed (`oms install <compositor>`, which adds one line to
#      the compositor's configuration). The shell writes the file that line
#      points to only once it runs, so a minimal starter file that launches
#      `oms` is left in ~/.local/share/oms when it does not exist yet; the
#      shell replaces it.
#   2. Start. The environment that was applied starts by itself when you log in
#      on tty1: a block in ~/.bash_profile runs the environment's
#      session_command. There is no display manager and no automatic login: you
#      still type your password. Turn it off with session_autostart=false in
#      ~/.config/om/oms.conf, or by deleting the block.
#
# Both steps are idempotent and report in OMS_APPLY_LOG. A failure here never
# makes the apply itself fail: the packages and files are already in place.
#
# Public API:
#   oms::session::after_apply <component_id>

# "~/..." in messages is display text, not a path to expand.
# shellcheck disable=SC2034,SC2088 # OMS_APPLY_BACKUPS is read by the TUI

[[ -n "${__OMS_SESSION_LOADED:-}" ]] && return 0
__OMS_SESSION_LOADED=1

readonly OMS_SESSION_BLOCK_ID="OMS session"

# The block that starts a session from tty1.
oms::session::_block() {
    local command="$1"

    printf '%s\n' \
        "# Starts ${command} when you log in on tty1 (written by OmShell)." \
        "# Turn it off with session_autostart=false in ~/.config/om/oms.conf," \
        "# or delete everything between the BEGIN and END lines." \
        "if [ -z \"\${WAYLAND_DISPLAY:-}\" ] && [ -z \"\${DISPLAY:-}\" ] && [ \"\${XDG_VTNR:-}\" = \"1\" ] \\" \
        "    && command -v ${command} >/dev/null 2>&1; then" \
        "    exec ${command}" \
        "fi"
}

oms::session::_autostart() {
    local id="$1" command name result stamp backup_root

    command="$(oms::registry::get "$id" session_command)"
    [[ -n "$command" ]] || return 0
    name="$(oms::registry::get "$id" name)"

    # A login manager starts the session itself; two starters would fight, and a
    # block written earlier is taken out so a later run is consistent.
    if oms::services::in_charge; then
        printf -v stamp '%(%Y%m%d-%H%M%S)T' -1
        result="$(om::fs::remove_block "${HOME}/.bash_profile" "$OMS_SESSION_BLOCK_ID" \
            "$(oms::config::backups_dir)/${stamp}" 2>/dev/null)" || result="unchanged"
        if [[ "$result" == "removed" ]]; then
            OMS_APPLY_LOG+=("Session: a login manager starts ${name}; the tty1 start in ~/.bash_profile was removed")
        else
            OMS_APPLY_LOG+=("Session: a login manager starts ${name}, so it is not started from tty1")
        fi
        return 0
    fi

    if [[ "$(oms::settings::get session_autostart)" == "false" ]]; then
        OMS_APPLY_LOG+=("Session: not started at login (session_autostart=false)")
        return 0
    fi

    printf -v stamp '%(%Y%m%d-%H%M%S)T' -1
    backup_root="$(oms::config::backups_dir)/${stamp}"
    if ! result="$(om::fs::managed_block "${HOME}/.bash_profile" "$OMS_SESSION_BLOCK_ID" \
        "$(oms::session::_block "$command")" "$backup_root" 2>/dev/null)"; then
        OMS_APPLY_LOG+=("Session: could not write ~/.bash_profile; start ${name} with: ${command}")
        om::log::warn "session: cannot write ${HOME}/.bash_profile"
        return 0
    fi
    [[ "$result" == "updated" ]] && OMS_APPLY_BACKUPS="$backup_root"
    if om::exec::is_dry_run; then
        OMS_APPLY_LOG+=("Session: ${name} would start when you log in on tty1 (~/.bash_profile)")
    else
        OMS_APPLY_LOG+=("Session: ${name} starts when you log in on tty1 (~/.bash_profile: ${result})")
    fi
}

# Copies the starter files of a compositor that do not exist yet.
oms::session::_seed() {
    local compositor="$1" source_dir file dest_dir name

    source_dir="$(oms::registry::get oms-shell dir)/starter/${compositor}"
    [[ -d "$source_dir" ]] || return 0
    dest_dir="${HOME}/.local/share/oms"
    for file in "$source_dir"/*; do
        [[ -f "$file" ]] || continue
        name="$(basename -- "$file")"
        [[ -e "${dest_dir}/${name}" ]] && continue
        om::exec::run -- install -D -m 0644 "$file" "${dest_dir}/${name}" >/dev/null || return 1
    done
}

oms::session::_link() {
    local compositor package
    local -a compositors=()

    oms::registry::has oms-shell || return 0
    IFS=, read -r -a compositors <<<"$(oms::registry::get oms-shell compositors)"
    (( ${#compositors[@]} > 0 )) || return 0

    if ! om::exec::is_dry_run && ! om::validate::command_exists oms; then
        # The Oms shell is not built yet (only an environment was applied).
        om::log::debug "session: oms is not installed; compositors are connected when it is"
        return 0
    fi

    for compositor in "${compositors[@]}"; do
        oms::registry::has "$compositor" || continue
        package="$(oms::registry::get "$compositor" detect_package)"
        [[ -n "$package" ]] || continue
        if ! om::exec::is_dry_run && ! om::pkg::is_installed "$package"; then
            continue
        fi
        if om::exec::run -- oms install "$compositor" >/dev/null && oms::session::_seed "$compositor"; then
            if om::exec::is_dry_run; then
                OMS_APPLY_LOG+=("Oms shell: would be connected to $(oms::registry::get "$compositor" name)")
            else
                OMS_APPLY_LOG+=("Oms shell: connected to $(oms::registry::get "$compositor" name)")
            fi
        else
            OMS_APPLY_LOG+=("Oms shell: could not connect it to $(oms::registry::get "$compositor" name); run: oms install ${compositor}")
            om::log::warn "session: oms install ${compositor} failed"
        fi
    done
}

# Runs after an apply. The component can be a whole selection (setup/engine.sh):
# what it requires is looked at too, so the session of the chosen environment is
# set up and the shell is connected, each once.
oms::session::after_apply() {
    local id="$1" member needs_link=0
    local -a members=()

    oms::component::closure "$id" members
    for member in "${members[@]}"; do
        if [[ "$(oms::registry::get "$member" type)" == "environment" ]]; then
            oms::session::_autostart "$member"
            needs_link=1
        fi
        [[ "$member" == "oms-shell" ]] && needs_link=1
    done
    # The Oms shell and the environments are applied in any order, so the
    # connection is checked after each.
    (( needs_link )) && oms::session::_link
    return 0
}
