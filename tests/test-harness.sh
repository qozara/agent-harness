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
assert_eq "15" "$core_skill_count" "core/skills contains exactly 15 skills"
assert_eq "9" "$opt_skill_count" "optional-skills contains exactly 9 skills"
if [[ -f "${HARNESS_ROOT}/core/mcp/mcp-servers.json" ]] && \
   [[ -f "${HARNESS_ROOT}/adapters/opencode/opencode.template.json" ]] && \
   [[ -f "${HARNESS_ROOT}/core/templates/AGENTS.md" ]] && \
   [[ -x "${HARNESS_ROOT}/core/scripts/deps-maintain.sh" ]] && \
   [[ -f "${HARNESS_ROOT}/core/scripts/lib/deps-graph.mjs" ]] && \
   [[ -f "${HARNESS_ROOT}/core/skills/deps-maintenance/SKILL.md" ]] && \
   [[ -f "${HARNESS_ROOT}/core/skills/infra-deployment/SKILL.md" ]] && \
   [[ -f "${HARNESS_ROOT}/adapters/antigravity/workflows/deps-maintenance.md" ]] && \
   [[ -f "${HARNESS_ROOT}/core/templates/workflows/deps-hygiene.yml" ]] && \
   [[ -f "${HARNESS_ROOT}/core/templates/workflows/ci-infra.yml" ]]; then
  pass "core MCP, OpenCode template, AGENTS.md template, deps-maintenance, and infra-deployment files exist"
else
  fail "missing expected core/adapter/template files for deps-maintenance or infra-deployment"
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
  vg_help="$("$VERIFY_GATES" --help 2>&1)"
  if [[ "$vg_help" == *"--strict-audit"* ]]; then
    pass "verify-gates --help documents --strict-audit"
  else
    fail "verify-gates --help missing --strict-audit"
  fi
  assert_cmd_passes "verify-gates --strict-audit passes on clean branch" "$VERIFY_GATES" "$repo_vg" --strict-audit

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

  # --with-deps-hygiene tests (node-lib vs node-app cron schedules & independence)
  repo_hyg_lib="$(make_temp_repo "repo-hyg-lib" "main")"
  printf '{"name":"hyg-lib","scripts":{"test":"vitest run"}}\n' > "${repo_hyg_lib}/package.json"
  assert_cmd_passes "repo-standardize --init --with-deps-hygiene scaffolds node-lib" "$REPO_STANDARDIZE" --init "$repo_hyg_lib" --type node-lib --with-deps-hygiene
  if [[ -f "${repo_hyg_lib}/.github/workflows/deps-hygiene.yml" ]] && \
     grep -q "0 6 \* \* 1" "${repo_hyg_lib}/.github/workflows/deps-hygiene.yml" && \
     grep -q "vars.ENABLE_DEPS_HYGIENE_SCHEDULE == 'true'" "${repo_hyg_lib}/.github/workflows/deps-hygiene.yml" && \
     grep -q "workflow_dispatch" "${repo_hyg_lib}/.github/workflows/deps-hygiene.yml" && \
     grep -q "actions/checkout@11d5960a326750d5838078e36cf38b85af677262" "${repo_hyg_lib}/.github/workflows/deps-hygiene.yml" && \
     ! grep -q "agent-harness" "${repo_hyg_lib}/.github/workflows/deps-hygiene.yml"; then
    pass "node-lib deps-hygiene.yml uses 06:00 Monday cron, schedule toggle, pinned SHAs, and zero agent-harness refs"
  else
    fail "node-lib deps-hygiene.yml missing expected schedule, SHA pins, or independence"
  fi
  assert_cmd_passes "repo-standardize --audit passes with deps-hygiene.yml" "$REPO_STANDARDIZE" --audit "$repo_hyg_lib"

  repo_hyg_app="$(make_temp_repo "repo-hyg-app" "main")"
  printf '{"name":"hyg-app","scripts":{"test":"vitest run"}}\n' > "${repo_hyg_app}/package.json"
  assert_cmd_passes "repo-standardize --init --with-deps-hygiene scaffolds node-app" "$REPO_STANDARDIZE" --init "$repo_hyg_app" --type node-app --with-deps-hygiene
  if [[ -f "${repo_hyg_app}/.github/workflows/deps-hygiene.yml" ]] && \
     grep -q "0 7 \* \* 1" "${repo_hyg_app}/.github/workflows/deps-hygiene.yml"; then
    pass "node-app deps-hygiene.yml uses 07:00 Monday cron"
  else
    fail "node-app deps-hygiene.yml missing 07:00 Monday cron"
  fi

  build_line="$(grep -n 'run_step "npm run build"' "${repo_hyg_app}/.github/workflows/deps-hygiene.yml" | cut -d: -f1)"
  check_line="$(grep -n 'run_step "npm run check"' "${repo_hyg_app}/.github/workflows/deps-hygiene.yml" | cut -d: -f1)"
  test_line="$(grep -n 'run_step "npm test"' "${repo_hyg_app}/.github/workflows/deps-hygiene.yml" | cut -d: -f1)"
  if [[ -n "$build_line" && -n "$check_line" && -n "$test_line" && "$build_line" -lt "$check_line" && "$build_line" -lt "$test_line" ]] && \
     grep -q "/tmp/hygiene-failed-step.log" "${repo_hyg_app}/.github/workflows/deps-hygiene.yml"; then
    pass "deps-hygiene.yml runs npm run build before npm run check and npm test and isolates failing step log"
  else
    fail "deps-hygiene.yml build-before-check/test ordering or failed-step log capture missing"
  fi

  # Custom-repo bypass: re-running --init --with-deps-hygiene must not overwrite or modify customized repo files
  repo_custom="$(make_temp_repo "repo-custom-bypass" "main")"
  mkdir -p "${repo_custom}/.github/workflows"
  printf '.DS_Store\n.env\n.env.*\nnode_modules/\n' > "${repo_custom}/.gitignore"
  printf '# Custom AGENTS\n' > "${repo_custom}/AGENTS.md"
  printf 'name: Custom CI\n' > "${repo_custom}/.github/workflows/ci.yml"
  printf 'name: Custom Hygiene\nenv:\n  PREBUILT_CATALOG_URL: custom\n' > "${repo_custom}/.github/workflows/deps-hygiene.yml"
  printf '{"name":"custom-app","scripts":{"test":"vitest run"}}\n' > "${repo_custom}/package.json"
  git -C "$repo_custom" add -A && git -C "$repo_custom" commit -m "custom setup" >/dev/null 2>&1
  assert_cmd_passes "repo-standardize --init safely bypasses existing custom repo files" "$REPO_STANDARDIZE" --init "$repo_custom" --type node-app --with-deps-hygiene
  if [[ -z "$(git -C "$repo_custom" status --porcelain)" ]] && grep -q "PREBUILT_CATALOG_URL: custom" "${repo_custom}/.github/workflows/deps-hygiene.yml"; then
    pass "repo-standardize --init leaves custom .gitignore, AGENTS.md, ci.yml, and deps-hygiene.yml untouched"
  else
    fail "repo-standardize --init modified existing customized repo files: $(git -C "$repo_custom" status --porcelain)"
  fi
