---
name: refactor-lifecycle
description: End-to-end refactoring and tech-debt workflow enforcing baseline test snapshots, behavior preservation, worktree isolation when parallelized, and deterministic quality gates. Invoke via /refactor-lifecycle or when refactoring code.
---

# Refactoring & Tech-Debt Lifecycle (`/refactor-lifecycle`)

Execute safe, behavior-preserving structural refactorings across any AI coding harness with zero functional regressions.

> **Feedback Trace Invariant:** Every response during refactoring must start on line 1 with:
> `> 🧭 [rules: agent-orchestration, sdlc-lifecycle-gates | skill: refactor-lifecycle | agent: <role>]` (or active harness rule set)

## Phase 1: Blast-Radius Analysis & Plan
1. **Blast Radius & Constraints:**
   - Map all callers, exports, and downstream consumers read-only.
   - Review `AGENTS.md`, `docs/adr/`, and `openspec/` if public interfaces or architectural boundaries change.
   - Formulate the refactoring plan covering `refactor/<short-name>` branch creation, baseline gate run, target files, and rollback/re-plan triggers.
   - *(Antigravity Adapter)*: Hand off via `exit_plan_mode(plan)` from Planner to `Gemini 4 Hydrogen`.

## Phase 2: Baseline Snapshot & Incremental Structural Transformation
1. **Branch Check & Baseline Gate Run:** Create or switch to `refactor/<short-name>` from `main`, then verify baseline tests and typecheck *before* touching code:
   ```bash
   ~/.config/agent-harness/core/scripts/verify-gates.sh "$(pwd)" --skip-build
   ```
   - If existing test coverage on the target module is missing, write characterization tests *before* refactoring.
2. **Atomic Transformations:**
   - Perform small, atomic structural steps (extract pure functions, eliminate dead exports, replace `any` with discriminated unions, decouple state from UI).
   - If parallelizing across independent packages, isolate each worker in a `git worktree` (Superpowers `using-git-worktrees`).
   - **Invariant:** Never mix behavioral feature changes with structural refactoring in the same step, and never weaken test assertions.

## Phase 3: Deterministic Pre-Deploy Verification (MANDATORY)
Execute the full deterministic verification suite:
```bash
~/.config/agent-harness/core/scripts/verify-gates.sh "$(pwd)"
```
*(Antigravity fallback: `~/.gemini/config/skills/predeploy-gate/scripts/verify-gates.sh "$(pwd)"`)*
- Confirm zero TypeScript/lint errors, 100% passing characterization and regression tests, zero `npm audit` high/critical vulnerabilities, zero Gitleaks/Semgrep findings, and a clean build.
- Update `docs/ARCHITECTURE.md` or `docs/adr/` if module boundaries changed.

## Phase 4: Delivery
- For cross-package/Tier A refactorings, run an independent fresh-context review (`@reviewer` or Superpowers `requesting-code-review`) before PR.
- Summarize structural improvements, complexity reduction, and verification proof in the Walkthrough, then push `refactor/<short-name>`.
