# Noms globalement uniques : les anciens coffre (kv-azpl-aks-…) et registre (acrazplaksprdfrc001) existent encore dans l'ancien tenant, d'où le préfixe « lab ».
locals {
  project     = "azpl"
  region_code = "frc"
  suffix      = "${var.environment}-${local.region_code}-001"

  hub = data.terraform_remote_state.platform.outputs.hub_virtual_network

  tags = {
    owner         = "kjourdan1"
    "cost-center" = "azure-platform"
    environment   = var.environment
    project       = local.project
    "managed-by"  = "terraform"
    component     = "lz-aks"
  }
}
