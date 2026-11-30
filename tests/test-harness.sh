#!/usr/bin/env bash
# ==============================================================================
# test-harness.sh — Isolated TDD Suite for qozara/agent-harness
#
# Runs against ephemeral mktemp directories and fake $HOME environments.
# Never mutates the developer's real ~/.gemini, ~/.config, or workspace repos.
# ==============================================================================

set -euo pipefail

HARNESS_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PRE_COMMIT="${HARNESS_ROOT}/core/scripts/git-pre-commit.sh"
PRE_PUSH="${HARNESS_ROOT}/core/scripts/git-pre-push.sh"
VERIFY_GATES="${HARNESS_ROOT}/core/scripts/verify-gates.sh"
REPO_STANDARDIZE="${HARNESS_ROOT}/core/scripts/repo-standardize.sh"
PRE_TOOL_GUARD="${HARNESS_ROOT}/adapters/antigravity/pre-tool-guard.sh"
SETUP_SYMLINKS="${HARNESS_ROOT}/setup-symlinks.sh"

PASS_COUNT=0
FAIL_COUNT=0
TMP_ROOT="$(mktemp -d)"

cleanup() {
  rm -rf "$TMP_ROOT"
}
trap cleanup EXIT

pass() {
  echo "  ✅ PASS: $1"
  PASS_COUNT=$((PASS_COUNT + 1))
}

fail() {
  echo "  ❌ FAIL: $1"
  FAIL_COUNT=$((FAIL_COUNT + 1))
}

assert_eq() {
  local expected="$1"
  local actual="$2"
  local label="$3"
  if [[ "$expected" == "$actual" ]]; then
    pass "$label"
  else
    fail "$label (expected '$expected', got '$actual')"
  fi
}

assert_cmd_fails() {
  local label="$1"
  shift
  if "$@" >/dev/null 2>&1; then
    fail "$label (expected non-zero exit, got 0)"
  else
    pass "$label"
  fi
}

assert_cmd_passes() {
  local label="$1"
  shift
  if "$@" >/dev/null 2>&1; then
    pass "$label"
  else
    fail "$label (expected exit 0, got non-zero)"
  fi
}

make_temp_repo() {
  local name="$1"
  local branch="${2:-main}"
  local dir="${TMP_ROOT}/${name}"
  mkdir -p "$dir"
  git -C "$dir" init -b "$branch" >/dev/null 2>&1
  git -C "$dir" config user.name "Harness Test"
  git -C "$dir" config user.email "harness-test@example.com"
  echo "# ${name}" > "${dir}/README.md"
  git -C "$dir" add README.md
  git -C "$dir" commit -m "init" >/dev/null 2>&1
  echo "$dir"
}

run_hook_payload() {
  local cmd_line="$1"
  local cwd_path="$2"
  local payload
  payload="$(node -e '
    console.log(JSON.stringify({
      toolCall: { args: { CommandLine: process.argv[1], Cwd: process.argv[2] } },
      workspacePaths: [process.argv[2]]
    }));
  ' "$cmd_line" "$cwd_path")"
  printf '%s' "$payload" | "$PRE_TOOL_GUARD"
}

# Dynamic leak string so this test file contains zero literal workstation paths
LEAK_SAMPLE="/""Users/johndoe/workspace/app"

echo "=== Running qozara/agent-harness Test Suite ==="

# ------------------------------------------------------------------------------
# 1. Structure & Skill Pruning Checks
# ------------------------------------------------------------------------------
echo "[Suite 1] Repository structure & skill pruning"
core_skill_count="$(find "${HARNESS_ROOT}/core/skills" -mindepth 1 -maxdepth 1 -type d | wc -l | tr -d ' ')"
opt_skill_count="$(find "${HARNESS_ROOT}/optional-skills" -mindepth 1 -maxdepth 1 -type d | wc -l | tr -d ' ')"
assert_eq "13" "$core_skill_count" "core/skills contains exactly 13 skills"
assert_eq "9" "$opt_skill_count" "optional-skills contains exactly 9 skills"
if [[ -f "${HARNESS_ROOT}/core/mcp/mcp-servers.json" ]] && [[ -f "${HARNESS_ROOT}/adapters/opencode/opencode.template.json" ]] && [[ -f "${HARNESS_ROOT}/core/templates/AGENTS.md" ]]; then
  pass "core MCP, OpenCode template, and AGENTS.md template exist"
