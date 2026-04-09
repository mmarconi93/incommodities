variable "name" {
  description = "Name of the AKS cluster"
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9-]+$", var.name))
    error_message = "Cluster name must contain only lowercase letters, numbers, and hyphens."
  }
}

variable "resource_group_name" {
  description = "Name of the resource group"
  type        = string
}

variable "location" {
  description = "Azure region"
  type        = string
}

variable "kubernetes_version" {
  description = "Kubernetes version"
  type        = string
  default     = null  # Uses latest if not specified
}

variable "sku_tier" {
  description = "AKS SKU tier: Free, Standard, or Premium"
  type        = string
  default     = "Standard"

  validation {
    condition     = contains(["Free", "Standard", "Premium"], var.sku_tier)
    error_message = "SKU tier must be Free, Standard, or Premium."
  }
}

variable "system_node_pool" {
  description = "System node pool configuration"
  type = object({
    vm_size   = optional(string, "Standard_D4s_v5")
    min_count = optional(number, 3)
    max_count = optional(number, 5)
    zones     = optional(list(number), [1, 2, 3])
  })
  default = {}
}

variable "app_node_pools" {
  description = "Map of application node pools"
  type = map(object({
    vm_size    = optional(string, "Standard_D8s_v5")
    min_count  = optional(number, 2)
    max_count  = optional(number, 10)
    zones      = optional(list(number), [1, 2, 3])
    node_labels = optional(map(string), {})
    node_taints = optional(list(string), [])
    priority   = optional(string, "Regular")
  }))
  default = {}
}

variable "network_config" {
  description = "Network configuration"
  type = object({
    plugin         = optional(string, "azure")
    policy         = optional(string, "calico")
    subnet_id      = string
    service_cidr   = optional(string, "10.0.0.0/16")
    dns_service_ip = optional(string, "10.0.0.10")
  })
}

variable "enable_azure_rbac" {
  description = "Enable Azure AD RBAC integration"
  type        = bool
  default     = true
}

variable "automatic_channel_upgrade" {
  description = "Kubernetes upgrade channel: patch, stable, rapid, node-image, or none"
  type        = string
  default     = "patch"

  validation {
    condition     = contains(["none", "patch", "rapid", "stable", "node-image"], var.automatic_channel_upgrade)
    error_message = "Must be one of: none, patch, rapid, stable, node-image."
  }
}

variable "disk_encryption_set_id" {
  description = "Resource ID of a disk encryption set for customer-managed key (CMK) encryption of cluster disks. Leave null to use Azure platform-managed keys."
  type        = string
  default     = null
}

variable "api_server_authorized_ip_ranges" {
  description = "List of CIDR ranges authorized to reach the API server. Empty list disables restriction."
  type        = list(string)
  default     = []
}

variable "log_retention_in_days" {
  description = "Log Analytics workspace retention in days"
  type        = number
  default     = 90
}

variable "tags" {
  description = "Tags to apply to all resources"
  type        = map(string)
  default     = {}
}

variable "private_cluster_enabled" {
  description = "Deploy the API server behind a private endpoint. Requires a private DNS zone or 'System' for Azure-managed."
  type        = bool
  default     = false
}

variable "private_dns_zone_id" {
  description = "Resource ID of the private DNS zone for the API server. Use 'System' for Azure-managed, 'None' to BYO DNS. Required when private_cluster_enabled = true."
  type        = string
  default     = "System"
}

variable "node_os_upgrade_channel" {
  description = "Node OS upgrade channel. Controls OS patching independent of Kubernetes upgrades. NodeImage is recommended for production."
  type        = string
  default     = "NodeImage"

  validation {
    condition     = contains(["None", "Unmanaged", "SecurityPatch", "NodeImage"], var.node_os_upgrade_channel)
    error_message = "Must be one of: None, Unmanaged, SecurityPatch, NodeImage."
  }
}

variable "key_vault_secrets_provider" {
  description = "Key Vault CSI driver configuration"
  type = object({
    secret_rotation_enabled  = optional(bool, true)
    secret_rotation_interval = optional(string, "2m")
  })
  default = {}
}

variable "enable_defender" {
  description = "Enable Microsoft Defender for Containers. Uses the cluster's Log Analytics workspace."
  type        = bool
  default     = false
}