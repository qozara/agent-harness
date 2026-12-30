#!/usr/bin/env bash
# ==============================================================================
# repo-standardize.sh — Qozara Repository Bootstrap & Standards Auditor
#
# Scaffolds consistent engineering standards for brand-new repositories (--init)
# and audits existing repositories (--audit / --audit-all) for AGENTS.md,
# .gitignore hygiene, deterministic Git hooks, GitHub Actions CI, security gates,
# and optional GitHub branch protection rulesets.
# ==============================================================================

set -euo pipefail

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
HARNESS_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
TEMPLATES_DIR="${HARNESS_ROOT}/core/templates"

MODE=""
TARGET_PATH="$(pwd)"
REPO_TYPE="auto"
WITH_REQUIRED_CHECKS=false
WITH_DEPS_HYGIENE=false
WITH_STAGING_SYNC=false
APPLY_GH_PROTECTION=false
CHECK_GITHUB=false
DRY_RUN=false

print_usage() {
  cat <<EOF
Usage: $0 <MODE> [OPTIONS]

Modes:
  --init <dir>              Bootstrap/standardize a brand-new or existing repository
  --audit [dir]             Audit a single repository against Qozara standards (default: cwd)
  --audit-all <parent_dir>  Audit every Git repository under <parent_dir>

Options:
  --type <type>             Repo type: auto (default), node-app, node-lib, static-site, harness
  --with-required-checks    Use in-job dorny/paths-filter CI template (safe for GitHub Rulesets)
  --with-deps-hygiene       Scaffold standalone .github/workflows/deps-hygiene.yml (cron off by default)
  --with-staging-sync       Scaffold .github/workflows/sync-staging.yml (unconditionally resets staging to main)
  --apply-gh-protection     Apply standard main branch ruleset on GitHub via gh api (requires origin)
  --check-github            Include live GitHub Actions & ruleset inspection during --audit
  --dry-run                 Preview --init actions without writing files
  -h, --help                Show this help message
EOF
}

detect_repo_type() {
  local dir="$1"
  if [[ "$REPO_TYPE" != "auto" ]]; then
    echo "$REPO_TYPE"
    return
  fi
  if [[ -f "${dir}/setup-symlinks.sh" && -d "${dir}/core/skills" ]]; then
    echo "harness"
  elif find "$dir" -maxdepth 2 -name "*.tf" -not -path "*/.terraform/*" 2>/dev/null | grep -q .; then
    echo "infra"
  elif [[ -f "${dir}/package.json" ]]; then
    if [[ -d "${dir}/apps" ]]; then
      echo "node-app"
    else
      echo "node-lib"
    fi
  elif [[ -f "${dir}/index.html" ]]; then
    echo "static-site"
  else
    echo "node-lib"
  fi
}

ensure_gitignore_entries() {
  local dir="$1"
  local gi="${dir}/.gitignore"
  local entries=(
    ".DS_Store"
    ".env"
    ".env.*"
    "!.env.example"
    "!.env.sample"
    "*.sqlite"
    "*.sqlite3"
    "*.ndjson"
    "*.db"
    "implementation_plan.md"
  )

  if [[ "$DRY_RUN" == "true" ]]; then
    echo "  [dry-run] Would ensure standard security/OS patterns in ${gi}"
    return
  fi

  if [[ ! -f "$gi" ]]; then
    cat > "$gi" <<'EOF'
# OS & Editor Artifacts
.DS_Store
*.swp
*.tmp
*.log

# Environment & Secrets
.env
.env.*
!.env.example
!.env.sample

# Generated Data & Ephemeral Plans
*.sqlite
*.sqlite3
*.ndjson
*.db
implementation_plan.md

# Build & Dependencies
node_modules/
dist/
build/
coverage/
EOF
    echo "  ✅ Created standard .gitignore"
    return
  fi

  if [[ -f "$gi" ]] && grep -Eq '(^|/)\.env($|\*)' "$gi" && grep -Fq '.DS_Store' "$gi"; then
    echo "  ✅ .gitignore already covers .env and .DS_Store (preserving repo customizations)"
    return
  fi

  local added=0
  local entry
  for entry in "${entries[@]}"; do
    if ! grep -Fxq "$entry" "$gi"; then
      if [[ "$added" -eq 0 ]]; then
        printf '\n# Standardized by agent-harness (repo-standardize.sh)\n' >> "$gi"
      fi
      printf '%s\n' "$entry" >> "$gi"
      added=$((added + 1))
    fi
  done
  if [[ "$added" -gt 0 ]]; then
    echo "  ✅ Appended ${added} standard ignore rule(s) to .gitignore"
  else
    echo "  ✅ .gitignore already contains standard rules"
  fi
}

