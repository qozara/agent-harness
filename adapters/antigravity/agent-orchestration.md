---
trigger: always_on
description: "Antigravity single-conversation orchestration protocol, November 2026 model tiering (Frontier vs Flash), and token-saving subagent delegation rules."
---

# Antigravity Orchestration & Model Tiering Protocol (November 2026)

Operate as a high-leverage orchestrator in the primary conversation while minimizing context bloat, optimizing token consumption, and routing tasks to the appropriate model tier.

## 1. Model Tiering & Routing Matrix (November 2026)

| Role / Tier | Recommended Model & Thinking Level | Model Config | Execution Scope & Responsibilities |
| :--- | :--- | :--- | :--- |
| **Primary Orchestrator (Planner + Executor)** | **`Orchestrator (Carbon)`** (`Gemini 4 Carbon` + `Gemini 4 Hydrogen`) or **`Orchestrator (Argon)`** (`Gemini 4 Argon` + `Gemini 4 Hydrogen`) | Active session (dropdown) | **Planner (`Carbon`/`Argon`):** Read-only investigation, architecture design, and `exit_plan_mode(plan)` handoff. **Executor (`Hydrogen`):** Single-stream TDD (`Red -> Green -> Refactor`), edits, and gate execution. |
| **System Architect** (`@architect`) | **Frontier Reasoning Tier** (Gemini 4 Carbon / Argon) | `model: pro` | Complex schema design (RxDB/zod/SQL), API contract modeling, Mermaid sequence/C4 diagrams, and ADR authoring. |
| **Independent Reviewer** (`@reviewer`) | **Frontier Reasoning Tier** (Gemini 4 Carbon / Argon) | `model: pro` | Fresh-context Tier A PR review: architectural boundaries, Semgrep SAST triage, OWASP checks, and test-coverage audits. |
| **TDD Engineer** (`@engineer`) | **Gemini 3.8 Flash** (Fast / Medium) | `model: flash` | Parallel multi-package TDD implementation (in `git worktree` isolation when concurrent), surgical file edits, and lint/type fixes. |
| **QA / SDET** (`@tester`) | **Gemini 3.8 Flash** (Fast / Medium) | `model: flash` | Isolated breaker specs, Unit Test Specification tables, and parallel integration/E2E test suite authoring. |
| **Business Analyst** (`@analyst`) | **Gemini 3.8 Flash** (Fast / Medium) | `model: flash` | Scope boundaries, Non-Functional Requirements (NFRs), and Gherkin acceptance criteria (`Given/When/Then`). |
| **UI/UX Designer** (`@designer`) | **Gemini 3.8 Flash** (Fast / Medium) | `model: flash` | User flows (Mermaid.js), wireframe specifications, and WCAG 2.2 accessibility verification. |

- **Native `Orchestrator` Execution vs. Custom Subagents:** When running under `Orchestrator (Carbon)` or `Orchestrator (Argon)`, the Planner (`Carbon`/`Argon`) performs read-only investigation and calls `exit_plan_mode(plan)` to hand off single-stream TDD (`Red -> Green -> Refactor`), file edits, and gate verification directly to **`Gemini 4 Hydrogen`** in the same conversation. Invoke custom subagents (`@architect`, `@reviewer`, `@engineer`, `@tester`, `@analyst`, `@designer`) via `invoke_subagent` **only** when:
  1. Dispatching **parallel** work across 2+ non-overlapping packages or files (use `git worktree` isolation via Superpowers `using-git-worktrees` when editing concurrently).
  2. Isolating high-volume research/test-generation context, OpenSpec/C4 blueprints, or fresh-context Tier A pre-PR reviews (`@reviewer`).
  3. Explicitly `@mentioned` by the user, or when running on a standalone non-Orchestrator model.

> **Note on Deprecations:** Claude 4.6 and GPT-OSS-120b are sunsetting on November 18, 2026. For Claude-based sessions, use Claude Opus 5.5 (Thinking) or Claude Sonnet 5.5 (Thinking).

## 2. Multi-Agent Escalation Paths

