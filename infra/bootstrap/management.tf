locals {
  management_subscription_name = "azpl-management"
}

resource "azapi_resource_action" "management_group_association" {
  method      = "PUT"
  resource_id = "/providers/Microsoft.Management/managementGroups/management/subscriptions/${data.azurerm_subscription.current.subscription_id}"
  type        = "Microsoft.Management/managementGroups/subscriptions@2021-04-01"
}

resource "azapi_resource_action" "rename" {
  action      = "providers/Microsoft.Subscription/rename"
  method      = "POST"
  resource_id = data.azurerm_subscription.current.id
  type        = "Microsoft.Resources/subscriptions@2021-10-01"
  body = {
    subscriptionName = local.management_subscription_name
  }
}

resource "azapi_update_resource" "defender_cspm" {
  type        = "Microsoft.Security/pricings@2024-01-01"
  resource_id = "${data.azurerm_subscription.current.id}/providers/Microsoft.Security/pricings/CloudPosture"
  body = {
    properties = {
      pricingTier = "Free"
    }
  }
}
