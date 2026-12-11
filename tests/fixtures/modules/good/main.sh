#!/usr/bin/env bash
# Test fixture: prints the environment contract it received from OM.
printf "OM_MODULE_ID=%s\n" "${OM_MODULE_ID:-}"
printf "OM_LAUNCHED_BY=%s\n" "${OM_LAUNCHED_BY:-}"
printf "OM_LIB_DIR=%s\n" "${OM_LIB_DIR:-}"
printf "OM_API_VERSION=%s\n" "${OM_API_VERSION:-}"
printf "OM_MODULE_DIR=%s\n" "${OM_MODULE_DIR:-}"
printf "ARGS=%s\n" "$*"
exit "${FIXTURE_EXIT_CODE:-0}"
