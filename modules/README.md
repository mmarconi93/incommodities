# modules/

This directory contains the reusable OpenTofu/Terraform modules that make up the AKS platform product. Each module is independently versioned and designed to be called from a root configuration — not executed directly.

---

## Available modules

| Module | Description |
|---|---|
| [`aks-cluster`](aks-cluster/) | Production-grade AKS cluster with autoscaling, RBAC, workload identity, and observability |

---

## aks-cluster

Provisions a fully-configured Azure Kubernetes Service cluster. Designed to encode the platform team's production standards so that consumers receive a hardened cluster by default with minimal configuration surface.

### What the module creates

| Resource | Notes |
|---|---|
| `azurerm_kubernetes_cluster` | The AKS cluster itself |
| System node pool | Dedicated to kube-system addons; app workloads are excluded |
| App node pools (`azurerm_kubernetes_cluster_node_pool`) | One per entry in `app_node_pools` — created dynamically |
| `azurerm_log_analytics_workspace` | Used by OMS agent and optional Defender |

The module does **not** create networking resources (VNet, subnet, UDRs). These are assumed to be pre-provisioned and passed in via `network_config.subnet_id`.

### Usage

Reference a pinned release tag to avoid unexpected changes:

```hcl
module "aks" {
  source = "git::https://github.com/mmarconi93/incommodities.git//modules/aks-cluster?ref=v1.0.0"

  name                = "aks-engineering-prod-eastus"
  resource_group_name = "rg-engineering-prod-eastus"
  location            = "eastus"

  network_config = {
    subnet_id      = var.aks_subnet_id
    service_cidr   = "10.100.0.0/16"
    dns_service_ip = "10.100.0.10"
  }
}
```

See [`examples/cluster-scaffold`](../examples/cluster-scaffold/) for a complete, annotated root configuration.

---

### Inputs

#### Required

| Name | Type | Description |
|---|---|---|
| `name` | `string` | Cluster name. Lowercase letters, numbers, and hyphens only. |
| `resource_group_name` | `string` | Target resource group (must already exist). |
| `location` | `string` | Azure region (e.g. `eastus`, `westus2`). |
| `network_config` | `object` | Network configuration — see below. |
| `network_config.subnet_id` | `string` | Resource ID of the pre-provisioned AKS subnet. |

#### Optional — Network

| Name | Type | Default | Description |
|---|---|---|---|
| `network_config.plugin` | `string` | `"azure"` | CNI plugin. `azure` (Azure CNI) recommended for corporate routing. |
| `network_config.policy` | `string` | `"calico"` | Network policy engine. |
| `network_config.service_cidr` | `string` | `"10.0.0.0/16"` | CIDR for Kubernetes services. Must be unique per cluster in the subscription. |
| `network_config.dns_service_ip` | `string` | `"10.0.0.10"` | DNS service IP. Must sit within `service_cidr`. |

#### Optional — Cluster

| Name | Type | Default | Description |
|---|---|---|---|
| `kubernetes_version` | `string` | `null` | Pin a specific version. `null` = latest stable, auto-detected at plan time. |
| `sku_tier` | `string` | `"Standard"` | `Free`, `Standard` (99.9% SLA), or `Premium` (LTS support). |
| `automatic_channel_upgrade` | `string` | `"patch"` | Control plane upgrade channel: `patch`, `stable`, `rapid`, `node-image`, or `none`. |
| `node_os_upgrade_channel` | `string` | `"NodeImage"` | Node OS patching channel: `None`, `Unmanaged`, `SecurityPatch`, or `NodeImage`. |

#### Optional — Node Pools

| Name | Type | Default | Description |
|---|---|---|---|
| `system_node_pool.vm_size` | `string` | `"Standard_D4s_v5"` | VM size for system pool nodes. |
| `system_node_pool.min_count` | `number` | `3` | Minimum nodes in system pool. |
| `system_node_pool.max_count` | `number` | `5` | Maximum nodes in system pool. |
| `system_node_pool.zones` | `list(number)` | `[1, 2, 3]` | Availability zones for system pool. |
| `app_node_pools` | `map(object)` | `{}` | Map of application node pools — see below. |

Each entry in `app_node_pools` supports:

| Key | Type | Default | Description |
|---|---|---|---|
| `vm_size` | `string` | `"Standard_D8s_v5"` | VM size. |
| `min_count` | `number` | `2` | Minimum node count. |
| `max_count` | `number` | `10` | Maximum node count. |
| `zones` | `list(number)` | `[1, 2, 3]` | Availability zones. |
| `priority` | `string` | `"Regular"` | `Regular` or `Spot`. Spot pools automatically get eviction policy and spot price configuration. |
| `node_labels` | `map(string)` | `{}` | Labels applied to nodes in this pool. |
| `node_taints` | `list(string)` | `[]` | Taints applied to nodes in this pool. |