install_repo_hooks() {
  local dir="$1"
  local git_dir="${dir}/.git"
  [[ -d "$git_dir" ]] || return 0

  if [[ -d "${dir}/.husky" ]] || [[ -f "${dir}/lefthook.yml" || -f "${dir}/.lefthook.yml" || -f "${dir}/lefthook.yaml" || -f "${dir}/.lefthook.yaml" ]]; then
    echo "  ⚠️  Skipping Git hooks (managed by husky/lefthook)"
    return 0
  fi

  if [[ "$DRY_RUN" == "true" ]]; then
    echo "  [dry-run] Would link pre-commit & pre-push hooks in ${git_dir}/hooks/"
    return 0
  fi

  mkdir -p "${git_dir}/hooks"
  ln -sfn "${HARNESS_ROOT}/core/scripts/git-pre-commit.sh" "${git_dir}/hooks/pre-commit"
  ln -sfn "${HARNESS_ROOT}/core/scripts/git-pre-push.sh" "${git_dir}/hooks/pre-push"
  echo "  ✅ Linked deterministic pre-commit & pre-push Git hooks"
}

apply_github_ruleset() {
  local dir="$1"
  if ! command -v gh >/dev/null 2>&1; then
    echo "  ⚠️  gh CLI not installed — skipping GitHub ruleset"
    return 0
  fi
  local remote_url repo_slug
  remote_url="$(git -C "$dir" remote get-url origin 2>/dev/null || true)"
  repo_slug="$(echo "$remote_url" | sed -E 's#^.*github\.com[:/]([^/]+/[^/.]+)(\.git)?$#\1#')"
  if [[ -z "$repo_slug" || "$repo_slug" == "$remote_url" ]]; then
    echo "  ⚠️  Could not infer GitHub owner/repo from origin — skipping GitHub ruleset"
    return 0
  fi

  if [[ "$DRY_RUN" == "true" ]]; then
    echo "  [dry-run] Would apply main branch ruleset to ${repo_slug}"
    return 0
  fi

  local payload
  if [[ "$WITH_REQUIRED_CHECKS" == "true" ]]; then
    payload='{
      "name": "Protect main",
      "target": "branch",
      "enforcement": "active",
      "conditions": { "ref_name": { "include": ["refs/heads/main"], "exclude": [] } },
      "rules": [
        { "type": "deletion" },
        { "type": "non_fast_forward" },
        { "type": "pull_request", "parameters": { "required_approving_review_count": 0, "dismiss_stale_reviews_on_push": true } },
        { "type": "required_status_checks", "parameters": { "strict_required_status_checks_policy": false, "required_status_checks": [{ "context": "Typecheck, Tests & Build" }] } }
      ]
    }'
  else
    payload='{
      "name": "Protect main",
      "target": "branch",
      "enforcement": "active",
      "conditions": { "ref_name": { "include": ["refs/heads/main"], "exclude": [] } },
      "rules": [
        { "type": "deletion" },
        { "type": "non_fast_forward" },
        { "type": "pull_request", "parameters": { "required_approving_review_count": 0, "dismiss_stale_reviews_on_push": true } }
      ]
    }'
  fi

  if printf '%s' "$payload" | gh api -X POST "repos/${repo_slug}/rulesets" --input - >/dev/null 2>&1; then
    echo "  ✅ Applied GitHub main ruleset to ${repo_slug}"
  else
    echo "  ⚠️  Could not create ruleset on ${repo_slug} (may already exist or require admin permissions)"
  fi
}