else
  fail "repo-standardize.sh missing or not executable"
fi

# ------------------------------------------------------------------------------
# 7. core/scripts/deps-maintain.sh & lib/deps-graph.mjs Tests
# ------------------------------------------------------------------------------
echo "[Suite 7] core/scripts/deps-maintain.sh & lib/deps-graph.mjs"
DEPS_MAINTAIN="${HARNESS_ROOT}/core/scripts/deps-maintain.sh"
DEPS_GRAPH="${HARNESS_ROOT}/core/scripts/lib/deps-graph.mjs"
if [[ -x "$DEPS_MAINTAIN" && -f "$DEPS_GRAPH" ]]; then
  assert_cmd_passes "deps-maintain.sh --help exits 0" "$DEPS_MAINTAIN" --help

  # Synthetic 3-repo workspace: lib-a (@demo/lib-a), app-b (depends on @demo/lib-a), site-c (static)
  TMP_WS="${TMP_ROOT}/deps-ws"
  mkdir -p "$TMP_WS"
  ws_lib="$(make_temp_repo "deps-ws/lib-a" "main")"
  mkdir -p "${ws_lib}/packages/core"
  printf '{"name":"lib-a-root","private":true,"workspaces":["packages/*"],"devDependencies":{"react":"^18.3.1","typescript":"^5.6.3","vitest":"^5.0.5"},"overrides":{"@vitest/mocker":"5.0.5","vite":"6.4.5"}}\n' > "${ws_lib}/package.json"
  printf '{"name":"@demo/lib-a","version":"1.0.0","publishConfig":{"access":"public"},"peerDependencies":{"react":">=18.0.0 <20.0.0"}}\n' > "${ws_lib}/packages/core/package.json"
  git -C "$ws_lib" add -A && git -C "$ws_lib" commit -m "init lib" >/dev/null 2>&1

  ws_app="$(make_temp_repo "deps-ws/app-b" "main")"
  printf '{"name":"@demo/app-b","version":"1.0.0","dependencies":{"@demo/lib-a":"^1.0.0"}}\n' > "${ws_app}/package.json"
  git -C "$ws_app" add -A && git -C "$ws_app" commit -m "init app" >/dev/null 2>&1

  ws_site="$(make_temp_repo "deps-ws/site-c" "main")"
  echo "<html></html>" > "${ws_site}/index.html"
  git -C "$ws_site" add -A && git -C "$ws_site" commit -m "init site" >/dev/null 2>&1

  waves_json="$(node "$DEPS_GRAPH" plan-waves "$TMP_WS")"
  waves_check="$(node -e '
    const data = JSON.parse(process.argv[1]);
    const w0 = (data.waves[0] || []).map(r => r.name);
    const w1 = (data.waves[1] || []).map(r => r.name);
    const all = data.waves.flat().map(r => r.name);
    if (w0.includes("lib-a") && w1.includes("app-b") && !all.includes("site-c")) process.exit(0);
    process.exit(1);
  ' "$waves_json" && echo "ok" || echo "fail")"
  assert_eq "ok" "$waves_check" "plan-waves places lib-a in Wave 0, app-b in Wave 1, and omits static site-c"

  outdated_file="${TMP_ROOT}/outdated.json"
  cat > "$outdated_file" <<'EOF'
{
  "react": { "current": "18.3.1", "wanted": "19.3.1", "latest": "19.3.1" },
  "typescript": { "current": "5.6.3", "wanted": "5.9.3", "latest": "7.0.2" },
  "vitest": { "current": "5.0.5", "wanted": "5.1.2", "latest": "5.1.2" }
}
EOF
  published_file="${TMP_ROOT}/published.json"
  printf '{"@demo/lib-a":"1.0.1"}\n' > "$published_file"

  node "$DEPS_GRAPH" bump-manifests "$ws_lib" --outdated-json "$outdated_file" --bump-patch-public >/dev/null
  lib_check="$(node -e '
    const fs = require("fs");
    const root = JSON.parse(fs.readFileSync(process.argv[1] + "/package.json", "utf8"));
    const pkg = JSON.parse(fs.readFileSync(process.argv[1] + "/packages/core/package.json", "utf8"));
    if (root.devDependencies.react === "^18.3.1" &&
        root.devDependencies.typescript === "^5.9.3" &&
        root.devDependencies.vitest === "^5.1.2" &&
        root.overrides["@vitest/mocker"] === "5.1.2" &&
        pkg.version === "1.0.1") process.exit(0);
    process.exit(1);
  ' "$ws_lib" && echo "ok" || echo "fail")"
  assert_eq "ok" "$lib_check" "bump-manifests preserves peer floor, bumps wanted, syncs overrides, and bumps public patch"

  node "$DEPS_GRAPH" bump-manifests "$ws_app" --published-json "$published_file" >/dev/null
  app_check="$(node -e '
    const fs = require("fs");
    const appPkg = JSON.parse(fs.readFileSync(process.argv[1] + "/package.json", "utf8"));
    if (appPkg.dependencies["@demo/lib-a"] === "^1.0.1") process.exit(0);
    process.exit(1);
  ' "$ws_app" && echo "ok" || echo "fail")"
  assert_eq "ok" "$app_check" "bump-manifests updates consumer range from published-json"

  git -C "$ws_app" checkout -- package.json
  log_file="${TMP_ROOT}/fail.log"
  printf 'line1\nERR audit failed\n' > "$log_file"
  node "$DEPS_GRAPH" write-escalation "$ws_app" --step audit --log-file "$log_file" >/dev/null
  if [[ -f "${ws_app}/.git/deps-escalation.json" ]] && [[ -z "$(git -C "$ws_app" status --porcelain)" ]]; then
    pass "write-escalation writes untracked .git/deps-escalation.json cleanly"
  else
    fail "write-escalation missing file or dirtied working tree"
  fi

  git -C "$ws_lib" checkout -- package.json packages/core/package.json
  dry_out="$("$DEPS_MAINTAIN" --all "$TMP_WS" --dry-run 2>&1)"
  if [[ "$dry_out" == *"Wave 0"* ]] && [[ "$dry_out" == *"lib-a"* ]] && [[ "$dry_out" == *"Wave 1"* ]] && [[ "$dry_out" == *"app-b"* ]]; then
    pass "deps-maintain.sh --all --dry-run prints Wave 0 and Wave 1 plan"
  else
    fail "deps-maintain.sh --all --dry-run unexpected output: $dry_out"
  fi

  # Portability check: core/scripts and core/templates must never hardcode org/repo names or local workspace paths
  if grep -rnE "quomida|quozen|ai-proxy|cloud-sync|google-auth|pwa-kit|@qozara|VSCodeProjects" "${HARNESS_ROOT}/core/scripts" "${HARNESS_ROOT}/core/templates" >/dev/null 2>&1; then
    fail "core/scripts or core/templates contains hardcoded repo/org/workspace names"
  else
    pass "core/scripts and core/templates contain zero hardcoded repo/org/workspace names"
  fi
