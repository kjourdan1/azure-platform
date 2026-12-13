data "azurerm_subscription" "current" {}

resource "azurerm_role_assignment" "operator_foundry_user" {
  scope              = data.azurerm_cognitive_account.foundry.id
  role_definition_id = "${data.azurerm_subscription.current.id}/providers/Microsoft.Authorization/roleDefinitions/53ca6127-db72-4b80-b1b0-d745d6d5456d"
  principal_id       = var.operator_object_id
}

locals {
  github_subject_base = "repo:kjourdan1@97712877/azure-platform@1325008901"
}

resource "azurerm_user_assigned_identity" "smoke" {
  name                = "id-${local.project}-ai-smoke-${local.suffix}"
  resource_group_name = azurerm_resource_group.ai.name
  location            = azurerm_resource_group.ai.location
  tags                = local.tags
}

resource "azurerm_federated_identity_credential" "smoke" {
  name                      = "github-environment-lab"
  user_assigned_identity_id = azurerm_user_assigned_identity.smoke.id
  issuer                    = "https://token.actions.githubusercontent.com"
  audience                  = ["api://AzureADTokenExchange"]
  subject                   = "${local.github_subject_base}:environment:lab"
}

resource "azurerm_role_assignment" "smoke_inference" {
  scope                = data.azurerm_cognitive_account.foundry.id
  role_definition_name = "Cognitive Services OpenAI User"
  principal_id         = azurerm_user_assigned_identity.smoke.principal_id
  principal_type       = "ServicePrincipal"
}

resource "azurerm_role_assignment" "ai_gateway_chat" {
  scope                = data.azurerm_cognitive_account.foundry.id
  role_definition_name = "Cognitive Services OpenAI User"
  principal_id         = data.terraform_remote_state.lz_aks.outputs.workload_identities.ai_chat.principal_id
  principal_type       = "ServicePrincipal"
}
