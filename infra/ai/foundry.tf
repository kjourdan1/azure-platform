resource "azurerm_resource_group" "ai" {
  name     = "rg-${local.project}-ai-${local.suffix}"
  location = var.location
  tags     = local.tags
}

# Le lab IA réutilise le compte Foundry de Sylo (infra/sylo/foundry.tf) au lieu d'en créer un
# second : un seul compte, un seul quota de modèles dans la subscription, aucun coût fixe en
# plus. Le compte, son projet `azure-platform` et le déploiement du petit modèle sont gérés
# par la couche sylo ; cette couche n'y ajoute que l'accès (rôles, diagnostics, identité de
# test). Les anciens noms du compte du lab (aif-azpl-prd-frc-001) restent réservés par l'ancien
# tenant le temps de la rétention de sa suppression.
data "azurerm_cognitive_account" "foundry" {
  name                = var.foundry.account_name
  resource_group_name = var.foundry.resource_group_name
}
