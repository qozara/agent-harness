# AGENTS.md — AI Coding Agent Guidelines (`qozara/agent-harness`)

This document defines operational guidelines, architectural invariants, and verification commands for AI coding agents working on **`qozara/agent-harness`**.

---

## Critical Repository Invariants (Do Not Break)

1. **Portable Core vs. Thin Tool Adapters**:
   - Keep `core/` (`core/rules/`, `core/skills/`, `core/scripts/`, `core/mcp/`, `core/templates/`) 100% vendor- and model-agnostic. Never put Antigravity-only, OpenCode-only, or Claude-only identifiers into `core/rules/sdlc-lifecycle-gates.md` or `core/scripts/`.
   - Tool-specific rules, hooks, agents, and configs belong exclusively under `adapters/<tool>/`.

2. **Cross-Machine Portability & Zero Workstation Path Leakage (NON-NEGOTIABLE)**:
   - Scripts and documentation MUST use `$HOME`, `SCRIPT_DIR`, or repository-relative paths—never absolute OS user home directories or `file:///` absolute URIs.
   - In guard scripts and tests that detect path leaks, construct the regex dynamically so literal path-leak substrings never appear in tracked files.

3. **No Credentials, Secrets, or OS Artifacts**:
   - Never commit `.env` files, API tokens, `.DS_Store`, or `.sqlite`/`.ndjson`/`.db` files.

4. **Test-Driven Development (`Red -> Green -> Refactor`)**:
   - Add or update assertions in `tests/test-harness.sh` *before* changing guard scripts (`git-pre-commit.sh`, `git-pre-push.sh`, `verify-gates.sh`, `pre-tool-guard.sh`) or `setup-symlinks.sh`.
   - Never weaken assertions or skip tests to force a passing run.

5. **GitFlow Branching & Protected `main` Policy**:
   - Never commit or push directly to `main` or `master`. Work on `feature/<name>`, `refactor/<name>`, `fix/<name>`, or `chore/<name>`.

6. **Infrastructure & Deployment Governance (`infra-deployment`)**:
   - All Qozara Cloudflare and Vercel infrastructure is managed in `qozara/infra` (`modules/qozara-app` + isolated `stacks/{foundation,ai-proxy,quozen,quomida,quodo}`). `agent-harness` itself requires no infra stack.

---

## Verification Command Registry

```bash
# Run isolated harness unit & integration test suite (temp git repos + temp $HOME)
./tests/test-harness.sh

# Verify active symlinks, installed CLIs, Superpowers, Git hooks, and sibling AGENTS.md coverage
./setup-symlinks.sh --doctor

# Run deterministic quality gates (branch policy, path/artifact leaks, gitleaks, semgrep)
./core/scripts/verify-gates.sh "$(pwd)"

# Preview multi-repo dependency maintenance Wave plan (dry-run)
./core/scripts/deps-maintain.sh --all "$(dirname "$(pwd)")" --dry-run
```

---

## Key File Map

| Component | File Path |
| :--- | :--- |
| Vendor-Agnostic SDLC Rules | `core/rules/sdlc-lifecycle-gates.md` |
| Core Portable Skills (15) | `core/skills/` |
| Optional Domain Skills (9) | `optional-skills/` |
| Deterministic Gate Runner | `core/scripts/verify-gates.sh` |
| Dependency Maintenance Driver & DAG Planner | `core/scripts/deps-maintain.sh`, `core/scripts/lib/deps-graph.mjs` |
| GitHub Actions Hygiene Schedule Controller | `core/scripts/deps-schedule.sh` |
| Repo Bootstrap & Standards Auditor | `core/scripts/repo-standardize.sh` |
| Git Pre-Commit & Pre-Push Hooks | `core/scripts/git-pre-commit.sh`, `core/scripts/git-pre-push.sh` |
| Canonical MCP Definitions | `core/mcp/mcp-servers.json` |
| Standard `AGENTS.md` & CI/Hygiene Templates | `core/templates/AGENTS.md`, `core/templates/workflows/` |
| Antigravity Adapter (Rules, Hooks, Subagents) | `adapters/antigravity/` |
| OpenCode Adapter (Multi-Provider + Ollama) | `adapters/opencode/opencode.template.json` |
| Multi-Target Installer & Health Check | `setup-symlinks.sh` |
| Isolated Shell Test Suite | `tests/test-harness.sh` |
