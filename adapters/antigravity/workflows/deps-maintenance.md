---
name: deps-maintenance
description: Deterministic dependency updates, strict npm audit hygiene, and chore/deps-hygiene Draft PR recovery via deps-maintain.sh.
---

Autonomously execute the `deps-maintenance` skill (`~/.gemini/config/skills/deps-maintenance/SKILL.md`) using `~/.config/agent-harness/core/scripts/deps-maintain.sh` black-box first, intervening only on Exit `2` (`.git/deps-escalation.json`) or open `chore/deps-hygiene` Draft PRs:
- **Response Badge:** Maintain line 1 trace badge: `> 🧭 [rules: agent-orchestration, sdlc-lifecycle-gates | skill: deps-maintenance | agent: <role>]`.
1. Run `deps-maintain.sh --all <parent_dir>` (or `--repo "$(pwd)"`) to compute topological Waves, update non-breaking ranges, sync `overrides`, and enforce `verify-gates.sh --strict-audit`.
2. If any repository exits `2` or has an open `[Needs Agent]` Draft PR on `chore/deps-hygiene`, read `.git/deps-escalation.json` / PR log, apply minimal surgical fixes with TDD, and re-run `verify-gates.sh --strict-audit`.
3. Enforce Diff Safety Policy: never auto-merge PRs where source or test code was modified by the agent; present a clear portfolio summary table upon completion.
