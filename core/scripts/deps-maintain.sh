#!/usr/bin/env bash
# ==============================================================================
# deps-maintain.sh — Deterministic Multi-Repo Dependency & Audit Driver
#
# Updates non-breaking npm dependencies across one repository (--repo) or a
# workspace of sibling repositories (--all) in topological Wave order (libraries
# before consumers), enforces verify-gates.sh --strict-audit, and writes a
# structured .git/deps-escalation.json handoff (Exit 2) or invokes --on-error
# when breaking changes or unfixable vulnerabilities require AI intervention.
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
DEPS_GRAPH="${SCRIPT_DIR}/lib/deps-graph.mjs"
VERIFY_GATES="${SCRIPT_DIR}/verify-gates.sh"

# Ensure Homebrew CLIs and nvm-managed Node/npm are available in non-interactive shells
export PATH="${PATH}:/opt/homebrew/bin:/usr/local/bin"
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

SCOPE="single"
TARGET_DIR="$(pwd)"
BRANCH_NAME="chore/deps-hygiene"
MODE="local"
ON_ERROR_CMD=""
CHECK_DRAFT_PRS=false
DRY_RUN=false

print_usage() {
  cat <<EOF
Usage: $0 [OPTIONS]

Deterministic non-breaking dependency updater and security audit runner with
structured AI-agent escalation (.git/deps-escalation.json / Exit 2).

Options:
  --repo <dir>         Update a single repository (default: current directory)
  --all <parent_dir>   Scan sibling repositories and run in topological Wave order
  --branch <name>      Target maintenance branch (default: chore/deps-hygiene)
  --mode <mode>        Delivery mode: local (default), pr, auto-merge
  --check-draft-prs    List open chore/deps-hygiene Draft PRs via gh before/during run
  --on-error <cmd>     Command invoked on failure: <cmd> <repo_dir> <escalation_json>
  --dry-run            Print topological Wave plan without mutating repositories
  -h, --help           Show this help message
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --repo)
      SCOPE="single"
      TARGET_DIR="$2"
      shift 2
      ;;
    --all)
      SCOPE="all"
      TARGET_DIR="$2"
      shift 2
      ;;
    --branch)
      BRANCH_NAME="$2"
      shift 2
      ;;
    --mode)
      MODE="$2"
      shift 2
      ;;
    --check-draft-prs)
      CHECK_DRAFT_PRS=true
      shift
      ;;
    --on-error)
      ON_ERROR_CMD="$2"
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
    *)
      echo "Unknown argument: $1" >&2
      print_usage >&2
      exit 1
      ;;
  esac
done

case "$MODE" in
  local|pr|auto-merge) ;;
  *)
    echo "Invalid --mode '$MODE'. Expected: local, pr, auto-merge" >&2
    exit 1
    ;;
esac

if [[ ! -f "$DEPS_GRAPH" ]]; then
  echo "❌ Missing helper script: ${DEPS_GRAPH}" >&2
  exit 1
fi

TARGET_DIR="$(cd "$TARGET_DIR" && pwd)"

if [[ "$SCOPE" == "single" ]]; then
  PLAN_JSON="$(node "$DEPS_GRAPH" plan-waves "$TARGET_DIR" --single)"
else
  PLAN_JSON="$(node "$DEPS_GRAPH" plan-waves "$TARGET_DIR")"
fi

if [[ "$DRY_RUN" == "true" ]]; then
  echo "============================================================"
  echo "📦 Dependency Maintenance Dry-Run Plan (${TARGET_DIR})"
  echo "============================================================"
  node -e '
    const plan = JSON.parse(process.argv[1]);
    plan.waves.forEach((wave, idx) => {
      console.log(`Wave ${idx}:`);
      for (const r of wave) {
        const pubs = r.publicPackages.map(p => `${p.name}@${p.version}`).join(", ");
        const deps = r.dependsOn.length ? ` (after: ${r.dependsOn.join(", ")})` : "";
        console.log(`  - ${r.name}${pubs ? ` [publishes: ${pubs}]` : ""}${deps}`);
      }
    });
    if (plan.skipped.length) {
      console.log("Skipped:");
      for (const s of plan.skipped) console.log(`  - ${s.name}: ${s.reason}`);
    }
  ' "$PLAN_JSON"
  exit 0
