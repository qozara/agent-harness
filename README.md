# qozara/agent-harness — Portable AI Engineering Harness

A **vendor- and model-agnostic** engineering harness (**Portable Core + Thin Tool Adapters**) that powers daily **Google Antigravity** workflows while supporting **OpenCode** (Anthropic / OpenAI / Gemini + local **Ollama** / **LM Studio**), **Claude Code**, and generic `AGENTS.md` / Agent Skills runners with zero lock-in.

It combines:
- **Portable Core (`core/`):** Vendor-neutral SDLC rules, 14 lean global skills (including `/repo-standards` and `/deps-maintenance`), deterministic pre-commit, pre-deploy, and dependency maintenance scripts (`verify-gates.sh`, `deps-maintain.sh`, `deps-schedule.sh`, `repo-standardize.sh`), canonical MCP server configs, and standard `AGENTS.md` + SHA-pinned GitHub Actions templates.
- **Deterministic Security & SAST:** **Gitleaks** secret scanning + **Semgrep** static analysis (both in Git hooks/`verify-gates.sh` and live via Semgrep MCP).
- **Living Brownfield Specs (OpenSpec):** Spec-driven workflow (`/openspec-propose` -> `/openspec-apply-change` -> `/openspec-verify-change` -> `/openspec-archive-change`) for Tier A multi-package/schema features.
- **Worktree Isolation, TDD & Independent Review (Superpowers):** `obra/superpowers` integration (`using-git-worktrees`, `test-driven-development`, `requesting-code-review`) paired with proportional ceremony (Tier B skips interactive brainstorming for single-prompt velocity).
- **Thin Tool Adapters (`adapters/`):** Antigravity native `Orchestrator (Carbon/Argon -> Hydrogen)` rules, hooks, and subagents (`adapters/antigravity/`), plus OpenCode multi-provider + local Ollama config (`adapters/opencode/`).

---

## Replicable Setup on Any Computer

This repository uses dynamic `$HOME` and `SCRIPT_DIR` resolution with zero hardcoded workstation paths or personal credentials.

### 1. Clone & Install
```bash
git clone https://github.com/qozara/agent-harness.git
cd agent-harness
chmod +x setup-symlinks.sh
./setup-symlinks.sh --targets antigravity
```

### 2. Multi-Harness Target Options & Health Check
```bash
# Link Antigravity only (default) + pre-commit & pre-push Git hooks across sibling repos
./setup-symlinks.sh --targets antigravity

# Link Antigravity + OpenCode + Claude Code + generic ~/.agents
./setup-symlinks.sh --targets all

# Also install obra/superpowers for the selected targets
./setup-symlinks.sh --targets antigravity --install-superpowers

# Install Git pre-commit & pre-push hooks only (skips repos using husky/lefthook)
./setup-symlinks.sh --git-hooks-only --projects-dir ~/my-projects

# Run full diagnostic audit (symlinks, CLIs, Superpowers, hooks, sibling AGENTS.md)
./setup-symlinks.sh --doctor

# Remove symlinks managed by agent-harness
./setup-symlinks.sh --clean-global
```

### 3. Bootstrap New Repositories & Audit Existing Ones (`repo-standardize.sh` / `/repo-standards`)
Guarantee consistent `AGENTS.md`, `.gitignore`, deterministic Git hooks, and SHA-pinned GitHub Actions CI across all new and existing repositories:
```bash
# Bootstrap a brand-new repository (node-app | node-lib | static-site | infra | harness) + standalone deps-hygiene workflow
./core/scripts/repo-standardize.sh --init ~/my-projects/my-new-repo --type node-lib --with-deps-hygiene

# Use --with-required-checks if main enforces required status checks (uses dorny/paths-filter instead of top-level paths-ignore)
./core/scripts/repo-standardize.sh --init ~/my-projects/my-app --type node-app --with-required-checks --with-deps-hygiene --apply-gh-protection

# Audit all sibling repositories locally + live GitHub ruleset compatibility
./core/scripts/repo-standardize.sh --audit-all ~/my-projects --check-github
```

