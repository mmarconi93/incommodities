# CI/CD Pipelines

This directory contains three workflows. Each has a distinct scope and trigger — they do not overlap.

| File | Scope | Trigger | Needs credentials? |
|---|---|---|---|
| [`module-ci.yml`](module-ci.yml) | `modules/aks-cluster/` — module source code | Changes to `modules/**` | No |
| [`module-release.yml`](module-release.yml) | `modules/aks-cluster/` — tagging and GitHub Release | Manual (`workflow_dispatch`) | No (uses `GITHUB_TOKEN`) |
| [`aks-deploy.yml`](aks-deploy.yml) | `examples/cluster-scaffold/` — cluster deployment | Changes to `examples/cluster-scaffold/**` | Yes (OIDC) |

---

## module-ci.yml — Module CI

**Scope:** `modules/aks-cluster/` only. This pipeline validates the reusable module source code whenever it changes. It has no plan or apply — a module is not a deployable root configuration.

No Azure credentials are required. All steps are purely static analysis.

```
Trigger: pull_request → main (modules/**)
Trigger: push → main       (modules/**)

┌──────────┐     ┌───────────────┐
│   Lint   │────▶│ Security Scan │
│          │     │               │
│ fmt      │     │ Checkov       │
│ validate │     │ SARIF upload  │
└──────────┘     └───────────────┘
```

**Why this exists separately:**
The module is the shared product consumed by all teams via `?ref=` version pins. A bad module commit should be caught before anyone cuts a new tag and before any cluster deployment pipeline even runs. Keeping module CI separate means module PRs get their own clear pass/fail signal without being mixed up with deployment concerns.

---

## module-release.yml — Module Release

**Scope:** `modules/aks-cluster/` — creates a versioned Git tag and GitHub Release. Triggered manually by the platform team; never runs automatically.

Tagging is a deliberate decision, not an automatic consequence of merging. Running this workflow signals to all consumers that a version is stable and safe to pin via `?ref=`.

```
Trigger: workflow_dispatch (manual — platform team only, must run from main)

Inputs:
  version       — e.g. v1.1.0  (validated: must match vMAJOR.MINOR.PATCH)
  release_type  — patch | minor | major
  release_notes — one-line title for the GitHub Release

┌───────────────────────────────────────────────────┐
│  1. Validate version format                        │
│  2. Confirm tag does not already exist             │
│  3. Print commits since last tag (for review)      │
│  4. Create annotated Git tag → push to GitHub      │
│  5. Extract CHANGELOG.md section for this version  │
│  6. Create GitHub Release with extracted notes     │
└───────────────────────────────────────────────────┘
```

**Pre-requisites before triggering:**
- `module-ci.yml` is green on `main`
- `CHANGELOG.md` `[Unreleased]` section has been moved to a versioned dated section and merged to `main`
- The correct version bump type has been chosen (see versioning rules in `README.md`)

**Why not automatic?**
Automatically tagging every merge to `main` would publish every intermediate commit as a release — including work-in-progress batches, documentation fixes, and partial feature additions. A human decides when a coherent, tested set of changes is ready to be called a version.

---

## aks-deploy.yml — Cluster Deployment

**Scope:** `examples/cluster-scaffold/` only. This pipeline lints, scans, plans, and applies the concrete AKS cluster configuration. It is the deployment pipeline for the cluster, not for the module source.

Azure credentials (OIDC) are required from the plan job onwards.

```
Trigger: pull_request → main (examples/cluster-scaffold/**)
Trigger: push → main       (examples/cluster-scaffold/**)

┌──────────┐   ┌───────────────┐   ┌─────────────┐   ┌───────────┐
│   Lint   │──▶│ Security Scan │──▶│    Plan     │──▶│   Apply   │
│          │   │               │   │             │   │           │
│ fmt      │   │ Checkov       │   │ tofu plan   │   │ tofu apply│
│ validate │   │ SARIF upload  │   │ PR comment  │   │ (main     │
└──────────┘   └───────────────┘   │ artifact    │   │  only +   │
                                   └─────────────┘   │  approval)│
                                                      └───────────┘
```

The apply job only runs on a push to `main` (after a PR is merged) and requires manual approval via the GitHub `prod` environment protection rule.

**Why this exists separately from module-ci:**
A cluster deployment has completely different requirements — it needs OIDC authentication, remote state, environment gates, and human approval before apply. Mixing these into the module CI pipeline would add credential requirements and deployment risk to what should be a simple static analysis check.

