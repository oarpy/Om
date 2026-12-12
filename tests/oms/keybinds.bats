#!/usr/bin/env bats
# The default keybindings of the Oms shell (Dank Material Shell's, where its
# documentation states them), the starter files OMS leaves for each compositor,
# and oms-terminal, which Super+Enter runs. Nothing is started.

# Each @test runs in its own subshell, so exported test variables are local to
# it on purpose; some globals are read by the code under test.
# shellcheck disable=SC2016,SC2030,SC2031,SC2034

load ../test_helper

CONFIG="${BATS_TEST_DIRNAME}/../../modules/oms/shell/config/Config.qml"
STARTER="${BATS_TEST_DIRNAME}/../../modules/oms/appearance/oms-shell/starter"
WRAPPER="${BATS_TEST_DIRNAME}/../../modules/oms/packages/oms-terminal/system/usr/local/bin/oms-terminal"

setup() {
    om_test_env
}

# The shell's own binds and the `custom` list, whitespace removed, so JSON that
# spans lines can be matched as one string.
defaults() {
    awk '
        /readonly property var defaultOmsBinds/ { on = 1 }
        /function getOmsDefault/ { on = 0 }
        /property list<var> custom: \[/ { on = 1 }
        on && /^            \]$/ { on = 0 }
        on { print }
    ' "$CONFIG" | tr -d ' \n'
}

# "MODS+KEY" for every bind of the defaults, one per line.
combos() {
    defaults | grep -oE '"modifiers":\[[^]]*\],"key":"[^"]+"' \
        | sed -E 's/"modifiers":\[([^]]*)\],"key":"([^"]+)"/\1+\2/; s/"//g; s/,/-/g'
}

@test "keybinds: Super+Enter opens the terminal through oms-terminal" {
    defaults | grep -qF '"name":"OpenTerminal","keys":[{"modifiers":["SUPER"],"key":"RETURN"}],"actions":[{"dispatcher":"exec","argument":"oms-terminal"'
}

@test "keybinds: Super+Q and Alt+F4 close the window" {
    defaults | grep -qF '"name":"CloseWindow","keys":[{"modifiers":["SUPER"],"key":"Q"},{"modifiers":["ALT"],"key":"F4"}]'
    [[ "$(defaults)" != *'"modifiers":["SUPER"],"key":"C"'* ]]
}

@test "keybinds: the launcher is Super+Space; Super alone binds nothing" {
    defaults | grep -qF '"launcher":{"modifiers":["SUPER"],"key":"SPACE"'
    run ! grep -qF '"key":"Super_L"' <(defaults)
}

@test "keybinds: clipboard, lock, settings, wallpapers and overview follow DMS" {
    local text
    text="$(defaults)"
    [[ "$text" == *'"clipboard":{"modifiers":["SUPER"],"key":"V"'* ]]
    [[ "$text" == *'"lockscreen":{"modifiers":["SUPER","ALT"],"key":"L"'* ]]
    [[ "$text" == *'"config":{"modifiers":["SUPER"],"key":"COMMA"'* ]]
    [[ "$text" == *'"wallpapers":{"modifiers":["SUPER"],"key":"Y"'* ]]
    [[ "$text" == *'"overview":{"modifiers":["SUPER"],"key":"TAB"'* ]]
}

@test "keybinds: toggling a window to floating moved to Super+W, to make room for the launcher" {
    defaults | grep -qF '"name":"ToggleFloating","keys":[{"modifiers":["SUPER"],"key":"W"}]'
}

@test "keybinds: volume, brightness and media keys are still bound" {
    local key
    for key in XF86AudioRaiseVolume XF86AudioLowerVolume XF86AudioMute XF86MonBrightnessUp XF86MonBrightnessDown XF86AudioPlay; do
        defaults | grep -qF "\"key\":\"${key}\"" || { printf 'not bound: %s\n' "$key" >&2; return 1; }
    done
}

@test "keybinds: no key combination is bound twice in the defaults" {
    local duplicates
    duplicates="$(combos | sort | uniq -d)"
    [ -z "$duplicates" ] || { printf 'bound twice:\n%s\n' "$duplicates" >&2; return 1; }
    [ "$(combos | wc -l)" -gt 100 ]
}