### 4. Full New-Machine Setup (CLIs, Superpowers, OpenCode & Secrets)
See [`bootstrap/NEW_MACHINE.md`](bootstrap/NEW_MACHINE.md) for the complete fresh-machine checklist (`Brewfile` with `gitleaks`, `semgrep`, `openspec`, `lefthook`, `uv`, `gh`; `nvm`/Node 22; Superpowers; OpenCode + Ollama; IDE settings; and auth/secrets).

---

## Architecture: Portable Core vs. Thin Adapters

```text
agent-harness/
├── core/                                    # 100% Vendor- & Model-Agnostic Core
│   ├── rules/
│   │   └── sdlc-lifecycle-gates.md          # 4-phase SDLC, TDD, security gates, trace badge
│   ├── skills/                              # 15 Lean Global Agent Skills (SKILL.md)
│   │   ├── feature-lifecycle/               # Tier B fast TDD vs. Tier A OpenSpec + worktrees + review
│   │   ├── refactor-lifecycle/              # Baseline snapshot + behavior-preserving transforms
│   │   ├── bugfix-lifecycle/                # Root-cause isolation + failing repro test first
│   │   ├── predeploy-gate/                  # Gate skill + relative symlink to verify-gates.sh
│   │   ├── deps-maintenance/                # /deps-maintenance — Deterministic DAG updater + agent escalation
│   │   ├── repo-standards/                  # /repo-standards — Bootstrap & audit repos consistently
│   │   ├── infra-deployment/                # /infra-deployment — OpenTofu IaC (isolated stacks) & preview-to-prod governance
│   │   ├── direct/                          # Minimal surgical execution (skips ceremony)
│   │   ├── analyze/                         # Strict read-only investigation & proposal
│   │   ├── github-cli/
│   │   ├── typescript-pro/
│   │   ├── vercel-react-best-practices/
│   │   ├── uv-package-manager/
│   │   ├── e2e-testing-patterns/
│   │   └── openapi-spec-generation/
│   ├── scripts/
│   │   ├── verify-gates.sh                  # Branch, path/artifact leak, gitleaks, docs-only fast path, tsc, lint, npm audit (--strict-audit), semgrep, tests, build
│   │   ├── deps-maintain.sh                 # Single/multi-repo non-breaking DAG updater + .git/deps-escalation.json handoff
│   │   ├── deps-schedule.sh                 # Enable/disable/status/run GitHub Actions deps-hygiene schedule (--all or single repo)
│   │   ├── lib/deps-graph.mjs               # Zero-dep Node 22 workspace Wave planner, peer-floor/override bumper & escalation writer
│   │   ├── repo-standardize.sh              # --init / --audit / --audit-all repo bootstrapper & CI/standards auditor (--with-deps-hygiene)
│   │   ├── git-pre-commit.sh                # Blocks main commits, .env* secrets, .sqlite/.ndjson/.db, path leaks, gitleaks
│   │   └── git-pre-push.sh                  # Portable pre-push wrapper calling verify-gates.sh
│   ├── mcp/
│   │   ├── mcp-servers.json                 # Canonical Semgrep MCP (uvx semgrep mcp)
│   │   └── snyk.optional.json               # Optional Snyk MCP snippet
│   └── templates/
│       ├── AGENTS.md                        # Standard Qozara root AGENTS.md template
│       └── workflows/                       # Canonical GitHub Actions templates (ci-node, ci-node-required-checks, ci-harness, ci-infra, deps-hygiene)
├── adapters/
│   ├── antigravity/                         # Google Antigravity Adapter (~/.gemini/config/)
│   │   ├── agent-orchestration.md           # Native Orchestrator (Carbon/Argon -> Hydrogen), /boost, /swarm
│   │   ├── hooks.json                       # PreToolUse hook -> pre-tool-guard.sh
│   │   ├── pre-tool-guard.sh                # Blocks main, staging .env*, runs pre-commit & pre-push gates
│   │   ├── agents/                          # architect, reviewer, engineer, tester, analyst, designer
│   │   ├── workflows/                       # Backward-compatible workflow wrappers
│   │   └── antigravity-config.template.json # Plugins, Semgrep MCP, and starter permissions
│   └── opencode/
│       └── opencode.template.json           # Multi-provider + Ollama/LM Studio + Semgrep MCP + Superpowers
├── optional-skills/                         # 9 opt-in domain skills (not globally symlinked by default)
├── bootstrap/
│   ├── NEW_MACHINE.md
│   ├── Brewfile
│   ├── extensions.txt
│   ├── settings.json
│   └── qozara.code-workspace
├── tests/
│   └── test-harness.sh                      # Isolated TDD suite (temp git repos + temp $HOME)
├── .github/workflows/ci.yml                 # Harness CI (test-harness.sh + PR-scoped Gitleaks CLI)
├── AGENTS.md
├── setup-symlinks.sh
└── README.md
```

