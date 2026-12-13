variable "budget_alert_email" {
  type        = string
  sensitive   = true
  description = "Destinataire des alertes de budget et du brief du matin."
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

resource "azapi_resource" "communication" {
  type      = "Microsoft.Communication/communicationServices@2023-04-01"
  name      = "acs-azpl-sylo-prd-001"
  parent_id = local.lz.resource_group.id
  location  = "global"
  tags      = local.tags

  body = {
    properties = {
      dataLocation = "Europe"
      linkedDomains = concat(
        [azurerm_email_communication_service_domain.azure_managed.id],
        var.mail_domain_stage == "linked" ? [azurerm_email_communication_service_domain.sylo_sh.id] : [],
      )
    }
  }

  response_export_values = ["properties.hostName"]
}

import {
  to = azapi_resource.communication
  id = "${local.lz.resource_group.id}/providers/Microsoft.Communication/communicationServices/acs-azpl-sylo-prd-001"
}

removed {
  from = azurerm_communication_service.sylo
  lifecycle {
    destroy = false
  }
}

removed {
  from = azurerm_communication_service_email_domain_association.sylo
  lifecycle {
    destroy = false
  }
}

variable "vps_routines_principal_id" {
  type        = string
  default     = "e9c8c5bb-53dd-413a-804f-46d4262810b8"
  description = "Identifiant d'objet du principal de service sylo-vps-routines (sortie du script). Vide : pas de droit d'envoi ACS."
  validation {
    condition     = var.vps_routines_principal_id == "" || can(regex("^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$", var.vps_routines_principal_id))
    error_message = "Un GUID en minuscules, ou vide."
  }
}

resource "azurerm_role_assignment" "vps_routines_email" {
  count                = var.vps_routines_principal_id == "" ? 0 : 1
  scope                = azapi_resource.communication.id
  role_definition_name = "Communication and Email Service Owner"
  principal_id         = var.vps_routines_principal_id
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

variable "mail_domain_stage" {
  type        = string
  default     = "linked"
  description = "Étape du domaine d'envoi sylo.sh : created, verify ou linked."
  validation {
    condition     = contains(["created", "verify", "linked"], var.mail_domain_stage)
    error_message = "created, verify ou linked."
  }
}

resource "azurerm_email_communication_service_domain" "sylo_sh" {
  name              = "sylo.sh"
  email_service_id  = azurerm_email_communication_service.sylo.id
  domain_management = "CustomerManaged"
  tags              = local.tags
}

resource "azapi_resource_action" "sylo_sh_verify" {
  for_each    = var.mail_domain_stage == "created" ? toset([]) : toset(["Domain", "SPF", "DKIM", "DKIM2"])
  type        = "Microsoft.Communication/emailServices/domains@2023-04-01"
  resource_id = azurerm_email_communication_service_domain.sylo_sh.id
  action      = "initiateVerification"
  method      = "POST"
  body        = { verificationType = each.key }
}

resource "azurerm_email_communication_service_domain_sender_username" "donotreply" {
  count                   = var.mail_domain_stage == "linked" ? 1 : 0
  name                    = "donotreply"
  email_service_domain_id = azurerm_email_communication_service_domain.sylo_sh.id
  display_name            = "Sylo"
}

output "mail_dns_records" {
  description = "Enregistrements DNS à poser chez le registrar pour envoyer depuis sylo.sh."
  value       = azurerm_email_communication_service_domain.sylo_sh.verification_records
}

import {
  for_each = var.mail_domain_stage == "linked" ? toset(["0"]) : toset([])
  to       = azurerm_email_communication_service_domain_sender_username.donotreply[0]
  id       = "${azurerm_email_communication_service_domain.sylo_sh.id}/senderUsernames/donotreply"
}
