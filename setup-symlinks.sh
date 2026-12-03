#!/usr/bin/env bash
# ==============================================================================
# setup-symlinks.sh
#
# Target-aware installer and health check (--doctor) for qozara/agent-harness.
# Links Portable Core rules, skills, scripts, and MCP definitions plus thin
# tool adapters for Antigravity, OpenCode, Claude Code, and generic harnesses.
#
# Cross-Machine Replicable: Uses standard POSIX paths and dynamic $HOME.
# ==============================================================================

set -euo pipefail

export PATH="/opt/homebrew/bin:/usr/local/bin:${PATH}"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CORE_DIR="${SCRIPT_DIR}/core"
ADAPTERS_DIR="${SCRIPT_DIR}/adapters"
ANTIGRAVITY_DIR="${ADAPTERS_DIR}/antigravity"
OPENCODE_DIR="${ADAPTERS_DIR}/opencode"

PROJECTS_ROOT="${ANTIGRAVITY_PROJECTS_DIR:-$(cd "${SCRIPT_DIR}/.." && pwd)}"
TARGETS_CSV="antigravity"
ACTION="global"
INSTALL_SUPERPOWERS=false

print_usage() {
    cat <<EOF
Usage: $0 [OPTIONS]

Options:
  --targets <list>          Comma-separated harness targets:
                            antigravity (default), opencode, claude, generic, all
  --global                  Link configured targets + install Git hooks (default)
  --git-hooks-only          Install pre-commit & pre-push Git hooks only
  --install-git-hooks       Alias for --git-hooks-only
  --projects-dir <dir>      Directory containing Git repositories for hooks & --doctor
                            (Defaults to: ${PROJECTS_ROOT})
  --install-superpowers     Install obra/superpowers for the selected targets
  --doctor                  Verify symlinks, CLIs, Superpowers, hooks, and sibling AGENTS.md
  --clean-global            Remove all agent-harness / legacy antigravity-agents symlinks
  -h, --help                Show this help message
EOF
}

ANTIGRAVITY_RULE_TARGETS=("${HOME}/.gemini/config/rules")
ANTIGRAVITY_SKILL_TARGETS=(
    "${HOME}/.gemini/config/skills"
    "${HOME}/.gemini/antigravity-cli/skills"
    "${HOME}/.gemini/skills"
    "${HOME}/.gemini/antigravity/skills"
)
ANTIGRAVITY_AGENT_TARGETS=(
    "${HOME}/.gemini/config/agents"
    "${HOME}/.gemini/antigravity/agents"
)
ANTIGRAVITY_WORKFLOW_TARGETS=(
    "${HOME}/.gemini/config/workflows"
    "${HOME}/.gemini/antigravity/workflows"
)
ANTIGRAVITY_SCRIPT_TARGETS=("${HOME}/.gemini/config/scripts")
ANTIGRAVITY_LEGACY_PRUNE_TARGETS=(
    "${HOME}/.gemini/antigravity/subagents"
    "${HOME}/.gemini/config/global_workflows"
)

ensure_executable() {
    chmod +x "${CORE_DIR}/scripts/verify-gates.sh" 2>/dev/null || true
    chmod +x "${CORE_DIR}/scripts/git-pre-commit.sh" 2>/dev/null || true
    chmod +x "${CORE_DIR}/scripts/git-pre-push.sh" 2>/dev/null || true
    chmod +x "${CORE_DIR}/scripts/repo-standardize.sh" 2>/dev/null || true
    chmod +x "${CORE_DIR}/scripts/deps-maintain.sh" 2>/dev/null || true
    chmod +x "${CORE_DIR}/scripts/deps-schedule.sh" 2>/dev/null || true
    chmod +x "${ANTIGRAVITY_DIR}/pre-tool-guard.sh" 2>/dev/null || true
    chmod +x "${SCRIPT_DIR}/tests/test-harness.sh" 2>/dev/null || true
}

is_harness_link_target() {
    local target="$1"
    [[ "$target" == "${SCRIPT_DIR}"* || "$target" == *"/antigravity-agents/"* || "$target" == *"/agent-harness/"* ]]
}

