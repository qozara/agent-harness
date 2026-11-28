# New Machine Bootstrap Guide (macOS / Linux)

End-to-end checklist to replicate your Google Antigravity + Qozara development environment on a fresh computer.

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

## 2. CLI Runtimes & Packages

1. **Install Homebrew packages** (from `antigravity-agents/`):
   ```bash
   brew bundle --file=bootstrap/Brewfile
   ```
2. **Install `nvm` and Node 22** (required by Qozara apps and Antigravity hook scripts):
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

---

## 3. Clone Repositories & Workspace Layout

Clone `antigravity-agents` and your Qozara repos into the same parent folder (e.g., `~/VSCodeProjects/qozara/`):

```bash
mkdir -p ~/VSCodeProjects/qozara && cd ~/VSCodeProjects/qozara
gh auth login

for repo in antigravity-agents quozen quozen-website quomida quomida-website qozara.github.io ai-proxy cloud-sync gdocs-schema google-auth pwa-kit; do
  gh repo clone "qozara/${repo}"
done

cp antigravity-agents/bootstrap/qozara.code-workspace .
```

---

## 4. Bootstrap Antigravity Configs, Plugins & IDE Settings

1. **Link rules, subagents, skills, lifecycle hooks, and Git `pre-push` hooks across all sibling repos:**
   ```bash
   cd ~/VSCodeProjects/qozara/antigravity-agents
   chmod +x setup-symlinks.sh
   ./setup-symlinks.sh
   ```
   *(Re-run `./setup-symlinks.sh --install-git-hooks` whenever you clone a new repo later.)*

2. **Install Antigravity Marketplace Plugins:**
   Open Antigravity's Plugin Marketplace and install/enable:
   - `chrome-devtools-plugin` (`antigravity-plugins-official`)
   - `modern-web-guidance-plugin` (`antigravity-plugins-official`)
   - `vercel-plugin` (`antigravity-plugins-partners`)

3. **Apply IDE `settings.json` & Extensions (optional):**
   ```bash
   cp bootstrap/settings.json "$HOME/Library/Application Support/Antigravity/User/settings.json"
   grep -vE '^\s*(#|$)' bootstrap/extensions.txt | xargs -n 1 antigravity --install-extension
   ```
   *(If `antigravity` CLI is not on `PATH`, install the listed extensions from the Extensions sidebar.)*

4. **Starter Permission Grants (optional):**
   Review `bootstrap/antigravity-config.template.json` for a clean, path-free baseline of `userSettings` and `globalPermissionGrants` to merge into `~/.gemini/config/config.json` (avoids re-approving `npm`, `git`, `gh`, `vercel`, and `verify-gates.sh` one by one).

---

## 5. Manual Authentication & Secrets Checklist

These are intentionally never committed to Git and must be restored per machine:

- [ ] **GitHub CLI:** `gh auth login`
- [ ] **Vercel CLI & Plugin:** `vercel login` (and authorize Vercel inside Antigravity's `vercel-plugin`)
- [ ] **npm Registry (for publishing `@qozara/*` packages):** `npm login`
- [ ] **Local `.env` files** (restore from your password manager):
  - `ai-proxy/.env` (see `ai-proxy/.env.example`)
  - `gdocs-schema/.env` (see `gdocs-schema/.env.sample`)
  - `quozen/.env` and `quozen/.env.test` (see `quozen/.env.example`)

---

## 6. Verify Setup

```bash
node -v && npm -v && gh auth status
~/.gemini/config/skills/predeploy-gate/scripts/verify-gates.sh --help
```

Open `qozara.code-workspace` in Antigravity and send a test prompt—confirm line 1 of the response displays:
```markdown
> 🧭 [rules: agent-orchestration, sdlc-lifecycle-gates | skill: none | agent: orchestrator]
```
