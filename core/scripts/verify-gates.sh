#!/usr/bin/env bash
# ==============================================================================
# verify-gates.sh — Deterministic Pre-Deploy Verification Gate Runner
#
# Automatically detects workspace tooling (Branch Policy, Hygiene & Path Leaks,
# Gitleaks Secret Scanning, TypeScript, ESLint, npm audit, Semgrep SAST,
# Vitest/Jest tests, and Build scripts) and runs deterministic checks.
# Exits non-zero on any gate failure to force self-correction.
# ==============================================================================

set -euo pipefail

WORKSPACE_DIR="$(pwd)"
if [[ $# -gt 0 && "${1:-}" != --* && "${1:-}" != -* ]]; then
  WORKSPACE_DIR="$1"
  shift
fi
cd "$WORKSPACE_DIR"

# Ensure Homebrew CLIs and nvm-managed Node/npm are available in non-interactive shells,
# keeping nvm's pinned Node version (e.g. .nvmrc / default) ahead of Homebrew's system node.
export PATH="${PATH}:/opt/homebrew/bin:/usr/local/bin"
export NVM_DIR="${NVM_DIR:-$HOME/.nvm}"
if [[ -s "${NVM_DIR}/nvm.sh" ]]; then
  # shellcheck disable=SC1091
  . "${NVM_DIR}/nvm.sh" --no-use >/dev/null 2>&1 || true
  if [[ -f ".nvmrc" ]]; then
    nvm use --silent >/dev/null 2>&1 || nvm use --silent default >/dev/null 2>&1 || true
  else
    nvm use --silent default >/dev/null 2>&1 || nvm use --silent node >/dev/null 2>&1 || true
  fi
fi
if ! command -v node >/dev/null 2>&1 && [[ -d "${NVM_DIR}/versions/node" ]]; then
  NVM_FALLBACK_BIN="$(ls -1dt "${NVM_DIR}"/versions/node/*/bin 2>/dev/null | head -n 1 || true)"
  [[ -n "${NVM_FALLBACK_BIN}" ]] && export PATH="${NVM_FALLBACK_BIN}:${PATH}"
fi

if [[ "${1:-}" == "--help" || "${1:-}" == "-h" ]]; then
  echo "Usage: verify-gates.sh [WORKSPACE_DIR] [--skip-build] [--skip-tests] [--force-all] [--strict-audit]"
  echo "Runs deterministic SDLC quality gates: Branch Policy, Hygiene/Path Leak Check, Gitleaks, Typecheck, Lint, npm audit, Semgrep SAST, Tests, and Build."
  echo "Automatically skips heavy code/test/build gates on docs-only changes unless --force-all is passed."
  echo "Pass --strict-audit to fail on any npm audit vulnerability (low/moderate/high/critical)."
  exit 0
fi

SKIP_BUILD=false
SKIP_TESTS=false
FORCE_ALL=false
STRICT_AUDIT=false
for arg in "$@"; do
  case "$arg" in
    --skip-build) SKIP_BUILD=true ;;
    --skip-tests) SKIP_TESTS=true ;;
    --force-all) FORCE_ALL=true ;;
    --strict-audit) STRICT_AUDIT=true ;;
  esac
done

echo "============================================================"
echo "🛡️  Running Deterministic SDLC Quality Gates"
echo "📁 Workspace: $(pwd)"
echo "============================================================"

# Dynamic regex so this script never embeds a literal workstation path leak
USER_PATH_REGEX="(/""Users/[a-zA-Z0-9_-]+|file:///""Users/)"

resolve_baseline_ref() {
  if git rev-parse --verify main >/dev/null 2>&1; then
    echo "main"
  elif git rev-parse --verify origin/main >/dev/null 2>&1; then
    echo "origin/main"
  elif git rev-parse --verify master >/dev/null 2>&1; then
    echo "master"
  else
    echo ""
  fi
}

