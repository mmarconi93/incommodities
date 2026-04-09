output "cluster_id" {
  description = "AKS cluster resource ID"
  value       = azurerm_kubernetes_cluster.cluster.id
}

output "cluster_name" {
  description = "AKS cluster name"
  value       = azurerm_kubernetes_cluster.cluster.name
}

output "kube_config" {
  description = "Kubeconfig for cluster access"
  value       = azurerm_kubernetes_cluster.cluster.kube_config_raw
  sensitive   = true
}

output "kubelet_identity" {
  description = "Kubelet managed identity"
  value = {
    client_id = azurerm_kubernetes_cluster.cluster.kubelet_identity[0].client_id
    object_id = azurerm_kubernetes_cluster.cluster.kubelet_identity[0].object_id
  }
}

output "node_resource_group" {
  description = "Auto-generated resource group for nodes"
  value       = azurerm_kubernetes_cluster.cluster.node_resource_group
}

output "oidc_issuer_url" {
  description = "OIDC issuer URL for workload identity"
  value       = azurerm_kubernetes_cluster.cluster.oidc_issuer_url
}

output "log_analytics_workspace_id" {
  description = "Resource ID of the Log Analytics workspace"
  value       = azurerm_log_analytics_workspace.aks.id
}

output "oms_agent_identity" {
  description = "OMS agent managed identity — use to grant Log Analytics Contributor if needed"
  value = {
    client_id = azurerm_kubernetes_cluster.cluster.oms_agent[0].oms_agent_identity[0].client_id
    object_id = azurerm_kubernetes_cluster.cluster.oms_agent[0].oms_agent_identity[0].object_id
  }
}

output "kube_admin_config" {
  description = "Admin kubeconfig — only populated when local accounts are enabled (enable_azure_rbac = false)"
  value       = azurerm_kubernetes_cluster.cluster.kube_admin_config_raw
  sensitive   = true
}

output "key_vault_secrets_provider_identity" {
  description = "Managed identity for the Key Vault CSI driver — assign Key Vault access policies or RBAC roles to this"
  value = {
    client_id = azurerm_kubernetes_cluster.cluster.key_vault_secrets_provider[0].secret_identity[0].client_id
    object_id = azurerm_kubernetes_cluster.cluster.key_vault_secrets_provider[0].secret_identity[0].object_id
  }
}