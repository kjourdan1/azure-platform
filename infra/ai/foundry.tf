resource "azurerm_resource_group" "ai" {
  name     = "rg-${local.project}-ai-${local.suffix}"
  location = var.location
  tags     = local.tags
}

data "azurerm_cognitive_account" "foundry" {
  name                = var.foundry.account_name
  resource_group_name = var.foundry.resource_group_name
}
