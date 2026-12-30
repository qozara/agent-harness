---
name: repo-standards
description: Bootstraps new repositories and audits existing repositories for Qozara engineering standards (AGENTS.md, .gitignore, deterministic Git hooks, GitHub Actions CI with docs-only fast paths, security gates, and branch protection). Use whenever creating a brand-new repository or inspecting/standardizing an existing repository.
---

# Repository Standardization & Bootstrap (`/repo-standards`)

Guarantees consistent engineering hygiene, security gates, and GitHub Actions CI across all new and existing Qozara repositories using the bundled script `~/.config/agent-harness/core/scripts/repo-standardize.sh`.

> **Feedback Trace Invariant:** Every response using this skill must start on line 1 with:
> `> 🧭 [rules: agent-orchestration, sdlc-lifecycle-gates | skill: repo-standards | agent: <role>]`

## When to Invoke
- Creating a **brand-new repository** (Node app, TypeScript library, static site, or tooling harness).
- Auditing an **existing repository** (or the entire workspace) for configuration drift, missing `AGENTS.md`, missing CI security gates, or docs-only CI misconfigurations.

## Codified Qozara Repository Standards (Lessons Learned)
1. **Root `AGENTS.md` (No legacy `.agent/`):** Every repo maintains a root `AGENTS.md` with invariants, verification commands, and a Key File Map.
2. **Standard `.gitignore`:** Always ignores `.DS_Store`, `.env`, `.env.*` (allowing `.env.example`/`.env.sample`), `*.sqlite`, `*.sqlite3`, `*.ndjson`, `*.db`, `implementation_plan.md`, `node_modules/`, `dist/`, `coverage/`.
3. **Deterministic Git Hooks:** Symlink `.git/hooks/pre-commit` and `.git/hooks/pre-push` to `agent-harness/core/scripts/` (auto-skipping repos managed by `husky` or `lefthook`). `verify-gates.sh` automatically runs a `< 1s` docs-only fast path (Branch Policy + Path-Leak Check + Gitleaks) when only `*.md`/`LICENSE` files change.
4. **GitHub Actions CI Best Practices:**
   - Always declare least-privilege `permissions: contents: read`.
   - Standardize on **Node 22** with `cache: 'npm'` and **pin all `uses:` GitHub Actions to immutable 40-character commit SHAs** (e.g., `actions/checkout@11d5960a... # v4`) to satisfy Semgrep supply-chain SAST rules.
   - Always run `npm run check`, `npm run lint` (if present), `npm audit --audit-level=high`, `npm test`, `npm run build`, open-source **Gitleaks CLI** (never the paid org-licensed `gitleaks-action`), and **Semgrep SAST** (`uvx semgrep scan --config auto --error`).
   - **Required Status Check Rule:**
     - If `main` has **no** required status checks -> use top-level `paths-ignore: ['**.md', 'LICENSE', 'LICENSE.*']`.
     - If `main` **enforces** required status checks via a GitHub Ruleset -> **NEVER** use top-level `paths-ignore` (PRs will hang waiting for status); use an in-job `dorny/paths-filter@v3` step (`--with-required-checks`) so docs-only PRs skip heavy steps while still reporting green.

## Commands

### 1. Bootstrap a Brand-New Repository
```bash
~/.config/agent-harness/core/scripts/repo-standardize.sh \
  --init /path/to/new-repo \
  --type node-lib          # node-app | node-lib | static-site | harness (auto-detected if omitted)
```
Add `--with-required-checks` if `main` will enforce required status checks via a GitHub Ruleset, `--with-deps-hygiene` to scaffold a standalone `.github/workflows/deps-hygiene.yml` (staggered Monday `06:00` UTC for `node-lib` / `07:00` UTC for `node-app`, schedule **off by default** unless repository variable `ENABLE_DEPS_HYGIENE_SCHEDULE == 'true'`, manual `workflow_dispatch` always available, zero API keys, Draft PR on escalation), `--with-staging-sync` to scaffold `.github/workflows/sync-staging.yml` (unconditionally resets `origin/staging` to `origin/main` on every push to `main` for apps with Vercel `preview.*` domains bound to `staging`), and `--apply-gh-protection` (optional) to create the standard `main` branch protection ruleset via `gh api`.

> **Custom-Repo Safe Bypass:** `--init` never overwrites existing repository customizations. If `AGENTS.md`, `.github/workflows/ci.yml`, `.github/workflows/deps-hygiene.yml` (for example with repo-specific `env:` variables such as prebuilt catalog URLs), `.github/workflows/sync-staging.yml`, or a `.gitignore` covering `.env` and `.DS_Store` already exist, re-running `repo-standardize.sh --init` safely skips them with zero edits.

### 2. Audit One Repository or All Sibling Repositories
```bash
# Audit current repo (includes staging sync workflow & origin/staging === origin/main drift check when origin/staging exists)
~/.config/agent-harness/core/scripts/repo-standardize.sh --audit "$(pwd)"

# Audit all repos in workspace (add --check-github to also inspect live GitHub rulesets & CI runs)
~/.config/agent-harness/core/scripts/repo-standardize.sh --audit-all "$(dirname "$(pwd)")" --check-github
```