### Zero Lock-In & Cross-Model Workflows

- **Antigravity Daily Driver:** Keeps exact slash commands (`/feature-lifecycle`, `/refactor-lifecycle`, `/bugfix-lifecycle`, `/predeploy-gate`, `/direct`, `/analyze`), line-1 `> 🧭` trace badge, and native `Orchestrator (Carbon/Argon -> Hydrogen)` routing.
- **OpenCode + Local LLMs (Ollama / LM Studio):** `adapters/opencode/opencode.template.json` maps `~/.config/opencode/skills/` directly to `core/skills/`, injects `AGENTS.md` + `sdlc-lifecycle-gates.md`, enables Semgrep MCP, and configures local `ollama` (`http://127.0.0.1:11434/v1`) and `lmstudio` (`http://127.0.0.1:1234/v1`) alongside frontier cloud providers.
- **Cross-Model Independent Review (Tier A):** Before opening a PR on Tier A features, run a fresh-context review using Antigravity's `@reviewer` subagent, Superpowers `requesting-code-review`, or OpenCode CLI against your branch diff:
  ```bash
  opencode run "Review git diff main..HEAD against AGENTS.md and report blocking security, boundary, or test gaps."
  ```

---

## Proportional Ceremony: Tier B vs. Tier A

| Tier | Scope | Planning | Execution | Review & Gates |
| :--- | :--- | :--- | :--- | :--- |
| **Tier B** | Standard domain/API feature or bugfix | Fast inline plan (bypasses Superpowers `brainstorming`) | Single-stream TDD (`Red -> Green -> Refactor`) | `verify-gates.sh` (`gitleaks` + `semgrep` + tests + build) |
| **Tier A** | Multi-package, UI flow, schema, or cross-repo change | OpenSpec (`/openspec-propose` -> `/openspec-apply-change` -> `/openspec-verify-change`) | Parallel streams isolated via `git worktree` (`using-git-worktrees`) | `verify-gates.sh` + fresh-context review (`@reviewer` / `requesting-code-review` / cross-model OpenCode) + `/openspec-archive-change` |

---

## Continuous Configuration Proof (Line-1 Trace Badge)

Every assistant response starts on line 1 with:
```markdown
> 🧭 [rules: agent-orchestration, sdlc-lifecycle-gates | skill: <active_skill|none> | agent: <role>]
```

| Prompt Scenario | Expected Line-1 Badge |
| :--- | :--- |
| Standard Q&A | `> 🧭 [rules: agent-orchestration, sdlc-lifecycle-gates \| skill: none \| agent: orchestrator]` |
| Read-Only Analysis (`/analyze`) | `> 🧭 [rules: agent-orchestration, sdlc-lifecycle-gates \| skill: analyze \| agent: orchestrator]` |
| Surgical Edit (`/direct`) | `> 🧭 [rules: agent-orchestration, sdlc-lifecycle-gates \| skill: direct \| agent: orchestrator]` |
| Feature Delivery (`/feature-lifecycle`) | `> 🧭 [rules: agent-orchestration, sdlc-lifecycle-gates \| skill: feature-lifecycle \| agent: orchestrator]` |
| Refactoring (`/refactor-lifecycle`) | `> 🧭 [rules: agent-orchestration, sdlc-lifecycle-gates \| skill: refactor-lifecycle \| agent: orchestrator]` |
| Bug Fix (`/bugfix-lifecycle`) | `> 🧭 [rules: agent-orchestration, sdlc-lifecycle-gates \| skill: bugfix-lifecycle \| agent: orchestrator]` |
| Independent Reviewer (`@reviewer`) | `> 🧭 [rules: agent-orchestration, sdlc-lifecycle-gates \| skill: predeploy-gate \| agent: reviewer]` |
| Pre-Deploy Gate (`/predeploy-gate`) | `> 🧭 [rules: agent-orchestration, sdlc-lifecycle-gates \| skill: predeploy-gate \| agent: orchestrator]` |
| Dependency Maintenance (`/deps-maintenance`) | `> 🧭 [rules: agent-orchestration, sdlc-lifecycle-gates \| skill: deps-maintenance \| agent: orchestrator]` |
| Repo Standardization (`/repo-standards`) | `> 🧭 [rules: agent-orchestration, sdlc-lifecycle-gates \| skill: repo-standards \| agent: orchestrator]` |

