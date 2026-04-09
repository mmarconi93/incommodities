# Fetch latest stable K8s version if not specified
data "azurerm_kubernetes_service_versions" "current" {
  location        = var.location
  include_preview = false
}

locals {
  kubernetes_version = coalesce(
    var.kubernetes_version,
    data.azurerm_kubernetes_service_versions.current.latest_version
  )

  default_tags = {
    "managed-by"  = "terraform"
    "module"      = "aks-cluster"
    "k8s-version" = local.kubernetes_version
  }

  tags = merge(local.default_tags, var.tags)
}

resource "azurerm_kubernetes_cluster" "cluster" {
  name                      = var.name
  location                  = var.location
  resource_group_name       = var.resource_group_name
  dns_prefix                = var.name
  kubernetes_version        = local.kubernetes_version
  sku_tier                  = var.sku_tier
  automatic_upgrade_channel = var.automatic_channel_upgrade
  node_os_upgrade_channel   = var.node_os_upgrade_channel
  disk_encryption_set_id    = var.disk_encryption_set_id
  oidc_issuer_enabled       = true
  workload_identity_enabled = true
  local_account_disabled    = var.enable_azure_rbac

  # Private cluster — routes API traffic through private endpoint
  private_cluster_enabled             = var.private_cluster_enabled
  private_dns_zone_id                 = var.private_cluster_enabled ? var.private_dns_zone_id : null
  private_cluster_public_fqdn_enabled = false

  # System node pool — only critical addons, dedicated from app workloads
  default_node_pool {
    name                         = "system"
    vm_size                      = var.system_node_pool.vm_size
    min_count                    = var.system_node_pool.min_count
    max_count                    = var.system_node_pool.max_count
    auto_scaling_enabled         = true
    zones                        = var.system_node_pool.zones
    only_critical_addons_enabled = true
    temporary_name_for_rotation  = "systemtemp"
    os_disk_type                 = "Ephemeral"
    os_disk_size_gb              = 128
    vnet_subnet_id               = var.network_config.subnet_id

    node_labels = {
      "nodepool-type" = "system"
    }
  }

  # Network configuration
  network_profile {
    network_plugin    = var.network_config.plugin
    network_policy    = var.network_config.policy
    load_balancer_sku = "standard"
    service_cidr      = var.network_config.service_cidr
    dns_service_ip    = var.network_config.dns_service_ip
  }

  # Managed identity — no service principals
  identity {
    type = "SystemAssigned"
  }

  # Azure AD RBAC
  dynamic "azure_active_directory_role_based_access_control" {
    for_each = var.enable_azure_rbac ? [1] : []
    content {
      azure_rbac_enabled = true
      managed            = true
    }
  }

  # Key Vault CSI secrets driver — enables workload identity + ESO/native secret mounts
  key_vault_secrets_provider {
    secret_rotation_enabled  = var.key_vault_secrets_provider.secret_rotation_enabled
    secret_rotation_interval = var.key_vault_secrets_provider.secret_rotation_interval
  }

  # Microsoft Defender for Containers
  dynamic "microsoft_defender" {
    for_each = var.enable_defender ? [1] : []
    content {
      log_analytics_workspace_id = azurerm_log_analytics_workspace.aks.id
    }
  }

  # OMS monitoring agent
  oms_agent {
    log_analytics_workspace_id = azurerm_log_analytics_workspace.aks.id
  }

  # API server access restriction
  dynamic "api_server_access_profile" {
    for_each = length(var.api_server_authorized_ip_ranges) > 0 ? [1] : []
    content {
      authorized_ip_ranges = var.api_server_authorized_ip_ranges
    }
  }

  # Maintenance window for control plane auto-upgrades
  maintenance_window_auto_upgrade {
    frequency   = "Weekly"
    interval    = 1
    day_of_week = "Sunday"
    start_time  = "02:00"
    duration    = 4
    utc_offset  = "+00:00"
  }

  # Separate maintenance window for node OS patching
  maintenance_window_node_os {
    frequency   = "Weekly"
    interval    = 1
    day_of_week = "Monday"
    start_time  = "02:00"
    duration    = 4
    utc_offset  = "+00:00"
  }

  tags = local.tags

  lifecycle {
    ignore_changes = [
      default_node_pool[0].node_count, # Managed by cluster autoscaler
      kubernetes_version,              # Managed by auto-upgrade channel
    ]
  }
}

# Application node pools
resource "azurerm_kubernetes_cluster_node_pool" "apps" {
  for_each = var.app_node_pools

  name                  = each.key
  kubernetes_cluster_id = azurerm_kubernetes_cluster.cluster.id
  vm_size               = each.value.vm_size
  min_count             = each.value.min_count
  max_count             = each.value.max_count
  auto_scaling_enabled  = true
  zones                 = each.value.zones
  os_disk_type          = "Ephemeral"
  os_disk_size_gb       = 128
  vnet_subnet_id        = var.network_config.subnet_id
  priority              = each.value.priority
  node_labels           = each.value.node_labels
  node_taints           = each.value.node_taints

  eviction_policy = each.value.priority == "Spot" ? "Delete" : null
  spot_max_price  = each.value.priority == "Spot" ? -1 : null

  tags = local.tags

  lifecycle {
    ignore_changes = [node_count]
  }
}

# Log Analytics workspace for OMS agent and optional Defender
resource "azurerm_log_analytics_workspace" "aks" {
  name                = "${var.name}-logs"
  location            = var.location
  resource_group_name = var.resource_group_name
  sku                 = "PerGB2018"
  retention_in_days   = var.log_retention_in_days

  tags = local.tags
}