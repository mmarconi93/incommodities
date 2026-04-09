# Repository Governance

This document is the authoritative reference for how this repository is governed. It defines the settings that must be configured in GitHub, why each exists, and how to change them.

---

## Initial setup checklist

Run through this once when the repository is created, or use it to audit an existing setup.

- [ ] Branch protection — `main` configured (see below)
- [ ] `prod` environment created with required reviewers
- [ ] `pr-preview` environment created with no reviewers
- [ ] Workflow permissions set
- [ ] Security features enabled
- [ ] Secrets and variables added to each environment

---

## Branch protection — `main`

**GitHub → Settings → Branches → Add branch ruleset → target: `main`**

### Pushes

| Setting | Value | Reason |
|---|---|---|
| Restrict who can push | Platform team members only | Enforces PR-only workflow — no direct commits to `main` |
| Allow force pushes | Disabled | Force-pushes rewrite history and break consumers pinned to a commit SHA |
| Allow deletions | Disabled | `main` must always exist |

### Pull requests

| Setting | Value | Reason |
|---|---|---|
| Require a pull request before merging | Enabled | All changes are reviewed and logged |
| Required approving reviews | 1 minimum | At least one human review before merge |
| Dismiss stale reviews on new commits | Enabled | New commits void prior approvals — prevents approve-then-quietly-change |
| Require review from Code Owners | **Enabled** | This is what activates `CODEOWNERS` — without it, CODEOWNERS is advisory only |
| Restrict review dismissal | Platform team only | Prevents contributors dismissing their own blocking reviews |
| Allow bypassing required pull requests | Nobody | No exceptions, including admins |

### Status checks

| Setting | Value | Reason |
|---|---|---|
| Require status checks to pass | Enabled | CI gates enforced before merge |
| Require branches to be up to date | Enabled | Prevents merging a PR that conflicts with a concurrent merge |

Required checks to add by name:

| Check name | Source workflow |
|---|---|
| `Lint & Format` | `module-ci.yml` (when `modules/**` changed) |
| `Security Scan` | `module-ci.yml` (when `modules/**` changed) |
| `Lint & Format` | `aks-deploy.yml` (when `examples/**` changed) |
| `Security Scan` | `aks-deploy.yml` (when `examples/**` changed) |
| `OpenTofu Plan` | `aks-deploy.yml` (when `examples/**` changed) |

> Note: GitHub only shows a check as available to add once it has run at least once. Merge an initial PR that touches the relevant paths before configuring required checks.

### Commit rules

| Setting | Value | Reason |
|---|---|---|
| Require signed commits | Enabled | Proves commits originate from verified contributors |
| Require linear history | Enabled | No merge commits — squash or rebase only, keeps `git log` readable |

---

## Environment protection — `prod`

**GitHub → Settings → Environments → New environment → `prod`**

| Setting | Value | Reason |
|---|---|---|
| Required reviewers | Platform team members (min 1) | Human approval before `tofu apply` runs against live infrastructure |
| Prevent self-review | Enabled | Author cannot approve their own deployment |
| Deployment branches | Protected branches only | Only code that passed branch protection can reach prod |

**Variables to add** (not secrets — these are non-sensitive identifiers):

| Name | Value |
|---|---|
| `ARM_TENANT_ID` | Azure Directory (tenant) ID |
| `ARM_SUBSCRIPTION_ID` | Azure Subscription ID |
| `ARM_CLIENT_ID` | App Registration client ID (for OIDC) |
| `TF_STATE_KEY` | State file path e.g. `aks-payments-prod-eastus/terraform.tfstate` |

No secrets needed — OIDC eliminates stored credentials.

---

## Environment protection — `pr-preview`

**GitHub → Settings → Environments → New environment → `pr-preview`**

| Setting | Value | Reason |
|---|---|---|
| Required reviewers | None | Plan jobs are read-only — no approval gate needed |
| Deployment branches | All branches | PRs from any branch need to run plans |

