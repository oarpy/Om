#!/usr/bin/env bash
# modules/omi/distros/archlinux/distro.sh — Arch Linux adapter hooks.
#
# Hooks are optional functions omi::distro::<id>::<hook>; the engine calls
# them through omi::distro::hook and treats a missing hook as "nothing to do".
#   configure_repos   prepare repositories in the live system before pacstrap
#   post_install      distribution-specific work after the base system

omi::distro::archlinux::configure_repos() {
    printf 'Arch Linux uses the repositories and mirror list of the live ISO.\n'
}

omi::distro::archlinux::post_install() {
    printf 'Nothing else to do for Arch Linux.\n'
}
