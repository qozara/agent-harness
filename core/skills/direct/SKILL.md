---
name: direct
description: Minimal, surgical execution mode that bypasses heavy SDLC ceremony (plans, unsolicited subagents, and pre-deploy gates). Invoke via /direct or automatically for formatting, copy tweaks, and narrowly scoped instructions.
---

# Direct Execution Mode (`/direct`)

Execute the user's literal instructions with minimal token and time overhead, bypassing the full 4-phase SDLC pipeline.

> **Feedback Trace Invariant:** Every response in Direct mode must start on line 1 with:
> `> 🧭 [rules: agent-orchestration, sdlc-lifecycle-gates | skill: direct | agent: <role>]`

## Execution Protocol
1. **Strict Scope Adherence:** Perform *only* the edits, commands, or formatting explicitly requested in the prompt.
2. **Antigravity Adapter Note:** When running in Antigravity `Orchestrator (Carbon/Argon)` Plan Mode, immediately invoke `exit_plan_mode` with a 1-sentence plan so `Gemini 4 Hydrogen` performs the surgical edit directly.
3. **No Unsolicited Ceremony:**
   - **Skip** formal planning documents and OpenSpec proposals.
   - **Skip** unsolicited subagent delegation *unless* the user explicitly names a subagent or skill in their prompt.
   - **Skip** full `/predeploy-gate` (`verify-gates.sh`) execution unless requested.
4. **Integrity Preserved:** Never leak absolute workstation paths or secrets (`.env*`), and respect any `@agent` or domain skill explicitly referenced by the user.
