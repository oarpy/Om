#!/usr/bin/env bash
# scripts/shell-wallpapers.sh — renders the wallpapers of the four Oms themes.
# Requires: Bash >= 4.4, rsvg-convert (librsvg), sed.
# Usage: scripts/shell-wallpapers.sh
#
# Each wallpaper is an original background plus the Om logo from
# shared/assets/brand/, following the brand guide (colour logo on ink or bone,
# one-colour white on dark backgrounds). The Oms shell derives its colours
# from the wallpaper, so these four images are what defines the four themes.
#
# Output: modules/oms/shell/assets/wallpapers_example/oms-<theme>.png

set -Euo pipefail

readonly WIDTH=2560 HEIGHT=1440
readonly LOGO_HEIGHT=560

root="$(cd -- "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")/.." && pwd -P)" || exit 1
brand="${root}/shared/assets/brand"
out="${root}/modules/oms/shell/assets/wallpapers_example"

command -v rsvg-convert >/dev/null 2>&1 || { printf 'shell-wallpapers: rsvg-convert not found\n' >&2; exit 1; }
mkdir -p -- "$out"
work="$(mktemp -d)" || exit 1
trap 'rm -rf -- "$work"' EXIT

# Prints the stacked logo (viewBox 0 0 256 344) centred as a nested <svg>.
logo() {
    local file="$1" width x y
    width=$(( LOGO_HEIGHT * 256 / 344 ))
    x=$(( (WIDTH - width) / 2 ))
    y=$(( (HEIGHT - LOGO_HEIGHT) / 2 ))
    printf '<svg x="%d" y="%d" width="%d" height="%d" viewBox="0 0 256 344">' "$x" "$y" "$width" "$LOGO_HEIGHT"
    sed -E -e 's/^<svg[^>]*>//' -e 's#</svg>[[:space:]]*$##' -e 's#<title>[^<]*</title>##' -- "$file"
    printf '</svg>'
}

# Four horizontal stripes across the middle of the screen.
stripes() {
    local -i top=432 band=144 i=0
    local color
    for color in "$@"; do
        printf '<rect x="0" y="%d" width="%d" height="%d" fill="%s"/>' "$(( top + band * i ))" "$WIDTH" "$band" "$color"
        i+=1
    done
}

# One flowing band from a given height down to the bottom edge.
wave() {
    local -i y="$1" swing="$2"
    printf '<path fill="%s" d="M0,%d C640,%d 1280,%d 1920,%d C2240,%d 2400,%d 2560,%d L2560,1440 L0,1440 Z"/>' \
        "$3" "$y" "$(( y - swing ))" "$(( y + swing ))" "$y" "$(( y - swing / 2 ))" "$(( y - swing / 3 ))" "$(( y + swing / 4 ))"
}

render() {
    local name="$1" body="$2"
    printf '<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="%d" viewBox="0 0 %d %d">%s</svg>\n' \
        "$WIDTH" "$HEIGHT" "$WIDTH" "$HEIGHT" "$body" >"${work}/${name}.svg"
    rsvg-convert --width "$WIDTH" --height "$HEIGHT" --output "${out}/${name}.png" "${work}/${name}.svg"
    printf 'rendered %s\n' "${out#"${root}/"}/${name}.png"
}

background() {
    printf '<rect width="%d" height="%d" fill="%s"/>' "$WIDTH" "$HEIGHT" "$1"
}

# Red: flowing warm bands, white logo.
render oms-red "$(
    background '#2a0700'
    wave 120 260 '#5c0f04'
    wave 330 -220 '#8c1a08'
    wave 560 240 '#b8290d'
    wave 800 -200 '#6e1305'
    wave 1010 180 '#d4461a'
    wave 1210 -140 '#3d0a02'
    logo "${brand}/variants/om-stacked-white.svg"
)"

# Mono: black with barely visible bands, white logo.
render oms-mono "$(
    background '#000000'
    wave 220 240 '#0d0d0d'
    wave 520 -220 '#151515'
    wave 860 200 '#0a0a0a'
    wave 1140 -160 '#111111'
    logo "${brand}/variants/om-stacked-white.svg"
)"

# Retro dark: Gruvbox stripes on its dark background, colour logo.
render oms-retro-dark "$(
    background '#282828'
    stripes '#689d6a' '#458588' '#d79921' '#cc241d'
    logo "${brand}/svg/om-stacked.svg"
)"

# Retro light: Gruvbox bright stripes on its light background, colour logo.
render oms-retro-light "$(
    background '#ebdbb2'
    stripes '#8ec07c' '#83a598' '#fabd2f' '#fb4934'
    logo "${brand}/svg/om-stacked.svg"
)"