---

## Automated Dependency Hygiene (Local + Standalone GitHub Actions)

`agent-harness` separates deterministic dependency maintenance from AI-assisted recovery so routine updates spend **0 LLM tokens** while breaking upgrades or cross-major CVEs automatically escalate to your agent:

### 1. Local Multi-Repo Driver (`deps-maintain.sh` / `/deps-maintenance`)
- **Zero Lock-In & Topological Waves:** Scans any workspace directory (`--all <parent_dir>`) or single repo (`--repo <dir>`), skips static/archived repos, orders library producers (`Wave 0`) before downstream consumers (`Wave 1+`), preserves `peerDependencies` compatibility floors, syncs matching `overrides` entries, verifies `npm ci --dry-run`, and runs `verify-gates.sh --strict-audit` (`0` vulnerabilities across all severities).
- **Agent-on-Exception Handoff (Exit `2`):** If `npm audit`, typecheck, tests, or build fail, `deps-maintain.sh` writes `<repo>/.git/deps-escalation.json` and either invokes `--on-error <cmd>` (e.g., `opencode run ...`) or stops with Exit `2` so Antigravity resolves the breaking fix and re-verifies deterministically.
- **Usage:**
  ```bash
  # Preview topological Wave order across all sibling repos
  ~/.config/agent-harness/core/scripts/deps-maintain.sh --all ~/my-projects --dry-run

  # Update one repo locally or open PRs across all sibling repos
  ~/.config/agent-harness/core/scripts/deps-maintain.sh --repo "$(pwd)"
  ~/.config/agent-harness/core/scripts/deps-maintain.sh --all ~/my-projects --mode pr --check-draft-prs
  ```

### 2. Standalone Per-Repo GitHub Actions Template (`--with-deps-hygiene`)
`repo-standardize.sh --init <repo> --with-deps-hygiene` copies a **self-contained** `.github/workflows/deps-hygiene.yml` (zero dependency on `agent-harness`, zero LLM API keys, zero custom PATs):
- **Staggered Crons & No-Op Fast Exit:** Library repos (`node-lib`) run Mondays at `06:00 UTC`; app repos (`node-app`) run Mondays at `07:00 UTC`. If nothing changed and `npm audit` is clean, the job exits early without running heavy test/build suites.
- **Monorepo Build-Before-Check/Test Order:** Runs `npm audit` → `npm run ci:prepare --if-present` → `build` → `check` → `lint` → `test`, so internal workspace `.d.ts` declarations and generated artifacts exist before typecheck, lint, and tests run.
- **Draft PR Escalation (Step-Isolated Logs):** Clean updates open or update a ready PR on `chore/deps-hygiene`; failing audits or checks isolate the failing step's log tail and open a **Draft PR** (`[Needs Agent]`) for local pickup via `/deps-maintenance`.
- **Custom-Repo Safe Bypass Guarantee:** Re-running `repo-standardize.sh --init <repo> --with-deps-hygiene` only creates *missing* files (`AGENTS.md`, `ci.yml`, `deps-hygiene.yml`, `.gitignore`) and preserves existing `.gitignore` files that already cover `.env` and `.DS_Store`. Repo-specific workflow customizations (such as custom `env:` variables for prebuilt artifacts) are **never overwritten**, and neither `deps-maintain.sh` nor `deps-schedule.sh` touches `.github/workflows/*`.

#### Operating the Controls (Step-by-Step Examples)

1. **One-time GitHub Actions PR Permission (Org or Repo Settings):**
   GitHub Actions needs permission for the built-in `GITHUB_TOKEN` to open PRs:
   - **Organization-wide:** *Organization Settings → Actions → General → Workflow permissions →* check **"Allow GitHub Actions to create and approve pull requests"**.
   - **Per-repository (via `gh` CLI):**
     ```bash
     gh api -X PUT repos/<owner>/<repo>/actions/permissions/workflow \
       -f default_workflow_permissions=read \
       -F can_approve_pull_request_reviews=true
     ```

