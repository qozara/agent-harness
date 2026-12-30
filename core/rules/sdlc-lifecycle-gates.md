---
trigger: always_on
description: "Vendor-agnostic verification gates, 4-phase SDLC progression, security controls, and integrity invariants."
---

# Mandatory SDLC Delivery Lifecycle & Quality Gates

Every non-trivial feature implementation, architectural refactoring, or bug fix MUST autonomously follow this 4-phase progression—even when the user only provides a short goal description. Never wait for the user to explicitly mention planning, branch creation, test-first execution, or pre-deploy verification in their prompt. Do not advance to the next phase until the current phase's exit criteria are satisfied.

> **Fine-Grained Bypass Exceptions:**
> - **Read-Only Analysis (`/analyze` or implicit questions/investigations):** Skip all 4 phases; strictly perform zero file edits or mutating commands.
> - **Direct Execution (`/direct` or trivial formatting/copy micro-edits):** Skip formal planning, unsolicited subagents, and full pre-deploy gate suites, executing only the literal instructions in the prompt while still enforcing Phase 4 Strict Integrity Rules.

## Phase 1: Planning, Blast Radius & Architecture
- **Branch Hygiene:** Verify the current Git branch first. Never commit or push directly to `main` or `master`; create or switch to a dedicated branch (`feature/<name>`, `refactor/<name>`, or `fix/<name>`).
- **ADR & Spec Check:** If `docs/adr/` or `openspec/` exists, review relevant Architectural Decision Records and living specifications for conflicts before designing changes.
- **Tiered Planning:**
  - **Tier B (Standard feature / bugfix):** Formulate a concise execution plan inline covering affected files, interface contracts, blast radius, security implications (OWASP Top 10, input validation, auth scopes), verification commands, and test targets.
  - **Tier A (UI / multi-component / schema / cross-repo):** Use OpenSpec (`/openspec-propose`) to capture requirements, specs, and task breakdown before modifying code.
- **Persistent Docs:** Only write persistent docs (`docs/adr/`, `README.md`) when architecture or public contracts change.

## Phase 2: TDD Execution & Isolation
- **Test-First Discipline (`Red -> Green -> Refactor`):**
  - **Features:** Write failing unit/integration tests covering happy paths, edge cases, and error states before implementing business logic.
  - **Bug Fixes:** Write a failing reproduction test that isolates the root cause before applying the fix.
  - **Refactorings:** Verify existing baseline tests pass before modifying structure, and preserve external behavior throughout.
- **Worktree Isolation:** When running parallel agent streams or concurrent multi-package tasks, isolate each stream in its own Git worktree (`git worktree`) before editing files.

## Phase 3: Deterministic Pre-Deploy Gates (MANDATORY)
Before declaring any task complete, opening a PR, or pushing a branch, execute `verify-gates.sh` (or all applicable project checks):
1. **Branch & Hygiene Check:** Active branch is not `main`/`master`; zero absolute workstation paths (`file:///` or OS user home directories), zero staged `.env*` secrets (except `.env.example`/`.env.sample`), and zero `.sqlite`/`.sqlite3`/`.ndjson`/`.db` artifacts.
2. **Secret Scanning (Gitleaks):** Run `gitleaks protect --staged --redact` and scan modified tracked files / branch commits with zero secret findings.
3. **Type & Lint Verification:** Run workspace typechecking (`npm run check` or `npx tsc --noEmit`) and linting (`npm run lint` if configured) with zero errors.
4. **Dependency & Static Security Scan:** Run `npm audit --audit-level=high` (zero high/critical vulnerabilities) and SAST (`semgrep scan --config auto --error`) with zero blocking findings.
5. **Test Suite & Build Verification:** Run unit, integration, and regression tests (`npm test` / `npx vitest run`, 100% pass) and workspace build (`npm run build`).
6. **Documentation & i18n Sync:** Update affected docs (`README.md`, `docs/`, `docs/adr/`, OpenAPI specs) and keep localization dictionaries (`en`/`es` if present) in sync.

