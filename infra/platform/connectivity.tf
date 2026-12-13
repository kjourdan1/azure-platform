resource "azurerm_resource_group" "connectivity" {
  name     = "rg-${local.project}-connectivity-${local.suffix}"
  location = var.location
  tags     = local.tags
}

resource "azurerm_virtual_network" "hub" {
  name                = "vnet-${local.project}-hub-${local.suffix}"
  resource_group_name = azurerm_resource_group.connectivity.name
  location            = azurerm_resource_group.connectivity.location
  address_space       = [var.hub_address_space]
  tags                = local.tags
}
