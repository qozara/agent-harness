---
name: github-cli
description: Standard workflows for GitHub repository management, pull requests, issue tracking, and GitHub Actions via the gh CLI, with fallback to standard git. Use whenever creating repos, managing PRs/issues, inspecting CI runs, or querying the GitHub API.
---

# GitHub CLI (`gh`) & Git Integration

Use the GitHub CLI (`gh`) for GitHub platform features, and standard `git` for core version control operations or when GitHub CLI features are unnecessary or not requested.

> **Feedback Trace Invariant:** Every response using this skill must start on line 1 with:
> `> 🧭 [rules: agent-orchestration, sdlc-lifecycle-gates | skill: github-cli | agent: <role>]`

## Environment & Binary Resolution
- Ensure `gh` is available on `$PATH` (e.g., `/opt/homebrew/bin/gh` on Apple Silicon macOS, `/usr/local/bin/gh` on Intel macOS/Linux, or installed via your system package manager).
- Assumes authentication is active via the user's local session (`gh auth status`).

## When to Use `gh` vs. Standard `git`
- **Use `gh`** for GitHub-specific platform features:
  - Repository creation (`gh repo create`)
  - Issues management (listing, viewing, commenting, closing issues)
  - GitHub Actions management (triggering workflows, watching runs, viewing CI logs)
  - Pull requests (creating, reviewing, checking PR status)
  - GitHub API queries (`gh api ...`)
- **Fallback to standard `git`** whenever:
  - The user only requests local or standard Git operations (committing, branching, staging, rebasing, checking diffs, inspecting `git log` or `git status`).
  - Standard push/pull operations to existing remotes (`git push origin <branch>`, `git pull`).
  - The repository is not hosted on GitHub or `gh` is not authenticated/applicable for the task.
  - The user explicitly asks for standard `git` commands.

## Standard `gh` Commands

1. **Repository Management:**
   - Create private repo: `gh repo create <name> --private --source=. --remote=origin`
   - Create public repo: `gh repo create <name> --public --source=. --remote=origin`
   - View repo info: `gh repo view <owner/repo>`

2. **Issues Management:**
   - List issues: `gh issue list`
   - View issue details: `gh issue view <issue-number> --comments`
   - Close an issue: `gh issue close <issue-number> --comment "Resolved via <commit/PR>"`
   - Reopen an issue: `gh issue reopen <issue-number>`

3. **GitHub Actions:**
   - List workflows: `gh workflow list`
   - Trigger a workflow: `gh workflow run <workflow-name-or-id> --ref <branch>`
   - List recent runs: `gh run list --limit 5`
   - Watch run progress: `gh run watch <run-id>`
   - Inspect failure logs: `gh run view <run-id> --log-failed`

4. **Pull Requests:**
   - Create a PR: `gh pr create --title "..." --body "..."`
   - Check PR checks / CI status: `gh pr checks`
   - View PR status: `gh pr status`

## Standard `git` Fallback Workflows
- **Pushing code:** `git push origin <branch>`
- **Creating/Switching branches:** `git checkout -b <branch>` or `git switch -c <branch>`
- **Staging and Committing:** `git add <files>` && `git commit -m "..."`
- **Checking status and diffs:** `git status`, `git diff`