## Phase 4: Review, Delivery & Integrity Guardrails
- **Independent Fresh-Context Review (Tier A):** Before opening a PR on Tier A changes, run an independent fresh-context code and security review (via `@reviewer`, Superpowers `requesting-code-review`, or cross-model CLI review).
- **Walkthrough Proof:** Summarize diffs, test output, and gate verification results in the final walkthrough.
- **Response Feedback Trace Badge:** Every response must start on line 1 with the trace badge:
  `> 🧭 [rules: <active_rules> | skill: <active_skill|none> | agent: <role>]`
- **Strict Integrity Rules (Zero Tolerance):**
  - Never delete, skip (`.skip`), or weaken assertions in existing tests to force a green build.
  - Never commit generated databases (`.sqlite`, `.ndjson`, `.db`), `.env` secrets, or ephemeral `implementation_plan.md` files unless explicitly tracked by the repo.
  - Never leak absolute workstation paths (OS user home directories or `file:///` absolute URIs) or personal PII into code, tests, ADRs, or documentation.

## Infrastructure & Production Deployment Governance (IaC-First)
- **Zero ClickOps:** Inspect live Cloudflare/Vercel state via MCP or read-only CLIs, but apply **all** infrastructure and environment schema mutations through version-controlled OpenTofu PRs in `qozara/infra` (isolated `stacks/foundation/` and `stacks/<app>/` using `modules/qozara-app`) via `tofu fmt` -> `tofu validate` -> `tofu plan -var-file=../../common.tfvars` (0 unexpected destroys) -> human review -> `tofu apply`.
- **Public-Ready Hygiene:** Never commit Cloudflare account/zone/record IDs, Vercel team/project/deployment/env IDs, account-prefixed `.r2.cloudflarestorage.com` endpoints, API tokens, env var values, `terraform.tfvars`, `backend.hcl`, `imports.generated.tf`, or `*.tfstate*` files. Run full-history `gitleaks` before any repo visibility change.
- **Preview Before Production:** Verify changes on Preview (`preview.*`) and pass `verify-gates.sh` + CI before promoting to Production (`main` / `vercel deploy --prod`); keep `vercel rollback` (app) and `git revert` + `tofu apply` (infra) ready as rollback paths.
- **Staging Pointer Invariant:** For apps with `preview.*` domains bound to `staging`, treat `staging` as an ephemeral UAT pointer (never open PRs into `staging`, never merge `staging` into `main`, and do not keep local `staging` checkouts). Push open PRs to preview via `git push --force-with-lease origin HEAD:refs/heads/staging`. After any merge to `main`, `origin/staging` MUST match `origin/main` (enforced unconditionally by `.github/workflows/sync-staging.yml`).

## Built-In Repository Maintenance Utilities (Use Before Manual Loops)
When maintaining, auditing, or bootstrapping repositories, always invoke the harness's deterministic scripts first and reserve LLM effort for escalated failures:
- **Pre-Deploy Verification (`verify-gates.sh`):** Run `~/.config/agent-harness/core/scripts/verify-gates.sh "$(pwd)"` (add `--strict-audit` to enforce 0 total `npm audit` vulnerabilities across all severities).
- **Dependency & Audit Maintenance (`/deps-maintenance`):** Run `~/.config/agent-harness/core/scripts/deps-maintain.sh --repo "$(pwd)"` or `--all "<parent_dir>"` to update non-breaking packages in topological Wave order and only escalate on `.git/deps-escalation.json` (Exit `2`) or open `chore/deps-hygiene` Draft PRs. Use `~/.config/agent-harness/core/scripts/deps-schedule.sh <enable|disable|status|run> <repo|--all>` to toggle or trigger standalone GitHub Actions hygiene schedules.
- **Repository Standardization (`/repo-standards`):** Run `~/.config/agent-harness/core/scripts/repo-standardize.sh --audit "$(pwd)"` (or `--init <dir> --with-deps-hygiene`) to verify or scaffold `AGENTS.md`, `.gitignore`, Git hooks, CI workflows, and standalone `deps-hygiene.yml`.