2. **Add to Any New or Existing Node Repository (Schedule Off by Default):**
   ```bash
   # Works on any new or existing repo (zero hardcoded project names)
   ~/.config/agent-harness/core/scripts/repo-standardize.sh \
     --init ~/my-projects/my-new-repo --type node-lib --with-deps-hygiene

   # Initialize schedule toggle variable as off so weekly cron consumes 0 Actions minutes until enabled
   ~/.config/agent-harness/core/scripts/deps-schedule.sh disable my-new-repo --projects-dir ~/my-projects
   ```

3. **Turn Weekly Scheduled Runs On or Off (`deps-schedule.sh` Quota Control):**
   Scheduled cron runs evaluate `if: github.event_name != 'schedule' || vars.ENABLE_DEPS_HYGIENE_SCHEDULE == 'true'`. When disabled (`"false"` or unset), GitHub skips the job **before** provisioning a runner (**0 Actions minutes consumed**). Use `deps-schedule.sh` on a single repository (name, local path, or `owner/repo`) or `--all` repositories containing `.github/workflows/deps-hygiene.yml`:
   ```bash
   # Single repository (resolves owner/repo from local git origin remote or accepts owner/repo)
   ~/.config/agent-harness/core/scripts/deps-schedule.sh enable my-app
   ~/.config/agent-harness/core/scripts/deps-schedule.sh disable my-app
   ~/.config/agent-harness/core/scripts/deps-schedule.sh status my-app

   # Portfolio-wide toggle across all hygiene-enabled repos in your workspace
   ~/.config/agent-harness/core/scripts/deps-schedule.sh enable --all --projects-dir ~/my-projects
   ~/.config/agent-harness/core/scripts/deps-schedule.sh disable --all --projects-dir ~/my-projects
   ~/.config/agent-harness/core/scripts/deps-schedule.sh status --all --projects-dir ~/my-projects

   # Preview commands without mutating GitHub variables
   ~/.config/agent-harness/core/scripts/deps-schedule.sh enable --all --dry-run
   ```
   *(Under the hood this manages the `ENABLE_DEPS_HYGIENE_SCHEDULE` GitHub repository variable via `gh variable set` / `gh variable get`.)*

4. **Trigger a Manual Run Anytime (`workflow_dispatch`):**
   Manual runs always execute even when `ENABLE_DEPS_HYGIENE_SCHEDULE` is `"false"`:
   ```bash
   # Trigger one repo or all repos immediately
   ~/.config/agent-harness/core/scripts/deps-schedule.sh run my-app
   ~/.config/agent-harness/core/scripts/deps-schedule.sh run --all --projects-dir ~/my-projects

   # Or inspect recent runs via gh CLI
   gh run list --workflow deps-hygiene.yml -R <owner>/<repo> --limit 5
   ```

5. **Pick Up an Automated Draft PR Locally (`/deps-maintenance`):**
   ```bash
   git checkout chore/deps-hygiene
   git pull
   ~/.config/agent-harness/core/scripts/verify-gates.sh "$(pwd)" --strict-audit
   # After fixing any breaking change / CVE and pushing:
   gh pr ready chore/deps-hygiene
   ```

---

## Privacy & Public Distribution Invariants
- **Zero Workstation Path Leakage:** Enforced by `git-pre-commit.sh` and Gate 2 in `verify-gates.sh`.
- **Zero Credentials / `.env*` Staging:** Enforced by `pre-tool-guard.sh`, `git-pre-commit.sh`, and Gate 2b (`gitleaks`).
- **Deterministic SAST & Docs-Only Fast Path:** Enforced by Gate 5b (`semgrep`) and live Semgrep MCP triage; `verify-gates.sh` automatically skips heavy code/test/build gates on docs-only (`*.md` / `LICENSE`) branches while still enforcing branch policy, path leaks, and Gitleaks (pass `--force-all` to override).
- **Self-Test Suite:** Run `./tests/test-harness.sh` anytime to validate all guards, `repo-standardize.sh`, and symlink targets in isolated temporary directories.
