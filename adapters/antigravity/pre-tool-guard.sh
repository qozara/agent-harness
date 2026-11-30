#!/usr/bin/env bash
# ==============================================================================
# pre-tool-guard.sh — Antigravity PreToolUse Lifecycle Hook for run_command
#
# Reads Antigravity hook JSON payload from stdin.
# 1. Blocks direct `git commit` or `git push` to `main` / `master`.
# 2. Blocks staging `.env*` secret files (`git add .env`, `git add -A` with
#    untracked unignored `.env*`, etc.; allows `.env.example` / `.env.sample`).
# 3. Invokes `git-pre-commit.sh` deterministic checks before `git commit`.
# 4. Enforces `verify-gates.sh` deterministic checks before `git push`.
# ==============================================================================

set -euo pipefail

# Ensure Homebrew and nvm-managed Node/npm are available in non-interactive shells
export PATH="/opt/homebrew/bin:/usr/local/bin:${PATH}"
if ! command -v node >/dev/null 2>&1; then
  export NVM_DIR="${NVM_DIR:-$HOME/.nvm}"
  if [[ -s "${NVM_DIR}/nvm.sh" ]]; then
    # shellcheck disable=SC1091
    . "${NVM_DIR}/nvm.sh" --no-use >/dev/null 2>&1 || true
    nvm use --silent default >/dev/null 2>&1 || nvm use --silent node >/dev/null 2>&1 || true
  fi
  if ! command -v node >/dev/null 2>&1 && [[ -d "${NVM_DIR}/versions/node" ]]; then
    NVM_FALLBACK_BIN="$(ls -1dt "${NVM_DIR}"/versions/node/*/bin 2>/dev/null | head -n 1 || true)"
    [[ -n "${NVM_FALLBACK_BIN}" ]] && export PATH="${NVM_FALLBACK_BIN}:${PATH}"
  fi
fi

if ! command -v node >/dev/null 2>&1; then
  echo '{"decision": "allow"}'
  exit 0
fi

