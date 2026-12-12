#!/usr/bin/env bash
# modules/omi/tui/steps/sizes.sh — how much of each disk the partitions use.
# Step contract: return 0 = next, 1 = back/cancel, 3 = nothing to ask (skip).
#
# By default the root partition takes the rest of the system disk and, when
# /home has its own disk, /home takes the whole of it. Choosing sizes makes
# them smaller; what is left stays unallocated. Sizes are whole GiB between
# the smallest OMI accepts and what the disk holds.

# labels/enabled/hints are passed by name to om::nav::menu (namerefs).
# shellcheck disable=SC2034
omi::step::sizes() {
    local choice root_dev home_dev root_gib home_gib hint
    local -a labels=() enabled=() hints=()

    omi::disks::probe || true
    if ! root_dev="$(omi::disks::find_by_id "$(omi::plan::get disk)")"; then
        return 3
    fi
    home_dev="$(omi::disks::find_by_id "$(omi::plan::get home_disk)")" || home_dev=""

    hint="The root partition takes the rest of the disk"
    [[ -n "$home_dev" ]] && hint+=", /home the whole home disk"
    labels=("Use all the space" "Choose the sizes")
    enabled=(1 1)
    hints=("$hint" "Smaller partitions; the rest of the disk stays unallocated")
    om::nav::menu choice "$(omi::wizard::heading "Partition sizes")" "$(omi::wizard::subtitle)" \
        labels enabled hints || return 1

    if (( choice == 0 )); then
        omi::plan::set root_size ""
        omi::plan::set home_size ""
        return 0
    fi

    root_gib="$(omi::step::_ask_size "Root partition (/)" "$OMI_MIN_ROOT_GIB" \
        "$(omi::layout::max_root_gib "$root_dev")" "$(omi::plan::get root_size)")" || return 1
    if [[ -n "$home_dev" ]]; then
        home_gib="$(omi::step::_ask_size "Home partition (/home)" "$OMI_MIN_HOME_GIB" \
            "$(omi::layout::max_home_gib "$home_dev")" "$(omi::plan::get home_size)")" || return 1
    else
        home_gib=""
    fi
    omi::plan::set root_size "$root_gib"
    omi::plan::set home_size "$home_gib"
}

# omi::step::_ask_size <what> <min> <max> <current> — prints the chosen GiB.
omi::step::_ask_size() {
    local what="$1" answer=""

    OMI_SIZE_MIN="$2"
    OMI_SIZE_MAX="$3"
    if (( OMI_SIZE_MAX < OMI_SIZE_MIN )); then
        om::ui::error "Partition sizes" "${what} cannot be made smaller: the disk holds at most ${OMI_SIZE_MAX} GiB." >&2
        return 1
    fi
    # The prompt goes to the terminal; only the answer is printed on stdout.
    om::ui::input answer "$(omi::wizard::heading "Partition sizes")" \
        "${what} size in GiB (${OMI_SIZE_MIN} to ${OMI_SIZE_MAX})" "${4:-$OMI_SIZE_MAX}" \
        omi::validate::size_in_range "Enter a whole number of GiB from ${OMI_SIZE_MIN} to ${OMI_SIZE_MAX}" >&2 || return 1
    printf '%s' "$answer"
}
