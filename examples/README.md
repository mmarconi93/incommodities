# examples/

This directory contains ready-to-use root configurations that call the platform modules. Each example is designed to be copied as the starting point for a real cluster deployment — not run directly from this path.

---

## Available examples

| Example | Description |
|---|---|
| [`cluster-scaffold`](cluster-scaffold/) | Standard production cluster — the recommended starting point for any new AKS deployment |

---

## cluster-scaffold

A complete, annotated root configuration for a single AKS cluster. It calls the `aks-cluster` module at a pinned version and exposes all module inputs as variables so that the same configuration file works across environments and teams without code changes.

### File layout

```
cluster-scaffold/
├── main.tf                    # Module call and output declarations
├── variables.tf               # All inputs — no hardcoded values in main.tf
├── backend.tf                 # Azure Storage remote state (OIDC-authenticated)
├── providers.tf               # AzureRM provider with production feature flags
└── terraform.tfvars.example   # Annotated example values — copy to terraform.tfvars
```

### How to use it for a new cluster

#### Step 1 — Copy the scaffold

Name the directory after the cluster for traceability:

```bash
cp -r examples/cluster-scaffold clusters/aks-<team>-<env>-<region>
# example: clusters/aks-engineering-prod-eastus
```

#### Step 2 — Set the remote state key

Open `backend.tf` and change the `key` field to a path unique to this cluster:

```hcl
terraform {
  backend "azurerm" {
    resource_group_name  = "rg-tfstate-prod"
    storage_account_name = "tfstateaksprod"
    container_name       = "tfstate"
    key                  = "aks-engineering-prod-eastus/terraform.tfstate"  # <-- change this
    use_oidc             = true
  }
}
```

The storage account is managed by the platform team. Do not change the resource group, account name, or container name.

#### Step 3 — Create your tfvars file

```bash
cp terraform.tfvars.example terraform.tfvars
```

`terraform.tfvars` is gitignored by default. Do not commit it — it may contain subscription IDs and other environment-specific values. Sensitive inputs (disk encryption set IDs, private DNS zone IDs) should be injected by the CI pipeline from GitHub Environment secrets, not committed to the repo.

Minimum required values:

```hcl
name                = "aks-engineering-prod-eastus"
resource_group_name = "rg-engineering-prod-eastus"
location            = "eastus"
aks_subnet_id       = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-network-prod/providers/Microsoft.Network/virtualNetworks/vnet-prod-eastus/subnets/snet-aks-prod"
environment         = "prod"
team                = "engineering"
cost_center         = "dev-001"
```

`aks_subnet_id` must be the resource ID of a subnet that has already been provisioned by the network team. It is intentionally not created here.

#### Step 4 — Pin the module version

Confirm the `?ref=` tag in `main.tf` points to the correct release:

```hcl
module "aks" {
  source = "git::https://github.com/mmarconi93/incommodities.git//modules/aks-cluster?ref=v1.0.0"
  ...
}
```