run_init() {
  local dir="$1"
  mkdir -p "$dir"
  dir="$(cd "$dir" && pwd)"
  local detected_type
  detected_type="$(detect_repo_type "$dir")"
  local repo_name
  repo_name="$(basename "$dir")"

  echo "=== Standardizing Repository: ${repo_name} (type: ${detected_type}) ==="

  if [[ ! -d "${dir}/.git" ]]; then
    if [[ "$DRY_RUN" == "true" ]]; then
      echo "  [dry-run] Would run git init -b main in ${dir}"
    else
      git -C "$dir" init -b main >/dev/null
      echo "  ✅ Initialized Git repository (branch: main)"
    fi
  fi

  ensure_gitignore_entries "$dir"

  # Root AGENTS.md
  if [[ ! -f "${dir}/AGENTS.md" ]]; then
    if [[ "$DRY_RUN" == "true" ]]; then
      echo "  [dry-run] Would copy core/templates/AGENTS.md -> ${dir}/AGENTS.md"
    else
      cp "${TEMPLATES_DIR}/AGENTS.md" "${dir}/AGENTS.md"
      echo "  ✅ Created root AGENTS.md from template"
    fi
  else
    echo "  ✅ Root AGENTS.md already exists (preserving repo customizations)"
  fi

  # GitHub Actions CI workflow
  if [[ "$detected_type" == "node-app" || "$detected_type" == "node-lib" ]]; then
    local wf_dest="${dir}/.github/workflows/ci.yml"
    local wf_src="${TEMPLATES_DIR}/workflows/ci-node.yml"
    if [[ "$WITH_REQUIRED_CHECKS" == "true" ]]; then
      wf_src="${TEMPLATES_DIR}/workflows/ci-node-required-checks.yml"
    fi
    if [[ ! -f "$wf_dest" ]]; then
      if [[ "$DRY_RUN" == "true" ]]; then
        echo "  [dry-run] Would create ${wf_dest} from $(basename "$wf_src")"
      else
        mkdir -p "${dir}/.github/workflows"
        cp "$wf_src" "$wf_dest"
        echo "  ✅ Created .github/workflows/ci.yml ($(basename "$wf_src"))"
      fi
    else
      echo "  ✅ .github/workflows/ci.yml already exists (preserving repo customizations)"
    fi

    if [[ "$WITH_DEPS_HYGIENE" == "true" ]]; then
      local dh_dest="${dir}/.github/workflows/deps-hygiene.yml"
      local dh_src="${TEMPLATES_DIR}/workflows/deps-hygiene.yml"
      local dh_cron="0 6 * * 1"
      [[ "$detected_type" == "node-app" ]] && dh_cron="0 7 * * 1"
      if [[ ! -f "$dh_dest" ]]; then
        if [[ "$DRY_RUN" == "true" ]]; then
          echo "  [dry-run] Would create ${dh_dest} (cron: ${dh_cron})"
        else
          mkdir -p "${dir}/.github/workflows"
          sed "s|__DEPS_CRON__|${dh_cron}|g" "$dh_src" > "$dh_dest"
          echo "  ✅ Created .github/workflows/deps-hygiene.yml (cron: ${dh_cron}, enabled via vars.ENABLE_DEPS_HYGIENE_SCHEDULE)"
        fi
      else
        echo "  ✅ .github/workflows/deps-hygiene.yml already exists (preserving repo customizations)"
      fi
    fi

    if [[ "$WITH_STAGING_SYNC" == "true" ]]; then
      local ss_src="${TEMPLATES_DIR}/workflows/sync-staging.yml"
      local ss_dest="${dir}/.github/workflows/sync-staging.yml"
      if [[ ! -f "$ss_dest" ]]; then
        if [[ "$DRY_RUN" == "true" ]]; then
          echo "  [dry-run] Would create ${ss_dest} from sync-staging.yml"
        else
          mkdir -p "${dir}/.github/workflows"
          cp "$ss_src" "$ss_dest"
          echo "  ✅ Created .github/workflows/sync-staging.yml"
        fi
      else
        echo "  ✅ .github/workflows/sync-staging.yml already exists (preserving repo customizations)"
      fi
    fi
  elif [[ "$detected_type" == "infra" ]]; then
    local wf_dest="${dir}/.github/workflows/ci.yml"
    local wf_src="${TEMPLATES_DIR}/workflows/ci-infra.yml"
    if [[ ! -f "$wf_dest" ]]; then
      if [[ "$DRY_RUN" == "true" ]]; then
        echo "  [dry-run] Would create ${wf_dest} from ci-infra.yml"
      else
        mkdir -p "${dir}/.github/workflows"
        cp "$wf_src" "$wf_dest"
        echo "  ✅ Created .github/workflows/ci.yml (ci-infra.yml)"
      fi
    else
      echo "  ✅ .github/workflows/ci.yml already exists (preserving repo customizations)"
    fi
  elif [[ "$detected_type" == "harness" ]]; then
    local wf_dest="${dir}/.github/workflows/ci.yml"
    if [[ ! -f "$wf_dest" ]]; then
      if [[ "$DRY_RUN" == "true" ]]; then
        echo "  [dry-run] Would create ${wf_dest} from ci-harness.yml"
      else
        mkdir -p "${dir}/.github/workflows"
        cp "${TEMPLATES_DIR}/workflows/ci-harness.yml" "$wf_dest"
        echo "  ✅ Created .github/workflows/ci.yml (ci-harness.yml)"
      fi
    fi
  else
    echo "  ℹ️  Static site type — skipping Node CI workflow"
  fi

  install_repo_hooks "$dir"

  if [[ "$APPLY_GH_PROTECTION" == "true" ]]; then
    apply_github_ruleset "$dir"
  fi
}