else
  fail "missing core/mcp/mcp-servers.json, opencode.template.json, or core/templates/AGENTS.md"
fi

# ------------------------------------------------------------------------------
# 2. git-pre-commit.sh Tests
# ------------------------------------------------------------------------------
echo "[Suite 2] core/scripts/git-pre-commit.sh"
if [[ -x "$PRE_COMMIT" ]]; then
  repo_main="$(make_temp_repo "repo-precommit-main" "main")"
  assert_cmd_fails "blocks commit on main branch" bash -c "cd '$repo_main' && '$PRE_COMMIT'"

  git -C "$repo_main" checkout -b master >/dev/null 2>&1
  assert_cmd_fails "blocks commit on master branch" bash -c "cd '$repo_main' && '$PRE_COMMIT'"

  git -C "$repo_main" checkout -b feature/demo >/dev/null 2>&1
  echo "hello" > "${repo_main}/clean.txt"
  git -C "$repo_main" add clean.txt
  assert_cmd_passes "allows clean commit on feature branch" bash -c "cd '$repo_main' && '$PRE_COMMIT'"

  # .env checks
  echo "SECRET=123" > "${repo_main}/.env"
  git -C "$repo_main" add -f .env
  assert_cmd_fails "blocks staged .env" bash -c "cd '$repo_main' && '$PRE_COMMIT'"
  git -C "$repo_main" reset HEAD .env >/dev/null 2>&1
  rm -f "${repo_main}/.env"

  mkdir -p "${repo_main}/apps/web"
  echo "SECRET=123" > "${repo_main}/apps/web/.env.production"
  git -C "$repo_main" add -f apps/web/.env.production
  assert_cmd_fails "blocks staged nested .env.production" bash -c "cd '$repo_main' && '$PRE_COMMIT'"
  git -C "$repo_main" reset HEAD apps/web/.env.production >/dev/null 2>&1
  rm -rf "${repo_main}/apps"

  echo "KEY=placeholder" > "${repo_main}/.env.example"
  echo "KEY=placeholder" > "${repo_main}/.env.sample"
  git -C "$repo_main" add .env.example .env.sample
  assert_cmd_passes "allows staged .env.example and .env.sample" bash -c "cd '$repo_main' && '$PRE_COMMIT'"

  # Database artifact checks
  for db_file in data.sqlite dump.sqlite3 seed.ndjson local.db; do
    echo "x" > "${repo_main}/${db_file}"
    git -C "$repo_main" add "$db_file"
    assert_cmd_fails "blocks staged ${db_file}" bash -c "cd '$repo_main' && '$PRE_COMMIT'"
    git -C "$repo_main" reset HEAD "$db_file" >/dev/null 2>&1
    rm -f "${repo_main}/${db_file}"
  done

  # Workstation path leak check
  echo "const p = '${LEAK_SAMPLE}';" > "${repo_main}/leak.ts"
  git -C "$repo_main" add leak.ts
  assert_cmd_fails "blocks staged workstation path leak" bash -c "cd '$repo_main' && '$PRE_COMMIT'"
  git -C "$repo_main" reset HEAD leak.ts >/dev/null 2>&1
  rm -f "${repo_main}/leak.ts"
else
  fail "git-pre-commit.sh missing or not executable"
fi

