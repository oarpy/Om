#!/usr/bin/env bash
# core/lib/shared.sh — loader for OM's shared layer.
# Requires: Bash >= 4.4.
#
# This is the single entry point that OM Core and every module source to get
# the shared libraries (core/lib) and the shared TUI components (core/tui).
# Modules locate it through OM_LIB_DIR (set by the dispatcher) or relative to
# their own directory when run standalone. Modules never depend on each other.

[[ -n "${__OM_SHARED_LOADED:-}" ]] && return 0

if [[ -z "${BASH_VERSINFO[0]:-}" ]] \
    || (( BASH_VERSINFO[0] < 4 || (BASH_VERSINFO[0] == 4 && BASH_VERSINFO[1] < 4) )); then
    printf 'om: Bash 4.4 or newer is required\n' >&2
    return 1
fi

__om_shared_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)" || return 1
__om_core_dir="$(dirname -- "$__om_shared_dir")"

# shellcheck source=core/lib/logging.sh
source "${__om_shared_dir}/logging.sh" || return 1
# shellcheck source=core/lib/errors.sh
source "${__om_shared_dir}/errors.sh" || return 1
# shellcheck source=core/lib/validation.sh
source "${__om_shared_dir}/validation.sh" || return 1
# shellcheck source=core/lib/kvfile.sh
source "${__om_shared_dir}/kvfile.sh" || return 1
# shellcheck source=core/lib/system.sh
source "${__om_shared_dir}/system.sh" || return 1
# shellcheck source=core/lib/exec.sh
source "${__om_shared_dir}/exec.sh" || return 1
# shellcheck source=core/lib/packages.sh
source "${__om_shared_dir}/packages.sh" || return 1
# shellcheck source=core/lib/filesystem.sh
source "${__om_shared_dir}/filesystem.sh" || return 1
# shellcheck source=core/lib/fetch.sh
source "${__om_shared_dir}/fetch.sh" || return 1
# shellcheck source=core/tui/colors.sh
source "${__om_core_dir}/tui/colors.sh" || return 1
# shellcheck source=core/tui/components.sh
source "${__om_core_dir}/tui/components.sh" || return 1
# shellcheck source=core/tui/navigation.sh
source "${__om_core_dir}/tui/navigation.sh" || return 1
# shellcheck source=core/tui/forms.sh
source "${__om_core_dir}/tui/forms.sh" || return 1
# shellcheck source=core/tui/dialogs.sh
source "${__om_core_dir}/tui/dialogs.sh" || return 1
# shellcheck source=core/tui/select.sh
source "${__om_core_dir}/tui/select.sh" || return 1
# shellcheck source=core/tui/choice.sh
source "${__om_core_dir}/tui/choice.sh" || return 1
# shellcheck source=core/tui/progress.sh
source "${__om_core_dir}/tui/progress.sh" || return 1

unset __om_shared_dir __om_core_dir
__OM_SHARED_LOADED=1
