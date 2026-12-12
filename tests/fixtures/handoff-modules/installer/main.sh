#!/usr/bin/env bash
# Test fixture: pretends to have installed a system. It describes it in
# OM_HANDOFF_FILE and unmounts it again when OM asks with --release.
if [[ "${1:-}" == "--release" ]]; then
    printf 'released %s\n' "${2:-}" >>"${FIXTURE_LOG:?}"
    exit "${FIXTURE_RELEASE_EXIT:-0}"
fi
printf '%s\n' \
    "handoff_version=1" "kind=target-system" "target=${FIXTURE_TARGET:?}" \
    "username=${FIXTURE_USER:-alice}" "volumes=${FIXTURE_VOLUMES-omi-home,omi-root}" \
    >"${OM_HANDOFF_FILE:?}"
exit "${FIXTURE_EXIT_CODE:-0}"