else
  fail "deps-maintain.sh or lib/deps-graph.mjs missing/not executable"
fi

echo "[Suite 8] core/scripts/deps-schedule.sh"
DEPS_SCHEDULE="${HARNESS_ROOT}/core/scripts/deps-schedule.sh"
if [[ -x "$DEPS_SCHEDULE" ]]; then
  assert_cmd_passes "deps-schedule.sh --help exits 0" "$DEPS_SCHEDULE" --help

  SCHED_WS="${TMP_ROOT}/sched-ws"
  mkdir -p "${SCHED_WS}/repo-https/.github/workflows" "${SCHED_WS}/repo-ssh/.github/workflows" "${SCHED_WS}/repo-no-hygiene"
  git -C "${SCHED_WS}/repo-https" init -q
  git -C "${SCHED_WS}/repo-https" remote add origin "https://github.com/acme/repo-https.git"
  touch "${SCHED_WS}/repo-https/.github/workflows/deps-hygiene.yml"

  git -C "${SCHED_WS}/repo-ssh" init -q
  git -C "${SCHED_WS}/repo-ssh" remote add origin "git@github.com:acme/Repo-SSH.git"
  touch "${SCHED_WS}/repo-ssh/.github/workflows/deps-hygiene.yml"

  git -C "${SCHED_WS}/repo-no-hygiene" init -q
  git -C "${SCHED_WS}/repo-no-hygiene" remote add origin "https://github.com/acme/repo-no-hygiene.git"

  GH_LOG="${TMP_ROOT}/gh-calls.log"
  STUB_GH="${TMP_ROOT}/stub-gh.sh"
  cat > "$STUB_GH" <<'EOF'
