# OM AI subsystem

The AI subsystem is part of OMS but independent of the desktop: it sets up
**AI coding agents** that are already installed. It needs no desktop
environment and none of the desktop components need it.

> **Status: phase 5, infrastructure.** OMS can install skills, agents and
> orchestrators into Claude Code and OpenCode, install Engram pinned and
> verified, and connect Engram to each agent after asking. The catalog holds
> **one minimal example of each kind**; the real catalog is still to be
> defined. Nothing has been applied to a real agent configuration yet: the
> flows are covered by tests with doubles and by read-only runs.

Open it from **OmShell > AI**, or see its state with `om run oms status`.

## Concepts

| Concept | What it is | Where it lives |
|---|---|---|
| Target | an AI coding agent OMS can set up | `modules/oms/ai/targets/<id>/target.conf` |
| Skill | reusable capability and instructions | `modules/oms/ai/skills/<id>/` |
| Agent | specialized agent with one responsibility | `modules/oms/ai/agents/<id>/` |
| Orchestrator | coordinates agents and skills | `modules/oms/ai/orchestrators/<id>/` |
| Engram | persistent memory for the agents | `modules/oms/ai/engram/` |

Skills, agents, orchestrators and Engram are ordinary
[OMS components](oms.md#components). They get the same inspection, apply,
backups, requirements and dry run as everything else. OMS does not install
the AI coding agents themselves.

## Targets

| Target | Detected by | Skills | Agents |
|---|---|---|---|
| Claude Code | `claude` | `~/.claude/skills/<id>/` | `~/.claude/agents/<id>.md` |
| OpenCode | `opencode` | `~/.config/opencode/skills/<id>/` | `~/.config/opencode/agents/<id>.md` |

A target is **active** when its command is installed and the user has not
excluded it. **OmShell > AI > AI agents** toggles the exclusion, which is
stored in the `ai_targets` setting:

| `ai_targets` | Meaning |
|---|---|
| empty | every installed target |
| `none` | no target |
| `claude-code,opencode` | only the listed targets |

OpenCode also reads `~/.claude/skills`. When both targets are active, a skill
is installed once, under `~/.claude/skills`, so OpenCode does not see it
twice. The target definition expresses this with `skills_via=claude-code`.

`target.conf` fields: `id`, `name`, `order`, `command`, `root`, `skills_dir`,
`agents_dir`, and optionally `skills_via`, `engram_setup`, `engram_config`
and `engram_key`. Paths may use `${HOME}` and `${XDG_CONFIG_HOME}`; nothing
else is expanded. A new agent is added with a new directory, without code
changes.

## Assets

An asset is a component directory whose `type` is `skill`, `agent` or
`orchestrator`:

```text
<id>/
├── component.conf            id, type, name, description, order, available, [requires]
├── skill/...                 -> <skills_dir>/<id>/...   (one format for every agent)
├── agent/<target>.md         -> <agents_dir>/<id>.md    (one file per agent)
└── files/<target>/...        -> <root>/...              (anything else, per agent)
```

- A **skill** is a directory with `SKILL.md` (`name` and `description` in
  its frontmatter). Both agents read the same format.
- An **agent** definition differs per agent, so each target has its own
  file. A target without a file is skipped.
  - Claude Code: frontmatter `name`, `description`, optional `tools`, `model`.
  - OpenCode: frontmatter `description`, `mode`, optional `permissions`.
- An **orchestrator** usually requires the skills and agents it coordinates
  (`requires=`) and ships its entry point through `files/<target>/`.

Files are installed for every active target. Applying an asset when no
target is active is refused with a reason. A file that already exists and
differs is backed up before it is replaced.

### Examples shipped

| Asset | Kind | What it does |
|---|---|---|
| `om-status` | skill | reports what OM has installed, using `om list` and `om run oms status` |
| `om-explorer` | agent | read-only investigator of OM's log and settings |
| `om-doctor` | orchestrator | diagnoses an OM problem using the two above; proposes a fix and waits |

They are examples of the format, not a catalog.

### om-omakase

`om-omakase` is a mini agent for the [Oms shell](oms.md#oms-shell): you say
what you want changed on the desktop, in plain words, and it does it. For
example "retro light theme", "move the bar to the bottom", "rounder corners"
or "lower the brightness a bit".

The idea comes from [Makase for Omarchy](https://github.com/itsthecsguy/omarchy-makase).
That project runs a small local model inside an Omarchy plugin; `om-omakase`
is an agent definition for Claude Code and OpenCode and shares no code or
model with it.

How it behaves:

1. It maps the request to a **fixed list of allowed actions**. Up to three
   changes per request.
2. It shows a plan with the exact command, or the file, key, old and new
   value, and asks "Apply? (yes / no)".
3. It applies the plan only after a yes, one change at a time.
4. "undo" reverses the last plan.
5. A request outside the list changes nothing, and it says so.

What it may touch:

| Area | Actions |
|---|---|
| Themes and wallpaper | `oms wallpaper` with the four Oms wallpapers and the eight colour schemes; `oms preset` |
| Settings | a fixed set of keys in `~/.config/oms/config/bar.json`, `dock.json` and `theme.json` (position, pinning, light and OLED mode, rounding, font size, animation speed) |
| Shell actions | `oms toggle bar`, `oms run <command>`, `oms brightness`, `oms screen`, `oms lock`, `oms reload` |

It never uses `sudo`, installs packages, or writes outside
`~/.config/oms/config/` and its undo folder (`~/.local/state/om/omakase/`).

A test checks that every command, colour scheme and settings key the agent
is allowed to use really exists in the shell's sources. The agent itself has
not been run against a live shell. In Claude Code the
orchestrator is a skill (`/om-doctor`); in OpenCode it is a primary agent.

## Engram

[Engram](https://github.com/Gentleman-Programming/engram) (MIT) is persistent
memory for AI coding agents: one static binary, a local SQLite database in
`~/.engram`, and an MCP server. Its cloud sync is optional and off by
default.

**Installation.** The `engram` component installs release **3.7.2**:

| Piece | Source | Pinned by |
|---|---|---|
| `engram` → `/usr/local/bin/engram` | `engram_3.7.2_linux_<arch>.tar.gz` from the GitHub release | SHA-256 from the release's `checksums.txt` |
| `jq`, `curl` | official repositories | pacman |

The archive is downloaded over https, checked against the pinned SHA-256
and unpacked; only the `engram` binary is installed. x86_64 and aarch64 are
supported.

**Connection.** Engram connects itself to an agent with
`engram setup <agent>`, which edits that agent's configuration. OMS never
edits those files. **OmShell > AI > Engram > Connect to …** shows the command
and the file it changes, asks for confirmation, and runs it in the normal
terminal, because Engram may ask questions.

| Target | Command OMS runs | Where the MCP entry ends up |
|---|---|---|
| Claude Code | `engram setup claude-code` | `~/.claude.json`, under `mcpServers` |
| OpenCode | `engram setup opencode` | `~/.config/opencode/opencode.json`, under `mcp` |

The connection state shown in the menu and in `status` is read from those
files with `jq`:

- `connected`: an `engram` server is registered
- `not connected`: the file is missing or has no such entry
- `unknown`: the file cannot be read as JSON, for example `opencode.jsonc`
  with comments

## Layout

```text
modules/oms/ai/
├── targets.sh               the AI agents: detection, active set
├── assets.sh                maps asset files to every active agent
├── engram.sh                connection state and `engram setup`
├── targets/<id>/target.conf
├── skills/<id>/  agents/<id>/  orchestrators/<id>/
└── engram/                  the Engram component (pinned download)
```

The menu is `modules/oms/tui/ai.sh`.

### Test hooks

| Variable | Default |
|---|---|
| `OMS_AI_TARGETS_DIR` | `modules/oms/ai/targets` |

The tests use the real target definitions with their commands replaced by
fake ones, and a fake `engram`, so the agents installed on the host never
change a result.

## Open points

- The catalog of skills, agents and orchestrators is not defined beyond the
  examples and `om-omakase`.
- `om-omakase` follows written rules; nothing technical stops the AI agent
  from ignoring them. Its Claude Code definition only has the `Bash` and
  `Read` tools.
- Nothing has been applied to a real Claude Code or OpenCode configuration.
- `engram setup` was not run for real; what it writes is taken from
  Engram's documentation.
- Only Claude Code and OpenCode are targets. Engram supports more agents.
- There is no removal: OMS does not delete installed assets or disconnect
  Engram.