Check the [releases page](https://github.com/mmarconi93/incommodities/releases) for available tags. Never use `?ref=main` in production — the main branch is not guaranteed stable.

#### Step 5 — Deploy

**Via CI (recommended):**

Push the new cluster directory to a feature branch and open a pull request. The pipeline lints, scans, and posts a plan diff to the PR. After review and merge to main, the apply runs automatically with a manual approval gate on the `prod` environment.

**Locally (for development or break-glass scenarios):**

```bash
cd clusters/aks-engineering-prod-eastus

# authenticate (OIDC via device flow, or managed identity if on an Azure VM)
az login --use-device-code

tofu init
tofu plan -var-file=terraform.tfvars -out=tfplan
# review the plan, then:
tofu apply tfplan
```

---

### Variables reference

#### Required (no defaults)

| Variable | Type | Description |
|---|---|---|
| `name` | `string` | Cluster name — lowercase, hyphens, numbers only |
| `resource_group_name` | `string` | Existing resource group to deploy into |
| `location` | `string` | Azure region |
| `aks_subnet_id` | `string` | Pre-provisioned subnet resource ID from the network team |
| `environment` | `string` | `dev`, `staging`, or `prod` — used for tagging |
| `team` | `string` | Owning team — used for tagging |
| `cost_center` | `string` | Billing cost center code |

#### Optional (production-safe defaults)

| Variable | Default | Notes |
|---|---|---|
| `kubernetes_version` | `null` (latest) | Pin only when you have a hard compatibility requirement |
| `sku_tier` | `"Standard"` | 99.9% SLA; use `"Premium"` for LTS support |
| `system_node_pool_vm_size` | `"Standard_D4s_v5"` | 4 vCPU / 16 GiB — right-sized for system addons |
| `system_node_pool_min` | `3` | Minimum for zone redundancy |
| `system_node_pool_max` | `5` | |
| `app_node_pools` | `{}` | Add pools per workload type — see `terraform.tfvars.example` |
| `service_cidr` | `"10.0.0.0/16"` | Must be unique per cluster in the subscription |
| `dns_service_ip` | `"10.0.0.10"` | Must sit inside `service_cidr` |
| `api_server_authorized_ip_ranges` | `[]` (unrestricted) | Strongly recommended to restrict in production |
| `private_cluster_enabled` | `false` | Enable for air-gapped / highly regulated environments |
| `enable_defender` | `false` | Recommended `true` for production |
| `disk_encryption_set_id` | `null` (platform-managed) | Set for CMK encryption compliance |
| `log_retention_in_days` | `90` | Adjust to meet your retention policy |
| `automatic_channel_upgrade` | `"patch"` | `patch` keeps the minor version stable, patches CVEs |
| `node_os_upgrade_channel` | `"NodeImage"` | Replaces node OS images — more reliable than in-place |

---

### Outputs

The scaffold exposes these outputs for downstream tooling. Access them with `tofu output` or reference them from other Terraform roots via remote state.

| Output | Description | Typical consumer |
|---|---|---|
| `cluster_id` | Full ARM resource ID | Azure Policy, monitoring rules |
| `cluster_name` | Short cluster name | ArgoCD cluster registration |
| `oidc_issuer_url` | OIDC issuer URL | Workload identity federations (External Secrets Operator, Cert Manager, etc.) |
| `kubelet_identity` | `{client_id, object_id}` | ACR pull role assignment; Key Vault access |
| `key_vault_secrets_provider_identity` | `{client_id, object_id}` | Key Vault Secrets User RBAC assignment |
| `node_resource_group` | Node VM resource group name | Custom policy assignments, Defender configuration |

---

### Post-deploy steps

After the cluster is provisioned, complete these steps before handing the cluster to application teams:

1. **Assign ACR pull role** to `kubelet_identity.object_id` on your container registry
2. **Assign Key Vault Secrets User** to `key_vault_secrets_provider_identity.object_id` on each Key Vault the cluster needs to read
3. **Register the cluster in ArgoCD** using `cluster_name` and the kubeconfig (retrieve with `tofu output -raw kube_config`)
4. **Configure workload identity** for each workload by creating an Entra ID federated credential referencing `oidc_issuer_url`
5. **Verify Defender alerts** are routing to the correct Log Analytics workspace if `enable_defender = true`

---

### Multi-cluster pattern

To manage several clusters (e.g. engineering-prod, engineering-staging, analytics-prod), use one directory per cluster, each with its own `backend.tf` key and `terraform.tfvars`:

```
clusters/
├── aks-engineering-prod-eastus/
│   ├── main.tf            # identical across clusters
│   ├── variables.tf       # identical across clusters
│   ├── backend.tf         # unique key per cluster
│   ├── providers.tf       # identical across clusters
│   └── terraform.tfvars   # unique values per cluster (gitignored)
├── aks-engineering-staging-eastus/
│   └── ...
└── aks-analytics-prod-westus2/
    └── ...
```

All `main.tf` and `variables.tf` files can be symlinks to a shared copy if desired, but keeping separate copies makes per-cluster divergence explicit and intentional.

---

### Common errors

**`Error: No valid credential sources found`**

You are not authenticated to Azure. Run `az login` locally, or verify that the GitHub Environment variables (`ARM_TENANT_ID`, `ARM_SUBSCRIPTION_ID`, `ARM_CLIENT_ID`) are set and that the federated credential on the App Registration is correctly scoped to the `prod` or `pr-preview` environment.

**`Error: Service CIDR overlaps with existing cluster`**

Each cluster in the same VNet or subscription must use a unique `service_cidr`. Change the range and coordinate with the network team.

**`Error: backend configuration changed`**

You changed the `backend.tf` after the state was already initialized. Run `tofu init -reconfigure` to migrate to the new backend configuration.

**`Error: creating/updating Kubernetes Cluster: ... quota exceeded`**

The subscription does not have enough vCPU quota for the requested VM size. File a quota increase request in the Azure portal or reduce `max_count` temporarily.