#!/usr/bin/env bash
echo "$*" >> "${GH_LOG_FILE}"
if [[ "${1:-}" == "variable" && "${2:-}" == "get" ]]; then
  echo "false"
fi
EOF
  chmod +x "$STUB_GH"

  : > "$GH_LOG"
  GH_BIN="$STUB_GH" GH_LOG_FILE="$GH_LOG" "$DEPS_SCHEDULE" enable repo-https --projects-dir "$SCHED_WS" >/dev/null
  if grep -qxF "variable set ENABLE_DEPS_HYGIENE_SCHEDULE --body true -R acme/repo-https" "$GH_LOG"; then
    pass "deps-schedule enable resolves local HTTPS repo name to owner/repo"
  else
    fail "deps-schedule enable single repo unexpected call: $(cat "$GH_LOG")"
  fi

  : > "$GH_LOG"
  GH_BIN="$STUB_GH" GH_LOG_FILE="$GH_LOG" "$DEPS_SCHEDULE" disable acme/custom-repo >/dev/null
  if grep -qxF "variable set ENABLE_DEPS_HYGIENE_SCHEDULE --body false -R acme/custom-repo" "$GH_LOG"; then
    pass "deps-schedule disable accepts explicit owner/repo slug"
  else
    fail "deps-schedule disable explicit slug unexpected call: $(cat "$GH_LOG")"
  fi

  : > "$GH_LOG"
  GH_BIN="$STUB_GH" GH_LOG_FILE="$GH_LOG" "$DEPS_SCHEDULE" enable --all --projects-dir "$SCHED_WS" >/dev/null
  if grep -qxF "variable set ENABLE_DEPS_HYGIENE_SCHEDULE --body true -R acme/repo-https" "$GH_LOG" && \
     grep -qxF "variable set ENABLE_DEPS_HYGIENE_SCHEDULE --body true -R acme/Repo-SSH" "$GH_LOG" && \
     ! grep -q "repo-no-hygiene" "$GH_LOG"; then
    pass "deps-schedule enable --all enables both HTTPS and SSH hygiene repos and skips non-hygiene repo"
  else
    fail "deps-schedule enable --all unexpected calls: $(cat "$GH_LOG")"
  fi

  : > "$GH_LOG"
  GH_BIN="$STUB_GH" GH_LOG_FILE="$GH_LOG" "$DEPS_SCHEDULE" disable --all --projects-dir "$SCHED_WS" >/dev/null
  if [[ "$(wc -l < "$GH_LOG" | tr -d ' ')" == "2" ]] && grep -q "variable set ENABLE_DEPS_HYGIENE_SCHEDULE --body false -R acme/Repo-SSH" "$GH_LOG"; then
    pass "deps-schedule disable --all disables all hygiene repos"
  else
    fail "deps-schedule disable --all unexpected calls: $(cat "$GH_LOG")"
  fi

  : > "$GH_LOG"
  status_out="$(GH_BIN="$STUB_GH" GH_LOG_FILE="$GH_LOG" "$DEPS_SCHEDULE" status --all --projects-dir "$SCHED_WS")"
  if [[ "$status_out" == *"acme/repo-https: disabled"* ]] && [[ "$status_out" == *"acme/Repo-SSH: disabled"* ]]; then
    pass "deps-schedule status --all reports schedule states cleanly"
  else
    fail "deps-schedule status --all unexpected output: $status_out"
  fi

  : > "$GH_LOG"
  GH_BIN="$STUB_GH" GH_LOG_FILE="$GH_LOG" "$DEPS_SCHEDULE" run --all --projects-dir "$SCHED_WS" >/dev/null
  if grep -qxF "workflow run deps-hygiene.yml -R acme/repo-https" "$GH_LOG" && \
     grep -qxF "workflow run deps-hygiene.yml -R acme/Repo-SSH" "$GH_LOG"; then
    pass "deps-schedule run --all triggers manual workflow_dispatch for all hygiene repos"
  else
    fail "deps-schedule run --all unexpected calls: $(cat "$GH_LOG")"
  fi

  : > "$GH_LOG"
  GH_BIN="$STUB_GH" GH_LOG_FILE="$GH_LOG" "$DEPS_SCHEDULE" enable --all --projects-dir "$SCHED_WS" --dry-run >/dev/null
  if [[ ! -s "$GH_LOG" ]]; then
    pass "deps-schedule --dry-run performs zero gh mutations"
  else
    fail "deps-schedule --dry-run invoked gh unexpectedly: $(cat "$GH_LOG")"
  fi