audit_single_repo() {
  local dir="$1"
  dir="$(cd "$dir" && pwd)"
  local repo_name detected_type issues=0
  repo_name="$(basename "$dir")"
  detected_type="$(detect_repo_type "$dir")"

  echo "=== Auditing: ${repo_name} (type: ${detected_type}) ==="

  # 1. Root AGENTS.md & no legacy .agent/
  if [[ -f "${dir}/AGENTS.md" ]]; then
    echo "  ✅ Root AGENTS.md present"
  else
    echo "  ❌ Missing root AGENTS.md"
    issues=$((issues + 1))
  fi
  if [[ -d "${dir}/.agent" ]]; then
    echo "  ❌ Legacy .agent/ directory still present (migrate to root AGENTS.md)"
    issues=$((issues + 1))
  fi

  # 2. .gitignore checks (for non-static or any repo with .gitignore)
  if [[ -f "${dir}/.gitignore" ]]; then
    if grep -Eq '(^|/)\.env($|\*)' "${dir}/.gitignore" && grep -Fq '.DS_Store' "${dir}/.gitignore"; then
      echo "  ✅ .gitignore covers .env and .DS_Store"
    else
      echo "  ⚠️  .gitignore missing .env or .DS_Store pattern"
      issues=$((issues + 1))
    fi
  elif [[ "$detected_type" != "static-site" ]]; then
    echo "  ❌ Missing .gitignore"
    issues=$((issues + 1))
  fi

  # 3. Git hooks
  if [[ -d "${dir}/.git" ]]; then
    if [[ -x "${dir}/.git/hooks/pre-commit" && -x "${dir}/.git/hooks/pre-push" ]] || \
       [[ -d "${dir}/.husky" || -f "${dir}/lefthook.yml" || -f "${dir}/.lefthook.yml" ]]; then
      echo "  ✅ Git pre-commit & pre-push hooks configured"
    else
      echo "  ❌ Missing pre-commit or pre-push Git hooks"
      issues=$((issues + 1))
    fi
  fi

  # 4. CI Workflow checks
  if [[ "$detected_type" == "node-app" || "$detected_type" == "node-lib" || "$detected_type" == "harness" ]]; then
    local ci_file="${dir}/.github/workflows/ci.yml"
    if [[ ! -f "$ci_file" ]]; then
      echo "  ❌ Missing .github/workflows/ci.yml"
      issues=$((issues + 1))
    else
      if grep -q "contents:[[:space:]]*read" "$ci_file"; then
        echo "  ✅ CI enforces least-privilege permissions (contents: read)"
      else
        echo "  ❌ CI missing 'permissions: contents: read'"
        issues=$((issues + 1))
      fi

      if grep -q "gitleaks" "$ci_file"; then
        echo "  ✅ CI includes Gitleaks secret scanning"
      else
        echo "  ❌ CI missing Gitleaks secret scanning"
        issues=$((issues + 1))
      fi

      if [[ "$detected_type" == "infra" ]]; then
        if grep -q "tofu" "$ci_file"; then
          echo "  ✅ CI includes OpenTofu validation"
        else
          echo "  ❌ CI missing OpenTofu validation"
          issues=$((issues + 1))
        fi
        if grep -Eq "(paths-ignore:|paths:|dorny/paths-filter)" "$ci_file"; then
          echo "  ✅ CI includes docs-only path filtering"
        else
          echo "  ❌ CI missing docs-only path filtering (paths-ignore or dorny/paths-filter)"
          issues=$((issues + 1))
        fi
      elif [[ "$detected_type" != "harness" ]]; then
        if grep -q "npm audit" "$ci_file"; then
          echo "  ✅ CI includes npm audit"
        else
          echo "  ❌ CI missing npm audit --audit-level=high"
          issues=$((issues + 1))
        fi

        if grep -Eq "(paths-ignore:|paths:|dorny/paths-filter)" "$ci_file"; then
          echo "  ✅ CI includes docs-only path filtering"
        else
          echo "  ❌ CI missing docs-only path filtering (paths-ignore or dorny/paths-filter)"
          issues=$((issues + 1))
        fi

        if [[ -f "${dir}/package.json" ]]; then
          if node -e "const p=require(process.argv[1]); process.exit(p.scripts && p.scripts.check ? 0 : 1);" "${dir}/package.json" 2>/dev/null; then
            if ! grep -q "npm run check" "$ci_file"; then
              echo "  ❌ package.json defines 'check' script but ci.yml does not run 'npm run check'"
              issues=$((issues + 1))
            fi
          fi
          if node -e "const p=require(process.argv[1]); process.exit(p.scripts && p.scripts.build ? 0 : 1);" "${dir}/package.json" 2>/dev/null; then
            if ! grep -q "npm run build" "$ci_file"; then
              echo "  ❌ package.json defines 'build' script but ci.yml does not run 'npm run build'"
              issues=$((issues + 1))
            fi
          fi
        fi

        if grep -Eq "node-version:[[:space:]]*['\"]?24" "$ci_file"; then
          echo "  ⚠️  CI uses Node 24 instead of standard Node 22"
          issues=$((issues + 1))
        fi
      fi
    fi

    local dh_file="${dir}/.github/workflows/deps-hygiene.yml"
    if [[ -f "$dh_file" ]]; then
      if grep -q "ENABLE_DEPS_HYGIENE_SCHEDULE" "$dh_file" && grep -q "workflow_dispatch" "$dh_file"; then
        echo "  ✅ deps-hygiene.yml includes schedule toggle and workflow_dispatch"
      else
        echo "  ⚠️  deps-hygiene.yml missing ENABLE_DEPS_HYGIENE_SCHEDULE toggle or workflow_dispatch"
        issues=$((issues + 1))
      fi
    fi

    if [[ -d "${dir}/.git" ]] && \
       git -C "$dir" rev-parse --verify origin/staging >/dev/null 2>&1 && \
       git -C "$dir" rev-parse --verify origin/main >/dev/null 2>&1; then
      local ss_file="${dir}/.github/workflows/sync-staging.yml"
      if [[ -f "$ss_file" ]]; then
        echo "  ✅ sync-staging.yml present for staging-bound repo"
      else
        echo "  ⚠️  Missing .github/workflows/sync-staging.yml (origin/staging exists)"
        issues=$((issues + 1))
      fi
      local staging_sha main_sha
      staging_sha="$(git -C "$dir" rev-parse origin/staging)"
      main_sha="$(git -C "$dir" rev-parse origin/main)"
      if [[ "$staging_sha" == "$main_sha" ]]; then
        echo "  ✅ origin/staging matches origin/main (${main_sha:0:7})"
      else
        echo "  ⚠️  origin/staging (${staging_sha:0:7}) differs from origin/main (${main_sha:0:7}) — expected to match unless a PR is actively in UAT"
        issues=$((issues + 1))
      fi
    fi
  fi

  # 5. Optional live GitHub check
  if [[ "$CHECK_GITHUB" == "true" ]] && command -v gh >/dev/null 2>&1 && [[ -d "${dir}/.git" ]]; then
    local remote_url repo_slug
    remote_url="$(git -C "$dir" remote get-url origin 2>/dev/null || true)"
    repo_slug="$(echo "$remote_url" | sed -E 's#^.*github\.com[:/]([^/]+/[^/.]+)(\.git)?$#\1#')"
    if [[ -n "$repo_slug" && "$repo_slug" != "$remote_url" ]]; then
      local rules_json
      rules_json="$(gh api "repos/${repo_slug}/rules/branches/main" 2>/dev/null || echo "[]")"
      if echo "$rules_json" | grep -q "required_status_checks"; then
        if [[ -f "${dir}/.github/workflows/ci.yml" ]] && grep -q "paths-ignore:" "${dir}/.github/workflows/ci.yml"; then
          echo "  ❌ CONFLICT: GitHub ruleset requires status checks on main, but ci.yml uses top-level paths-ignore (use dorny/paths-filter instead!)"
          issues=$((issues + 1))
        else
          echo "  ✅ GitHub ruleset required_status_checks compatible with ci.yml"
        fi
      fi
    fi
  fi

  if [[ "$issues" -eq 0 ]]; then
    echo "  🎉 ${repo_name}: 0 issues"
    return 0
  else
    echo "  ⚠️  ${repo_name}: ${issues} issue(s) found"
    return 1
  fi
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --init|--new)
      MODE="init"
      TARGET_PATH="$2"
      shift 2
      ;;
    --audit)
      MODE="audit"
      if [[ $# -gt 1 && "${2:-}" != --* ]]; then
        TARGET_PATH="$2"
        shift 2
      else
        shift
      fi
      ;;
    --audit-all)
      MODE="audit-all"
      TARGET_PATH="$2"
      shift 2
      ;;
    --type)
      REPO_TYPE="$2"
      shift 2
      ;;
    --with-required-checks)
      WITH_REQUIRED_CHECKS=true
      shift
      ;;
    --with-deps-hygiene)
      WITH_DEPS_HYGIENE=true
      shift
      ;;
    --with-staging-sync)
      WITH_STAGING_SYNC=true
      shift
      ;;
    --apply-gh-protection)
      APPLY_GH_PROTECTION=true
      shift
      ;;
    --check-github)
      CHECK_GITHUB=true
      shift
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
      echo "Unknown argument: $1"
      print_usage
      exit 1
      ;;
  esac
done

case "$MODE" in
  init)
    run_init "$TARGET_PATH"
    ;;
  audit)
    audit_single_repo "$TARGET_PATH"
    ;;
  audit-all)
    total_failed=0
    while IFS= read -r -d '' git_dir; do
      repo_dir="$(dirname "$git_dir")"
      if ! audit_single_repo "$repo_dir"; then
        total_failed=$((total_failed + 1))
      fi
    done < <(find "$TARGET_PATH" -maxdepth 3 -name ".git" -type d -print0 2>/dev/null | sort -z)
    echo "============================================================"
    if [[ "$total_failed" -eq 0 ]]; then
      echo "🎉 ALL REPOSITORIES PASSED STANDARDS AUDIT"
      exit 0
    else
      echo "⚠️  ${total_failed} repository(ies) reported standards issues"
      exit 1
    fi
    ;;
  *)
    print_usage
    exit 1
    ;;
esac
