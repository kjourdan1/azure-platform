locals {
  project = "azpl"

  region_codes = {
    francecentral = "frc"
    westeurope    = "euw"
  }
  region_code = local.region_codes[var.location]

  names = {
    resource_group          = "rg-${local.project}-tfstate-${var.environment}-${local.region_code}-001"
    resource_group_identity = "rg-${local.project}-identity-${var.environment}-${local.region_code}-001"
    storage_account         = "st${local.project}tfstate${var.environment}${local.region_code}002"
  }

  tags = {
    owner         = var.owner
    "cost-center" = var.cost_center
    environment   = var.environment
    project       = local.project
    "managed-by"  = "terraform"
    component     = "bootstrap"
  }
}
