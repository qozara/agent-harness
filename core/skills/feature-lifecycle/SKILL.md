---
name: feature-lifecycle
description: End-to-end feature delivery workflow with proportional ceremony (fast Tier B inline TDD vs. Tier A OpenSpec + git worktrees + independent review) and deterministic pre-deploy gates. Invoke via /feature-lifecycle or when implementing new features.
---

# Feature Delivery Lifecycle (`/feature-lifecycle`)

Run the complete feature software development lifecycle across any supported AI coding harness (Antigravity, OpenCode, Claude Code, or CLI agents) while keeping ceremony proportional to risk.

> **Feedback Trace Invariant:** Every response during feature delivery must start on line 1 with:
> `> 🧭 [rules: agent-orchestration, sdlc-lifecycle-gates | skill: feature-lifecycle | agent: <role>]` (or active harness rule set)

## Decision Tree: Proportional Ceremony Selection

Classify the feature before planning or spawning workers:

- **Tier B — Standard Domain / API / Single-Package Feature:**
  - **Explicitly bypass Superpowers' interactive `brainstorming` skill** to preserve single-prompt autonomous velocity.
  - Formulate a concise inline execution plan -> branch (`feature/<short-name>`) -> TDD (`Red -> Green -> Refactor`, compatible with Superpowers `test-driven-development`) -> `verify-gates.sh`.
- **Tier A — UI / Multi-Component / Schema / Cross-Repo Feature:**
  - Use **OpenSpec** for living brownfield specifications: `/openspec-propose` -> `/openspec-apply-change` -> `/openspec-verify-change` -> `/openspec-archive-change` (initialize once per repo with `openspec init`).
  - Use **Superpowers `using-git-worktrees`** (`git worktree`) whenever dispatching parallel subagents or `/swarm` workers so concurrent edits stay isolated.
  - Require an **independent fresh-context review** (Superpowers `requesting-code-review`, `@reviewer` subagent, or cross-model review via `opencode run`) before opening a Pull Request.

> **Antigravity Adapter Note:** Under native Antigravity `Orchestrator (Carbon/Argon)`, the Planner inspects `docs/adr/` and `openspec/` read-only, hands off via `exit_plan_mode(plan)`, and `Gemini 4 Hydrogen` executes single-stream Red-Green-Refactor directly (delegating to `@designer`/`@analyst`/`@architect`/`@tester`/`@engineer`/`@reviewer` only when specialized artifacts, parallel worktree streams, or Tier A fresh-context reviews are needed).

## Phase 1: Discovery, Spec & Plan
1. **ADR & Spec Scan:** Inspect `AGENTS.md`, `docs/adr/`, and `openspec/` (if present) read-only for architectural constraints.
2. **Proportional Planning:**
   - **Tier B:** Formulate a concise inline plan covering `feature/<short-name>` branch, affected files, interface contracts, security controls (OWASP, input validation, auth scopes), verification commands, and test cases.
   - **Tier A:** Run `/openspec-propose` to align specs, schemas, and tasks (optionally involving `@designer` for WCAG 2.2 wireframes or `@analyst` for Gherkin NFRs).

## Phase 2: Shift-Left QA & TDD Implementation
1. **Branch Check:** Ensure you are on `feature/<short-name>` (branching from updated `main`).
2. **Test Specification & Breaker Analysis:** Enumerate happy paths, boundary conditions, null/error states, and security checks.
3. **Red -> Green -> Refactor:**
   - **Red:** Write failing unit/integration tests matching the specification first and confirm they fail.
   - **Green:** Implement minimal, clean domain and presentation code to pass tests.
   - **Refactor:** Apply `typescript-pro` and `vercel-react-best-practices` (if React) while keeping all tests green. Use Semgrep MCP live while coding to catch SAST issues early.
   - *(Tier A OpenSpec)*: Execute `/openspec-apply-change` and `/openspec-verify-change` to confirm spec-to-implementation parity.

## Phase 3: Deterministic Pre-Deploy Verification (MANDATORY)
Execute the portable verification gate runner:
```bash
~/.config/agent-harness/core/scripts/verify-gates.sh "$(pwd)"
```
*(Antigravity fallback: `~/.gemini/config/skills/predeploy-gate/scripts/verify-gates.sh "$(pwd)"`)*
- Verify Branch Policy, Zero Workstation Path/Artifact Leakage, Gitleaks secret scan, TypeScript/lint, `npm audit --audit-level=high`, Semgrep SAST, 100% passing tests, and clean build.
- Update documentation (`README.md`, `docs/`, `docs/adr/`), archive Tier A OpenSpec changes (`/openspec-archive-change`), and synchronize i18n locale dictionaries (`en`/`es`) if user-facing strings changed.

## Phase 4: Independent Review, Walkthrough & PR Preparation
- **Tier A Fresh-Context Review:** Trigger `@reviewer`, Superpowers `requesting-code-review`, or a cross-model review (`opencode run ...`) against the diff before opening the PR.
- **Walkthrough & Push:** Produce a concise Walkthrough summarizing changed files, test coverage added, and deterministic gate output, then push `feature/<short-name>` (runs `git-pre-push.sh`).