# 1. Git Branch Protection, Hygiene & Secret Scanning
if git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  CURRENT_BRANCH="$(git branch --show-current || true)"
  if [[ "$CURRENT_BRANCH" == "main" || "$CURRENT_BRANCH" == "master" ]]; then
    echo "❌ [GATE 1 FAILED] Direct work on protected branch '${CURRENT_BRANCH}' is forbidden."
    echo "   -> Checkout a dedicated branch: git checkout -b feature/<name> | fix/<name> | refactor/<name>"
    exit 1
  fi
  echo "✅ [Gate 1: Branch Policy] Active branch: ${CURRENT_BRANCH:-detached}"

  # Gate 2: Workstation Path, Tracked .env*, & Generated Artifact Leakage Check
  CHANGED_FILES="$(git status --porcelain | awk '{print $NF}' || true)"
  if [[ -n "$CHANGED_FILES" ]]; then
    while IFS= read -r f; do
      [[ -z "$f" ]] && continue
      base_name="$(basename "$f")"
      if [[ "$base_name" =~ ^\.env($|\.) ]] && [[ ! "$base_name" =~ ^\.env\.(example|sample|template)$ ]]; then
        if git ls-files --error-unmatch "$f" >/dev/null 2>&1 || ! git check-ignore -q "$f" 2>/dev/null; then
          # Only fail if staged or tracked; untracked gitignored .env is fine
          if git diff --cached --name-only | grep -Fxq "$f" || git ls-files --error-unmatch "$f" >/dev/null 2>&1; then
            echo "❌ [GATE 2 FAILED] Tracked or staged .env secret file detected: $f"
            exit 1
          fi
        fi
      fi
      if [[ "$f" =~ \.(sqlite|sqlite3|ndjson|db)$ ]]; then
        echo "❌ [GATE 2 FAILED] Generated database/data artifact detected in git status: $f"
        exit 1
      fi
      if [[ -f "$f" ]]; then
        if LC_ALL=C grep -EIn "${USER_PATH_REGEX}" "$f" >/dev/null 2>&1; then
          echo "❌ [GATE 2 FAILED] Absolute workstation path leaked in file: $f"
          LC_ALL=C grep -EIn "${USER_PATH_REGEX}" "$f" || true
          exit 1
        fi
        # Infra repo public-ready ID-leak guard (only when *.tf files exist in repo)
        if [[ "$f" =~ \.tf$ ]] && [[ "$base_name" != "imports.generated.tf" ]]; then
          infra_id_regex='((prj|team|dpl)_[A-Za-z0-9]{10,}|[0-9a-f]{32}\.r2\.cloudflarestorage\.com|"[0-9a-f]{32}")'
          if LC_ALL=C grep -EIn "${infra_id_regex}" "$f" >/dev/null 2>&1; then
            echo "❌ [GATE 2 FAILED] Infrastructure account/project/record ID leaked in tracked file: $f"
            echo "   -> Move identifiers to gitignored terraform.tfvars, backend.hcl, or imports.generated.tf"
            exit 1
          fi
        fi
      fi
    done <<< "$CHANGED_FILES"
  fi
  echo "✅ [Gate 2: Hygiene & Zero Path Leakage] Clean"

  # Gate 2b: Deterministic Secret Scanning (Gitleaks)
  BASELINE_REF="$(resolve_baseline_ref)"
  if command -v gitleaks >/dev/null 2>&1; then
    echo "⏳ [Gate 2b: Secrets] Running gitleaks..."
    if ! git diff --cached --quiet 2>/dev/null; then
      gitleaks protect --staged --redact --no-banner
    fi

    MODIFIED_TRACKED="$(git diff --name-only --diff-filter=ACMRTUXB HEAD 2>/dev/null || true)"
    if [[ -n "$MODIFIED_TRACKED" ]]; then
      TMP_SCAN_DIR="$(mktemp -d)"
      trap 'rm -rf "$TMP_SCAN_DIR"' EXIT
      while IFS= read -r mf; do
        [[ -z "$mf" || ! -f "$mf" ]] && continue
        mkdir -p "${TMP_SCAN_DIR}/$(dirname "$mf")"
        cp "$mf" "${TMP_SCAN_DIR}/${mf}"
      done <<< "$MODIFIED_TRACKED"
      gitleaks detect --no-git --source "$TMP_SCAN_DIR" --redact --no-banner
      rm -rf "$TMP_SCAN_DIR"
      trap - EXIT
    fi

    if [[ -n "$BASELINE_REF" ]] && git rev-parse HEAD >/dev/null 2>&1; then
      AHEAD_COUNT="$(git rev-list --count "${BASELINE_REF}..HEAD" 2>/dev/null || echo "0")"
      if [[ "$AHEAD_COUNT" -gt 0 ]]; then
        gitleaks detect --source . --log-opts="${BASELINE_REF}..HEAD" --redact --no-banner
      fi
    fi
    echo "✅ [Gate 2b: Secrets] Zero secrets detected"
  else
    echo "⚠️  [Gate 2b: Secrets] gitleaks not installed — skipping secret scan (install via Brewfile)"
  fi

  # Docs-Only Fast Path: if every changed file is documentation/license, skip heavy code/test/build gates
  if [[ "$FORCE_ALL" == "false" ]]; then
    ALL_CHANGED_FILES="$(
      {
        if [[ -n "${BASELINE_REF:-}" ]] && git rev-parse HEAD >/dev/null 2>&1; then
          git diff --name-only "${BASELINE_REF}...HEAD" 2>/dev/null || true
        fi
        git diff --cached --name-only 2>/dev/null || true
        git diff --name-only 2>/dev/null || true
        git ls-files --others --exclude-standard 2>/dev/null || true
      } | awk 'NF' | sort -u
    )"
    if [[ -n "$ALL_CHANGED_FILES" ]]; then
      DOCS_ONLY=true
      while IFS= read -r cf; do
        if [[ ! "$cf" =~ (\.[mM][dD]$|^(.*\/)?(LICENSE|COPYING)(\.[^/]+)?$) ]]; then
          DOCS_ONLY=false
          break
        fi
      done <<< "$ALL_CHANGED_FILES"
      if [[ "$DOCS_ONLY" == "true" ]]; then
        echo "ℹ️  [Docs-Only Fast Path] Only documentation files changed — skipping Typecheck, Lint, Audit, Semgrep, Tests & Build (pass --force-all to run full suite)."
        if git rev-parse HEAD >/dev/null 2>&1; then
          COMMIT_HASH="$(git rev-parse HEAD)"
          touch "/tmp/.gate_passed_${COMMIT_HASH}"
        fi
        echo "============================================================"
        echo "🎉 ALL APPLICABLE QUALITY GATES PASSED (DOCS-ONLY)"
        echo "============================================================"
        exit 0
      fi
    fi
  fi
