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

# Déploiement du portfolio par OIDC : le workflow de portfolio-kj se connecte avec cette identité
# et lit lui-même le jeton de déploiement du site. Aucun secret stocké côté GitHub.
resource "azurerm_user_assigned_identity" "portfolio_deploy" {
  name                = "id-${local.project}-portfolio-deploy-${local.suffix}"
  resource_group_name = local.lz.resource_group.name
  location            = local.lz.resource_group.location
  tags                = local.tags
}

# Branche main uniquement : un workflow lancé depuis une autre branche ne peut pas déployer.
resource "azurerm_federated_identity_credential" "portfolio_deploy" {
  name                      = "github-portfolio-kj-main"
  user_assigned_identity_id = azurerm_user_assigned_identity.portfolio_deploy.id
  issuer                    = "https://token.actions.githubusercontent.com"
  audience                  = ["api://AzureADTokenExchange"]
  subject                   = "repo:kjourdan1/portfolio-kj:ref:refs/heads/main"
}

# Contributor limité à ce seul site : lire le jeton de déploiement, rien d'autre.
resource "azurerm_role_assignment" "portfolio_deploy" {
  scope                = azapi_resource.portfolio.id
  role_definition_name = "Contributor"
  principal_id         = azurerm_user_assigned_identity.portfolio_deploy.principal_id
  principal_type       = "ServicePrincipal"
}

output "portfolio_deploy_client_id" {
  description = "Client ID de l'identité de déploiement (identifiant, pas un secret)."
  value       = azurerm_user_assigned_identity.portfolio_deploy.client_id
}
