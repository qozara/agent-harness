#!/usr/bin/env bash
# ==============================================================================
# git-pre-push.sh — Deterministic Git Pre-Push Hook
#
# Installed into .git/hooks/pre-push to guarantee that neither an agent nor a
# manual push can bypass branch policy, secrets, SAST, typecheck, test, or build
# verification gates.
# ==============================================================================

set -e

export PATH="/opt/homebrew/bin:/usr/local/bin:${PATH}"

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
REPO_ROOT="$(git rev-parse --show-toplevel)"
VERIFY_SCRIPT="${SCRIPT_DIR}/verify-gates.sh"

if [[ ! -x "$VERIFY_SCRIPT" && -x "${HOME}/.config/agent-harness/core/scripts/verify-gates.sh" ]]; then
  VERIFY_SCRIPT="${HOME}/.config/agent-harness/core/scripts/verify-gates.sh"
elif [[ ! -x "$VERIFY_SCRIPT" && -x "${HOME}/.gemini/config/skills/predeploy-gate/scripts/verify-gates.sh" ]]; then
  VERIFY_SCRIPT="${HOME}/.gemini/config/skills/predeploy-gate/scripts/verify-gates.sh"
fi

if [[ -x "$VERIFY_SCRIPT" ]]; then
  "$VERIFY_SCRIPT" "$REPO_ROOT"
else
  echo "Running fallback pre-push verification in ${REPO_ROOT}..."
  cd "$REPO_ROOT"
  if [[ -f "package.json" ]]; then
    npm audit --audit-level=high
    CI=true npm test
    npm run build --if-present
  fi
fi
