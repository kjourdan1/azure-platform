locals {
  subscriptions = {
    lz_sylo = {
      alias_name       = "azpl-lz-sylo"
      management_group = "online"
      budget_amount    = 100
    }
  }

  subscription_tags = {
    owner         = "kjourdan1"
    "cost-center" = "azure-platform"
    project       = "azpl"
    "managed-by"  = "terraform"
  }

  resource_providers = {
    "Microsoft.ApiManagement"           = []
    "Microsoft.App"                     = []
    "Microsoft.CognitiveServices"       = []
    "Microsoft.Communication"           = []
    "Microsoft.Consumption"             = []
    "Microsoft.ContainerRegistry"       = []
    "Microsoft.ContainerService"        = []
    "Microsoft.DBforPostgreSQL"         = []
    "Microsoft.Insights"                = []
    "Microsoft.KeyVault"                = []
    "Microsoft.KubernetesConfiguration" = []
    "Microsoft.ManagedIdentity"         = []
    "Microsoft.Network"                 = []
    "Microsoft.OperationalInsights"     = []
    "Microsoft.Storage"                 = []
    "Microsoft.Web"                     = []
  }

  budget_notifications = {
    actual-20    = { threshold = 20, type = "Actual" }
    actual-50    = { threshold = 50, type = "Actual" }
    actual-100   = { threshold = 100, type = "Actual" }
    forecast-100 = { threshold = 100, type = "Forecasted" }
  }
}

removed {
  from = azapi_resource.subscription_alias

  lifecycle {
    destroy = false
  }
}

data "azapi_resource_list" "subscriptions" {
  type      = "Microsoft.Resources/subscriptions@2022-12-01"
  parent_id = "/"

  response_export_values = {
    enabled = "value[?state == 'Enabled'].{name: displayName, id: subscriptionId}"
  }
}

locals {
  existing_subscription_ids = { for sub in data.azapi_resource_list.subscriptions.output.enabled : sub.name => sub.id }

  subscription_ids = { for key, sub in local.subscriptions : key => local.existing_subscription_ids[sub.alias_name] }
}

removed {
  from = module.subscriptions

  lifecycle {
    destroy = false
  }
}

module "vended_subscriptions" {
  source   = "git::https://github.com/Azure/terraform-azure-avm-ptn-alz-sub-vending.git?ref=28577b03cf4ad2cd5faa2e9ee7991f07c7c2dab0"
  for_each = local.subscriptions

  location         = var.location
  enable_telemetry = false

  subscription_alias_enabled   = false
  subscription_id              = local.subscription_ids[each.key]
  subscription_display_name    = each.value.alias_name
  subscription_update_existing = true
  subscription_tags            = local.subscription_tags

  subscription_management_group_association_enabled = true
  subscription_management_group_id                  = each.value.management_group

  subscription_register_resource_providers_enabled      = true
  subscription_register_resource_providers_and_features = local.resource_providers

  budget_enabled = true
  budgets = {
    monthly = {
      name              = "budget-azpl-${replace(each.key, "_", "-")}-prd"
      amount            = try(each.value.budget_amount, var.budget_amount)
      time_grain        = "Monthly"
      time_period_start = var.budget_start_date
      time_period_end   = var.budget_end_date
      notifications = {
        for name, n in local.budget_notifications : name => {
          enabled        = true
          operator       = "GreaterThanOrEqualTo"
          threshold      = n.threshold
          threshold_type = n.type
          contact_emails = [var.budget_alert_email]
        }
      }
    }
  }
}
