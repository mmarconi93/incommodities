# incommodities — AKS Platform Module

Internal infrastructure library for provisioning production-grade Azure Kubernetes Service clusters on behalf of InCommodities engineering teams.

---

## What this is

This repository provides two things:

1. **A reusable Terraform/OpenTofu module** (`modules/aks-cluster/`) — the standard, opinionated AKS cluster definition that encodes platform team defaults for networking, security, scalability, and reliability. Teams consume it by reference at a pinned version tag.

2. **A reference deployment** (`examples/cluster-scaffold/`) — a complete root configuration that calls the module. Copy it to provision a new cluster; all values are driven by a `.tfvars` file, nothing is hardcoded.

---

## Repository layout

```
incommodities/
├── LICENSE
├── CHANGELOG.md
├── CONTRIBUTING.md
├── CODE_OF_CONDUCT.md
├── SECURITY.md
├── .gitignore
├── .checkov.yaml
├── modules/
│   ├── README.md                     ← module inputs, outputs, and design reference
│   └── aks-cluster/
├── examples/
│   ├── README.md                     ← deployment walkthrough and post-deploy steps
│   └── cluster-scaffold/
└── .github/
    ├── CODEOWNERS
    ├── GOVERNANCE.md                 ← branch protection, environment rules, setup checklist
    ├── dependabot.yml
    ├── pull_request_template.md
    └── workflows/
        ├── module-ci.yml
        ├── module-release.yml
        ├── aks-deploy.yml
        └── README.md                 ← pipeline details and OIDC setup guide
```

---

## Architecture

```
  Pre-provisioned by network team (not managed here)
  VNet ── AKS Subnet ── Route Tables / UDRs
                │
                │ subnet_id (input variable)
                ▼
  modules/aks-cluster
  ├── System node pool     (dedicated, zones 1-2-3)
  ├── App node pools       (autoscaling, Spot support, per-workload)
  └── Log Analytics        (OMS + optional Defender)

  Network:   Azure CNI + Calico     Identity: SystemAssigned MI
  RBAC:      Azure AD integrated    Secrets:  Key Vault CSI driver
  Upgrades:  patch channel          OS patch: NodeImage channel
                │
                │ called at pinned ?ref=vX.Y.Z
                ▼
  examples/cluster-scaffold
  └── one directory per deployed cluster, all values from .tfvars
```

---

## Quickstart

For a full step-by-step deployment guide see [examples/README.md](examples/README.md).

The short version:

```bash
# 1. Copy the scaffold
cp -r examples/cluster-scaffold clusters/aks-<team>-<env>-<region>

# 2. Set a unique state key in backend.tf
   key = "aks-payments-prod-eastus/terraform.tfstate"

# 3. Create your tfvars
cp terraform.tfvars.example terraform.tfvars   # fill in, never commit

# 4. Open a PR — CI lints, scans, and plans automatically
   After merge, apply runs with a manual approval gate
```

---

## Pipelines

| Workflow | Trigger | Purpose |
|---|---|---|
| `module-ci.yml` | Changes to `modules/**` | Lint, validate, Checkov scan of module source |
| `module-release.yml` | Manual | Create an annotated tag and GitHub Release |
| `aks-deploy.yml` | Changes to `examples/cluster-scaffold/**` | Lint, scan, plan, and apply the cluster |

All pipelines authenticate to Azure via OIDC — no stored credentials anywhere. See [.github/workflows/README.md](.github/workflows/README.md) for setup details.

---

## Module versioning

| Tag | Type | Notes |
|---|---|---|
| `v1.0.0` | Initial release | Baseline production configuration |

| Bump | When |
|---|---|
| **MAJOR** | Breaking change — variable rename/removal, resource recreation |
| **MINOR** | Backwards-compatible addition — new optional variable or output |
| **PATCH** | Backwards-compatible fix — docs, defaults, no infrastructure change |

Releases are cut manually via the **Module Release** workflow. See [CONTRIBUTING.md](CONTRIBUTING.md) for the full release process.

Consumers upgrade by bumping `?ref=` in their `main.tf` and running `tofu init -upgrade`. Never use `?ref=main` in a deployed cluster config.

---

## Key decisions and assumptions

| Decision | Rationale |
|---|---|
| Azure CNI over kubenet | Pod IPs routable in the VNet — required for corporate routing, UDRs, and firewall integration |
| Dedicated system node pool | `only_critical_addons_enabled = true` isolates kube-system from application pressure |
| Ephemeral OS disks | No managed disk cost per node, faster node recycling during upgrades |
| `lifecycle { ignore_changes }` on `node_count` and `kubernetes_version` | Prevents Terraform fighting the cluster autoscaler and upgrade channel at runtime |
| OIDC everywhere | No service principals, no stored secrets — in the cluster identity, the pipeline auth, and the state backend |

| Assumption | Detail |
|---|---|
| Network is pre-provisioned | VNet, AKS subnet, and UDRs exist before apply. `subnet_id` is an input, not created here. |
| Resource group exists | Module deploys into it but does not create it. |
| State backend exists | Storage account and container are platform-managed. |
| Service CIDRs are coordinated | Each cluster needs a unique `service_cidr` — the module does not detect conflicts. |
| Post-deploy RBAC is caller responsibility | Kubelet and CSI driver identities are exposed as outputs; role assignments are not made by this module. |

---

## Contributing and governance

- [CONTRIBUTING.md](CONTRIBUTING.md) — branch strategy, commit conventions, module change rules, breaking change process
- [.github/GOVERNANCE.md](.github/GOVERNANCE.md) — branch protection rules, environment protection, required status checks, security settings
- [SECURITY.md](SECURITY.md) — vulnerability reporting and security design principles
- [CHANGELOG.md](CHANGELOG.md) — version history

---

## Maintainers

Platform Engineering team. Raise questions via `#platform-infra` or open a GitHub issue.