**Variables to add** (same names as `prod`, different `TF_STATE_KEY`):

| Name | Value |
|---|---|
| `ARM_TENANT_ID` | Same as prod |
| `ARM_SUBSCRIPTION_ID` | Same as prod |
| `ARM_CLIENT_ID` | Same as prod |
| `TF_STATE_KEY` | Preview state path e.g. `aks-payments-staging-eastus/terraform.tfstate` |

---

## Repository general settings

**GitHub → Settings → General**

| Setting | Value | Reason |
|---|---|---|
| Default branch | `main` | |
| Allow merge commits | Disabled | Linear history — squash or rebase only |
| Allow squash merging | Enabled | Default merge strategy |
| Allow rebase merging | Enabled | For PRs with clean atomic commits |
| Automatically delete head branches | Enabled | Keeps branch list clean after merge |
| Allow auto-merge | Disabled | Merges always require active human action |
| Issues | Enabled | Required for drift detection issues and security advisories |
| Wiki | Disabled | Documentation lives in the repo as Markdown |

---

## Workflow permissions

**GitHub → Settings → Actions → General**

| Setting | Value | Reason |
|---|---|---|
| Actions permissions | All actions allowed | Pinned action versions are reviewed via Dependabot |
| Default workflow token permissions | Read repository contents | Workflows declare elevated permissions explicitly in their `permissions:` block |
| Allow GitHub Actions to create and approve pull requests | Enabled | Required for plan PR comments and drift detection to open issues |

---

## Security settings

**GitHub → Settings → Security**

| Setting | Value | Reason |
|---|---|---|
| Private vulnerability reporting | Enabled | Required for the `SECURITY.md` advisory reporting flow |
| Dependency graph | Enabled | Required for Dependabot to function |
| Dependabot alerts | Enabled | Surfaces CVEs in GitHub Actions dependencies |
| Dependabot security updates | Enabled | Auto-opens PRs for security-relevant version bumps |
| Secret scanning | Enabled | Detects accidentally committed credentials |
| Secret scanning push protection | Enabled | Blocks pushes containing detected secrets before they land |
| Code scanning (SARIF) | Enabled | Required for Checkov SARIF results to appear in the Security tab |

---

## CODEOWNERS

[`CODEOWNERS`](CODEOWNERS) defines who must review changes to specific paths. It only takes effect when **"Require review from Code Owners"** is enabled in branch protection above.

| Path | Required reviewer | Why |
|---|---|---|
| `*` (default) | `@mmarconi93` | Catch-all |
| `modules/` | `@mmarconi93` | Changes affect all downstream consumers |
| `.github/` | `@mmarconi93` | Pipeline and security config |
| `.checkov.yaml` | `@mmarconi93` | Adding a skip is a security decision |
| `README.md` | `@mmarconi93` | Public interface contract |

---

## Governance change process

Changes to these settings require:

1. A PR updating this document to reflect the intended change
2. Platform team approval on that PR
3. Apply the change in the GitHub UI after the PR is merged

This ensures governance changes are reviewed and logged in git history before being applied — even though the application itself is a UI step.

**Emergency bypass (break-glass):**
If a setting must change immediately without a PR:
1. Make the change in the GitHub UI
2. Open a GitHub issue logging the change, justification, and who made it
3. Open a PR to update this document within one business day
4. Merge the PR and close the issue

---

## At organisation scale

If this module is adopted across many teams each running their own copy of this repo, replace per-repo branch protection with **GitHub organisation-level rulesets**:

**GitHub → Organisation Settings → Rules → Rulesets**

A single ruleset targeting `**/main` applies the same protection to every matching repository automatically. No per-repo setup needed, no documentation drift between repos.

This is the point at which the Terraform GitHub provider becomes worth its overhead — one Terraform root managing org-level rulesets for all repositories, rather than one-per-repo configuration.