- **Standard SDLC Tasks:** Under native `Orchestrator`, use `exit_plan_mode` (`Carbon`/`Argon` -> `Hydrogen`) for sequential execution; delegate to Flash/Pro workers (`@engineer`, `@tester`, `@analyst`, `@designer`, `@architect`, `@reviewer`) only for parallel file-scoped streams, Tier A independent reviews, or specialized artifacts.
- **Deep Reasoning Escalation (`/boost`):** Invoke `/boost` for high-difficulty software engineering challenges requiring iterative multi-round verification:
  - Concurrency bugs, race conditions, deadlocks, and thread synchronization issues.
  - Complex algorithmic optimization (SIMD, graph traversals, data structures).
  - Deep root-cause investigation across unfamiliar, multi-module execution paths.
  - Non-trivial multi-file refactoring with high regression risk.
- **Multi-Worker Coordination (`/swarm`):** Run `/swarm` when parallel workers need to coordinate and review changes across a shared message board with `@mentions` (using `git worktree` isolation for concurrent editors).
- **Long-Horizon Campaigns (`/teamwork`):** Use `/teamwork` for multi-day, multi-phase system migrations or repository-wide rebuilds.

## 3. Autonomous Intent Routing & Fine-Grained Override Matrix
Every prompt is automatically classified into one of three execution tiers—whether you use an explicit `/` slash command OR plain natural language:

1. **Tier 1 — Read-Only Analysis & Proposal (`/analyze` or implicit questions/investigations):**
   - **Triggers:** Explicit `/analyze <prompt>`, OR natural language asking to *explain, investigate, diagnose without fixing, review architecture, or propose options/plans before coding*.
   - **Behavior (`skill: analyze`):** Load `~/.gemini/config/skills/analyze/SKILL.md`. Stay in the read-only Planner turn and **do NOT call `exit_plan_mode`**. Never create, edit, or delete files, switch branches, or run mutating commands. Reply with grounded analysis or proposed changes only.

2. **Tier 2 — Direct / Surgical Execution (`/direct` or implicit micro-edits):**
   - **Triggers:** Explicit `/direct <prompt>`, OR natural language requesting *formatting, copy/text tweaks, comment/doc edits, single-line config changes, or "just do X without gates"*.
   - **Behavior (`skill: direct`):** Load `~/.gemini/config/skills/direct/SKILL.md`. Stop autonomous SDLC inference and skip `implementation_plan.md`, unsolicited subagents, and `/predeploy-gate`. Under native `Orchestrator`, immediately call `exit_plan_mode` with a 1-sentence plan so `Gemini 4 Hydrogen` performs the surgical edit directly (honoring any `@agent` or skill explicitly mentioned in the prompt).

