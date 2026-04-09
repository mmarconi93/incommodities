# Changelog

All notable changes to this module are documented here.

Format follows [Keep a Changelog](https://keepachangelog.com/en/1.0.0/).
This project uses [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

Versioning rules for this module:
- **MAJOR** (`v2.0.0`) — breaking changes: variable renames or removals, resource type changes, anything that requires a destroy/recreate of existing clusters
- **MINOR** (`v1.1.0`) — backwards-compatible additions: new optional variables, new outputs, new optional resources
- **PATCH** (`v1.0.1`) — backwards-compatible fixes: documentation corrections, tag fixes, default value adjustments that do not affect existing clusters

---

## [Unreleased]

---

## [1.0.0] — 2026-04-09

### Added

**Module: `aks-cluster`**

- AKS cluster resource with the following production defaults:
  - Azure CNI networking with Calico network policy
  - SystemAssigned managed identity (no service principals)
  - Azure AD RBAC integration with local accounts disabled
  - OIDC issuer and workload identity enabled
  - Key Vault CSI secrets driver with secret rotation
  - Ephemeral OS disks on all node pools
  - Multi-zone node distribution (zones 1, 2, 3)
  - Cluster autoscaler on system and application node pools
  - Automatic patch upgrade channel for the control plane
  - NodeImage OS upgrade channel for node OS patching
  - Dual maintenance windows (control plane: Sunday 02:00, nodes: Monday 02:00)
  - Standard SKU tier (99.9% SLA) as default
- Dynamic application node pool creation via `app_node_pools` map variable
- Spot instance support on application node pools with configurable eviction policy
- Log Analytics workspace provisioned alongside the cluster (OMS agent enabled)
- Optional Microsoft Defender for Containers integration
- Optional private cluster mode with configurable DNS zone
- Optional customer-managed key (CMK) disk encryption via `disk_encryption_set_id`
- Optional API server IP allowlist via `api_server_authorized_ip_ranges`
- Input validation on `name` (regex), `sku_tier` (enum), `automatic_channel_upgrade` (enum), `node_os_upgrade_channel` (enum)
- Auto-detection of latest stable Kubernetes version when `kubernetes_version` is null
- Lifecycle rules to prevent Terraform drift fighting the cluster autoscaler and upgrade channel

**Outputs**

- `cluster_id`, `cluster_name`, `kube_config` (sensitive), `kube_admin_config` (sensitive)
- `kubelet_identity` — for ACR pull and Key Vault role assignments
- `oidc_issuer_url` — for workload identity federated credential setup
- `key_vault_secrets_provider_identity` — for Key Vault Secrets User role assignment
- `node_resource_group`, `log_analytics_workspace_id`, `oms_agent_identity`

**Example: `cluster-scaffold`**

- Complete root configuration calling the module at `?ref=v1.0.0`
- Azure Storage remote backend with OIDC authentication (`use_oidc = true`)
- AzureRM provider with resource group deletion protection and Key Vault soft-delete settings
- Annotated `terraform.tfvars.example` covering all variables with production guidance

**CI/CD Pipeline**

- GitHub Actions workflow: lint → security scan → plan → apply (with manual approval gate)
- OIDC authentication to Azure — no stored credentials
- Checkov security scanning with SARIF upload to GitHub Security tab
- OpenTofu plan posted as PR comment for reviewer visibility
- Plan artifact saved and applied exactly — no re-plan at apply time
- Concurrency control — one run per ref, apply never cancelled mid-execution

**Repository**

- `.gitignore` excluding `.terraform/`, `terraform.tfvars`, `*.auto.tfvars`, plan files, and secrets
- `.editorconfig` enforcing 2-space HCL indent, LF line endings, UTF-8
- `.checkov.yaml` centralising Checkov framework, skip list, and rationale
- `CODEOWNERS` enforcing platform team review on module, pipeline, and security config paths
- Pull request template with breaking-change and security checklists
- `SECURITY.md` with vulnerability reporting process and severity guidelines
- `CHANGELOG.md` (this file)
- Dependabot configuration for weekly GitHub Actions version updates
- Drift detection workflow for daily plan-against-live-state monitoring

---

[Unreleased]: https://github.com/mmarconi93/incommodities/compare/v1.0.0...HEAD
[1.0.0]: https://github.com/mmarconi93/incommodities/releases/tag/v1.0.0
