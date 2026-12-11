# Changelog

All notable changes to OM are documented here. Versions follow
[Semantic Versioning](https://semver.org).

## [Unreleased]

## [0.1.0] — Phase 1: OM Core

### Added

- `om` executable with the `list`, `run <id>`, `help` and `version` commands
  and an interactive main menu.
- Layered configuration (defaults, `/etc/om`, `~/.config/om`, environment),
  parsed safely without sourcing.
- Leveled file logging and an exit-code contract shared with modules.
- Module registry based on declarative `module.conf` manifests, with
  compatibility checks (API version, minimum OM version, root, required
  commands, environment).
- Dispatcher that runs modules as isolated child processes.
- Dependency-free Bash TUI with an interactive mode and a plain
  (pipe/test-friendly) mode.
- OMI and OMS placeholder modules that run on their own or from OM.
- bats test suites (core, omi, oms, integration) and lint/test scripts.
