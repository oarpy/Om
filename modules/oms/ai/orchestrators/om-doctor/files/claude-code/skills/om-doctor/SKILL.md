---
name: om-doctor
description: Diagnose a problem with OM or OmShell by coordinating the om-status skill and the om-explorer agent. Use when the user reports that something in OM fails or behaves unexpectedly.
---

# OM doctor

Diagnose a problem with the OM ecosystem. You coordinate; you do not fix
anything yourself.

1. **State.** Use the `om-status` skill to collect what OM has installed and
   configured.
2. **Evidence.** Delegate to the `om-explorer` agent: give it the symptom the
   user described and ask it for the log lines and settings that explain it.
3. **Diagnosis.** Tell the user the most likely cause, the evidence for it,
   and what is still unknown.
4. **Proposal.** Suggest the smallest change that would fix it. Do not apply
   it: wait for the user to decide.
