# Contributing

Thank you for contributing to the AKS platform module. This document covers everything you need to know before opening a pull request.

---

## Table of contents

- [Who can contribute](#who-can-contribute)
- [What needs a PR](#what-needs-a-pr)
- [Branch strategy](#branch-strategy)
- [Development setup](#development-setup)
- [Contribution workflow](#contribution-workflow)
- [Commit message convention](#commit-message-convention)
- [Module change rules](#module-change-rules)
- [Breaking changes](#breaking-changes)
- [Review and merge](#review-and-merge)
- [Release process](#release-process)

---

## Who can contribute

Anyone with repository access may open a pull request. Merging to `main` requires approval from the platform team as defined in [CODEOWNERS](.github/CODEOWNERS). Changes to protected paths (module source, pipeline definitions, security config) require platform team sign-off regardless of who else has approved.

---

## What needs a PR

Everything. No direct commits to `main`. This includes:

- Module changes (`modules/`)
- Pipeline changes (`.github/workflows/`)
- Documentation updates to `README.md`, `CHANGELOG.md`, `SECURITY.md`
- Changes to `.checkov.yaml`, `CODEOWNERS`, or `dependabot.yml`

The only exception is the initial repository bootstrap.

---

## Branch strategy

| Branch | Purpose | Who pushes |
|---|---|---|
| `main` | Stable, releasable state — every commit here could be tagged | Platform team (via PR merge only) |
| `feat/<description>` | New features or additions | Any contributor |
| `fix/<description>` | Bug fixes | Any contributor |
| `chore/<description>` | Non-functional changes (docs, dependencies, config) | Any contributor |

Branch names are lowercase with hyphens. Keep them short and descriptive:

```
feat/add-cni-overlay-support
fix/autoscaler-lifecycle-ignore
chore/update-checkov-action
```

---

## Development setup

### Prerequisites

| Tool | Version | Purpose |
|---|---|---|
| [OpenTofu](https://opentofu.org/docs/intro/install/) | >= 1.6.0 | Terraform-compatible CLI |
| [Checkov](https://www.checkov.io/2.Basics/Installing%20Checkov.html) | Latest | Security scanning |
| [Azure CLI](https://learn.microsoft.com/en-us/cli/azure/install-azure-cli) | Latest | Local authentication |
| [GitHub CLI](https://cli.github.com/) | Latest | Release management |

### Local validation

Run these before pushing — the CI pipeline will catch failures, but faster feedback locally saves round-trips:

```bash
# Format check (run from repo root)
tofu fmt -check -recursive -diff

# Auto-fix formatting
tofu fmt -recursive

# Validate the module
tofu -chdir=modules/aks-cluster init -backend=false
tofu -chdir=modules/aks-cluster validate

# Validate the example config
tofu -chdir=examples/cluster-scaffold init -backend=false
tofu -chdir=examples/cluster-scaffold validate

# Security scan (uses .checkov.yaml for config)
checkov -d modules/aks-cluster --config-file .checkov.yaml
checkov -d examples/cluster-scaffold --config-file .checkov.yaml
```

---

## Contribution workflow

1. **Create a branch** from the latest `main`

   ```bash
   git checkout main && git pull origin main
   git checkout -b feat/your-feature-name
   ```

2. **Make your changes** — keep commits focused; one logical change per commit

3. **Run local validation** (see above) — fix any fmt or validate failures before pushing

4. **Update documentation** if the change affects:
   - Module inputs or outputs → update `modules/README.md` inputs/outputs tables
   - Public interface → update root `README.md` assumptions or design decisions
   - Skipped Checkov checks → update `.checkov.yaml` and the skip table in `.github/workflows/README.md`
   - Version history → add an entry to the `[Unreleased]` section in `CHANGELOG.md`

5. **Push and open a PR** — the PR template will appear automatically; complete the relevant checklists

6. **Wait for CI** — both `module-ci.yml` (if you changed `modules/`) and `aks-deploy.yml` (if you changed `examples/`) must be green before review

7. **Address review feedback** — push additional commits to the same branch; do not force-push after review has started

8. **Squash or merge** — the platform team will choose the merge strategy based on the PR scope

---

## Commit message convention

Use the [Conventional Commits](https://www.conventionalcommits.org/en/v1.0.0/) format:

```
<type>(<scope>): <short description>

[optional body]

[optional footer: e.g. BREAKING CHANGE: ...]
```

| Type | When to use |
|---|---|
| `feat` | New variable, new output, new optional resource |
| `fix` | Bug fix that corrects existing behaviour |
| `chore` | Dependency bumps, formatting, documentation, config |
| `refactor` | Code restructure with no behaviour change |
| `test` | Validation additions (if a test framework is added later) |

Examples:

```
feat(aks-cluster): add disk_encryption_set_id variable for CMK support

fix(aks-cluster): correct lifecycle ignore for kubernetes_version

chore(deps): bump checkov-action from v12 to v13

feat(aks-cluster)!: rename network_config.plugin to network_config.cni_plugin

BREAKING CHANGE: callers must rename the field in their module calls.
```

The `!` suffix and `BREAKING CHANGE:` footer signal a major version bump.

---

## Module change rules

Changes to `modules/aks-cluster/` are changes to the shared product that every downstream team depends on. Apply extra care:

| Rule | Detail |
|---|---|
| All new variables must be optional | Required variable additions are breaking changes — see below |
| All new variables need descriptions and types | No untyped or undescribed inputs |
| Input validation should be added for constrained values | Use `validation {}` blocks for enums and format-constrained strings |
| New resources must be covered by Checkov | If Checkov flags the new resource, either fix it or add a documented skip to `.checkov.yaml` |
| `terraform.tfvars.example` must be updated | If a new variable is relevant to operators, add a commented example |
| Outputs must be marked `sensitive = true` if they contain secrets | Kubeconfigs, tokens, passwords |

---

## Breaking changes

A breaking change is anything that requires a consumer to modify their configuration or that causes Terraform to destroy and recreate an existing resource.

Common breaking changes in Terraform modules:

| Change | Why it breaks |
|---|---|
| Renaming a variable | Callers referencing the old name get an error |
| Removing a variable | Callers passing it get an error |
| Adding a required variable (no default) | Callers that don't pass it get an error |
| Changing a resource `type` | Terraform plans a destroy + recreate |
| Changing a resource `name` or `for_each` key | Terraform plans a destroy + recreate |
| Changing `default_node_pool` attributes | AKS may require the node pool to be recreated |

When your change is breaking:

1. Add `!` to the commit type: `feat(aks-cluster)!: ...`
2. Add a `BREAKING CHANGE:` footer to the commit body describing what callers must do
3. Note it prominently in the PR description using the breaking change checklist in the PR template
4. Add a migration note to the `[Unreleased]` section of `CHANGELOG.md`
5. The platform team will bump the major version when cutting the release

---

## Review and merge

All PRs require:

- At least **one approval** from a CODEOWNERS reviewer
- All CI checks green (`module-ci.yml` and/or `aks-deploy.yml` depending on what changed)
- No unresolved review comments

For changes to protected paths (`modules/`, `.github/`, `.checkov.yaml`, `README.md`), the CODEOWNERS rule enforces platform team approval — this cannot be bypassed.

**Stale review dismissal:** If new commits are pushed after a review approval, the approval is automatically dismissed and re-review is required. This prevents approved-then-quietly-changed PRs.

Do not merge your own PRs. Even platform team members should have another team member review their changes to the module.

---

## Release process

Releases are not triggered by merging. After your changes are on `main` and `module-ci.yml` is green:

1. Update `CHANGELOG.md` — move `[Unreleased]` entries to a dated version section
2. A platform team member runs the **Module Release** workflow manually from GitHub Actions
3. The workflow creates the annotated tag and GitHub Release
4. Consumers can then update their `?ref=` pin

See the [versioning and release process](README.md#module-versioning) section of the root README for full details.
