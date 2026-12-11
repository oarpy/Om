#!/usr/bin/env bash
# core/dispatcher.sh — launches registered modules in isolated processes.
# Requires: Bash >= 4.4, core/lib/shared.sh, core/config.sh, core/registry.sh.
#
# Modules always run as child processes (never sourced), so a crashing module
# cannot take OM down. The child receives this environment contract:
#   OM_ROOT OM_VERSION OM_API_VERSION OM_LIB_DIR OM_LOG_FILE OM_LOG_LEVEL
#   OM_COLOR OM_MODULE_ID OM_MODULE_DIR OM_LAUNCHED_BY=om
# and reports back through the exit-code contract in core/lib/errors.sh.
#
# Public API:
#   om::dispatcher::run <id> [args...]   returns the module's exit code, or
#                                        USAGE (unknown id) / INCOMPATIBLE
#   om::dispatcher::busy                 true while a module is running

[[ -n "${__OM_CORE_DISPATCHER_LOADED:-}" ]] && return 0
__OM_CORE_DISPATCHER_LOADED=1

__om_dispatcher_busy=0

om::dispatcher::busy() {
    [[ "$__om_dispatcher_busy" == "1" ]]
}

om::dispatcher::run() {
    local id="${1:-}"
    shift || true
    local entry status rc

    if ! om::registry::has "$id"; then
        om::error::print "unknown module: '${id}'"
        return "$OM_EXIT_USAGE"
    fi

    status="$(om::registry::get "$id" status)"
    if [[ "$status" != "available" ]]; then
        om::error::print "module '${id}' cannot run: $(om::registry::get "$id" reason)"
        return "$OM_EXIT_INCOMPATIBLE"
    fi

    entry="$(om::registry::get "$id" entry)"
    om::log::info "launching module ${id} $(om::registry::get "$id" version)"

    __om_dispatcher_busy=1
    # `env` sets the contract explicitly (some of these are readonly in OM).
    env -- \
        OM_ROOT="$OM_ROOT" \
        OM_VERSION="$OM_VERSION" \
        OM_API_VERSION="$OM_API_VERSION" \
        OM_LIB_DIR="${OM_ROOT}/core/lib" \
        OM_LOG_FILE="$(om::log::file)" \
        OM_LOG_LEVEL="$(om::log::level)" \
        OM_COLOR="$(om::config::get color)" \
        OM_MODULE_ID="$id" \
        OM_MODULE_DIR="$(om::registry::get "$id" dir)" \
        OM_LAUNCHED_BY="om" \
        "${BASH:-bash}" -- "$entry" "$@"
    rc=$?
    __om_dispatcher_busy=0

    if (( rc == OM_EXIT_OK )); then
        om::log::info "module ${id} finished"
    else
        om::log::warn "module ${id} $(om::error::describe "$rc") (exit ${rc})"
    fi
    return "$rc"
}
