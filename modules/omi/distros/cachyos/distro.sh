#!/usr/bin/env bash
# modules/omi/distros/cachyos/distro.sh — CachyOS adapter hooks.
#
# Follows the MANUAL method of the CachyOS wiki ("Adding Our Repositories to
# an Existing Arch Linux Install", wiki.cachyos.org/features/optimized_repos)
# instead of running the cachyos-repo.sh script, because OM never executes
# unverified remote scripts:
#   1. import and locally sign the CachyOS key
#   2. bootstrap the [cachyos] repository, install the keyring and mirror
#      lists from it (pacman verifies them with that key)
#   3. place the repositories for the CPU level above [core] and let pacman
#      accept that level's packages (Architecture option)
# The same repositories and architectures are written to the new system's
# pacman.conf.
#
# Test hooks: OMI_LDSO (dynamic loader used to read the CPU level),
# OMI_LIVE_PACMAN_CONF (pacman.conf of the live system).

readonly OMI_CACHYOS_KEY="F3B607488DB35A47"
readonly OMI_CACHYOS_KEYSERVER="keyserver.ubuntu.com"
# shellcheck disable=SC2016 # $arch and $repo are expanded by pacman
readonly OMI_CACHYOS_BOOTSTRAP_SERVER='https://mirror.cachyos.org/repo/$arch/$repo'
readonly -a OMI_CACHYOS_BOOTSTRAP_PACKAGES=(
    cachyos-keyring cachyos-mirrorlist cachyos-v3-mirrorlist cachyos-v4-mirrorlist
)

omi::distro::cachyos::live_pacman_conf() {
    printf '%s' "${OMI_LIVE_PACMAN_CONF:-/etc/pacman.conf}"
}

# Prints v4, v3 or x86-64. glibc's loader reports the supported levels; v4 is
# only used when AVX-512 is really present (the CachyOS wiki warns that some
# Intel CPUs report v4 without being able to run AVX-512).
omi::distro::cachyos::cpu_level() {
    local ldso="${OMI_LDSO:-/lib/ld-linux-x86-64.so.2}" report="" flags=""

    report="$("$ldso" --help 2>/dev/null)" || report=""
    if [[ -r "${OM_SYS_CPUINFO:-/proc/cpuinfo}" ]]; then
        flags="$(grep -m1 '^flags' "${OM_SYS_CPUINFO:-/proc/cpuinfo}" 2>/dev/null)" || flags=""
    fi

    if [[ "$report" == *"x86-64-v4 (supported"* && " ${flags} " == *" avx512f "* ]]; then
        printf 'v4'
    elif [[ "$report" == *"x86-64-v3 (supported"* ]]; then
        printf 'v3'
    else
        printf 'x86-64'
    fi
}

# omi::distro::cachyos::architectures <level> — pacman's Architecture option.
# The optimized repositories publish x86_64_v3 / x86_64_v4 packages, which the
# live system's pacman (Arch's) installs only when that architecture is listed;
# the wiki's manual method gets there by installing CachyOS's own pacman, which
# checks the CPU by itself.
omi::distro::cachyos::architectures() {
    case "$1" in
        v4) printf 'x86_64 x86_64_v3 x86_64_v4' ;;
        v3) printf 'x86_64 x86_64_v3' ;;
        *) printf 'auto' ;;
    esac
}

# omi::distro::cachyos::config_for <pacman.conf text> <level>
#   Prints the configuration with the level's repositories and architectures.
omi::distro::cachyos::config_for() {
    local conf="$1" level="$2" content

    content="$(omi::pacman::with_repos "$conf" "$(omi::distro::cachyos::repo_block "$level")")" || return 1
    omi::pacman::with_architecture "$content" "$(omi::distro::cachyos::architectures "$level")"
}

# omi::distro::cachyos::repo_block <level> — final repository sections.
omi::distro::cachyos::repo_block() {
    local level="$1" repo

    if [[ "$level" == "v3" || "$level" == "v4" ]]; then
        for repo in "cachyos-${level}" "cachyos-core-${level}" "cachyos-extra-${level}"; do
            printf '[%s]\nInclude = /etc/pacman.d/cachyos-%s-mirrorlist\n\n' "$repo" "$level"
        done
    fi
    printf '[cachyos]\nInclude = /etc/pacman.d/cachyos-mirrorlist\n'
}

omi::distro::cachyos::configure_repos() {
    local level conf_file conf content

    level="$(omi::distro::cachyos::cpu_level)"
    conf_file="$(omi::distro::cachyos::live_pacman_conf)"
    printf 'CachyOS repositories for CPU level: %s\n' "$level"

    conf="$(<"$conf_file")" || { om::log::error "cachyos: cannot read ${conf_file}"; return 1; }

    om::exec::run -- pacman-key --recv-keys "$OMI_CACHYOS_KEY" --keyserver "$OMI_CACHYOS_KEYSERVER" || return 1
    om::exec::run -- pacman-key --lsign-key "$OMI_CACHYOS_KEY" || return 1

    content="$(omi::pacman::with_repos "$conf" \
        "[cachyos]"$'\n'"Server = ${OMI_CACHYOS_BOOTSTRAP_SERVER}")" || return 1
    omi::install::write_live_file "$conf_file" 0644 "${content}"$'\n' || return 1
    om::exec::run -- pacman -Sy --noconfirm --needed "${OMI_CACHYOS_BOOTSTRAP_PACKAGES[@]}" || return 1

    content="$(omi::distro::cachyos::config_for "$conf" "$level")" || return 1
    omi::install::write_live_file "$conf_file" 0644 "${content}"$'\n' || return 1
    om::exec::run -- pacman -Sy
}

omi::distro::cachyos::post_install() {
    local level target_conf conf content

    level="$(omi::distro::cachyos::cpu_level)"
    target_conf="${OMI_TARGET}/etc/pacman.conf"
    if [[ -r "$target_conf" ]]; then
        conf="$(<"$target_conf")"
    elif om::exec::is_dry_run; then
        # Simulation: the target does not exist; use the live file as template.
        conf="$(<"$(omi::distro::cachyos::live_pacman_conf)")" || return 1
    else
        om::log::error "cachyos: ${target_conf} not found"
        return 1
    fi

    content="$(omi::distro::cachyos::config_for "$conf" "$level")" || return 1
    omi::install::write_file /etc/pacman.conf 0644 "${content}"$'\n' || return 1
    omi::install::chroot pacman-key --populate archlinux cachyos
}