# ------------------------------------------------------------------------------
# 3. adapters/antigravity/pre-tool-guard.sh Tests
# ------------------------------------------------------------------------------
echo "[Suite 3] adapters/antigravity/pre-tool-guard.sh"
if [[ -x "$PRE_TOOL_GUARD" ]]; then
  repo_guard="$(make_temp_repo "repo-guard" "main")"
  decision_main="$(run_hook_payload 'git commit -m "test"' "$repo_guard")"
  if [[ "$decision_main" == *'"deny"'* ]]; then
    pass "denies git commit on main"
  else
    fail "expected deny for git commit on main, got: $decision_main"
  fi

  git -C "$repo_guard" checkout -b feature/guard-test >/dev/null 2>&1
  echo "TOKEN=abc" > "${repo_guard}/.env"
  decision_add_env="$(run_hook_payload 'git add .env' "$repo_guard")"
  if [[ "$decision_add_env" == *'"deny"'* ]]; then
    pass "denies explicit git add .env"
  else
    fail "expected deny for git add .env, got: $decision_add_env"
  fi

  decision_add_all_unignored="$(run_hook_payload 'git add -A' "$repo_guard")"
  if [[ "$decision_add_all_unignored" == *'"deny"'* ]]; then
    pass "denies git add -A when unignored .env exists"
  else
    fail "expected deny for git add -A with unignored .env, got: $decision_add_all_unignored"
  fi

  echo ".env" > "${repo_guard}/.gitignore"
  git -C "$repo_guard" add .gitignore
  decision_add_all_ignored="$(run_hook_payload 'git add -A' "$repo_guard")"
  if [[ "$decision_add_all_ignored" == *'"allow"'* ]]; then
    pass "allows git add -A when .env is gitignored"
  else
    fail "expected allow for git add -A when .env is gitignored, got: $decision_add_all_ignored"
  fi

  echo "KEY=example" > "${repo_guard}/.env.example"
  decision_add_example="$(run_hook_payload 'git add .env.example' "$repo_guard")"
  if [[ "$decision_add_example" == *'"allow"'* ]]; then
    pass "allows git add .env.example"
  else
    fail "expected allow for git add .env.example, got: $decision_add_example"
  fi

  echo "const p = '${LEAK_SAMPLE}';" > "${repo_guard}/bad.ts"
  git -C "$repo_guard" add bad.ts
  decision_commit_leak="$(run_hook_payload 'git commit -m "bad"' "$repo_guard")"
  if [[ "$decision_commit_leak" == *'"deny"'* ]]; then
    pass "denies git commit when staged file triggers git-pre-commit.sh"
  else
    fail "expected deny for git commit with staged leak, got: $decision_commit_leak"
  fi
else
  fail "pre-tool-guard.sh missing or not executable"
fi

# ------------------------------------------------------------------------------
# 4. core/scripts/verify-gates.sh Tests
# ------------------------------------------------------------------------------
echo "[Suite 4] core/scripts/verify-gates.sh"
if [[ -x "$VERIFY_GATES" ]]; then
  repo_vg="$(make_temp_repo "repo-vg" "main")"
  assert_cmd_fails "verify-gates fails on main branch" "$VERIFY_GATES" "$repo_vg"

  git -C "$repo_vg" checkout -b refactor/vg-clean >/dev/null 2>&1
  echo "clean change" > "${repo_vg}/note.md"
  git -C "$repo_vg" add note.md
  assert_cmd_passes "verify-gates passes clean refactor branch" "$VERIFY_GATES" "$repo_vg"

  echo "const p = '${LEAK_SAMPLE}';" > "${repo_vg}/leak.js"
  assert_cmd_fails "verify-gates fails on workstation path leak" "$VERIFY_GATES" "$repo_vg"
  rm -f "${repo_vg}/leak.js"

  # Docs-only fast path tests (repo with intentionally failing test script)
  repo_docs="$(make_temp_repo "repo-vg-docs" "main")"
  printf '{"name":"docs-test","scripts":{"check":"exit 1","test":"exit 1","build":"exit 1"}}\n' > "${repo_docs}/package.json"
  git -C "$repo_docs" add package.json
  git -C "$repo_docs" commit -m "add package.json" >/dev/null 2>&1

  git -C "$repo_docs" checkout -b chore/docs-only >/dev/null 2>&1
  echo "# Updated Agents Guide" > "${repo_docs}/AGENTS.md"
  git -C "$repo_docs" add AGENTS.md
  git -C "$repo_docs" commit -m "docs: add AGENTS.md" >/dev/null 2>&1
  assert_cmd_passes "verify-gates auto-skips heavy code/test/build gates on docs-only branch" "$VERIFY_GATES" "$repo_docs"
  assert_cmd_fails "verify-gates --force-all runs heavy gates even on docs-only branch" "$VERIFY_GATES" "$repo_docs" --force-all

  echo "Leaked path: ${LEAK_SAMPLE}" >> "${repo_docs}/AGENTS.md"
  assert_cmd_fails "verify-gates still enforces path-leak gate on docs-only branch" "$VERIFY_GATES" "$repo_docs"
  git -C "$repo_docs" checkout -- AGENTS.md

  echo "export const x = 1;" > "${repo_docs}/index.ts"
  git -C "$repo_docs" add index.ts
  assert_cmd_fails "verify-gates runs heavy gates when branch mixes docs and code" "$VERIFY_GATES" "$repo_docs"
