resource "azurerm_dns_zone" "lab" {
  name                = var.dns_zone_name
  resource_group_name = azurerm_resource_group.shared.name
  tags                = local.tags

  lifecycle {
    prevent_destroy = true
  }
}
