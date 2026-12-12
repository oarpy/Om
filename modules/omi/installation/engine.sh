#!/usr/bin/env bash
# modules/omi/installation/engine.sh — runs the installation steps in order.
# Requires: Bash >= 4.4, OM shared layer, OMI plan/disks files and the
#           installation step files.
#
# Each step is a function omi::install::step::<name> returning 0 on success.
# While it runs, the transcript file receives everything: step output, the
# "[dry-run] ..." lines in simulation, command output and OMI's log lines.
# The screen only shows progress. On failure the engine stops, unmounts the
# target and closes the LUKS volume.
#
# Public API:
#   omi::install::run       0 on success; sets OMI_TRANSCRIPT and, on
#                           failure, OMI_INSTALL_FAILED_STEP
#   OMI_INSTALL_STEPS, OMI_INSTALL_TITLES

[[ -n "${__OMI_INSTALL_ENGINE_LOADED:-}" ]] && return 0
__OMI_INSTALL_ENGINE_LOADED=1

readonly -a OMI_INSTALL_STEPS=(
    preflight partition encrypt format mount repositories packages fstab
    system users bootloader environment post_install finalize
)
declare -grA OMI_INSTALL_TITLES=(
    [preflight]="Checking the system"
    [partition]="Partitioning the disk"
    [encrypt]="Encrypting the root partition"
    [format]="Creating file systems"
    [mount]="Mounting file systems"
    [repositories]="Preparing repositories"
    [packages]="Installing packages (this can take several minutes)"
    [fstab]="Writing the file system table"
    [system]="Configuring the system"
    [users]="Creating the user account"
    [bootloader]="Installing the boot loader"
    [environment]="Configuring the environment"
    [post_install]="Distribution-specific setup"
    [finalize]="Finishing"
)

OMI_TRANSCRIPT=""
OMI_INSTALL_FAILED_STEP=""

omi::install::_new_transcript() {
    local dir stamp
    dir="$(omi::config::transcript_dir)"
    printf -v stamp '%(%Y%m%d-%H%M%S)T' -1
    (umask 077 && mkdir -p -- "$dir") || return 1
    OMI_TRANSCRIPT="${dir}/install-${stamp}.log"
    (umask 077 && : >"$OMI_TRANSCRIPT") || return 1
}

# Leaves no mounts or open volumes behind after a failure.
omi::install::cleanup() {
    printf 'Cleaning up after the failure.\n'
    if om::exec::is_dry_run || mountpoint -q -- "$OMI_TARGET" 2>/dev/null; then
        om::exec::run -- umount -R "$OMI_TARGET" || true
    fi
    if [[ "$(omi::plan::get encrypt)" == "true" ]]; then
        # /home first: it is opened after the root volume.
        if omi::install::has_home_disk \
            && { om::exec::is_dry_run || [[ -e "/dev/mapper/${OMI_LUKS_HOME_NAME}" ]]; }; then
            om::exec::run -- cryptsetup close "$OMI_LUKS_HOME_NAME" || true
        fi
        if om::exec::is_dry_run || [[ -e "/dev/mapper/${OMI_LUKS_NAME}" ]]; then
            om::exec::run -- cryptsetup close "$OMI_LUKS_NAME" || true
        fi
    fi
}

omi::install::run() {
    local step title heading rc previous_log
    local -i index=0 total=${#OMI_INSTALL_STEPS[@]}

    OMI_INSTALL_FAILED_STEP=""
    if ! omi::install::_new_transcript; then
        om::log::error "install: cannot create a transcript in $(omi::config::transcript_dir)"
        OMI_INSTALL_FAILED_STEP="transcript"
        return 1
    fi

    heading="Installing $(omi::catalog::distro "$(omi::plan::get distro)" name)"
    om::exec::is_dry_run && heading="Simulating the installation"
    om::log::info "install: started ($(omi::wizard::subtitle)); transcript ${OMI_TRANSCRIPT}"

    # Route OMI's log and command output into the transcript while installing.
    previous_log="$(om::log::file)"
    om::log::init "$OMI_TRANSCRIPT" || true
    omi::install::_steps "$heading" "$total"
    rc=$?
    om::log::init "$previous_log" || true

    if (( rc == 0 )); then
        om::log::info "install: finished; transcript ${OMI_TRANSCRIPT}"
    else
        om::log::error "install: failed at ${OMI_INSTALL_FAILED_STEP}; transcript ${OMI_TRANSCRIPT}"
    fi
    return "$rc"
}

omi::install::_steps() {
    local heading="$1" total="$2" step title rc
    local -i index=0

    for step in "${OMI_INSTALL_STEPS[@]}"; do
        index+=1
        title="${OMI_INSTALL_TITLES[$step]}"
        om::ui::progress "$heading" "$index" "$total" "$title"
        om::log::info "install: step ${index}/${total} ${step}"
        printf '\n== [%d/%d] %s ==\n' "$index" "$total" "$title" >>"$OMI_TRANSCRIPT"

        "omi::install::step::${step}" >>"$OMI_TRANSCRIPT" 2>&1
        rc=$?
        if (( rc != 0 )); then
            OMI_INSTALL_FAILED_STEP="$step"
            om::log::error "install: step ${step} failed (exit ${rc})"
            printf 'Step failed (exit %d).\n' "$rc" >>"$OMI_TRANSCRIPT"
            omi::install::cleanup >>"$OMI_TRANSCRIPT" 2>&1
            return 1
        fi
    done

    return 0
}
