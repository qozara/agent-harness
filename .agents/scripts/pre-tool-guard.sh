#!/usr/bin/env bash
# ==============================================================================
# pre-tool-guard.sh — Antigravity PreToolUse Lifecycle Hook for run_command
#
# Reads Antigravity hook JSON payload from stdin.
# 1. Blocks direct `git commit` or `git push` to `main` / `master`.
# 2. Enforces deterministic verification gates before allowing `git push`.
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

# Block direct push or commit on main/master
if [[ "$COMMAND_LINE" =~ git[[:space:]]+(commit|push) ]]; then
  if [[ -d "$CWD_PATH" ]]; then
    BRANCH="$(git -C "$CWD_PATH" branch --show-current 2>/dev/null || true)"
    if [[ "$BRANCH" == "main" || "$BRANCH" == "master" ]] || [[ "$COMMAND_LINE" =~ origin[[:space:]]+(main|master) ]]; then
      echo '{"decision": "deny", "reason": "Blocked by deterministic guard: Direct commits or pushes to main/master are forbidden. Create a feature/, fix/, or refactor/ branch first."}'
      exit 0
    fi
  fi
fi

# Run deterministic pre-deploy verification before git push
if [[ "$COMMAND_LINE" =~ git[[:space:]]+push ]]; then
  VERIFY_SCRIPT="${HOME}/.gemini/config/skills/predeploy-gate/scripts/verify-gates.sh"
  if [[ -x "$VERIFY_SCRIPT" && -d "$CWD_PATH" ]]; then
    HEAD_COMMIT="$(git -C "$CWD_PATH" rev-parse HEAD 2>/dev/null || true)"
    GATE_MARKER="/tmp/.gate_passed_${HEAD_COMMIT}"
    if [[ -n "$HEAD_COMMIT" && -f "$GATE_MARKER" ]]; then
      echo '{"decision": "allow"}'
      exit 0
    fi
    if ! "$VERIFY_SCRIPT" "$CWD_PATH" >/tmp/antigravity_prepush_gate.log 2>&1; then
      FAIL_REASON="$(tail -n 15 /tmp/antigravity_prepush_gate.log | tr '\n' ' ' | sed 's/"/\\"/g')"
      echo "{\"decision\": \"deny\", \"reason\": \"Pre-push deterministic verification failed: ${FAIL_REASON}\"}"
      exit 0
    fi
    if [[ -n "$HEAD_COMMIT" ]]; then
      touch "$GATE_MARKER"
    fi
  fi
fi

echo '{"decision": "allow"}'