@test "starters: each compositor gets a terminal, a close-window bind and the shell" {
    grep -qx 'exec-once = oms' "${STARTER}/hyprland/hyprland.conf"
    grep -qx 'bind = SUPER, RETURN, exec, oms-terminal' "${STARTER}/hyprland/hyprland.conf"
    grep -qx 'bind = SUPER, Q, killactive' "${STARTER}/hyprland/hyprland.conf"

    grep -qF 'hl.exec_cmd("oms")' "${STARTER}/hyprland/hyprland.lua"
    grep -qF 'hl.bind("SUPER + RETURN", hl.dsp.exec_cmd("oms-terminal"))' "${STARTER}/hyprland/hyprland.lua"
    grep -qF 'hl.bind("SUPER + Q", hl.dsp.window.close())' "${STARTER}/hyprland/hyprland.lua"

    grep -qx 'spawn-at-startup "oms"' "${STARTER}/niri/niri.kdl"
    grep -qF 'Mod+Return { spawn "oms-terminal"; }' "${STARTER}/niri/niri.kdl"
    grep -qF 'Mod+Q { close-window; }' "${STARTER}/niri/niri.kdl"
}

@test "starters: no key is bound twice inside one starter file" {
    local file
    for file in hyprland/hyprland.conf hyprland/hyprland.lua niri/niri.kdl; do
        local keys
        # Comment lines mention the keys too; only the binds count.
        keys="$(grep -vE '^[[:space:]]*(//|#|--)' "${STARTER}/${file}" \
            | grep -oE '(bind = [A-Z]+, [A-Za-z0-9]+|"SUPER \+ [A-Za-z0-9]+"|Mod\+[A-Za-z+]+)' | sort | uniq -d)"
        [ -z "$keys" ] || { printf '%s: %s\n' "$file" "$keys" >&2; return 1; }
    done
}

# --- oms-terminal -----------------------------------------------------------------

fake_terminals() {
    local name
    mkdir -p "${BATS_TEST_TMPDIR}/bin"
    for name in "$@"; do
        printf '%s\n' '#!/usr/bin/env bash' "printf '%s' \"${name} \$*\"" >"${BATS_TEST_TMPDIR}/bin/${name}"
        chmod +x "${BATS_TEST_TMPDIR}/bin/${name}"
    done
    export PATH="${BATS_TEST_TMPDIR}/bin:/usr/bin:/bin"
}

set_terminal() {
    mkdir -p "${XDG_CONFIG_HOME}/om"
    printf 'terminal=%s\n' "$1" >"${XDG_CONFIG_HOME}/om/oms.conf"
}

@test "oms-terminal: runs the terminal chosen in the setup wizard, with the arguments it gets" {
    fake_terminals kitty alacritty foot
    set_terminal alacritty
    run "$WRAPPER" --title demo
    [ "$status" -eq 0 ]
    [ "$output" = "alacritty --title demo" ]
}

@test "oms-terminal: without a choice, or when the chosen one is gone, the first installed one" {
    fake_terminals foot alacritty
    run "$WRAPPER"
    [ "$output" = "alacritty " ]
    set_terminal kitty
    run "$WRAPPER"
    [ "$output" = "alacritty " ]
}

@test "oms-terminal: only terminals of the catalog are ever run" {
    fake_terminals kitty
    printf '%s\n' '#!/usr/bin/env bash' 'touch "$HOME/pwned"' >"${BATS_TEST_TMPDIR}/bin/evil"
    chmod +x "${BATS_TEST_TMPDIR}/bin/evil"
    local value
    for value in evil 'evil;touch x' '../bin/evil' '$(touch x)' ''; do
        set_terminal "$value"
        run "$WRAPPER"
        [ "$output" = "kitty " ] || { printf 'ran something for: %s\n' "$value" >&2; return 1; }
    done
    [ ! -e "${HOME}/pwned" ]
}

@test "oms-terminal: no terminal is a clear error" {
    export PATH="${BATS_TEST_TMPDIR}/empty:/usr/bin:/bin"
    run "$WRAPPER"
    [ "$status" -eq 1 ]
    [[ "$output" == *"no terminal found"* ]]
}

@test "oms-terminal: is installed as a system file and the Oms shell requires it" {
    export OM_SYS_EUID=1000
    om_load_oms
    unset OMS_COMPONENT_PATHS
    oms::registry::load
    oms::component::inspect oms-shell
    [[ " ${OMS_INSPECT_SYSTEM[*]} " == *" /usr/local/bin/oms-terminal "* ]]
    [ -x "$WRAPPER" ]
    [ "$(oms::registry::get oms-shell requires)" = "desktop-base,oms-terminal" ]
}
