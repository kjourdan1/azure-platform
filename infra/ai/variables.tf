variable "location" {
  description = "Région du compte Foundry. France Central : le déploiement Data Zone garde le traitement dans l'UE."
  type        = string
  default     = "francecentral"
}

variable "environment" {
  description = "Code d'environnement intégré aux noms."
  type        = string
  default     = "prd"
}

variable "operator_object_id" {
  description = "Object ID Entra de l'opérateur humain, utilisateur du projet Foundry."
  type        = string
}

variable "foundry" {
  description = "Compte Foundry de Sylo (couche infra/sylo), réutilisé par le lab : nom du compte et de son resource group."
  type = object({
    account_name        = string
    resource_group_name = string
  })
  default = {
    account_name        = "aif-azpl-sylo-prd-frc-001"
    resource_group_name = "rg-azpl-sylo-prd-frc-001"
  }
}

variable "chat_deployment" {
  description = "Nom du déploiement de conversation du compte (paramètre model des appels). Défini par la couche sylo (small_model), plafonné là-bas."
  type        = string
  default     = "gpt-5.4-mini"
}
