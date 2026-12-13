locals {
  billing_profile_id = regex("^(.*/billingProfiles/[^/]+)", var.subscription_billing_scope)[0]

  global_budget_notifications = {
    actual_50    = { threshold = 50, type = "Actual" }
    actual_80    = { threshold = 80, type = "Actual" }
    actual_100   = { threshold = 100, type = "Actual" }
    forecast_100 = { threshold = 100, type = "Forecasted" }
  }
}

resource "azapi_resource" "global_budget" {
  type      = "Microsoft.Consumption/budgets@2023-05-01"
  name      = "budget-${local.project}-global"
  parent_id = local.billing_profile_id

  body = {
    properties = {
      category  = "Cost"
      amount    = var.global_budget_amount
      timeGrain = "Monthly"
      timePeriod = {
        startDate = var.budget_start_date
        endDate   = var.budget_end_date
      }
      notifications = {
        for name, n in local.global_budget_notifications : name => {
          enabled       = true
          operator      = "GreaterThanOrEqualTo"
          threshold     = n.threshold
          thresholdType = n.type
          contactEmails = [var.budget_alert_email]
        }
      }
    }
  }
}

resource "azapi_resource" "lab_anomaly_alert" {
  type      = "Microsoft.CostManagement/scheduledActions@2023-11-01"
  name      = "anomaly-${local.project}-management"
  parent_id = data.azurerm_subscription.current.id

  body = {
    kind = "InsightAlert"
    properties = {
      displayName       = "Cost anomaly management"
      status            = "Enabled"
      notificationEmail = var.budget_alert_email
      viewId            = "${data.azurerm_subscription.current.id}/providers/Microsoft.CostManagement/views/ms:DailyAnomalyByResourceGroup"
      notification = {
        to      = [var.budget_alert_email]
        subject = "Cost anomaly management"
      }
      schedule = {
        frequency = "Daily"
        startDate = var.anomaly_alert_start_date
        endDate   = var.budget_end_date
      }
    }
  }
}
