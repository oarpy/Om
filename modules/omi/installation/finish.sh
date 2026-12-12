#!/usr/bin/env bash
# modules/omi/installation/finish.sh — environment, distro extras, finalize.

# Copies the profile's files/ tree into the target (mode 0644) and enables
# its services. Profile files are configuration, never secrets.
omi::install::step::environment() {
    local environment files_dir file relative content
    local -a services=() files=()

    environment="$(omi::plan::get environment)"
    files_dir="${OMI_DIR}/environments/${environment}/files"

    if [[ -d "$files_dir" ]]; then
        mapfile -t files < <(cd -- "$files_dir" && find . -type f | sort)
    fi
    for file in "${files[@]}"; do
        relative="${file#./}"
        if ! om::validate::relative_path "$relative"; then
            om::log::error "environment: unsafe file path '${relative}' in ${files_dir}"
            return 1
        fi
        content="$(<"${files_dir}/${relative}")"
        omi::install::write_file "/${relative}" 0644 "${content}"$'\n' || return 1
    done

    omi::install::keyboard || return 1

    omi::catalog::split "$(omi::catalog::env "$environment" services)" services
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
    if omi::handoff::wanted; then
        # OM Core finishes the setup and asks for `omi --release` afterwards.
        omi::handoff::write
        return
    fi
    om::exec::run -- umount -R "$OMI_TARGET" || return 1
    if [[ "$(omi::plan::get encrypt)" == "true" ]]; then
        if omi::install::has_home_disk; then
            om::exec::run -- cryptsetup close "$OMI_LUKS_HOME_NAME" || return 1
        fi
        om::exec::run -- cryptsetup close "$OMI_LUKS_NAME" || return 1
    fi
}
