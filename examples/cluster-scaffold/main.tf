# ---------------------------------------------------------------------------
# Cluster root configuration.
# This file does not change between clusters — all values come from .tfvars
# To upgrade the module version, bump the ?ref= tag after platform team
# cuts a new release.
# ---------------------------------------------------------------------------

module "aks" {
  source = "git::https://github.com/mmarconi93/incommodities.git//modules/aks-cluster?ref=v1.0.0"

  # --- Required ---------------------------------------------------------------
  name                = var.name
  resource_group_name = var.resource_group_name
  location            = var.location

  # --- Networking -------------------------------------------------------------
  network_config = {
    subnet_id      = var.aks_subnet_id
    service_cidr   = var.service_cidr
    dns_service_ip = var.dns_service_ip
  }

  # --- Node pools -------------------------------------------------------------
  system_node_pool = {
    vm_size   = var.system_node_pool_vm_size
    min_count = var.system_node_pool_min
    max_count = var.system_node_pool_max
  }

  app_node_pools = var.app_node_pools

  # --- Security ---------------------------------------------------------------
  enable_azure_rbac               = true  # never disable in prod
  api_server_authorized_ip_ranges = var.api_server_authorized_ip_ranges
  private_cluster_enabled         = var.private_cluster_enabled
  private_dns_zone_id             = var.private_dns_zone_id
  disk_encryption_set_id          = var.disk_encryption_set_id
  enable_defender                 = var.enable_defender

  # --- Reliability ------------------------------------------------------------
  sku_tier                  = var.sku_tier
  kubernetes_version        = var.kubernetes_version
  automatic_channel_upgrade = var.automatic_channel_upgrade
  node_os_upgrade_channel   = var.node_os_upgrade_channel

  # --- Observability ----------------------------------------------------------
  log_retention_in_days = var.log_retention_in_days

  # --- Tags -------------------------------------------------------------------
  tags = {
    environment = var.environment
    team        = var.team
    cost-center = var.cost_center
  }
}

# ---------------------------------------------------------------------------
# Outputs — expose what downstream tooling needs (ArgoCD, ESO, pipelines)
# ---------------------------------------------------------------------------

output "cluster_id" {
  description = "AKS cluster resource ID"
  value       = module.aks.cluster_id
}

output "cluster_name" {
  description = "AKS cluster name"
  value       = module.aks.cluster_name
}

output "oidc_issuer_url" {
  description = "OIDC issuer URL — needed to configure workload identity federations"
  value       = module.aks.oidc_issuer_url
}

output "kubelet_identity" {
  description = "Kubelet managed identity — assign ACR pull and Key Vault roles here"
  value       = module.aks.kubelet_identity
}

output "key_vault_secrets_provider_identity" {
  description = "KV CSI driver identity — assign Key Vault Secrets User role here"
  value       = module.aks.key_vault_secrets_provider_identity
}

output "node_resource_group" {
  description = "Auto-generated resource group containing node VMs and disks"
  value       = module.aks.node_resource_group
}