# -----------------------------------------------------------------------------------
# Remote state backend.
# Edit: storage_account_name and key only.
# The storage account must exist before terraform/tofu init — provision it separately
# or ask the platform team for the account name for your subscription.
# ------------------------------------------------------------------------------------

terraform {
  backend "azurerm" {
    resource_group_name  = "rg-tfstate-prod"       # platform-managed, don't change
    storage_account_name = "tfstateaksprod"        # platform-managed, don't change
    container_name       = "tfstate"               # platform-managed, don't change
    key                  = "CHANGE-ME/terraform.tfstate"  # e.g. aks-prod-eastus/terraform.tfstate
    use_oidc             = true
  }
}