fi

# 3. Node / TypeScript / Package Checks (if package.json exists)
if [[ -f "package.json" ]]; then
  has_script() {
    node -e "const pkg = require('./package.json'); process.exit(pkg.scripts && pkg.scripts['$1'] ? 0 : 1);" 2>/dev/null
  }

  # Gate 3: Typechecking
  if has_script "check"; then
    echo "⏳ [Gate 3: Typecheck] Running npm run check..."
    npm run check
    echo "✅ [Gate 3: Typecheck] Passed"
  elif has_script "typecheck"; then
    echo "⏳ [Gate 3: Typecheck] Running npm run typecheck..."
    npm run typecheck
    echo "✅ [Gate 3: Typecheck] Passed"
  elif [[ -f "tsconfig.json" ]]; then
    echo "⏳ [Gate 3: Typecheck] Running npx tsc --noEmit..."
    npx tsc --noEmit
    echo "✅ [Gate 3: Typecheck] Passed"
  fi

  # Gate 4: Linting (if present)
  if has_script "lint"; then
    echo "⏳ [Gate 4: Lint] Running npm run lint..."
    npm run lint
    echo "✅ [Gate 4: Lint] Passed"
  fi

  # Gate 5: Dependency Security Audit
  if [[ "$STRICT_AUDIT" == "true" ]]; then
    echo "⏳ [Gate 5: Security Audit] Running strict npm audit (0 vulnerabilities allowed)..."
    npm audit
    echo "✅ [Gate 5: Security Audit] Zero vulnerabilities (strict)"
  else
    echo "⏳ [Gate 5: Security Audit] Running npm audit --audit-level=high..."
    npm audit --audit-level=high
    echo "✅ [Gate 5: Security Audit] Zero high/critical vulnerabilities"
  fi
fi