resolve_script_dir() {
  local src="${BASH_SOURCE[0]}"
  while [ -L "$src" ]; do
    local dir
    dir="$(cd -P "$(dirname "$src")" && pwd)"
    src="$(readlink "$src")"
    [[ "$src" != /* ]] && src="${dir}/${src}"
  done
  cd -P "$(dirname "$src")" && pwd
}

SCRIPT_DIR="$(resolve_script_dir)"
HARNESS_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
PRE_COMMIT_SCRIPT="${HARNESS_ROOT}/core/scripts/git-pre-commit.sh"
VERIFY_SCRIPT="${HARNESS_ROOT}/core/scripts/verify-gates.sh"

if [[ ! -x "$PRE_COMMIT_SCRIPT" && -x "${HOME}/.config/agent-harness/core/scripts/git-pre-commit.sh" ]]; then
  PRE_COMMIT_SCRIPT="${HOME}/.config/agent-harness/core/scripts/git-pre-commit.sh"
fi
if [[ ! -x "$VERIFY_SCRIPT" && -x "${HOME}/.config/agent-harness/core/scripts/verify-gates.sh" ]]; then
  VERIFY_SCRIPT="${HOME}/.config/agent-harness/core/scripts/verify-gates.sh"
elif [[ ! -x "$VERIFY_SCRIPT" && -x "${HOME}/.gemini/config/skills/predeploy-gate/scripts/verify-gates.sh" ]]; then
  VERIFY_SCRIPT="${HOME}/.gemini/config/skills/predeploy-gate/scripts/verify-gates.sh"
fi

PAYLOAD="$(cat)"

COMMAND_LINE="$(echo "$PAYLOAD" | node -e '
  let data = "";
  process.stdin.on("data", chunk => data += chunk);
  process.stdin.on("end", () => {
    try {
      const parsed = JSON.parse(data);
      console.log((parsed.toolCall && parsed.toolCall.args && parsed.toolCall.args.CommandLine) || "");
    } catch {
      console.log("");
    }
  });
')"

CWD_PATH="$(echo "$PAYLOAD" | node -e '
  let data = "";
  process.stdin.on("data", chunk => data += chunk);
  process.stdin.on("end", () => {
    try {
      const parsed = JSON.parse(data);
      const cwd = (parsed.toolCall && parsed.toolCall.args && parsed.toolCall.args.Cwd) || (parsed.workspacePaths && parsed.workspacePaths[0]) || process.cwd();
      console.log(cwd);
    } catch {
      console.log(process.cwd());
    }
  });
')"

if [[ -z "$COMMAND_LINE" ]]; then
  echo '{"decision": "allow"}'
  exit 0
fi

# Extract explicit `git -C <path>` if present in COMMAND_LINE
GIT_C_DIR="$(printf '%s' "$COMMAND_LINE" | node -e '
  let s = "";
  process.stdin.on("data", c => s += c);
  process.stdin.on("end", () => {
    const m = s.match(/git\s+-C\s+("([^"]+)"|\x27([^\x27]+)\x27|(\S+))/);
    console.log(m ? (m[2] || m[3] || m[4] || "") : "");
  });
')"
TARGET_REPO="${GIT_C_DIR:-$CWD_PATH}"

deny_with_reason() {
  local msg="$1"
  node -e 'console.log(JSON.stringify({ decision: "deny", reason: process.argv[1] }))' "$msg"
  exit 0
}

# 1. Block staging .env* secret files via git add / git commit -a
if [[ "$COMMAND_LINE" =~ git[[:space:]]+(-C[[:space:]]+[^[:space:]]+[[:space:]]+)?(add|commit) ]]; then
  # Check explicit .env* tokens in git add commands
  if [[ "$COMMAND_LINE" =~ git[[:space:]]+(-C[[:space:]]+[^[:space:]]+[[:space:]]+)?add[[:space:]] ]]; then
    for tok in $COMMAND_LINE; do
      clean_tok="${tok//\"/}"
      clean_tok="${clean_tok//\'/}"
      base_tok="$(basename "$clean_tok" 2>/dev/null || echo "$clean_tok")"
      if [[ "$base_tok" =~ ^\.env($|\.) ]] && [[ ! "$base_tok" =~ ^\.env\.(example|sample|template)$ ]]; then
        deny_with_reason "Blocked by deterministic guard: Staging secret file '${clean_tok}' is forbidden. Use .env.example or .env.sample for templates."
      fi
    done

    # Check wildcard/bulk git add (-A, --all, .) when unignored .env* exists in working tree
    if [[ "$COMMAND_LINE" =~ [[:space:]](-A|--all|\.|./)([[:space:]]|$) ]] && [[ -d "$TARGET_REPO" ]]; then
      UNIGNORED_ENV="$(git -C "$TARGET_REPO" status --porcelain 2>/dev/null | awk '{print $NF}' | while IFS= read -r f; do
        b="$(basename "$f")"
        if [[ "$b" =~ ^\.env($|\.) ]] && [[ ! "$b" =~ ^\.env\.(example|sample|template)$ ]]; then
          echo "$f"
        fi
      done || true)"
      if [[ -n "$UNIGNORED_ENV" ]]; then
        deny_with_reason "Blocked by deterministic guard: Bulk 'git add' would stage unignored secret file (${UNIGNORED_ENV}). Add it to .gitignore or stage explicit files."
      fi
    fi
  fi
fi

# 2. Block direct push or commit on main/master
if [[ "$COMMAND_LINE" =~ git[[:space:]]+(-C[[:space:]]+[^[:space:]]+[[:space:]]+)?(commit|push) ]]; then
  if [[ -d "$TARGET_REPO" ]]; then
    BRANCH="$(git -C "$TARGET_REPO" branch --show-current 2>/dev/null || true)"
    if [[ "$BRANCH" == "main" || "$BRANCH" == "master" ]] || [[ "$COMMAND_LINE" =~ origin[[:space:]]+(main|master) ]]; then
      deny_with_reason "Blocked by deterministic guard: Direct commits or pushes to main/master are forbidden. Create a feature/, fix/, refactor/, or chore/ branch first."
    fi
  fi
fi

# 3. Invoke git-pre-commit.sh checks before allowing git commit
if [[ "$COMMAND_LINE" =~ git[[:space:]]+(-C[[:space:]]+[^[:space:]]+[[:space:]]+)?commit ]]; then
  if [[ -x "$PRE_COMMIT_SCRIPT" && -d "$TARGET_REPO" ]]; then
    if ! (cd "$TARGET_REPO" && "$PRE_COMMIT_SCRIPT") >/tmp/antigravity_precommit_gate.log 2>&1; then
      FAIL_REASON="$(tail -n 15 /tmp/antigravity_precommit_gate.log | tr '\n' ' ')"
      deny_with_reason "Pre-commit deterministic guard failed: ${FAIL_REASON}"
    fi
  fi
fi

# 4. Run deterministic pre-deploy verification before git push
if [[ "$COMMAND_LINE" =~ git[[:space:]]+(-C[[:space:]]+[^[:space:]]+[[:space:]]+)?push ]]; then
  if [[ -x "$VERIFY_SCRIPT" && -d "$TARGET_REPO" ]]; then
    HEAD_COMMIT="$(git -C "$TARGET_REPO" rev-parse HEAD 2>/dev/null || true)"
    GATE_MARKER="/tmp/.gate_passed_${HEAD_COMMIT}"
    if [[ -n "$HEAD_COMMIT" && -f "$GATE_MARKER" ]]; then
      echo '{"decision": "allow"}'
      exit 0
    fi
    if ! "$VERIFY_SCRIPT" "$TARGET_REPO" >/tmp/antigravity_prepush_gate.log 2>&1; then
      FAIL_REASON="$(tail -n 15 /tmp/antigravity_prepush_gate.log | tr '\n' ' ')"
      deny_with_reason "Pre-push deterministic verification failed: ${FAIL_REASON}"
    fi
    if [[ -n "$HEAD_COMMIT" ]]; then
      touch "$GATE_MARKER"
    fi
  fi
fi

echo '{"decision": "allow"}'