else
  fail "deps-schedule.sh missing or not executable"
fi

# ------------------------------------------------------------------------------
# 10. Infra repo standards & ID-leak guard
# ------------------------------------------------------------------------------
echo "[Suite 10] Infra repo standards & ID-leak guard"
repo_infra="$(make_temp_repo "repo-infra-test" "feature/infra-check")"
mkdir -p "${repo_infra}/cloudflare"
cat > "${repo_infra}/cloudflare/versions.tf" <<'EOF'
terraform {
  required_version = ">= 1.10.0"
}
EOF
"$REPO_STANDARDIZE" --init "$repo_infra" >/dev/null 2>&1
audit_infra_out="$("$REPO_STANDARDIZE" --audit "$repo_infra" 2>&1 || true)"
if [[ "$audit_infra_out" == *"type: infra"* ]] && [[ "$audit_infra_out" == *"0 issues"* ]]; then
  pass "repo-standardize auto-detects infra (*.tf) repo and passes audit cleanly"
else
  fail "repo-standardize infra audit failed: $audit_infra_out"
fi

# Verify verify-gates.sh blocks account/project IDs in infra repos
fake_prj="prj_""AbCdEfGh1234567890"
printf 'locals { pid = "%s" }\n' "$fake_prj" > "${repo_infra}/cloudflare/leak.tf"
git -C "$repo_infra" add cloudflare/leak.tf >/dev/null 2>&1
assert_cmd_fails "verify-gates blocks Vercel project ID in infra repo" "$VERIFY_GATES" "$repo_infra"

rm -f "${repo_infra}/cloudflare/leak.tf"
git -C "$repo_infra" reset HEAD -- cloudflare/leak.tf >/dev/null 2>&1 || true

echo "----------------------------------------------"
echo "Summary: ${PASS_COUNT} passed, ${FAIL_COUNT} failed"
if [[ "$FAIL_COUNT" -gt 0 ]]; then
  exit 1
fi