# Gate 5b: Deterministic SAST (Semgrep)
if git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  if command -v semgrep >/dev/null 2>&1; then
    BASELINE_REF="${BASELINE_REF:-$(resolve_baseline_ref)}"
    echo "⏳ [Gate 5b: SAST] Running semgrep scan --config auto --error..."
    SEMGREP_ARGS=(scan --config auto --error)
    if [[ -n "$BASELINE_REF" ]] && git rev-parse HEAD >/dev/null 2>&1; then
      SEMGREP_ARGS+=(--baseline-commit "$BASELINE_REF")
    fi
    SEMGREP_OUTPUT=""
    SEMGREP_EXIT=0
    if [[ ! -w "${HOME}" ]] || { [[ -e "${HOME}/.semgrep" ]] && [[ ! -w "${HOME}/.semgrep" ]]; } || ! mkdir -p "${HOME}/.semgrep" 2>/dev/null; then
      SEMGREP_OUTPUT="$(SEMGREP_LOG_FILE="/tmp/semgrep.log" SEMGREP_SETTINGS_FILE="/tmp/semgrep-settings.yml" SEMGREP_VERSION_CACHE_PATH="/tmp/semgrep-version" semgrep "${SEMGREP_ARGS[@]}" 2>&1)" || SEMGREP_EXIT=$?
    else
      SEMGREP_OUTPUT="$(semgrep "${SEMGREP_ARGS[@]}" 2>&1)" || SEMGREP_EXIT=$?
    fi
    if [[ "$SEMGREP_EXIT" -eq 0 ]]; then
      echo "✅ [Gate 5b: SAST] Zero blocking Semgrep findings"
    elif [[ "$SEMGREP_EXIT" -eq 7 ]] || { [[ "$SEMGREP_EXIT" -ne 1 ]] && echo "$SEMGREP_OUTPUT" | grep -Eiq "(ConnectionError|Failed to download|HTTPSConnectionPool|Temporary failure in name resolution|nodename nor servname|Operation not permitted|PermissionError)"; }; then
      echo "⚠️  [Gate 5b: SAST] Semgrep auto rules unreachable in offline/restricted sandbox — skipping online rule fetch (re-run with network access before pushing)"
    elif [[ "$SEMGREP_EXIT" -eq 1 ]]; then
      echo "$SEMGREP_OUTPUT"
      echo "❌ [GATE 5b FAILED] Semgrep reported blocking SAST findings."
      exit 1
    else
      echo "$SEMGREP_OUTPUT"
      echo "❌ [GATE 5b FAILED] Semgrep exited with code ${SEMGREP_EXIT}."
      exit "$SEMGREP_EXIT"
    fi
  else
    echo "⚠️  [Gate 5b: SAST] semgrep not installed — skipping SAST scan (install via Brewfile)"
  fi
fi

if [[ -f "package.json" ]]; then
  has_script() {
    node -e "const pkg = require('./package.json'); process.exit(pkg.scripts && pkg.scripts['$1'] ? 0 : 1);" 2>/dev/null
  }

  # Gate 6: Automated Tests
  if [[ "$SKIP_TESTS" == "false" ]]; then
    if has_script "test:predeploy"; then
      echo "⏳ [Gate 6: Tests] Running npm run test:predeploy..."
      npm run test:predeploy
      echo "✅ [Gate 6: Tests] Passed"
    elif has_script "test:all:non-interactive"; then
      echo "⏳ [Gate 6: Tests] Running npm run test:all:non-interactive..."
      npm run test:all:non-interactive
      echo "✅ [Gate 6: Tests] Passed"
    elif has_script "test"; then
      echo "⏳ [Gate 6: Tests] Running npm test..."
      CI=true npm test
      echo "✅ [Gate 6: Tests] Passed"
    fi
  fi

  # Gate 7: Build Verification
  if [[ "$SKIP_BUILD" == "false" ]] && has_script "build"; then
    echo "⏳ [Gate 7: Build] Running npm run build..."
    npm run build
    echo "✅ [Gate 7: Build] Passed"
  fi
fi

if git rev-parse HEAD >/dev/null 2>&1; then
  COMMIT_HASH="$(git rev-parse HEAD)"
  touch "/tmp/.gate_passed_${COMMIT_HASH}"
fi

echo "============================================================"
echo "🎉 ALL DETERMINISTIC QUALITY GATES PASSED"
echo "============================================================"
