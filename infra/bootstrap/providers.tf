provider "azurerm" {
  features {}

  storage_use_azuread = true

  resource_providers_to_register = [
    "Microsoft.Storage",
    "Microsoft.ManagedIdentity",
    "Microsoft.Consumption",
  ]
}

provider "azapi" {}

provider "github" {
  owner = var.manage_github ? var.github_owner : null
}
