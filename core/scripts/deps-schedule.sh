#!/usr/bin/env bash
# ==============================================================================
# deps-schedule.sh — Portable GitHub Actions Dependency Hygiene Controller
#
# Enables, disables, inspects, or triggers standalone .github/workflows/
# deps-hygiene.yml runs across a single repository or --all repositories in a
# workspace directory (via GitHub repository variable
# ENABLE_DEPS_HYGIENE_SCHEDULE and workflow_dispatch).
#
# Zero hardcoded repo names, org names, or workstation paths.
# ==============================================================================

set -euo pipefail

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
export PATH="${PATH}:/opt/homebrew/bin:/usr/local/bin"

DEFAULT_PROJECTS_DIR="${ANTIGRAVITY_PROJECTS_DIR:-$(cd "${SCRIPT_DIR}/../../.." && pwd)}"
GH_BIN="${GH_BIN:-gh}"

ACTION=""
TARGET_REPO=""
ALL_REPOS=false
PROJECTS_DIR="$DEFAULT_PROJECTS_DIR"
OWNER=""
DRY_RUN=false

print_usage() {
  cat <<EOF
Usage:
  $0 <enable|disable|status|run> <repo> [OPTIONS]
  $0 <enable|disable|status|run> --all  [OPTIONS]

Controls the standalone .github/workflows/deps-hygiene.yml GitHub Actions
workflow (weekly cron toggle via ENABLE_DEPS_HYGIENE_SCHEDULE + manual dispatch).

Actions:
  enable                 Set ENABLE_DEPS_HYGIENE_SCHEDULE=true  (enables weekly cron)
  disable                Set ENABLE_DEPS_HYGIENE_SCHEDULE=false (0 Actions minutes)
  status                 Print current ENABLE_DEPS_HYGIENE_SCHEDULE state
  run                    Trigger workflow_dispatch run now (deps-hygiene.yml)

Target Selection:
  <repo>                 Repository name (e.g. my-app), local path (. or ~/projects/my-app),
                         or GitHub slug (owner/repo)
  --all                  Target every Git repo under --projects-dir that has
                         .github/workflows/deps-hygiene.yml

Options:
  --projects-dir <dir>   Workspace root containing Git repos (default: ${DEFAULT_PROJECTS_DIR})
  --owner <org>          Fallback GitHub owner/org when <repo> is not found locally
  --dry-run              Print planned gh commands without executing them
  -h, --help             Show this help message
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --all)
      ALL_REPOS=true
      shift
      ;;
    --projects-dir)
      [[ $# -ge 2 ]] || { echo "Error: --projects-dir requires a value" >&2; exit 1; }
      PROJECTS_DIR="$2"
      shift 2
      ;;
    --owner)
      [[ $# -ge 2 ]] || { echo "Error: --owner requires a value" >&2; exit 1; }
      OWNER="$2"
      shift 2
      ;;
    --dry-run)
      DRY_RUN=true
      shift
      ;;
    -h|--help)
      print_usage
      exit 0
      ;;
    -*)
      echo "Unknown option: $1" >&2
      print_usage >&2
      exit 1
      ;;
    *)
      if [[ -z "$ACTION" ]]; then
        ACTION="$1"
      elif [[ -z "$TARGET_REPO" ]]; then
        TARGET_REPO="$1"
      else
        echo "Unexpected positional argument: $1" >&2
        print_usage >&2
        exit 1
      fi
      shift
      ;;
  esac
done

case "$ACTION" in
  enable|disable|status|run) ;;
  "")
    echo "Error: missing action (expected: enable, disable, status, or run)" >&2
    print_usage >&2
    exit 1
    ;;
  *)
    echo "Error: invalid action '$ACTION' (expected: enable, disable, status, or run)" >&2
    print_usage >&2
    exit 1
    ;;
esac

if [[ "$ALL_REPOS" == true && -n "$TARGET_REPO" ]]; then
  echo "Error: specify either <repo> or --all, not both" >&2
  exit 1
fi

if [[ "$ALL_REPOS" == false && -z "$TARGET_REPO" ]]; then
  echo "Error: specify a <repo> or pass --all" >&2
  print_usage >&2
  exit 1
fi

if [[ "$DRY_RUN" == false ]] && ! command -v "$GH_BIN" >/dev/null 2>&1; then
  echo "Error: GitHub CLI '$GH_BIN' not found on PATH" >&2
  exit 1
fi

# Extract owner/repo from a local git repository's origin remote URL
extract_owner_repo() {
  local repo_dir="$1"
  local remote_url slug
  remote_url="$(git -C "$repo_dir" remote get-url origin 2>/dev/null || true)"
  [[ -n "$remote_url" ]] || return 1

  # Normalize https://github.com/owner/repo(.git), ssh://git@github.com/owner/repo(.git),
  # or git@github.com:owner/repo(.git)
  slug="$(printf '%s' "$remote_url" | sed -E \
    -e 's#^[a-zA-Z]+://([^/@]+@)?github\.com[:/]+##i' \
    -e 's#^git@github\.com:##i' \
    -e 's#\.git/?$##' \
    -e 's#/$##')"

  if [[ "$slug" =~ ^[^/]+/[^/]+$ && "$slug" != "$remote_url" ]]; then
    printf '%s' "$slug"
    return 0
  fi
  return 1
}