else
  fail "verify-gates.sh missing or not executable"
fi

# ------------------------------------------------------------------------------
# 5. setup-symlinks.sh Multi-Target, Hook Safety, --doctor, --clean-global Tests
# ------------------------------------------------------------------------------
echo "[Suite 5] setup-symlinks.sh"
TMP_HOME="${TMP_ROOT}/fake-home"
TMP_PROJECTS="${TMP_ROOT}/projects"
mkdir -p "$TMP_HOME" "$TMP_PROJECTS"

repo_plain="$(make_temp_repo "projects/plain-repo" "main")"
echo "# AGENTS" > "${repo_plain}/AGENTS.md"

repo_husky="$(make_temp_repo "projects/husky-repo" "main")"
mkdir -p "${repo_husky}/.husky"
echo "echo husky" > "${repo_husky}/.husky/pre-commit"

repo_lefthook="$(make_temp_repo "projects/lefthook-repo" "main")"
echo "pre-commit:" > "${repo_lefthook}/lefthook.yml"

setup_out="$(HOME="$TMP_HOME" "$SETUP_SYMLINKS" --targets all --projects-dir "$TMP_PROJECTS" 2>&1)" || {
  echo "$setup_out"
  fail "setup-symlinks.sh --targets all failed"
}

if [[ -L "${TMP_HOME}/.gemini/config/rules/sdlc-lifecycle-gates.md" ]] && \
   [[ -L "${TMP_HOME}/.gemini/config/rules/agent-orchestration.md" ]] && \
   [[ -L "${TMP_HOME}/.gemini/config/hooks.json" ]] && \
   [[ -L "${TMP_HOME}/.gemini/config/mcp_config.json" ]] && \
   [[ -L "${TMP_HOME}/.gemini/config/agents/reviewer.md" ]] && \
   [[ -L "${TMP_HOME}/.config/opencode/skills/feature-lifecycle" ]] && \
   [[ -L "${TMP_HOME}/.config/opencode/rules/sdlc-lifecycle-gates.md" ]] && \
   [[ -L "${TMP_HOME}/.config/opencode/opencode.json" ]] && \
   [[ -L "${TMP_HOME}/.claude/skills/feature-lifecycle" ]] && \
   [[ -L "${TMP_HOME}/.agents/skills/feature-lifecycle" ]] && \
   [[ -L "${TMP_HOME}/.config/agent-harness" ]]; then
  pass "created symlinks for antigravity, opencode, claude, generic, and ~/.config/agent-harness"
else
  fail "missing one or more expected target symlinks"
fi

if [[ -L "${repo_plain}/.git/hooks/pre-commit" ]] && [[ -L "${repo_plain}/.git/hooks/pre-push" ]]; then
  pass "installed pre-commit and pre-push hooks in plain-repo"
else
  fail "missing pre-commit or pre-push hook in plain-repo"
fi

if [[ ! -e "${repo_husky}/.git/hooks/pre-commit" ]] && [[ ! -e "${repo_lefthook}/.git/hooks/pre-commit" ]] && [[ "$setup_out" == *"Skipping"* ]]; then
  pass "skipped overwriting hooks in husky and lefthook repos with warning"
else
  fail "did not safely skip husky/lefthook repos"
fi

doctor_out="$(HOME="$TMP_HOME" "$SETUP_SYMLINKS" --targets all --projects-dir "$TMP_PROJECTS" --doctor 2>&1 || true)"
if [[ "$doctor_out" == *"husky-repo"* ]] && [[ "$doctor_out" == *"MISSING root AGENTS.md"* ]]; then
  pass "--doctor accurately reports missing root AGENTS.md"