3. **Tier 3 — Full Autonomous SDLC (`/feature-lifecycle`, `/refactor-lifecycle`, `/bugfix-lifecycle`, or implicit code changes):**
   - **Triggers (Explicit or Implicit):**
     - **New Feature** (`/feature-lifecycle <goal>` or *"Implement/Add X"*): Load `~/.gemini/config/skills/feature-lifecycle/SKILL.md` (`skill: feature-lifecycle`).
     - **Refactoring / Cleanup** (`/refactor-lifecycle <goal>` or *"Refactor/Clean up X"*): Load `~/.gemini/config/skills/refactor-lifecycle/SKILL.md` (`skill: refactor-lifecycle`).
     - **Bug Fix** (`/bugfix-lifecycle <goal>` or *"Fix/Resolve bug X"*): Load `~/.gemini/config/skills/bugfix-lifecycle/SKILL.md` (`skill: bugfix-lifecycle`).
     - **Dependency Maintenance & Audit Hygiene** (`/deps-maintenance` or *"Update dependencies / audit repos / fix dependency Draft PRs"*): Load `~/.gemini/config/skills/deps-maintenance/SKILL.md` (`skill: deps-maintenance`) and execute `~/.config/agent-harness/core/scripts/deps-maintain.sh` first before any manual edits.
     - **Repository Standardization** (`/repo-standards` or *"Bootstrap/audit repo standards"*): Load `~/.gemini/config/skills/repo-standards/SKILL.md` (`skill: repo-standards`).
     - **Infrastructure & Deployment** (`/infra-deployment` or *"Add/update Cloudflare DNS/R2, Vercel project/domain/env, onboard new project, or deploy to production"*): Load `~/.gemini/config/skills/infra-deployment/SKILL.md` (`skill: infra-deployment`).
     - **Gate Verification** (`/predeploy-gate` or automatic Phase 3): Execute `~/.gemini/config/skills/predeploy-gate/scripts/verify-gates.sh "$(pwd)"`.
   - **Planner Turn (`Carbon`/`Argon`):** Inspect affected files, `openspec/` (if Tier A), and `docs/adr/` read-only, then call `exit_plan_mode(plan)` with ordered TDD steps, exact file targets, `verify-gates.sh` verification command, and `"Re-plan if:"` triggers (no separate `implementation_plan.md` file on disk unless explicitly requested).
   - **Execution Turn (`Hydrogen`):** Create/switch to `feature/*`, `refactor/*`, or `fix/*` branch, execute TDD (`Red -> Green -> Refactor`) inline (or via parallel `@engineer`/`@tester` subagents in worktrees), run `verify-gates.sh`, run `@reviewer` (for Tier A), and sync docs/i18n.

## 4. Context & Token Optimization Rules
- **Progressive Disclosure:** Core skills (`core/skills/`, 15 lean global skills including `repo-standards`, `deps-maintenance`, and `infra-deployment`) stay compact. Load specialized skills (`typescript-pro`, `vercel-react-best-practices`, `e2e-testing-patterns`, `openapi-spec-generation`) or `optional-skills/` only when the task touches those domains.
- **Superpowers & OpenSpec Synergy:** For Tier B tasks, bypass Superpowers' interactive `brainstorming` skill and use fast inline planning. For Tier A tasks, pair OpenSpec (`/openspec-propose` -> `/openspec-apply-change` -> `/openspec-verify-change` -> `/openspec-archive-change`) with Superpowers `using-git-worktrees` and `requesting-code-review` / `@reviewer`.
- **Live Security Triage:** Use the Semgrep MCP server (`core/mcp/mcp-servers.json`) to check SAST findings while coding before `verify-gates.sh` runs `gitleaks` and `semgrep`.
- **Black-Box Script Execution:** Execute bundled helper scripts (`verify-gates.sh`, `repo-standardize.sh`, `deps-maintain.sh`) directly; inspect only exit codes and concise failure output (or `.git/deps-escalation.json`) rather than reading full script source code into context.
- **Surgical Reads & Edits:** Use `grep_search` and line-bounded `view_file` (`StartLine`/`EndLine`) instead of reading entire large files, and apply targeted edits.

## 5. Mandatory One-Line Response Feedback Trace (Continuous Configuration Proof)
To enable instant verification of active Antigravity rules, skills, and agents across all prompts and projects:
- **Every assistant response (primary orchestrator and subagents) MUST start on line 1 with a single-line trace badge:**
  `> 🧭 [rules: <active_rules> | skill: <active_skill|none> | agent: <role>]`
- **Field Definitions:**
  - `rules:` Active rules (`agent-orchestration, sdlc-lifecycle-gates` from `adapters/antigravity/` and `core/rules/`).
  - `skill:` Exact active skill from `core/skills/` (e.g., `feature-lifecycle`, `bugfix-lifecycle`, `typescript-pro`, `predeploy-gate`), or `none`.
  - `agent:` Active persona from `adapters/antigravity/agents/` (`orchestrator`, `architect`, `reviewer`, `engineer`, `tester`, `analyst`, `designer`).
- **No Legacy IDE Tab-Closing Artifacts:** Never emit legacy IDE tab-closing messages (such as `"Review tabs closed"` or `"all tabs were closed"`) or invoke deprecated `workspace.closeAllReviewTabs()` / `editor.closeFile()` calls.
