#!/usr/bin/env bash
# ==============================================================================
# git-pre-commit.sh — Deterministic Git Pre-Commit Security & Hygiene Hook
#
# Installed into .git/hooks/pre-commit (or invoked by agent pre-tool guards).
# Enforces:
#   1. Protected main/master branch policy.
#   2. Blocking staged .env* secret files (allows .env.example/.sample/.template).
#   3. Blocking generated database/data artifacts (.sqlite, .sqlite3, .ndjson, .db).
#   4. Blocking workstation path leaks in staged files.
#   5. Deterministic secret scanning via gitleaks when installed.
# ==============================================================================

set -euo pipefail

export PATH="/opt/homebrew/bin:/usr/local/bin:${PATH}"

if ! git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
  exit 0
fi

REPO_ROOT="$(git rev-parse --show-toplevel)"
cd "$REPO_ROOT"

# 1. Protected branch check
CURRENT_BRANCH="$(git branch --show-current 2>/dev/null || true)"
if [[ "$CURRENT_BRANCH" == "main" || "$CURRENT_BRANCH" == "master" ]]; then
  echo "❌ [PRE-COMMIT FAILED] Direct commits to protected branch '${CURRENT_BRANCH}' are forbidden."
  echo "   -> Checkout a dedicated branch: git checkout -b feature/<name> | fix/<name> | refactor/<name>"
  exit 1
fi

# 2. Inspect staged files
STAGED_FILES="$(git diff --cached --name-only --diff-filter=ACMR 2>/dev/null || true)"
if [[ -z "$STAGED_FILES" ]]; then
  exit 0
fi

# Constructed dynamically so this script contains no literal workstation path substring
USER_PATH_REGEX="(/""Users/[a-zA-Z0-9_-]+|file:///""Users/)"

while IFS= read -r file_path; do
  [[ -z "$file_path" ]] && continue
  base_name="$(basename "$file_path")"

  # Block .env* secret files (allow .env.example, .env.sample, .env.template)
  if [[ "$base_name" =~ ^\.env($|\.) ]] && [[ ! "$base_name" =~ ^\.env\.(example|sample|template)$ ]]; then
    echo "❌ [PRE-COMMIT FAILED] Staged environment secret file is forbidden: ${file_path}"
    echo "   -> Unstage with: git reset HEAD -- \"${file_path}\""
    exit 1
  fi

  # Block generated database/data artifacts
  if [[ "$file_path" =~ \.(sqlite|sqlite3|ndjson|db)$ ]]; then
    echo "❌ [PRE-COMMIT FAILED] Generated database/data artifact staged: ${file_path}"
    echo "   -> Unstage with: git reset HEAD -- \"${file_path}\""
    exit 1
  fi

  # Block workstation path leaks in staged blob content
  if git cat-file -e ":${file_path}" 2>/dev/null; then
    if git show ":${file_path}" 2>/dev/null | LC_ALL=C grep -EIn "${USER_PATH_REGEX}" >/dev/null 2>&1; then
      echo "❌ [PRE-COMMIT FAILED] Absolute workstation path leaked in staged file: ${file_path}"
      git show ":${file_path}" 2>/dev/null | LC_ALL=C grep -EIn "${USER_PATH_REGEX}" || true
      exit 1
    fi
  fi
done <<< "$STAGED_FILES"

# 3. Deterministic secret scanning via Gitleaks (when installed)
if command -v gitleaks >/dev/null 2>&1; then
  if ! gitleaks protect --staged --redact --no-banner; then
    echo "❌ [PRE-COMMIT FAILED] Gitleaks detected potential secrets in staged changes."
    exit 1
  fi
fi

exit 0
