resource "azurerm_monitor_diagnostic_setting" "foundry" {
  name                       = "to-platform-law"
  target_resource_id         = data.azurerm_cognitive_account.foundry.id
  log_analytics_workspace_id = data.terraform_remote_state.platform.outputs.log_analytics_workspace_id

  enabled_log {
    category_group = "allLogs"
  }

  enabled_metric {
    category = "AllMetrics"
  }
}