#### Optional — Security

| Name | Type | Default | Description |
|---|---|---|---|
| `enable_azure_rbac` | `bool` | `true` | Enable Azure AD RBAC. Disabling this also re-enables local accounts — do not disable in production. |
| `api_server_authorized_ip_ranges` | `list(string)` | `[]` | CIDRs permitted to reach the API server. Empty = unrestricted. |
| `private_cluster_enabled` | `bool` | `false` | Route API traffic through a private endpoint. |
| `private_dns_zone_id` | `string` | `"System"` | Private DNS zone resource ID. `"System"` = Azure-managed. Only used when `private_cluster_enabled = true`. |
| `disk_encryption_set_id` | `string` | `null` | Resource ID of a Disk Encryption Set for CMK encryption. `null` = platform-managed keys. |
| `enable_defender` | `bool` | `false` | Enable Microsoft Defender for Containers. |
| `key_vault_secrets_provider.secret_rotation_enabled` | `bool` | `true` | Enable automatic secret rotation in the KV CSI driver. |
| `key_vault_secrets_provider.secret_rotation_interval` | `string` | `"2m"` | Rotation poll interval. |

#### Optional — Observability

| Name | Type | Default | Description |
|---|---|---|---|
| `log_retention_in_days` | `number` | `90` | Log Analytics workspace retention period. |
| `tags` | `map(string)` | `{}` | Additional tags merged with module-managed defaults (`managed-by`, `module`, `k8s-version`). |

---

### Outputs

| Name | Sensitive | Description |
|---|---|---|
| `cluster_id` | No | Full ARM resource ID of the cluster. |
| `cluster_name` | No | Cluster name. |
| `kube_config` | Yes | Raw kubeconfig. |
| `kube_admin_config` | Yes | Admin kubeconfig — only populated when `enable_azure_rbac = false`. |
| `kubelet_identity` | No | `{client_id, object_id}` of the kubelet managed identity. Assign ACR pull and Key Vault roles to this. |
| `node_resource_group` | No | Auto-generated resource group containing node VMs and disks. |
| `oidc_issuer_url` | No | OIDC issuer URL. Needed to configure workload identity federations for pods. |
| `log_analytics_workspace_id` | No | Log Analytics workspace resource ID. |
| `oms_agent_identity` | No | `{client_id, object_id}` of the OMS agent identity. |
| `key_vault_secrets_provider_identity` | No | `{client_id, object_id}` of the KV CSI driver identity. Assign Key Vault Secrets User role to this. |

---

### Production defaults explained

| Setting | Value | Rationale |
|---|---|---|
| `local_account_disabled` | `true` (when RBAC enabled) | Eliminates standing credential that bypasses RBAC |
| `oidc_issuer_enabled` | `true` | Required for workload identity — pods authenticate to Azure without secrets |
| `workload_identity_enabled` | `true` | Enables pod-level federated identity |
| `os_disk_type` | `Ephemeral` | Faster boot, reduced latency, no extra managed disk cost |
| `only_critical_addons_enabled` | `true` (system pool) | Prevents application pods from crowding out system components |
| `load_balancer_sku` | `"standard"` | Required for zone-redundant deployments and private link |
| `identity.type` | `"SystemAssigned"` | No service principal rotation or credential management needed |
| Maintenance windows | Sun 02:00 (control plane), Mon 02:00 (nodes) | Scheduled off-hours to reduce workload impact |
| `lifecycle.ignore_changes` | `node_count`, `kubernetes_version` | Prevents Terraform from fighting the autoscaler and upgrade channel |

---

### Upgrade guidance

When the platform team publishes a new module version, update the `?ref=` tag in your root configuration:

```hcl
source = "git::https://github.com/mmarconi93/incommodities.git//modules/aks-cluster?ref=v1.1.0"
```

Then run `tofu plan` to review the diff before applying. Changes that trigger node pool recreation (VM size, OS disk configuration, zone changes) will cycle all nodes — ensure workloads have appropriate disruption budgets before proceeding.

---

### Known limitations

- **Service CIDR conflicts**: Each cluster in the same subscription must use a distinct `service_cidr`. Overlapping ranges cause inter-cluster routing failures. Coordinate with the network team when provisioning.
- **Private cluster + DNS**: Private clusters require DNS resolution to reach the API server private endpoint. Ensure the DNS zone is linked to any VNet from which you will run `tofu apply` (including CI runners).
- **Spot node pools**: Spot nodes can be evicted without warning. Do not schedule stateful workloads or anything without a `PodDisruptionBudget` on Spot pools.
