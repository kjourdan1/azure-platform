resource "azurerm_user_assigned_identity" "build" {
  name                = "id-${local.project}-build-${local.suffix}"
  resource_group_name = azurerm_resource_group.shared.name
  location            = azurerm_resource_group.shared.location
  tags                = local.tags
}

resource "azurerm_federated_identity_credential" "build" {
  name                      = "github-branch-main"
  user_assigned_identity_id = azurerm_user_assigned_identity.build.id
  issuer                    = "https://token.actions.githubusercontent.com"
  audience                  = ["api://AzureADTokenExchange"]
  subject                   = "${local.github_subject_base}:ref:refs/heads/main"
}

resource "azurerm_role_assignment" "build_push" {
  scope                = azurerm_container_registry.aks.id
  role_definition_name = "AcrPush"
  principal_id         = azurerm_user_assigned_identity.build.principal_id
  principal_type       = "ServicePrincipal"
}