# Link a single file cleanly if target doesn't exist, is empty, or is already managed by this harness
safe_link_file() {
    local src="$1"
    local dest="$2"
    mkdir -p "$(dirname "$dest")"
    if [[ -L "$dest" ]]; then
        ln -sfn "$src" "$dest"
    elif [[ ! -e "$dest" || ! -s "$dest" ]]; then
        rm -f "$dest"
        ln -sfn "$src" "$dest"
    else
        echo "   ⚠️  Skipping ${dest} (non-empty user file exists; template at ${src})"
    fi
}

# Remove symlinks inside <target_dir> pointing to this repo (or legacy antigravity-agents)
# whose resolved target is not among <expected_sources...>
prune_stale_symlinks() {
    local target_dir="$1"
    shift
    [[ -d "$target_dir" ]] || return 0

    local old_nullglob
    old_nullglob="$(shopt -p nullglob || true)"
    shopt -s nullglob

    local entry link_target expected keep
    for entry in "$target_dir"/*; do
        [[ -L "$entry" ]] || continue
        link_target="$(readlink "$entry" || true)"
        if is_harness_link_target "$link_target"; then
            keep=false
            for expected in "$@"; do
                if [[ "$link_target" == "$expected" ]]; then
                    keep=true
                    break
                fi
            done
            if [[ "$keep" == "false" || ! -e "$entry" ]]; then
                rm -f "$entry"
                echo "   - Pruned stale symlink: ${entry} -> ${link_target}"
            fi
        fi
    done

    eval "$old_nullglob"
}

remove_repo_symlinks() {
    local target_dir="$1"
    [[ -d "$target_dir" ]] || return 0

    local old_nullglob
    old_nullglob="$(shopt -p nullglob || true)"
    shopt -s nullglob

    local entry link_target
    for entry in "$target_dir"/*; do
        [[ -L "$entry" ]] || continue
        link_target="$(readlink "$entry" || true)"
        if is_harness_link_target "$link_target"; then
            rm -f "$entry"
        fi
    done

    eval "$old_nullglob"
}

link_directory_items() {
    local target_dir="$1"
    shift
    local sources=("$@")
    mkdir -p "$target_dir"
    prune_stale_symlinks "$target_dir" "${sources[@]}"
    local src dest_path
    for src in "${sources[@]}"; do
        [[ -e "$src" ]] || continue
        dest_path="${target_dir}/$(basename "$src")"
        if [[ -d "$dest_path" && ! -L "$dest_path" ]]; then
            rm -rf "$dest_path"
        fi
        ln -sfn "$src" "$dest_path"
    done
}

collect_core_skills() {
    local old_nullglob
    old_nullglob="$(shopt -p nullglob || true)"
    shopt -s nullglob
    local d
    for d in "${CORE_DIR}/skills"/*; do
        [[ -d "$d" ]] && echo "$d"
    done
    eval "$old_nullglob"
}

collect_core_rules() {
    local old_nullglob
    old_nullglob="$(shopt -p nullglob || true)"
    shopt -s nullglob
    local f
    for f in "${CORE_DIR}/rules"/*.md; do
        [[ -f "$f" ]] && echo "$f"
    done
    eval "$old_nullglob"
}

link_common_root() {
    mkdir -p "${HOME}/.config"
    ln -sfn "$SCRIPT_DIR" "${HOME}/.config/agent-harness"
}

setup_antigravity() {
    echo "=== Configuring Antigravity Adapter ==="
    local core_rules=() core_skills=() ag_agents=() ag_workflows=() core_scripts=()
    while IFS= read -r line; do [[ -n "$line" ]] && core_rules+=("$line"); done < <(collect_core_rules)
    while IFS= read -r line; do [[ -n "$line" ]] && core_skills+=("$line"); done < <(collect_core_skills)

    local all_rules=("${core_rules[@]}")
    [[ -f "${ANTIGRAVITY_DIR}/agent-orchestration.md" ]] && all_rules+=("${ANTIGRAVITY_DIR}/agent-orchestration.md")

    local old_nullglob
    old_nullglob="$(shopt -p nullglob || true)"
    shopt -s nullglob
    for f in "${ANTIGRAVITY_DIR}/agents"/*.md; do ag_agents+=("$f"); done
    for f in "${ANTIGRAVITY_DIR}/workflows"/*.md; do ag_workflows+=("$f"); done
    for f in "${CORE_DIR}/scripts"/*.sh; do core_scripts+=("$f"); done
    eval "$old_nullglob"

    local all_scripts=("${core_scripts[@]}")
    [[ -f "${ANTIGRAVITY_DIR}/pre-tool-guard.sh" ]] && all_scripts+=("${ANTIGRAVITY_DIR}/pre-tool-guard.sh")

    for target_dir in "${ANTIGRAVITY_RULE_TARGETS[@]}"; do
        link_directory_items "$target_dir" "${all_rules[@]}"
    done
    for target_dir in "${ANTIGRAVITY_SKILL_TARGETS[@]}"; do
        link_directory_items "$target_dir" "${core_skills[@]}"
    done
    for target_dir in "${ANTIGRAVITY_AGENT_TARGETS[@]}"; do
        link_directory_items "$target_dir" "${ag_agents[@]}"
    done
    for target_dir in "${ANTIGRAVITY_WORKFLOW_TARGETS[@]}"; do
        link_directory_items "$target_dir" "${ag_workflows[@]}"
    done
    for target_dir in "${ANTIGRAVITY_SCRIPT_TARGETS[@]}"; do
        link_directory_items "$target_dir" "${all_scripts[@]}"
    done

    if [[ -f "${ANTIGRAVITY_DIR}/hooks.json" ]]; then
        mkdir -p "${HOME}/.gemini/config"
        ln -sfn "${ANTIGRAVITY_DIR}/hooks.json" "${HOME}/.gemini/config/hooks.json"
    fi
    if [[ -f "${CORE_DIR}/mcp/mcp-servers.json" ]]; then
        safe_link_file "${CORE_DIR}/mcp/mcp-servers.json" "${HOME}/.gemini/config/mcp_config.json"
    fi

    for target_dir in "${ANTIGRAVITY_LEGACY_PRUNE_TARGETS[@]}"; do
        remove_repo_symlinks "$target_dir"
    done

    echo "✅ Antigravity linked (${#all_rules[@]} rules, ${#core_skills[@]} skills, ${#ag_agents[@]} agents, ${#all_scripts[@]} scripts)"
}

setup_opencode() {
    echo "=== Configuring OpenCode Adapter ==="
    local core_rules=() core_skills=()
    while IFS= read -r line; do [[ -n "$line" ]] && core_rules+=("$line"); done < <(collect_core_rules)
    while IFS= read -r line; do [[ -n "$line" ]] && core_skills+=("$line"); done < <(collect_core_skills)

    link_directory_items "${HOME}/.config/opencode/rules" "${core_rules[@]}"
    link_directory_items "${HOME}/.config/opencode/skills" "${core_skills[@]}"
    if [[ -f "${OPENCODE_DIR}/opencode.template.json" ]]; then
        safe_link_file "${OPENCODE_DIR}/opencode.template.json" "${HOME}/.config/opencode/opencode.json"
    fi
    echo "✅ OpenCode linked (${#core_rules[@]} rules, ${#core_skills[@]} skills -> ~/.config/opencode)"
}

setup_claude() {
    echo "=== Configuring Claude Code Adapter ==="
    local core_rules=() core_skills=()
    while IFS= read -r line; do [[ -n "$line" ]] && core_rules+=("$line"); done < <(collect_core_rules)
    while IFS= read -r line; do [[ -n "$line" ]] && core_skills+=("$line"); done < <(collect_core_skills)

    link_directory_items "${HOME}/.claude/rules" "${core_rules[@]}"
    link_directory_items "${HOME}/.claude/skills" "${core_skills[@]}"
    echo "✅ Claude Code linked (${#core_rules[@]} rules, ${#core_skills[@]} skills -> ~/.claude)"
}

setup_generic() {
    echo "=== Configuring Generic (~/.agents) Target ==="
    local core_rules=() core_skills=()
    while IFS= read -r line; do [[ -n "$line" ]] && core_rules+=("$line"); done < <(collect_core_rules)
    while IFS= read -r line; do [[ -n "$line" ]] && core_skills+=("$line"); done < <(collect_core_skills)

    link_directory_items "${HOME}/.agents/rules" "${core_rules[@]}"
    link_directory_items "${HOME}/.agents/skills" "${core_skills[@]}"
    echo "✅ Generic ~/.agents linked (${#core_rules[@]} rules, ${#core_skills[@]} skills)"
}

repo_uses_external_hook_manager() {
    local repo_dir="$1"
    local git_dir="$2"
    if [[ -d "${repo_dir}/.husky" ]] || \
       [[ -f "${repo_dir}/lefthook.yml" || -f "${repo_dir}/.lefthook.yml" || -f "${repo_dir}/lefthook.yaml" || -f "${repo_dir}/.lefthook.yaml" ]]; then
        return 0
    fi
    local hook_file
    for hook_file in "${git_dir}/hooks/pre-commit" "${git_dir}/hooks/pre-push"; do
        if [[ -f "$hook_file" && ! -L "$hook_file" ]] && grep -Eiq "(lefthook|husky)" "$hook_file" 2>/dev/null; then
            return 0
        fi
    done
    return 1
}

install_git_hooks() {
    echo "=== Installing Deterministic Git pre-commit & pre-push Hooks ==="
    echo "Target Directory: ${PROJECTS_ROOT}"
    ensure_executable
    local count=0 skipped=0
    if [[ -d "${PROJECTS_ROOT}" ]]; then
        while IFS= read -r -d '' git_dir; do
            local repo_dir repo_name
            repo_dir="$(dirname "$git_dir")"
            repo_name="$(basename "$repo_dir")"
            if repo_uses_external_hook_manager "$repo_dir" "$git_dir"; then
                echo "   ⚠️  Skipping ${repo_name}: Git hooks managed by lefthook/husky"
                skipped=$((skipped + 1))
                continue
            fi
            mkdir -p "${git_dir}/hooks"
            ln -sfn "${CORE_DIR}/scripts/git-pre-commit.sh" "${git_dir}/hooks/pre-commit"
            ln -sfn "${CORE_DIR}/scripts/git-pre-push.sh" "${git_dir}/hooks/pre-push"
            echo "   - Linked pre-commit & pre-push hooks -> ${repo_name}"
            count=$((count + 1))
        done < <(find "${PROJECTS_ROOT}" -maxdepth 3 -name ".git" -type d -print0 2>/dev/null)
    fi
    echo "✅ Installed deterministic hooks across ${count} repositories (skipped ${skipped} managed by lefthook/husky)."
    echo ""
}

expand_targets() {
    local raw="$1"
    local out=()
    local item
    IFS=',' read -ra parts <<< "$raw"
    for item in "${parts[@]}"; do
        item="$(echo "$item" | tr '[:upper:]' '[:lower:]' | tr -d '[:space:]')"
        case "$item" in
            all)
                out+=(antigravity opencode claude generic)
                ;;
            antigravity|opencode|claude|generic)
                out+=("$item")
                ;;
            "")
                ;;
            *)
                echo "Unknown target: $item" >&2
                exit 1
                ;;
        esac
    done
    printf '%s\n' "${out[@]}" | awk '!seen[$0]++'
}

install_superpowers_for_targets() {
    echo "=== Installing obra/superpowers ==="
    local target
    while IFS= read -r target; do
        case "$target" in
            antigravity)
                if command -v agy >/dev/null 2>&1; then
                    agy plugin install https://github.com/obra/superpowers || echo "⚠️  agy plugin install failed; install https://github.com/obra/superpowers via Antigravity Plugins UI."
                else
                    echo "⚠️  'agy' CLI not found; install https://github.com/obra/superpowers manually in Antigravity."
                fi
                ;;
            opencode|claude|generic)
                if command -v npx >/dev/null 2>&1; then
                    npx -y skills add obra/superpowers -g -y || echo "⚠️  npx skills add obra/superpowers failed."
                else
                    echo "⚠️  'npx' not found; cannot install universal skills package."
                fi
                ;;
        esac
    done < <(expand_targets "$TARGETS_CSV")
}

check_superpowers_installed() {
    local found=false
    if [[ -d "${HOME}/.gemini/config/plugins" ]] && find "${HOME}/.gemini/config/plugins" -maxdepth 2 -iname "*superpowers*" 2>/dev/null | grep -q .; then
        found=true
    fi
    if [[ "$found" == "false" ]] && command -v agy >/dev/null 2>&1; then
        if agy plugin list 2>/dev/null | grep -iq "superpowers"; then
            found=true
        fi
    fi
    for p in "${HOME}/.agents/skills/using-superpowers" "${HOME}/.claude/skills/using-superpowers" "${HOME}/.config/opencode/skills/using-superpowers"; do
        [[ -e "$p" ]] && found=true
    done
    if [[ "$found" == "true" ]]; then
        echo "  ✅ Superpowers (obra/superpowers): installed"
    else
        echo "  ⚠️  Superpowers (obra/superpowers): not detected (run: ./setup-symlinks.sh --install-superpowers)"
    fi
}

run_doctor() {
    echo "============================================================"
    echo "🩺 agent-harness Doctor"
    echo "============================================================"
    echo "Repo Root:     ${SCRIPT_DIR}"
    echo "Projects Root: ${PROJECTS_ROOT}"
    echo ""

    local warnings=0

    echo "[1/4] Symlinks & Config Links"
    if [[ -L "${HOME}/.config/agent-harness" ]]; then
        echo "  ✅ ~/.config/agent-harness -> $(readlink "${HOME}/.config/agent-harness")"
    else
        echo "  ❌ MISSING ~/.config/agent-harness"
        warnings=$((warnings + 1))
    fi

    local target
    while IFS= read -r target; do
        case "$target" in
            antigravity)
                for p in \
                    "${HOME}/.gemini/config/rules/sdlc-lifecycle-gates.md" \
                    "${HOME}/.gemini/config/rules/agent-orchestration.md" \
                    "${HOME}/.gemini/config/skills/feature-lifecycle" \
                    "${HOME}/.gemini/config/skills/deps-maintenance" \
                    "${HOME}/.gemini/config/agents/reviewer.md" \
                    "${HOME}/.gemini/config/scripts/git-pre-commit.sh" \
                    "${HOME}/.gemini/config/scripts/deps-maintain.sh" \
                    "${HOME}/.gemini/config/scripts/deps-schedule.sh" \
                    "${HOME}/.gemini/config/scripts/pre-tool-guard.sh" \
                    "${HOME}/.gemini/config/hooks.json"; do
                    if [[ -e "$p" ]]; then
                        echo "  ✅ ${p}"
                    else
                        echo "  ❌ MISSING/BROKEN ${p}"
                        warnings=$((warnings + 1))
                    fi
                done
                ;;
            opencode)
                for p in "${HOME}/.config/opencode/rules/sdlc-lifecycle-gates.md" "${HOME}/.config/opencode/skills/feature-lifecycle" "${HOME}/.config/opencode/opencode.json"; do
                    if [[ -e "$p" ]]; then
                        echo "  ✅ ${p}"
                    else
                        echo "  ❌ MISSING/BROKEN ${p}"
                        warnings=$((warnings + 1))
                    fi
                done
                ;;
            claude)
                for p in "${HOME}/.claude/rules/sdlc-lifecycle-gates.md" "${HOME}/.claude/skills/feature-lifecycle"; do
                    if [[ -e "$p" ]]; then
                        echo "  ✅ ${p}"
                    else
                        echo "  ❌ MISSING/BROKEN ${p}"
                        warnings=$((warnings + 1))
                    fi
                done
                ;;
            generic)
                for p in "${HOME}/.agents/rules/sdlc-lifecycle-gates.md" "${HOME}/.agents/skills/feature-lifecycle"; do
                    if [[ -e "$p" ]]; then
                        echo "  ✅ ${p}"
                    else
                        echo "  ❌ MISSING/BROKEN ${p}"
                        warnings=$((warnings + 1))
                    fi
                done
                ;;
        esac
    done < <(expand_targets "$TARGETS_CSV")
    echo ""

    echo "[2/4] Core & Optional CLI Binaries"
    local cmd
    for cmd in node gh uv gitleaks semgrep openspec lefthook; do
        if command -v "$cmd" >/dev/null 2>&1; then
            echo "  ✅ ${cmd}: $(command -v "$cmd")"
        else
            echo "  ⚠️  MISSING ${cmd} (install via bootstrap/Brewfile)"
            warnings=$((warnings + 1))
        fi
    done
    for cmd in agy opencode ollama; do
        if command -v "$cmd" >/dev/null 2>&1; then
            echo "  ℹ️  ${cmd}: $(command -v "$cmd")"
        else
            echo "  ℹ️  ${cmd}: not installed (optional)"
        fi
    done
    echo ""

    echo "[3/4] Superpowers"
    check_superpowers_installed
    echo ""

    echo "[4/4] Sibling Repositories Audit (${PROJECTS_ROOT})"
    if [[ -d "${PROJECTS_ROOT}" ]]; then
        while IFS= read -r -d '' git_dir; do
            local repo_dir repo_name agents_status hook_status legacy_note
            repo_dir="$(dirname "$git_dir")"
            repo_name="$(basename "$repo_dir")"
            if [[ -f "${repo_dir}/AGENTS.md" ]]; then
                agents_status="AGENTS.md ✅"
            else
                agents_status="MISSING root AGENTS.md ⚠️"
                warnings=$((warnings + 1))
            fi
            if [[ -x "${git_dir}/hooks/pre-commit" && -x "${git_dir}/hooks/pre-push" ]] || repo_uses_external_hook_manager "$repo_dir" "$git_dir"; then
                hook_status="hooks ✅"
            else
                hook_status="hooks missing ⚠️"
                warnings=$((warnings + 1))
            fi
            legacy_note=""
            if [[ -d "${repo_dir}/.agent" ]]; then
                legacy_note=" | ⚠️ legacy .agent/ present"
                warnings=$((warnings + 1))
            fi
            echo "  - ${repo_name}: ${agents_status} | ${hook_status}${legacy_note}"
        done < <(find "${PROJECTS_ROOT}" -maxdepth 3 -name ".git" -type d -print0 2>/dev/null | sort -z)
    fi
    echo ""
    echo "Doctor finished with ${warnings} warning(s)."
}

clean_global() {
    echo "=== Cleaning Global Harness Symlinks ==="
    local target_dir
    for target_dir in \
        "${ANTIGRAVITY_RULE_TARGETS[@]}" \
        "${ANTIGRAVITY_SKILL_TARGETS[@]}" \
        "${ANTIGRAVITY_AGENT_TARGETS[@]}" \
        "${ANTIGRAVITY_WORKFLOW_TARGETS[@]}" \
        "${ANTIGRAVITY_SCRIPT_TARGETS[@]}" \
        "${ANTIGRAVITY_LEGACY_PRUNE_TARGETS[@]}" \
        "${HOME}/.config/opencode/rules" \
        "${HOME}/.config/opencode/skills" \
        "${HOME}/.claude/rules" \
        "${HOME}/.claude/skills" \
        "${HOME}/.agents/rules" \
        "${HOME}/.agents/skills"; do
        remove_repo_symlinks "$target_dir"
    done

    local single_link link_target
    for single_link in \
        "${HOME}/.config/agent-harness" \
        "${HOME}/.gemini/config/hooks.json" \
        "${HOME}/.gemini/config/mcp_config.json" \
        "${HOME}/.config/opencode/opencode.json"; do
        if [[ -L "$single_link" ]]; then
            link_target="$(readlink "$single_link" || true)"
            if is_harness_link_target "$link_target" || [[ "$link_target" == "$SCRIPT_DIR" ]]; then
                rm -f "$single_link"
            fi
        fi
    done
    echo "✅ Global symlinks cleaned."
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --targets)
            TARGETS_CSV="$2"
            shift 2
            ;;
        --projects-dir)
            PROJECTS_ROOT="$2"
            shift 2
            ;;
        --global)
            ACTION="global"
            shift
            ;;
        --git-hooks-only|--install-git-hooks)
            ACTION="git-hooks"
            shift
            ;;
        --install-superpowers)
            INSTALL_SUPERPOWERS=true
            shift
            ;;
        --doctor)
            ACTION="doctor"
            shift
            ;;
        --clean-global)
            ACTION="clean"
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

case "$ACTION" in
    global)
        ensure_executable
        link_common_root
        while IFS= read -r target; do
            case "$target" in
                antigravity) setup_antigravity ;;
                opencode) setup_opencode ;;
                claude) setup_claude ;;
                generic) setup_generic ;;
            esac
        done < <(expand_targets "$TARGETS_CSV")
        install_git_hooks
        if [[ "$INSTALL_SUPERPOWERS" == "true" ]]; then
            install_superpowers_for_targets
        fi
        echo "🎉 Agent harness setup complete!"
        ;;
    git-hooks)
        install_git_hooks
        ;;
    doctor)
        run_doctor
        ;;
    clean)
        clean_global
        ;;
esac
