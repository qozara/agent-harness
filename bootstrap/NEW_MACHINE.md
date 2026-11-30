# New Machine Bootstrap Guide (macOS / Linux)

End-to-end checklist to replicate your **`qozara/agent-harness`** + **Qozara** development environment on a fresh computer (Antigravity, OpenCode + Ollama, Claude Code, Gitleaks, Semgrep, OpenSpec, and Superpowers).

---

## 1. Core Apps & System Prerequisites

1. **Xcode Command Line Tools (macOS):**
   ```bash
   xcode-select --install
   ```
2. **Homebrew:** Install from [brew.sh](https://brew.sh), then ensure `/opt/homebrew/bin` is on your `PATH`.
3. **Google Antigravity:** Download and install the Antigravity App / IDE / CLI and sign in with your Google account.
4. **Git Identity:**
   ```bash
   git config --global user.name "<Your Name>"
   git config --global user.email "<Your Email>"
   ```

---

## 2. CLI Runtimes & Security / Spec Tooling

1. **Install Homebrew packages** (from `agent-harness/`):
   ```bash
   brew bundle --file=bootstrap/Brewfile
   ```
   This installs `gh`, `yarn`, `uv`, `gitleaks` (secret scanning), `semgrep` (SAST), `openspec` (spec-driven Tier A workflow), and `lefthook`.
2. **Install `nvm` and Node 22** (required by Qozara apps and hook scripts):
   ```bash
   curl -o- https://raw.githubusercontent.com/nvm-sh/nvm/v0.40.1/install.sh | bash
   # Restart your shell, then:
   nvm install 22
   nvm alias default 22
   ```
3. **Install Vercel CLI & Playwright Chromium** (for Qozara deploys and E2E tests):
   ```bash
   npm install -g vercel
   npx playwright install chromium
   ```
4. **Optional — Terminal & Local-LLM Stack (OpenCode + Ollama):**
   Uncomment `brew "opencode"` and `brew "ollama"` in `bootstrap/Brewfile` (or install directly):
   ```bash
   brew install opencode ollama
   ollama pull qwen2.5-coder:7b
   ```

---

## 3. Clone Repositories & Workspace Layout

Clone `agent-harness` and your Qozara repos into the same parent folder (e.g., `~/VSCodeProjects/qozara/`):

```bash
mkdir -p ~/VSCodeProjects/qozara && cd ~/VSCodeProjects/qozara
gh auth login

for repo in agent-harness quozen quozen-website quomida quomida-website qozara.github.io ai-proxy cloud-sync google-auth pwa-kit; do
  gh repo clone "qozara/${repo}"
done

cp agent-harness/bootstrap/qozara.code-workspace .
```

---

## 4. Bootstrap Agent Harness, Superpowers, OpenSpec & Plugins

1. **Link rules, subagents, skills, hooks, Semgrep MCP, and Git `pre-commit`/`pre-push` hooks:**
   ```bash
   cd ~/VSCodeProjects/qozara/agent-harness
   chmod +x setup-symlinks.sh
   ./setup-symlinks.sh --targets antigravity
   ```
   To also configure OpenCode, Claude Code, and generic `~/.agents`:
   ```bash
   ./setup-symlinks.sh --targets all
   ```
   *(Re-run `./setup-symlinks.sh --git-hooks-only` whenever you clone a new repo later.)*

2. **Install `obra/superpowers`:**
   - **Antigravity:**
     ```bash
     agy plugin install https://github.com/obra/superpowers
     ```
   - **OpenCode / Universal:**
     ```bash
     npx skills add obra/superpowers
     ```
   Or automate both via `./setup-symlinks.sh --targets all --install-superpowers`.

3. **Initialize OpenSpec in Tier A repositories (per repo, once):**
   ```bash
   cd ~/VSCodeProjects/qozara/quomida && openspec init
   ```

4. **Install Antigravity Marketplace Plugins:**
   Open Antigravity's Plugin Marketplace and install/enable:
   - `chrome-devtools-plugin` (`antigravity-plugins-official`)
   - `modern-web-guidance-plugin` (`antigravity-plugins-official`)
   - `vercel-plugin` (`antigravity-plugins-partners`)

5. **Apply IDE `settings.json` & Extensions (optional):**
   ```bash
   cp bootstrap/settings.json "$HOME/Library/Application Support/Antigravity/User/settings.json"
   grep -vE '^\s*(#|$)' bootstrap/extensions.txt | xargs -n 1 antigravity --install-extension
   ```

6. **Starter Config & Permissions (optional):**
   - **Antigravity:** Merge `adapters/antigravity/antigravity-config.template.json` into `~/.gemini/config/config.json` (and note `core/mcp/mcp-servers.json` configures `uvx semgrep mcp`).
   - **OpenCode:** `./setup-symlinks.sh --targets opencode` links `adapters/opencode/opencode.template.json` to `~/.config/opencode/opencode.json` (unless you already have a custom `opencode.json`).

---

## 5. Manual Authentication & Secrets Checklist

These are intentionally never committed to Git and must be restored per machine:

- [ ] **GitHub CLI:** `gh auth login`
- [ ] **Vercel CLI & Plugin:** `vercel login` (and authorize Vercel inside Antigravity's `vercel-plugin`)
- [ ] **npm Registry (for publishing `@qozara/*` packages):** `npm login`
- [ ] **Local `.env` files** (restore from your password manager):
  - `ai-proxy/.env` (see `ai-proxy/.env.example`)
  - `quozen/.env` and `quozen/.env.test` (see `quozen/.env.example`)

---

## 6. Verify Setup

```bash
cd ~/VSCodeProjects/qozara/agent-harness
./setup-symlinks.sh --doctor
./tests/test-harness.sh
./core/scripts/repo-standardize.sh --audit-all ~/VSCodeProjects/qozara --check-github
./core/scripts/verify-gates.sh --help
```

*(Whenever creating a brand-new repository later, run `./core/scripts/repo-standardize.sh --init <path> --type <node-app|node-lib|static-site>` or invoke `/repo-standards`.)*

Open `qozara.code-workspace` in Antigravity and send a test prompt—confirm line 1 of the response displays:
```markdown
> 🧭 [rules: agent-orchestration, sdlc-lifecycle-gates | skill: none | agent: orchestrator]
```
