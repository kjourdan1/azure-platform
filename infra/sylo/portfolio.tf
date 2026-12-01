# Portfolio (www.killianjourdan.com) repris dans la subscription de Sylo. Une Static Web App ne
# change pas de tenant : on la recrée ici, on valide le nouveau site, puis on bascule le DNS
# (docs/runbooks/migration-portfolio.md). L'ancienne reste en service jusqu'à la bascule.
# azapi plutôt qu'azurerm : pas de lecture de la clé de déploiement (listSecrets) dans le state.
# Région eastus2 : westeurope et francecentral refusent les nouvelles Static Web Apps sur cette
# subscription (locationineligible). Le contenu est servi en global, la région ne porte que les métadonnées.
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
