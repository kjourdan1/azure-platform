resource "azurerm_cognitive_account" "foundry" {
  #checkov:skip=CKV_AZURE_134:Endpoint public : les charges sortent d'ACA sans IP fixe (NAT Gateway interdite) ; accès Entra uniquement (clés désactivées)
  #checkov:skip=CKV2_AZURE_22:Chiffrement CMK : Key Vault et rotation à opérer, chiffrement Microsoft par défaut
  #checkov:skip=CKV_AZURE_247:Compte d'inférence seule, sans agent ni outil sortant
  name                  = "aif-${local.project}-sylo-${local.suffix}"
  resource_group_name   = local.lz.resource_group.name
  location              = local.lz.resource_group.location
  kind                  = "AIServices"
  sku_name              = "S0"
  custom_subdomain_name = "aif-${local.project}-sylo-${local.suffix}"

  local_auth_enabled            = false
  public_network_access_enabled = true
  project_management_enabled    = true

  identity {
    type = "SystemAssigned"
  }

  tags = local.tags
}

resource "azurerm_cognitive_account_project" "platform" {
  name                 = "azure-platform"
  cognitive_account_id = azurerm_cognitive_account.foundry.id
  location             = local.lz.resource_group.location
  display_name         = "Azure Platform"
  description          = "Projet de la plateforme : agents et évaluations."

  identity {
    type = "SystemAssigned"
  }

  tags = local.tags
}

resource "azurerm_cognitive_deployment" "small" {
  name                   = var.small_model.name
  cognitive_account_id   = azurerm_cognitive_account.foundry.id
  version_upgrade_option = "NoAutoUpgrade"

  model {
    format  = "OpenAI"
    name    = var.small_model.name
    version = var.small_model.version
  }

  sku {
    name     = "DataZoneStandard"
    capacity = var.small_model.capacity
  }
}

resource "azurerm_cognitive_deployment" "transcribe" {
  name                   = var.transcribe_model.name
  cognitive_account_id   = azurerm_cognitive_account.foundry.id
  version_upgrade_option = "NoAutoUpgrade"

  model {
    format  = "OpenAI"
    name    = var.transcribe_model.name
    version = var.transcribe_model.version
  }

  sku {
    name     = "DataZoneStandard"
    capacity = var.transcribe_model.capacity
  }

  depends_on = [azurerm_cognitive_deployment.small]
}
