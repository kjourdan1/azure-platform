locals {
  workload_identities = toset([
    "external_secrets",
    "external_dns",
    "ai_chat",
    "ai_cost",
  ])

  workload_roles = {
    external_secrets = {
      identity = "external_secrets"
      role     = "Key Vault Secrets Officer"
      scope    = azurerm_key_vault.aks.id
    }
    external_dns = {
      identity = "external_dns"
      role     = "DNS Zone Contributor"
      scope    = azurerm_dns_zone.lab.id
    }
    ai_cost_billing = {
      identity = "ai_cost"
      role     = "Cost Management Reader"
      scope    = local.alz_root_management_group_id
    }
    ai_cost_inventory = {
      identity = "ai_cost"
      role     = "Reader"
      scope    = local.alz_root_management_group_id
    }
  }

  alz_root_management_group_id = "/providers/Microsoft.Management/managementGroups/alz"
}

resource "azurerm_user_assigned_identity" "workload" {
  for_each = local.workload_identities

  name                = "id-${local.project}-${replace(each.key, "_", "-")}-${local.suffix}"
  resource_group_name = azurerm_resource_group.shared.name
  location            = azurerm_resource_group.shared.location
  tags                = local.tags
}

resource "azurerm_role_assignment" "workload" {
  for_each = local.workload_roles

  scope                = each.value.scope
  role_definition_name = each.value.role
  principal_id         = azurerm_user_assigned_identity.workload[each.value.identity].principal_id
  principal_type       = "ServicePrincipal"
}