fi

TMP_RUN_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_RUN_DIR"' EXIT
PUBLISHED_JSON="${TMP_RUN_DIR}/published.json"
echo '{}' > "$PUBLISHED_JSON"

get_gh_slug() {
  local dir="$1"
  local remote_url slug
  remote_url="$(git -C "$dir" remote get-url origin 2>/dev/null || true)"
  slug="$(echo "$remote_url" | sed -E 's#^.*github\.com[:/]([^/]+/[^/.]+)(\.git)?$#\1#')"
  if [[ -n "$slug" && "$slug" != "$remote_url" ]]; then
    echo "$slug"
  fi
}

is_repo_archived() {
  local slug="$1"
  [[ -n "$slug" ]] || return 1
  command -v gh >/dev/null 2>&1 || return 1
  local archived
  archived="$(gh repo view "$slug" --json isArchived --jq '.isArchived' 2>/dev/null || echo "false")"
  [[ "$archived" == "true" ]]
}

wait_for_npm_version() {
  local pkg_name="$1"
  local target_ver="$2"
  local attempt=0
  local max_attempts=24
  echo "⏳ Waiting for ${pkg_name}@${target_ver} on npm registry..."
  while [[ "$attempt" -lt "$max_attempts" ]]; do
    local live_ver
    live_ver="$(npm view "${pkg_name}@${target_ver}" version 2>/dev/null || true)"
    if [[ "$live_ver" == "$target_ver" ]]; then
      echo "✅ Confirmed ${pkg_name}@${target_ver} live on npm"
      return 0
    fi
    attempt=$((attempt + 1))
    sleep 10
  done
  echo "❌ Timed out waiting for ${pkg_name}@${target_ver} on npm" >&2
  return 1
}

escalate_repo() {
  local repo_dir="$1"
  local step_name="$2"
  local log_file="$3"
  local audit_json="$4"
  local outdated_json="$5"

  local esc_file
  esc_file="$(node "$DEPS_GRAPH" write-escalation "$repo_dir" --step "$step_name" --log-file "$log_file" --audit-json "$audit_json" --outdated-json "$outdated_json")"
  echo "❌ [ESCALATION] ${repo_dir} failed at '${step_name}' -> ${esc_file}" >&2

  if [[ -n "$ON_ERROR_CMD" ]]; then
    echo "🤖 Invoking --on-error handler for $(basename "$repo_dir")..."
    local cmd_parts=()
    read -r -a cmd_parts <<< "$ON_ERROR_CMD"
    if "${cmd_parts[@]}" "$repo_dir" "$esc_file"; then
      echo "🔁 Re-running deterministic verification after --on-error fix..."
      if "$VERIFY_GATES" "$repo_dir" --strict-audit; then
        echo "✅ Recovery verified for $(basename "$repo_dir")"
        return 0
      fi
    fi
    echo "❌ --on-error recovery did not pass verify-gates.sh --strict-audit" >&2
  fi
  return 2
}

