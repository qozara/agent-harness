---
name: predeploy-gate
description: Runs deterministic pre-deploy quality gates (branch policy, path/artifact leakage, Gitleaks secrets, TypeScript typecheck, lint, npm audit, Semgrep SAST, tests, and build). Use before completing any feature, refactoring, or bug fix, or invoke directly via /predeploy-gate.
---

# Deterministic Pre-Deploy Verification Gate (`/predeploy-gate`)

Executes the bundled black-box verification script to deterministically validate all repository invariants before completing a task or pushing a branch.

> **Feedback Trace Invariant:** Every response during gate execution must start on line 1 with:
> `> 🧭 [rules: agent-orchestration, sdlc-lifecycle-gates | skill: predeploy-gate | agent: <role>]`

## Execution Protocol

1. **Run the Bundled Verification Script (Do NOT read script source into context):**
   Execute `verify-gates.sh` from the active workspace root:
   ```bash
   ~/.config/agent-harness/core/scripts/verify-gates.sh "$(pwd)"
   ```
   *(Antigravity fallback: `~/.gemini/config/skills/predeploy-gate/scripts/verify-gates.sh "$(pwd)"`)*

2. **Self-Correction Loop on Failure:**
   - **Gate 1 (Protected Branch):** Create and switch to `feature/<name>`, `refactor/<name>`, `fix/<name>`, or `chore/<name>`.
   - **Gate 2 (Hygiene / Path / Artifact Leak):** Remove absolute workstation paths, tracked/staged `.env*` secrets, or `.sqlite`/`.ndjson`/`.db` files.
   - **Gate 2b (Secrets — Gitleaks):** Remove any leaked credentials/tokens from staged changes, working tree, or branch commits and rotate exposed secrets.
   - **Gate 3/4 (Typecheck/Lint):** Fix all TypeScript or ESLint errors.
   - **Gate 5 (Security Audit):** Resolve vulnerable packages or update `overrides` in `package.json`.
   - **Gate 5b (SAST — Semgrep):** Triage and remediate blocking static analysis findings (use Semgrep MCP if available).
   - **Gate 6 (Tests):** Fix regressions in implementation logic—never weaken or skip tests.
   - **Gate 7 (Build):** Resolve bundling, DTS, or schema compilation errors.

3. **Documentation & i18n Check:**
   - Confirm `README.md`, `docs/`, `docs/adr/`, and `openspec/` (if used) reflect any architectural or contract changes.
   - If the project maintains locale dictionaries (`en`/`es`), verify keys match 100%.
