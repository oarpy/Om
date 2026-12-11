#!/usr/bin/env bash
# modules/omi/installation/finish.sh — environment, distro extras, finalize.

omi::install::step::environment() {
    local -a services=()

    omi::catalog::split "$(omi::catalog::env "$(omi::plan::get environment)" services)" services
    if (( ${#services[@]} == 0 )); then
        printf 'No services to enable for this environment.\n'
        return 0
    fi
    omi::install::chroot systemctl enable "${services[@]}"
}

omi::install::step::post_install() {
    omi::distro::hook post_install
}

omi::install::step::finalize() {
    if [[ -n "${OMI_TRANSCRIPT:-}" ]]; then
        om::exec::run -- install -D -m 0600 "$OMI_TRANSCRIPT" "${OMI_TARGET}/var/log/omi/install.log" \
            || om::log::warn "could not copy the transcript to the new system"
    fi
    om::exec::run -- umount -R "$OMI_TARGET" || return 1
    if [[ "$(omi::plan::get encrypt)" == "true" ]]; then
        om::exec::run -- cryptsetup close "$OMI_LUKS_NAME" || return 1
    fi
}
