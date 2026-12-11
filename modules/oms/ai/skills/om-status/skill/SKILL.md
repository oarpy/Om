---
name: om-status
description: Report the state of the OM ecosystem on this machine (modules, desktop environments, AI setup). Use when the user asks what OM or OmShell has installed or configured.
---

# OM status

Collect the state with these read-only commands and summarize it for the user:

1. `om list` shows the modules OM discovered and whether each one can run.
2. `om run oms status` shows the distribution, the running and installed
   desktop environments, the AI agents, Engram, and the state of every
   OmShell component.

Rules:

- Run only these two commands. Do not install, apply or change anything.
- If `om` is not found, say that OM is not installed and stop.
- Quote the lines you rely on, and say so when something is not shown.
