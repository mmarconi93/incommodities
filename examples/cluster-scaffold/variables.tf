# ---------------------------------------------------------------------------
# Required — must be set in terraform.tfvars, no defaults
# ---------------------------------------------------------------------------

variable "name" {
  description = "AKS cluster name (lowercase, hyphens, numbers only)"
  type        = string
}

variable "resource_group_name" {
  description = "Name of the existing resource group to deploy into"
  type        = string
}

variable "location" {
  description = "Azure region (e.g. eastus, westus2, centralus)"
  type        = string
}

variable "aks_subnet_id" {
  description = "Resource ID of the pre-provisioned AKS subnet — from network team or pipeline output"
  type        = string
}

variable "environment" {
  description = "Environment label for tags (dev, staging, prod)"
  type        = string
}

variable "team" {
  description = "Owning team label for tags"
  type        = string
}

variable "cost_center" {
  description = "Cost center code for billing attribution"
  type        = string
}

# ---------------------------------------------------------------------------
# Optional — safe to omit, module defaults are production-grade
# ---------------------------------------------------------------------------

variable "kubernetes_version" {
  description = "Pin a specific Kubernetes version. Null = latest stable."
  type        = string
  default     = null
}

variable "sku_tier" {
  description = "AKS SKU tier. Standard = 99.9% SLA. Premium adds LTS."
  type        = string
  default     = "Standard"
}

variable "system_node_pool_vm_size" {
  description = "VM size for the system node pool"
  type        = string
  default     = "Standard_D4s_v5"
}

variable "system_node_pool_min" {
  description = "Minimum node count for the system pool"
  type        = number
  default     = 3
}

variable "system_node_pool_max" {
  description = "Maximum node count for the system pool"
  type        = number
  default     = 5
}

variable "app_node_pools" {
  description = "Map of application node pools"
  type = map(object({
    vm_size     = optional(string, "Standard_D8s_v5")
    min_count   = optional(number, 2)
    max_count   = optional(number, 10)
    zones       = optional(list(number), [1, 2, 3])
    node_labels = optional(map(string), {})
    node_taints = optional(list(string), [])
    priority    = optional(string, "Regular")
  }))
  default = {}
}

variable "service_cidr" {
  description = "CIDR for Kubernetes services. Must not overlap with VNet or other clusters in the same subscription."
  type        = string
  default     = "10.0.0.0/16"
}

variable "dns_service_ip" {
  description = "DNS service IP. Must sit within service_cidr."
  type        = string
  default     = "10.0.0.10"
}

variable "api_server_authorized_ip_ranges" {
  description = "CIDRs allowed to reach the API server. Empty = unrestricted."
  type        = list(string)
  default     = []
}

variable "private_cluster_enabled" {
  description = "Route API traffic through a private endpoint"
  type        = bool
  default     = false
}

variable "private_dns_zone_id" {
  description = "Private DNS zone resource ID. Only relevant when private_cluster_enabled = true."
  type        = string
  default     = "System"
}

variable "enable_defender" {
  description = "Enable Microsoft Defender for Containers"
  type        = bool
  default     = false
}

variable "disk_encryption_set_id" {
  description = "Resource ID of a disk encryption set for CMK encryption. Null = platform-managed keys."
  type        = string
  default     = null
}

variable "log_retention_in_days" {
  description = "Log Analytics workspace retention in days"
  type        = number
  default     = 90
}

variable "automatic_channel_upgrade" {
  description = "Control plane upgrade channel: patch, stable, rapid, node-image, or none"
  type        = string
  default     = "patch"
}

variable "node_os_upgrade_channel" {
  description = "Node OS patch channel: None, Unmanaged, SecurityPatch, or NodeImage"
  type        = string
  default     = "NodeImage"
}