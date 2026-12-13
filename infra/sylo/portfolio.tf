resource "azapi_resource" "portfolio" {
  type      = "Microsoft.Web/staticSites@2025-03-01"
  name      = "swa-${local.project}-portfolio-${local.suffix}"
  parent_id = local.lz.resource_group.id
  location  = "eastus2"
  tags      = local.tags

  body = {
    sku = {
      name = "Free"
      tier = "Free"
    }
    properties = {
      stagingEnvironmentPolicy = "Enabled"
      allowConfigFileUpdates   = true
      enterpriseGradeCdnStatus = "Disabled"
    }
  }
}

output "portfolio" {
  description = "Nom d'hôte par défaut du nouveau portfolio (cible du CNAME www)."
  value       = azapi_resource.portfolio.output.properties.defaultHostname
}