resolve_single_target() {
  local input="$1"
  local slug=""

  if [[ "$input" == */* && ! -d "$input" ]]; then
    printf '%s' "$input"
    return 0
  fi

  if [[ -d "$input" ]]; then
    if slug="$(extract_owner_repo "$input")"; then
      printf '%s' "$slug"
      return 0
    fi
    echo "Error: '$input' has no recognizable GitHub origin remote" >&2
    return 1
  fi

  if [[ -d "${PROJECTS_DIR}/${input}" ]]; then
    if slug="$(extract_owner_repo "${PROJECTS_DIR}/${input}")"; then
      printf '%s' "$slug"
      return 0
    fi
    echo "Error: '${PROJECTS_DIR}/${input}' has no recognizable GitHub origin remote" >&2
    return 1
  fi

  if [[ -n "$OWNER" ]]; then
    printf '%s/%s' "$OWNER" "$input"
    return 0
  fi

  local inferred_slug
  if inferred_slug="$(extract_owner_repo "$(pwd)")"; then
    printf '%s/%s' "${inferred_slug%%/*}" "$input"
    return 0
  fi

  echo "Error: cannot resolve repository '$input'. Pass owner/repo, a valid path, --projects-dir <dir>, or --owner <org>." >&2
  return 1
}

TARGETS=()

if [[ "$ALL_REPOS" == true ]]; then
  if [[ ! -d "$PROJECTS_DIR" ]]; then
    echo "Error: projects directory does not exist: $PROJECTS_DIR" >&2
    exit 1
  fi

  old_nullglob="$(shopt -p nullglob || true)"
  shopt -s nullglob
  for candidate in "${PROJECTS_DIR}"/*; do
    [[ -d "$candidate" ]] || continue
    [[ -e "${candidate}/.git" ]] || continue
    [[ -f "${candidate}/.github/workflows/deps-hygiene.yml" ]] || continue
    if slug="$(extract_owner_repo "$candidate")"; then
      TARGETS+=("$slug")
    fi
  done
  eval "$old_nullglob"

  if [[ ${#TARGETS[@]} -eq 0 ]]; then
    echo "No repositories with .github/workflows/deps-hygiene.yml found under: ${PROJECTS_DIR}"
    exit 0
  fi
else
  TARGETS+=("$(resolve_single_target "$TARGET_REPO")")
fi

FAILURES=0

run_for_repo() {
  local slug="$1"

  case "$ACTION" in
    enable)
      if [[ "$DRY_RUN" == true ]]; then
        echo "[dry-run] ${GH_BIN} variable set ENABLE_DEPS_HYGIENE_SCHEDULE --body true -R ${slug}"
      else
        if "$GH_BIN" variable set ENABLE_DEPS_HYGIENE_SCHEDULE --body true -R "$slug" >/dev/null; then
          echo "✅ ${slug}: ENABLE_DEPS_HYGIENE_SCHEDULE=true (weekly schedule enabled)"
        else
          echo "❌ ${slug}: failed to set ENABLE_DEPS_HYGIENE_SCHEDULE=true" >&2
          FAILURES=$((FAILURES + 1))
        fi
      fi
      ;;
    disable)
      if [[ "$DRY_RUN" == true ]]; then
        echo "[dry-run] ${GH_BIN} variable set ENABLE_DEPS_HYGIENE_SCHEDULE --body false -R ${slug}"
      else
        if "$GH_BIN" variable set ENABLE_DEPS_HYGIENE_SCHEDULE --body false -R "$slug" >/dev/null; then
          echo "✅ ${slug}: ENABLE_DEPS_HYGIENE_SCHEDULE=false (weekly schedule disabled; 0 Actions minutes)"
        else
          echo "❌ ${slug}: failed to set ENABLE_DEPS_HYGIENE_SCHEDULE=false" >&2
          FAILURES=$((FAILURES + 1))
        fi
      fi
      ;;
    status)
      if [[ "$DRY_RUN" == true ]]; then
        echo "[dry-run] ${GH_BIN} variable get ENABLE_DEPS_HYGIENE_SCHEDULE -R ${slug}"
      else
        local val=""
        if val="$("$GH_BIN" variable get ENABLE_DEPS_HYGIENE_SCHEDULE -R "$slug" 2>/dev/null)"; then
          val="$(printf '%s' "$val" | tr -d '\r\n')"
          if [[ "$val" == "true" ]]; then
            echo "🟢 ${slug}: enabled (ENABLE_DEPS_HYGIENE_SCHEDULE=true)"
          else
            echo "⏸️  ${slug}: disabled (ENABLE_DEPS_HYGIENE_SCHEDULE=${val:-unset})"
          fi
        else
          echo "⏸️  ${slug}: disabled (ENABLE_DEPS_HYGIENE_SCHEDULE unset)"
        fi
      fi
      ;;
    run)
      if [[ "$DRY_RUN" == true ]]; then
        echo "[dry-run] ${GH_BIN} workflow run deps-hygiene.yml -R ${slug}"
      else
        if "$GH_BIN" workflow run deps-hygiene.yml -R "$slug" >/dev/null; then
          echo "🚀 ${slug}: triggered manual deps-hygiene.yml run"
        else
          echo "❌ ${slug}: failed to trigger deps-hygiene.yml" >&2
          FAILURES=$((FAILURES + 1))
        fi
      fi
      ;;
  esac
}

for target in "${TARGETS[@]}"; do
  run_for_repo "$target"
done

if [[ "$FAILURES" -gt 0 ]]; then
  exit 1
fi
