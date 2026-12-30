---
name: infra-deployment
description: Deterministic Infrastructure-as-Code (OpenTofu) and production/preview deployment governance for Cloudflare and Vercel across Qozara repositories. Use whenever onboarding a new project, changing DNS/R2/TLS/Vercel config, or performing preview/production deployments.
---

# Infrastructure & Deployment Governance (`/infra-deployment`)

Enforces version-controlled, deterministic infrastructure management (OpenTofu in `qozara/infra` with **isolated per-app states** and the reusable `modules/qozara-app` module) and controlled preview-to-production deployments across all Qozara projects at **\$0/month**.

> **Feedback Trace Invariant:** Every response using this skill must start on line 1 with:
> `> 🧭 [rules: agent-orchestration, sdlc-lifecycle-gates | skill: infra-deployment | agent: <role>]`

---

## Architecture (`qozara/infra`)

- **`modules/qozara-app/`:** Reusable OpenTofu module encapsulating Vercel project, production/staging domains, env var schema (`ignore_changes = [value]`), and Cloudflare DNS (including optional GitHub Pages marketing CNAME and `_vercel` verification TXTs).
- **`stacks/foundation/`** (`foundation/terraform.tfstate`): Org-wide, slow-moving Cloudflare resources (`qozara.org` TLS/HTTPS settings, apex A records, `www`, MX/SPF/DKIM/DMARC, Google site verification TXTs).
- **`stacks/<app>/`** (`apps/<app>/terraform.tfstate`): Isolated per-app stacks (`ai-proxy`, `quozen` [web + api], `quomida` [+ bespoke `r2.tf`], `quodo`).
- **Pure libraries & tooling** (`pwa-kit`, `cloud-sync`, `google-auth`, `agent-harness`): No `qozara/infra` stack needed unless a hosted site or domain is added.

---

## Core Invariants (NON-NEGOTIABLE)

1. **Zero ClickOps / IaC-First:**
   - Use Cloudflare MCP / Vercel MCP / CLIs for **read-only inspection and troubleshooting**.
   - **ALL** infrastructure mutations (Cloudflare DNS, zone TLS/HTTPS, R2 buckets/domains/CORS, Vercel projects, custom domains, env var schemas) MUST go through `qozara/infra` via Pull Request targeting only the affected stack:
     `tofu fmt -check -recursive` → `tofu -chdir=stacks/<stack> validate` → `tofu -chdir=stacks/<stack> plan -var-file=../../common.tfvars` → human review (0 unexpected destroys) → `tofu -chdir=stacks/<stack> apply -var-file=../../common.tfvars`.
2. **Public-Ready Repository Hygiene (Zero IDs, Secrets, or PII in Git):**
   - Never commit Cloudflare account/zone/record IDs, Vercel team/project/deployment/env IDs, R2 S3 endpoints with account prefixes, API tokens, `*.tfvars`, `backend.hcl`, `imports.generated.tf`, `*.tfstate*`, or personal email addresses.
   - Shared org identifiers live in root gitignored `common.tfvars` and `backend.hcl`; per-stack identifiers live in gitignored `stacks/<stack>/terraform.tfvars`.
   - Vercel environment variable **values** are never stored in git; OpenTofu manages names and targets with `lifecycle { ignore_changes = [value] }`, while secret values are set via `vercel env add` or the Vercel dashboard.
   - Run full-history `gitleaks detect --source . --log-opts="--all" --redact` before any visibility change.
3. **Environment Separation & Controlled Production Deployments:**
   - **Development / Preview first:** Feature branches deploy to Vercel Preview (`preview.*` domains bound to `staging`).
   - **Staging Pointer Invariant (UAT):** Treat `staging` as an ephemeral preview pointer—do not keep local `staging` checkouts, never commit directly to or open PRs against `staging`, and never merge `staging` into `main`. Deploy an open PR branch to `preview.*` via:
     ```bash
     git push --force-with-lease origin HEAD:refs/heads/staging
     ```
     On every merge/push to `main`, `.github/workflows/sync-staging.yml` unconditionally resets `origin/staging` to `origin/main` so `origin/staging === origin/main` at rest.
   - **Production promotion gate:** Before merging to `main` or running `vercel deploy --prod`:
     1. `verify-gates.sh` and CI are 100% green.
     2. Preview deployment (`preview.*`) is smoke-tested.
     3. If infrastructure changed, `tofu plan` is clean and applied for the affected stack.
     4. Rollback path is confirmed: `vercel rollback` (app) and `git revert` + `tofu apply` (infra).

---

## New Project Onboarding Checklist

1. Bootstrap app repo with `~/.config/agent-harness/core/scripts/repo-standardize.sh --init <dir> --type <node-app|node-lib|static-site>` (add `--with-staging-sync` for apps with `preview.*` domains bound to `staging`).
2. Create `qozara/infra/stacks/<app>/` (`versions.tf` with `key = "apps/<app>/terraform.tfstate"`, `variables.tf`, `main.tf` calling `module "<app>" { source = "../../modules/qozara-app" ... }`, `outputs.tf`, `terraform.tfvars.example`).
3. Add app-specific bespoke resources (e.g., `r2.tf`) only inside `stacks/<app>/`—never duplicate R2 custom domain CNAMEs in DNS records.
4. Add app-level routing/headers in `<app>/vercel.json`.
5. Open PR in `qozara/infra` → verify `tofu fmt` / `tofu validate` / `tofu plan` → apply → set secret env var values in Vercel via `vercel env add`.

---

## Drift Detection Routine

Periodically compare live state against version-controlled IaC:
1. Run read-only inspection via Cloudflare MCP / Vercel MCP.
2. Run `tofu -chdir=stacks/<stack> plan -var-file=../../common.tfvars` in `qozara/infra`.
3. Reconcile any drift via PR—never leave manual dashboard edits untracked.
