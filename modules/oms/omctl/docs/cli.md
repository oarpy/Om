# CLI reference

## Syntax

```text
omctl [--version|-v|version]
omctl [-c <path>] daemon
omctl subscribe
omctl <category> <action> [arguments...]
```

`-c` only affects the daemon and must appear before `daemon`. Run `omctl` with
no arguments to see the built-in summary. The CLI formats objects and lists as
indented JSON; scalar results are printed without quotes. A normal successful
operation prints `Success`.

## Windows

IDs are opaque strings. If an action accepts an optional ID and it is omitted,
it usually acts on the active window.

```sh
omctl window list
omctl window active
omctl window focus 0x123abc
omctl window focus-dir l             # l, r, u, d
omctl window close [id]
omctl window move r [id]
omctl window resize 1200 800 [id]
omctl window toggle-floating [id]
omctl window fullscreen 1 [id]
omctl window maximize 1 [id]
omctl window fake-fullscreen 1 [id]
omctl window pin 1 [id]
omctl window toggle-group [id]
omctl window group-nav f              # f/next or b/prev depending on backend
omctl window layout-prop scroller_proportion +0.1 [id]
omctl window move-pixel 100 80 [id]
omctl window move-to-workspace-silent 3 [id]
```

`fullscreen`, `maximize`, `fake-fullscreen`, and `pin` accept `1` to enable and
`0` to disable. `move` and `focus-dir` use `l`, `r`, `u`, or `d`. Size and
position are expressed in backend-defined pixels; see [Backends](compositors.md)
for differences. `layout-prop` is currently used only for Mango scroller layout
proportions.

## Workspaces and monitors

```sh
omctl workspace list
omctl workspace active
omctl workspace switch 3
omctl workspace switch r+1
omctl workspace move-to 4 [window-id]
omctl workspace toggle-special [name]

omctl monitor list
omctl monitor focus DP-1
omctl monitor move-to DP-1 [window-id]
omctl monitor set-dpms DP-1 0
```

To move a window silently, use `omctl window
move-to-workspace-silent <workspace> [window-id]`. Workspace IDs and semantics
may vary; Mango uses composite IDs of the form `<monitor>:<tag>`.

## Layouts and overview

```sh
omctl layout list
omctl layout current
omctl layout set scroller
omctl layout next                 # wraps by default
omctl layout prev 0               # does not wrap at the end
omctl overview toggle
```

`layout list` reports `compositor` and `source` (`dynamic` or `static`). niri's
list is static and `set` is not supported. `overview toggle` is implemented on
niri and Mango, but not Hyprland.

## Configuration and keybinds

```sh
omctl config get gaps.inner
omctl config set gaps.inner 8
omctl config batch '{"gaps.inner":8,"gaps.outer":12,"blur.enabled":true}'
omctl config apply '{"appearance":{"gaps":{"inner":8}}}'
omctl config raw-batch 'keyword general:gaps_in 8'
omctl config get-animations
omctl config bind-key SUPER Return 'exec kitty'
omctl config unbind-key SUPER Return
omctl config keybinds-batch '{"binds":[{"modifiers":["SUPER"],"key":"Return","dispatcher":"exec","argument":"kitty","enabled":true}],"unbinds":[]}'
omctl config reload
```

`config set` receives its value as CLI text; for `config batch`, JSON preserves
the value types. `config apply` receives a string containing a `ConfigUniversal`
object, not a file name. `raw-batch` is Hyprland-specific. Interactive changes
are not persisted to TOML: edit the config file to preserve them across daemon
restarts. `config reload` reloads the compositor's root config; it does not
read the TOML file again by itself.

## System and idle

```sh
omctl system execute 'notify-send hello'
omctl system get-cursor-position
omctl system switch-keyboard-layout [next|prev|<index>]
omctl system set-keyboard-layouts 'us,es' 'altgr-intl,'
omctl system get-capabilities
omctl system get-compositor
omctl system keymon-status
omctl system exit

omctl system idle-inhibit 1
omctl system idle-wait 30000
omctl system resume-wait 30000
omctl system is-idle 30000
omctl system input-idle-wait 30000
omctl system input-resume-wait 30000
omctl system is-input-idle 30000
omctl system is-inhibited

omctl system idle-monitor-create [timeout_ms] [respect_inhibitors 0|1] [enabled 0|1]
omctl system idle-monitor-update <id> [timeout_ms] [respect_inhibitors 0|1] [enabled 0|1]
omctl system idle-monitor-get <id>
omctl system idle-monitor-destroy <id>
omctl system idle-inhibitor-create [enabled 0|1]
omctl system idle-inhibitor-set <id> <0|1>
omctl system idle-inhibitor-get <id>
omctl system idle-inhibitor-destroy <id>
omctl system inhibit-system <0|1>
omctl system is-system-inhibited
omctl system app-inhibit-check [pattern...]
omctl system media-inhibit-check
```

Timeouts are in milliseconds. `idle-wait` and `resume-wait` respect idle
protocol inhibitors; `input-*` observes physical input and ignores them.
`idle-inhibit` manages a persistent compatibility Wayland inhibitor.
`inhibit-system` is different: it uses `systemd-inhibit` to block system sleep
or idle. The wait commands are blocking.

## Dark mode and brightness

```sh
omctl darkmode status
omctl darkmode on
omctl darkmode off
omctl darkmode toggle

omctl brightness list [monitor]
omctl brightness get <monitor>
omctl brightness set <monitor> <0..1>
omctl brightness set <0..1>          # all devices
omctl brightness adjust <monitor> <delta>
omctl brightness adjust <delta>      # all devices
omctl brightness save [monitor]
omctl brightness restore [monitor]
```

Brightness is normalized to a value between `0` and `1`; `adjust` accepts a
positive or negative delta. Common names include `backlight`,
`backlight-<device>`, and `ddc-<bus>`. See [System services](services.md) for
permissions, dependencies, and persistence.

## Applications and icons

```sh
omctl application list
omctl application search firefox
omctl application get org.mozilla.firefox.desktop
omctl application top
omctl application launch org.mozilla.firefox.desktop
omctl application launch org.mozilla.firefox.desktop <action-id>
omctl icon resolve firefox [48]
```

`application top` returns the full usage ranking from the CLI; a limit can
only be specified through IPC. The RPC also supports identity resolution and
explicit usage recording.

## Notifications and events

```sh
omctl notification list
omctl notification history
omctl notification active
omctl notification dismiss <id>
omctl notification close <id>
omctl notification delete <id>
omctl subscribe
```

`close` and `dismiss` remove a notification from the active list but keep it in
history. `delete` also removes it from history. The CLI does not expose every
notification method or any tray methods; they are available through the IPC
API documented in [IPC API](ipc-api.md).