process_repo() {
  local repo_dir="$1"
  local has_public="$2"
  local repo_name
  repo_name="$(basename "$repo_dir")"
  local slug
  slug="$(get_gh_slug "$repo_dir" || true)"

  echo ""
  echo "============================================================"
  echo "🔧 Maintaining: ${repo_name} (${repo_dir})"
  echo "============================================================"

  if is_repo_archived "$slug"; then
    echo "⏭️  Skipping ${repo_name}: GitHub repository ${slug} is archived (read-only)."
    return 0
  fi

  if [[ "$CHECK_DRAFT_PRS" == "true" && -n "$slug" ]] && command -v gh >/dev/null 2>&1; then
    local draft_prs
    draft_prs="$(gh pr list -R "$slug" --state open --head "$BRANCH_NAME" --json number,title,isDraft,url --jq '.[] | select(.isDraft==true) | "#\(.number) \(.title) (\(.url))"' 2>/dev/null || true)"
    if [[ -n "$draft_prs" ]]; then
      echo "📌 Open Draft PR(s) detected on ${slug}: ${draft_prs}"
    fi
  fi

  if [[ -n "$(git -C "$repo_dir" status --porcelain)" ]]; then
    echo "❌ Working tree is not clean in ${repo_dir}. Commit or stash local changes first." >&2
    return 1
  fi

  local base_branch="main"
  if ! git -C "$repo_dir" rev-parse --verify main >/dev/null 2>&1; then
    base_branch="master"
  fi
  git -C "$repo_dir" switch "$base_branch" >/dev/null
  if git -C "$repo_dir" remote get-url origin >/dev/null 2>&1; then
    git -C "$repo_dir" pull --ff-only >/dev/null 2>&1 || true
  fi
  git -C "$repo_dir" switch -C "$BRANCH_NAME" >/dev/null

  local outdated_json="${TMP_RUN_DIR}/${repo_name}-outdated.json"
  local audit_json="${TMP_RUN_DIR}/${repo_name}-audit.json"
  local step_log="${TMP_RUN_DIR}/${repo_name}-step.log"
  : > "$step_log"

  npm --prefix "$repo_dir" outdated --workspaces --include-workspace-root --json > "$outdated_json" 2>/dev/null || true

  local bump_args=(bump-manifests "$repo_dir" --outdated-json "$outdated_json" --published-json "$PUBLISHED_JSON")
  if [[ "$has_public" == "true" ]]; then
    bump_args+=(--bump-patch-public)
  fi
  local bump_summary
  bump_summary="$(node "$DEPS_GRAPH" "${bump_args[@]}")"
  echo "$bump_summary"

  if ! npm --prefix "$repo_dir" update >"$step_log" 2>&1; then
    escalate_repo "$repo_dir" "npm-update" "$step_log" "$audit_json" "$outdated_json" || return $?
  fi
  if ! npm --prefix "$repo_dir" install >>"$step_log" 2>&1; then
    escalate_repo "$repo_dir" "npm-install" "$step_log" "$audit_json" "$outdated_json" || return $?
  fi
  if ! npm --prefix "$repo_dir" ci --dry-run >>"$step_log" 2>&1; then
    escalate_repo "$repo_dir" "npm-ci-dry-run" "$step_log" "$audit_json" "$outdated_json" || return $?
  fi

  local audit_ok=true
  if ! npm --prefix "$repo_dir" audit --json > "$audit_json" 2>>"$step_log"; then
    audit_ok=false
    # Self-heal stale nested lockfile subtrees once when overrides exist
    if node -e 'const p=require(process.argv[1]); process.exit(p.overrides ? 0 : 1)' "${repo_dir}/package.json" 2>/dev/null; then
      echo "🧹 Regenerating lockfile once to clear stale nested subtrees under overrides..."
      rm -rf "${repo_dir}/package-lock.json" "${repo_dir}/node_modules" "${repo_dir}"/apps/*/node_modules "${repo_dir}"/packages/*/node_modules
      npm --prefix "$repo_dir" install >>"$step_log" 2>&1 || true
      if npm --prefix "$repo_dir" audit --json > "$audit_json" 2>>"$step_log"; then
        audit_ok=true
      fi
    fi
  fi

  if [[ "$audit_ok" == "true" ]] && git -C "$repo_dir" diff --quiet; then
    echo "✅ ${repo_name}: UP_TO_DATE (0 vulnerabilities, no manifest/lockfile changes)"
    git -C "$repo_dir" switch "$base_branch" >/dev/null
    git -C "$repo_dir" branch -D "$BRANCH_NAME" >/dev/null 2>&1 || true
    return 0
  fi

  if ! "$VERIFY_GATES" "$repo_dir" --strict-audit >"$step_log" 2>&1; then
    cat "$step_log"
    escalate_repo "$repo_dir" "verify-gates" "$step_log" "$audit_json" "$outdated_json" || return $?
  fi

  # Check Diff Safety Policy: auto-merge only if strictly manifest/lockfile files changed
  local changed_files manifest_only=true
  changed_files="$(git -C "$repo_dir" status --porcelain | awk '{print $NF}')"
  while IFS= read -r cf; do
    [[ -z "$cf" ]] && continue
    if [[ ! "$cf" =~ (^|/)package(-lock)?\.json$ ]]; then
      manifest_only=false
      break
    fi
  done <<< "$changed_files"

  if [[ "$MODE" == "local" ]]; then
    echo "✅ ${repo_name}: verified locally on branch '${BRANCH_NAME}' (manifest_only=${manifest_only})."
    return 0
  fi

  # Stage only package manifests/lockfile if manifest_only; otherwise let human/agent review full diff
  if [[ "$manifest_only" == "true" ]]; then
    while IFS= read -r cf; do
      [[ -z "$cf" ]] && continue
      git -C "$repo_dir" add "$cf"
    done <<< "$changed_files"
  else
    git -C "$repo_dir" add -A
  fi
  git -C "$repo_dir" commit -m "chore(deps): update dependencies to latest non-breaking versions" >/dev/null
  git -C "$repo_dir" push -u origin "$BRANCH_NAME" --force-with-lease

  if [[ -n "$slug" ]] && command -v gh >/dev/null 2>&1; then
    local pr_num
    pr_num="$(gh pr list -R "$slug" --state open --head "$BRANCH_NAME" --json number --jq '.[0].number // empty' 2>/dev/null || true)"
    if [[ -z "$pr_num" ]]; then
      gh pr create -R "$slug" --base "$base_branch" --head "$BRANCH_NAME" \
        --title "chore(deps): update dependencies to latest non-breaking versions" \
        --body "Automated non-breaking dependency updates and strict npm audit verification (0 vulnerabilities)."
      pr_num="$(gh pr list -R "$slug" --state open --head "$BRANCH_NAME" --json number --jq '.[0].number // empty')"
    fi

    if [[ "$MODE" == "auto-merge" && "$manifest_only" == "true" && -n "$pr_num" ]]; then
      gh pr checks "$pr_num" -R "$slug" --watch
      gh pr merge "$pr_num" -R "$slug" --squash --delete-branch
      git -C "$repo_dir" switch "$base_branch" >/dev/null
      git -C "$repo_dir" pull --ff-only >/dev/null
      git -C "$repo_dir" branch -D "$BRANCH_NAME" >/dev/null 2>&1 || true

      # Record newly bumped public packages and wait for npm availability before next Wave
      if [[ "$has_public" == "true" ]]; then
        local bumped_pairs
        bumped_pairs="$(node -e 'const s=JSON.parse(process.argv[1]); for (const [k,v] of Object.entries(s.bumpedPackages||{})) console.log(k+" "+v);' "$bump_summary")"
        while IFS=' ' read -r pub_name pub_ver; do
          [[ -z "$pub_name" ]] && continue
          wait_for_npm_version "$pub_name" "$pub_ver"
          node -e '
            const fs = require("fs");
            const data = JSON.parse(fs.readFileSync(process.argv[1], "utf8"));
            data[process.argv[2]] = process.argv[3];
            fs.writeFileSync(process.argv[1], JSON.stringify(data, null, 2));
          ' "$PUBLISHED_JSON" "$pub_name" "$pub_ver"
        done <<< "$bumped_pairs"
      fi
    elif [[ "$manifest_only" == "false" ]]; then
      echo "⚠️  ${repo_name}: non-manifest files modified — skipping auto-merge for human review (PR #${pr_num})."
    fi
  fi
}

WAVE_COUNT="$(node -e 'const p=JSON.parse(process.argv[1]); console.log(p.waves.length);' "$PLAN_JSON")"
for ((w = 0; w < WAVE_COUNT; w++)); do
  echo ""
  echo "🌊 Starting Wave ${w}..."
  while IFS=$'\t' read -r repo_path has_public; do
    [[ -z "$repo_path" ]] && continue
    process_repo "$repo_path" "$has_public"
  done < <(node -e '
    const plan = JSON.parse(process.argv[1]);
    const wave = plan.waves[Number(process.argv[2])] || [];
    for (const r of wave) {
      console.log(`${r.path}\t${r.publicPackages.length > 0 ? "true" : "false"}`);
    }
  ' "$PLAN_JSON" "$w")
done

echo ""
echo "🎉 Dependency maintenance run complete."
