# --- Brief du matin (ADR-034 du dépôt sylo) : n8n envoie chaque jour à 8 h un seul mail à Killian.
# Azure Communication Services, domaine géré par Azure (expéditeur DoNotReply@<id>.azurecomm.net) : aucun
# enregistrement DNS à poser chez le registrar. n8n s'authentifie avec son identité managée, sans clé.
# Le destinataire est l'adresse des alertes de budget (secret GitHub BUDGET_ALERT_EMAIL), recopiée dans le
# Key Vault : elle n'apparaît jamais dans ce dépôt public.

variable "budget_alert_email" {
  type        = string
  sensitive   = true
  description = "Adresse de Killian (alertes de budget), destinataire unique du brief du matin."
}

resource "azurerm_email_communication_service" "sylo" {
  name                = "ecs-azpl-sylo-prd-001"
  resource_group_name = local.lz.resource_group.name
  data_location       = "Europe"
  tags                = local.tags
}

resource "azurerm_email_communication_service_domain" "azure_managed" {
  name              = "AzureManagedDomain"
  email_service_id  = azurerm_email_communication_service.sylo.id
  domain_management = "AzureManaged"
  tags              = local.tags
}

resource "azurerm_communication_service" "sylo" {
  name                = "acs-azpl-sylo-prd-001"
  resource_group_name = local.lz.resource_group.name
  data_location       = "Europe"
  tags                = local.tags
}

resource "azurerm_communication_service_email_domain_association" "sylo" {
  communication_service_id = azurerm_communication_service.sylo.id
  email_service_domain_id  = azurerm_email_communication_service_domain.azure_managed.id
}

# Rôle intégré minimal documenté pour l'envoi de mail par Entra ID.
resource "azurerm_role_assignment" "n8n_email" {
  scope                = azurerm_communication_service.sylo.id
  role_definition_name = "Communication and Email Service Owner"
  principal_id         = local.lz.workload_identities.n8n.principal_id
  principal_type       = "ServicePrincipal"
}

resource "azurerm_key_vault_secret" "brief_recipient" {
  #checkov:skip=CKV_AZURE_41:Adresse de destination, pas un identifiant : aucune expiration.
  name         = "brief-recipient"
  value        = var.budget_alert_email
  key_vault_id = local.lz.key_vault.id
  content_type = "text/plain"

  lifecycle {
    prevent_destroy = true
  }
}
