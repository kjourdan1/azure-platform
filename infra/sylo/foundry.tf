# Petit modèle de Sylo (ADR-026, ADR-027) : extraction des mails et brouillons rédigés par n8n.
# Compte Foundry dans la subscription Sylo (le compte de la stack ai n'existe pas dans ce tenant).
# Aucun coût fixe : seul le token consommé est facturé. Aucune clé : n8n demande un jeton Entra
# avec son identité managée (rôle Cognitive Services OpenAI User ci-dessous).
resource "azurerm_cognitive_account" "foundry" {
  #checkov:skip=CKV_AZURE_134:Endpoint public : n8n sort d'ACA sans IP fixe (NAT Gateway interdite) ; accès Entra uniquement (clés désactivées)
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

# Projet repris de la stack ai de l'ancien tenant : espace de travail (agents, évaluations).
# Le déploiement de modèle ci-dessous est partagé, aucun second modèle n'est créé.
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

# Data Zone Standard : traitement dans la zone UE, facturé au token. Version épinglée.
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

resource "azurerm_role_assignment" "n8n_foundry" {
  scope                = azurerm_cognitive_account.foundry.id
  role_definition_name = "Cognitive Services OpenAI User"
  principal_id         = local.lz.workload_identities.n8n.principal_id
  principal_type       = "ServicePrincipal"
}

# Transcription des mémos vocaux (voix de tiers) : Data Zone Standard pour rester dans l'UE.
# gpt-4o-mini-transcribe n'existe qu'en Global Standard, d'où ce modèle. Facturé à l'usage.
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

  depends_on = [azurerm_cognitive_deployment.small] # un déploiement à la fois sur le compte
}

# L'API transcrit et extrait les mémos vocaux elle-même (exception à ADR-027), sans clé.
resource "azurerm_role_assignment" "api_foundry" {
  scope                = azurerm_cognitive_account.foundry.id
  role_definition_name = "Cognitive Services OpenAI User"
  principal_id         = local.lz.workload_identities.api.principal_id
  principal_type       = "ServicePrincipal"
}