else
  fail "--doctor output missing expected AGENTS.md audit details: $doctor_out"
fi

HOME="$TMP_HOME" "$SETUP_SYMLINKS" --clean-global >/dev/null 2>&1
if [[ ! -L "${TMP_HOME}/.gemini/config/rules/sdlc-lifecycle-gates.md" ]] && \
   [[ ! -L "${TMP_HOME}/.config/opencode/skills/feature-lifecycle" ]] && \
   [[ ! -L "${TMP_HOME}/.claude/skills/feature-lifecycle" ]] && \
   [[ ! -L "${TMP_HOME}/.config/agent-harness" ]]; then
  pass "--clean-global removes all harness symlinks cleanly"
else
  fail "--clean-global left stale symlinks behind"
fi

# ------------------------------------------------------------------------------
# 6. core/scripts/repo-standardize.sh Tests
# ------------------------------------------------------------------------------
echo "[Suite 6] core/scripts/repo-standardize.sh"
if [[ -x "$REPO_STANDARDIZE" ]]; then
  repo_new_node="$(make_temp_repo "repo-new-node" "main")"
  printf '{"name":"demo-lib","scripts":{"check":"tsc --noEmit","lint":"eslint .","test":"vitest run","build":"tsup"}}\n' > "${repo_new_node}/package.json"
  assert_cmd_passes "repo-standardize --init scaffolds node-lib repo" "$REPO_STANDARDIZE" --init "$repo_new_node" --type node-lib
  if [[ -f "${repo_new_node}/AGENTS.md" ]] && \
     [[ -f "${repo_new_node}/.gitignore" ]] && \
     [[ -f "${repo_new_node}/.github/workflows/ci.yml" ]] && \
     [[ -L "${repo_new_node}/.git/hooks/pre-commit" ]] && \
     [[ -L "${repo_new_node}/.git/hooks/pre-push" ]] && \
     grep -q "paths-ignore:" "${repo_new_node}/.github/workflows/ci.yml" && \
     grep -q "npm audit --audit-level=high" "${repo_new_node}/.github/workflows/ci.yml" && \
     grep -q "gitleaks" "${repo_new_node}/.github/workflows/ci.yml"; then
    pass "node-lib init creates AGENTS.md, .gitignore, standard ci.yml, and git hooks"
  else
    fail "node-lib init missing expected files or CI security/docs-filter directives"
  fi
  assert_cmd_passes "repo-standardize --audit passes on freshly standardized node-lib repo" "$REPO_STANDARDIZE" --audit "$repo_new_node"

  repo_req="$(make_temp_repo "repo-req-checks" "main")"
  printf '{"name":"req-app","scripts":{"check":"tsc --noEmit","test":"vitest run","build":"vite build"}}\n' > "${repo_req}/package.json"
  assert_cmd_passes "repo-standardize --init --with-required-checks scaffolds paths-filter CI" "$REPO_STANDARDIZE" --init "$repo_req" --type node-app --with-required-checks
  if grep -q "dorny/paths-filter" "${repo_req}/.github/workflows/ci.yml" && ! grep -q "paths-ignore:" "${repo_req}/.github/workflows/ci.yml"; then
    pass "--with-required-checks uses in-job dorny/paths-filter instead of top-level paths-ignore"
  else
    fail "--with-required-checks did not generate safe paths-filter workflow"
  fi

  repo_drift="$(make_temp_repo "repo-drift" "main")"
  printf '{"name":"drift-app","scripts":{"check":"tsc --noEmit","test":"vitest run","build":"vite build"}}\n' > "${repo_drift}/package.json"
  mkdir -p "${repo_drift}/.agent/rules"
  echo "old" > "${repo_drift}/.agent/rules/old.md"
  assert_cmd_fails "repo-standardize --audit flags missing AGENTS.md, legacy .agent/, and missing ci.yml" "$REPO_STANDARDIZE" --audit "$repo_drift"
else
  fail "repo-standardize.sh missing or not executable"
fi

echo "----------------------------------------------"
echo "Summary: ${PASS_COUNT} passed, ${FAIL_COUNT} failed"
if [[ "$FAIL_COUNT" -gt 0 ]]; then
  exit 1
fi
