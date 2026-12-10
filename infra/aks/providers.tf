data "terraform_remote_state" "landing_zone" {
  backend = "azurerm"
  config = {
    resource_group_name  = "rg-azpl-tfstate-prd-frc-001"
    storage_account_name = "stazpltfstateprdfrc002"
    container_name       = "tfstate"
    key                  = "landing-zone.tfstate"
    use_azuread_auth     = true
  }
}

data "terraform_remote_state" "lz_aks" {
  backend = "azurerm"
  config = {
    resource_group_name  = "rg-azpl-tfstate-prd-frc-001"
    storage_account_name = "stazpltfstateprdfrc002"
    container_name       = "tfstate"
    key                  = "lz-aks.tfstate"
    use_azuread_auth     = true
  }
}

provider "azurerm" {
  features {
    # Un APIM supprimé reste 48 h en suppression réversible et bloque son nom. lab-down
    # le purge lui-même ; ceci couvre un terraform destroy.
    api_management {
      purge_soft_delete_on_destroy = true
    }
  }
  subscription_id = data.terraform_remote_state.landing_zone.outputs.subscription_ids.lz_aks
}
