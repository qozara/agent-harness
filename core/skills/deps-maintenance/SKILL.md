---
name: deps-maintenance
description: Deterministic multi-repo dependency updates, strict npm audit remediation (0 vulnerabilities), and chore/deps-hygiene Draft PR recovery using deps-maintain.sh. Use whenever asked to update dependencies, run audit hygiene across one or more repos, or resolve automated dependency escalation Draft PRs.
---

# Dependency Maintenance & Audit Hygiene (`/deps-maintenance`)

Runs deterministic non-breaking dependency updates and strict `npm audit` verification across a single repository (`--repo`) or an entire workspace (`--all`) in topological Wave order (libraries before consumers), escalating to the AI agent **only** when breaking changes, cross-major CVEs, or failing tests/builds require code fixes.

> **Feedback Trace Invariant:** Every response using this skill must start on line 1 with:
> `> 🧭 [rules: agent-orchestration, sdlc-lifecycle-gates | skill: deps-maintenance | agent: <role>]`

## Execution Protocol

1. **Always Run the Deterministic Driver First (Black-Box):**
   - Single repo:
     ```bash
     ~/.config/agent-harness/core/scripts/deps-maintain.sh --repo "$(pwd)" --mode pr --check-draft-prs
     ```
   - Multi-repo workspace (topological Wave order: public libraries → npm registry wait → downstream apps):
     ```bash
     ~/.config/agent-harness/core/scripts/deps-maintain.sh --all "$(dirname "$(pwd)")" --mode pr --check-draft-prs
     ```
   - Preview Wave order without modifying files:
     ```bash
     ~/.config/agent-harness/core/scripts/deps-maintain.sh --all "$(dirname "$(pwd)")" --dry-run
     ```

2. **Check Open Escalation Draft PRs (Option 2A Cloud Handoff):**
   - If a repo's standalone `.github/workflows/deps-hygiene.yml` opened a Draft PR on `chore/deps-hygiene`, check out that branch locally, inspect the PR failure log, resolve the breaking change or CVE, re-run `verify-gates.sh --strict-audit`, push, and mark the PR ready (`gh pr ready`).

3. **Agent Takeover on Exit `2` (`.git/deps-escalation.json`):**
   - When `deps-maintain.sh` exits `2`, read `<repo>/.git/deps-escalation.json` (`failedStep`, `auditSummary`, `outdatedMajors`, `logTail`).
   - Apply **systematic debugging + TDD** (`Red -> Green -> Refactor`):
     - Prefer clean `overrides` or non-breaking patches first.
     - Step across a major version only when required by an advisory or peer compatibility, verifying peer constraints and code call sites.
   - Re-run deterministic strict verification before committing or pushing:
     ```bash
     ~/.config/agent-harness/core/scripts/verify-gates.sh "$(pwd)" --strict-audit
     ```

4. **Diff Safety Policy (NON-NEGOTIABLE):**
   - **Manifest-only diff** (`package.json` + `package-lock.json` only) with all strict gates green → eligible for `--mode auto-merge`.
   - **Source, test, or CI workflow files modified** during agent recovery → keep in a standard PR for human review (and run `@reviewer` on multi-file changes); **never** unattended auto-merge into `main`.

## GitHub Actions Controls (Standalone Option 2A)

Any Node repository standardized with `--with-deps-hygiene` runs `.github/workflows/deps-hygiene.yml` independently with zero dependency on `agent-harness`:

- **Scaffold on a new or existing repo:**
  ```bash
  ~/.config/agent-harness/core/scripts/repo-standardize.sh --init <repo_dir> --type <node-lib|node-app> --with-deps-hygiene
  ~/.config/agent-harness/core/scripts/deps-schedule.sh disable <repo_dir>
  ```
- **Toggle weekly scheduled runs (single repo or `--all`; 0 Actions minutes when disabled):**
  ```bash
  ~/.config/agent-harness/core/scripts/deps-schedule.sh enable <repo|owner/repo>
  ~/.config/agent-harness/core/scripts/deps-schedule.sh disable <repo|owner/repo>
  ~/.config/agent-harness/core/scripts/deps-schedule.sh enable --all --projects-dir "$(dirname "$(pwd)")"
  ~/.config/agent-harness/core/scripts/deps-schedule.sh disable --all --projects-dir "$(dirname "$(pwd)")"
  ~/.config/agent-harness/core/scripts/deps-schedule.sh status --all
  ```
- **Trigger manually anytime (bypasses schedule toggle):**
  ```bash
  ~/.config/agent-harness/core/scripts/deps-schedule.sh run <repo|--all>
  ```
- **PR creation prerequisite:** Ensure *"Allow GitHub Actions to create and approve pull requests"* is enabled in Organization/Repository **Settings → Actions → General → Workflow permissions**.
