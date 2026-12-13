locals {
  project     = "azpl"
  region_code = "frc"
  suffix      = "${var.environment}-${local.region_code}-001"
  pg_suffix   = "${var.environment}-neu-001"

  names = {
    resource_group = "rg-${local.project}-sylo-${local.suffix}"
    vnet           = "vnet-${local.project}-sylo-${local.suffix}"
    law            = "log-${local.project}-sylo-${local.suffix}"
    key_vault      = "kv-${local.project}-sylo-${local.suffix}"
    registry       = "acr${local.project}sylo${var.environment}${local.region_code}001"
  }

  tags = {
    owner         = "kjourdan1"
    "cost-center" = "sylo"
    environment   = var.environment
    project       = local.project
    "managed-by"  = "terraform"
    component     = "lz-sylo"
  }

  workloads = toset(["api", "web"])
}