---

## Job details — aks-deploy.yml

### Lint & Format

Operates on `examples/cluster-scaffold/`. Fails fast so that security scanning and planning time is not wasted on malformed configuration.

| Step | Command | What it catches |
|---|---|---|
| Format check | `tofu fmt -check -recursive -diff` | Inconsistent whitespace, alignment, or brace style |
| Validate | `tofu init -backend=false && tofu validate` | Unknown variables, invalid references, type mismatches |

`tofu init -backend=false` skips remote state initialization — it only downloads providers for syntax validation. No credentials required at this stage.

### Security Scan

Runs [Checkov](https://www.checkov.io/) against `examples/cluster-scaffold/`. `soft_fail: false` is set in [`.checkov.yaml`](../../.checkov.yaml) — any finding that is not explicitly skipped will fail the job and block the PR.

Findings are uploaded to the GitHub Security tab as SARIF, where they persist after the pipeline run completes.

**Skipped checks and rationale:**

The canonical skip list lives in [`.checkov.yaml`](../../.checkov.yaml) with justification comments. Current skips:

| Check ID | Reason |
|---|---|
| `CKV_AZURE_141` | Local accounts disabled — handled by `enable_azure_rbac` variable; Checkov cannot infer the variable default |
| `CKV2_AZURE_29` | Network policy — Calico is enforced via `network_config.policy`; Checkov does not recognize the variable-driven approach |

New skips must be added to `.checkov.yaml` (not inline in the workflow), justified with a comment, and approved by a CODEOWNERS reviewer.

The same `.checkov.yaml` governs `module-ci.yml` — the skip rationale applies to both pipelines.

### Plan

Runs on both pull requests and pushes to main. Performs a full `tofu plan` against live Azure state using OIDC authentication.

On pull requests:
- Posts the plan output as a collapsible comment on the PR
- Deletes the previous plan comment before posting to keep the thread clean
- The plan shows exactly what will be created, changed, or destroyed

On push to main:
- Uploads the binary plan artifact (`tfplan`) with a 5-day retention window
- The apply job downloads and applies this exact artifact — no re-plan at apply time

**Environment selection:**

| Event | GitHub Environment | Purpose |
|---|---|---|
| `pull_request` | `pr-preview` | Provides environment variables for read-only plan |
| `push` to `main` | `prod` | Has protection rules; gates the apply approval |

### Apply

Applies the binary plan artifact produced by the plan job. Uses `auto-approve` safely because:

1. The artifact is the exact plan reviewed in the PR — no re-planning, no drift between review and apply
2. Manual approval has already been granted via the GitHub Environment protection rule

---

## OIDC authentication

The `aks-deploy.yml` authenticates to Azure using OIDC federated identity. No stored secrets or service principal credentials are used anywhere.

### How it works at runtime

```
GitHub Actions Runner
  │
  │  1. Runner requests a short-lived JWT from GitHub's OIDC provider.
  │     The JWT contains claims: repo, branch, workflow, environment, actor.
  │     It is signed by GitHub and expires in minutes.
  │
  ▼
GitHub OIDC Provider
   https://token.actions.githubusercontent.com
  │
  │  2. The JWT is presented to Azure AD (Entra ID) via the
  │     azure/login@v2 action.
  │
  ▼
Azure AD (Entra ID)
  │
  │  3. Azure validates the JWT:
  │     a. Issuer matches the registered GitHub OIDC URL
  │     b. Subject matches the federated credential's filter
  │        e.g.  repo:your-org/incommodities:environment:prod
  │     c. Token is not expired
  │     d. Audience is "api://AzureADTokenExchange"
  │
  │  4. If all checks pass, Azure issues a short-lived access token
  │     scoped to the subscription and roles assigned to the App Registration.
  │
  ▼
Azure Resource Manager
  OpenTofu authenticates with this token — no password, no key, no secret.
```

### Relevant workflow settings

```yaml
permissions:
  id-token: write   # required — allows the runner to request a JWT from GitHub

env:
  ARM_USE_OIDC:        "true"   # tells the AzureRM provider to use OIDC
  ARM_USE_AZUREAD:     "true"   # enables Azure AD auth for backend storage
  ARM_CLIENT_ID:       ${{ vars.ARM_CLIENT_ID }}
  ARM_TENANT_ID:       ${{ vars.ARM_TENANT_ID }}
  ARM_SUBSCRIPTION_ID: ${{ vars.ARM_SUBSCRIPTION_ID }}
```

`ARM_CLIENT_ID`, `ARM_TENANT_ID`, and `ARM_SUBSCRIPTION_ID` are not secrets — they are non-sensitive identifiers stored as GitHub Environment variables. No client secret or certificate is stored anywhere.

---

## Azure-side setup

Complete these steps once per repository.

### Step 1 — Create an App Registration in Entra ID

```
Azure Portal → Entra ID → App registrations → New registration
  Name:             github-actions-incommodities
  Supported types:  Accounts in this organizational directory only
```

Note the **Application (client) ID** and **Directory (tenant) ID**.

### Step 2 — Assign IAM roles on the subscription

```
Azure Portal → Subscriptions → <your subscription> → Access control (IAM)
  → Add role assignment

Role 1:  Contributor
  → Allows creating and managing all resources

Role 2:  User Access Administrator
  → Allows the pipeline to assign RBAC roles to the kubelet managed identity
    (e.g. ACR Pull on the container registry, Key Vault Secrets User on vaults)

Assign to: <the App Registration from Step 1>
```

If least privilege is a hard requirement, scope both roles to the specific resource groups for the cluster and the state storage account, rather than the full subscription.

### Step 3 — Add Federated Credentials

Create one federated credential per GitHub Environment used by the pipelines.

```
Azure Portal → Entra ID → App registrations → <your app>
  → Certificates & secrets → Federated credentials → Add credential
  Scenario: GitHub Actions deploying Azure resources

For the prod environment:
  Organization:  your-org
  Repository:    incommodities
  Entity type:   Environment
  Environment:   prod
  Subject:       repo:your-org/incommodities:environment:prod

For the pr-preview environment (for plan on PRs):
  Environment:   pr-preview
  Subject:       repo:your-org/incommodities:environment:pr-preview
```

The environment name must match the GitHub Environment name in the workflow exactly, including case.

### Step 4 — Configure GitHub Environment variables

```
GitHub → Settings → Environments → prod (repeat for pr-preview)
  Variables:
    ARM_TENANT_ID       = <Directory (tenant) ID>
    ARM_SUBSCRIPTION_ID = <Subscription ID>
    ARM_CLIENT_ID       = <Application (client) ID>
    TF_STATE_KEY        = aks-payments-prod-eastus/terraform.tfstate

Protection rules (prod only):
  Required reviewers: <platform team members>
```

---

## Concurrency and safety

```yaml
concurrency:
  group: ${{ github.workflow }}-${{ github.ref }}
  cancel-in-progress: false
```

`aks-deploy.yml` uses `cancel-in-progress: false` — an in-progress apply must never be cancelled as it can leave resources in a partially-provisioned state and corrupt the state lock.

`module-ci.yml` uses `cancel-in-progress: true` — it is safe to cancel a superseded static analysis run.

---

## Troubleshooting

**`Error: AADSTS70021: No matching federated identity record found`**

The subject claim in the GitHub JWT does not match any federated credential on the App Registration. Check the federated credential subject: `repo:<org>/<repo>:environment:<env>` — every field must match exactly, including case.

**Module CI passes but cluster deploy fails validation**

The module is fetched remotely via `?ref=` — `module-ci.yml` validates the local source, but the deploy pipeline fetches the pinned tag from GitHub. Ensure the `?ref=` tag in `examples/cluster-scaffold/main.tf` points to the same commit that passed module CI.

**Checkov flags an issue that is a false positive**

Add the check ID to the `skip-check` list in [`.checkov.yaml`](../../.checkov.yaml) with a comment explaining why. Do not add it inline to either workflow. The entry applies to both `module-ci.yml` and `aks-deploy.yml` and is subject to CODEOWNERS review.

**Plan comment does not appear on the PR**

The `pull-requests: write` permission is required at the workflow level. If the repository belongs to an organisation with restrictive default token permissions, a repository admin may need to enable "Allow GitHub Actions to create and approve pull requests" in repository settings.

**State lock timeout during apply**

Another apply is running or a previous run was forcibly cancelled while holding the state lock. Check the Azure Storage container for a `.tflock` blob. Only delete it after confirming no apply is genuinely in progress.
