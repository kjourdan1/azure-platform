data "github_user" "approver" {
  count    = var.manage_github ? 1 : 0
  username = var.github_owner
}

resource "github_repository_environment" "prd" {
  count = var.manage_github ? 1 : 0

  repository          = var.github_repository
  environment         = var.github_environment
  can_admins_bypass   = false
  prevent_self_review = false

  reviewers {
    users = [data.github_user.approver[0].id]
  }

  deployment_branch_policy {
    protected_branches     = false
    custom_branch_policies = true
  }
}

resource "github_repository_environment_deployment_policy" "prd_main" {
  count = var.manage_github ? 1 : 0

  repository     = var.github_repository
  environment    = github_repository_environment.prd[0].environment
  branch_pattern = "main"
}

resource "github_actions_secret" "repo" {
  for_each = var.manage_github ? {
    AZURE_TENANT_ID       = data.azurerm_subscription.current.tenant_id
    AZURE_SUBSCRIPTION_ID = data.azurerm_subscription.current.subscription_id
    AZURE_CLIENT_ID_PLAN  = azurerm_user_assigned_identity.ci["plan"].client_id
    OPERATOR_OBJECT_ID    = var.operator_object_id
  } : {}

  repository  = var.github_repository
  secret_name = each.key
  value       = each.value
}

resource "github_actions_environment_secret" "apply_client_id" {
  count = var.manage_github ? 1 : 0

  repository  = var.github_repository
  environment = github_repository_environment.prd[0].environment
  secret_name = "AZURE_CLIENT_ID_APPLY"
  value       = azurerm_user_assigned_identity.ci["apply"].client_id
}
