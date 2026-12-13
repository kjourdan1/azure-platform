data "azurerm_client_config" "current" {}

resource "azurerm_resource_group" "sylo" {
  name     = local.names.resource_group
  location = var.location
  tags     = local.tags
}

resource "azurerm_virtual_network" "sylo" {
  name                = local.names.vnet
  resource_group_name = azurerm_resource_group.sylo.name
  location            = azurerm_resource_group.sylo.location
  address_space       = [var.address_space]
  tags                = local.tags
}

resource "azurerm_subnet" "aca" {
  name                 = "snet-aca"
  resource_group_name  = azurerm_resource_group.sylo.name
  virtual_network_name = azurerm_virtual_network.sylo.name
  address_prefixes     = [cidrsubnet(var.address_space, 3, 0)]

  network_security_group_id_wo         = azurerm_network_security_group.sylo.id
  network_security_group_id_wo_version = 1

  delegation {
    name = "aca"
    service_delegation {
      name    = "Microsoft.App/environments"
      actions = ["Microsoft.Network/virtualNetworks/subnets/join/action"]
    }
  }
}

resource "azurerm_virtual_network" "pg" {
  name                = "vnet-${local.project}-sylo-${local.pg_suffix}"
  resource_group_name = azurerm_resource_group.sylo.name
  location            = var.pg_location
  address_space       = [var.pg_address_space]
  tags                = local.tags
}

resource "azurerm_network_security_group" "pg" {
  name                = "nsg-${local.project}-sylo-${local.pg_suffix}"
  resource_group_name = azurerm_resource_group.sylo.name
  location            = var.pg_location
  tags                = local.tags
}

resource "azurerm_subnet" "pg" {
  name                 = "snet-pg"
  resource_group_name  = azurerm_resource_group.sylo.name
  virtual_network_name = azurerm_virtual_network.pg.name
  address_prefixes     = [cidrsubnet(var.pg_address_space, 4, 0)]

  network_security_group_id_wo         = azurerm_network_security_group.pg.id
  network_security_group_id_wo_version = 1

  delegation {
    name = "pg"
    service_delegation {
      name    = "Microsoft.DBforPostgreSQL/flexibleServers"
      actions = ["Microsoft.Network/virtualNetworks/subnets/join/action"]
    }
  }
}

resource "azurerm_network_security_group" "sylo" {
  name                = "nsg-${local.project}-sylo-${local.suffix}"
  resource_group_name = azurerm_resource_group.sylo.name
  location            = azurerm_resource_group.sylo.location
  tags                = local.tags
}

resource "azurerm_private_dns_zone" "pg" {
  name                = "privatelink.postgres.database.azure.com"
  resource_group_name = azurerm_resource_group.sylo.name
  tags                = local.tags
}

resource "azurerm_private_dns_zone_virtual_network_link" "pg" {
  name                = "link-${local.names.vnet}"
  private_dns_zone_id = azurerm_private_dns_zone.pg.id
  virtual_network_id  = azurerm_virtual_network.sylo.id
  tags                = local.tags
}

resource "azurerm_private_dns_zone_virtual_network_link" "pg_neu" {
  name                = "link-vnet-${local.project}-sylo-${local.pg_suffix}"
  private_dns_zone_id = azurerm_private_dns_zone.pg.id
  virtual_network_id  = azurerm_virtual_network.pg.id
  tags                = local.tags
}

resource "azurerm_virtual_network_peering" "sylo_to_pg" {
  name                         = "peer-sylo-frc-to-neu"
  resource_group_name          = azurerm_resource_group.sylo.name
  virtual_network_name         = azurerm_virtual_network.sylo.name
  remote_virtual_network_id    = azurerm_virtual_network.pg.id
  allow_virtual_network_access = true
}

resource "azurerm_virtual_network_peering" "pg_to_sylo" {
  name                         = "peer-sylo-neu-to-frc"
  resource_group_name          = azurerm_resource_group.sylo.name
  virtual_network_name         = azurerm_virtual_network.pg.name
  remote_virtual_network_id    = azurerm_virtual_network.sylo.id
  allow_virtual_network_access = true
}

resource "azurerm_log_analytics_workspace" "sylo" {
  name                = local.names.law
  resource_group_name = azurerm_resource_group.sylo.name
  location            = azurerm_resource_group.sylo.location
  sku                 = "PerGB2018"
  retention_in_days   = 30
  daily_quota_gb      = 0.5
  tags                = local.tags

  lifecycle {
    prevent_destroy = true
  }
}

resource "azurerm_key_vault" "sylo" {
  #checkov:skip=CKV_AZURE_189:Accès public conservé : les runners GitHub hébergés n'ont pas d'IP fixe ; l'authentification est Entra uniquement.
  #checkov:skip=CKV2_AZURE_32:Pas de private endpoint : coût fixe évité.
  #checkov:skip=CKV_AZURE_109:Pare-feu réseau reporté avec le runner self-hosted.
  name                       = local.names.key_vault
  resource_group_name        = azurerm_resource_group.sylo.name
  location                   = azurerm_resource_group.sylo.location
  tenant_id                  = data.azurerm_client_config.current.tenant_id
  sku_name                   = "standard"
  rbac_authorization_enabled = true
  soft_delete_retention_days = 7
  purge_protection_enabled   = true
  tags                       = local.tags

  lifecycle {
    prevent_destroy = true
  }
}

resource "azurerm_container_registry" "sylo" {
  #checkov:skip=CKV_AZURE_163:Scan de vulnérabilités : Defender non facturé sur cette subscription.
  #checkov:skip=CKV_AZURE_165:Géo-réplication : SKU Basic, coût évité.
  #checkov:skip=CKV_AZURE_164:Images non signées.
  #checkov:skip=CKV_AZURE_167:Rétention des manifests non taguées : SKU Basic.
  #checkov:skip=CKV_AZURE_233:Zone redundancy : SKU Basic.
  #checkov:skip=CKV_AZURE_237:Dedicated data endpoint : SKU Basic.
  #checkov:skip=CKV_AZURE_139:Accès public conservé pour la CI applicative Azure DevOps.
  #checkov:skip=CKV_AZURE_166:Quarantaine des images : fonctionnalité du SKU Premium.
  name                = local.names.registry
  resource_group_name = azurerm_resource_group.sylo.name
  location            = azurerm_resource_group.sylo.location
  sku                 = "Basic"
  admin_enabled       = false
  tags                = local.tags

  lifecycle {
    prevent_destroy = true
  }
}

resource "azurerm_user_assigned_identity" "workload" {
  for_each = local.workloads

  name                = "id-${local.project}-sylo-${each.key}-${local.suffix}"
  resource_group_name = azurerm_resource_group.sylo.name
  location            = azurerm_resource_group.sylo.location
  tags                = local.tags
}

resource "azurerm_role_assignment" "acr_pull" {
  for_each = local.workloads

  scope                = azurerm_container_registry.sylo.id
  role_definition_name = "AcrPull"
  principal_id         = azurerm_user_assigned_identity.workload[each.key].principal_id
  principal_type       = "ServicePrincipal"
}

resource "azurerm_role_assignment" "kv_secrets_user" {
  for_each = toset(["api"])

  scope                = azurerm_key_vault.sylo.id
  role_definition_name = "Key Vault Secrets User"
  principal_id         = azurerm_user_assigned_identity.workload[each.key].principal_id
  principal_type       = "ServicePrincipal"
}

data "azurerm_management_group" "root" {
  name = data.azurerm_client_config.current.tenant_id
}

resource "azurerm_role_assignment" "api_cost_reader" {
  scope                = data.azurerm_management_group.root.id
  role_definition_name = "Cost Management Reader"
  principal_id         = azurerm_user_assigned_identity.workload["api"].principal_id
  principal_type       = "ServicePrincipal"
}

resource "azurerm_role_assignment" "kv_secrets_officer_apply" {
  scope                = azurerm_key_vault.sylo.id
  role_definition_name = "Key Vault Secrets Officer"
  principal_id         = data.azurerm_client_config.current.object_id
}

resource "azurerm_role_definition" "container_apps_list_secrets" {
  name        = "role-${local.project}-sylo-listsecrets-${local.suffix}"
  scope       = azurerm_resource_group.sylo.id
  description = "Lister les secrets des Container Apps et jobs de Sylo (plan Terraform en lecture seule)."

  permissions {
    actions = [
      "Microsoft.App/containerApps/listSecrets/action",
      "Microsoft.App/jobs/listSecrets/action",
    ]
  }

  assignable_scopes = [azurerm_resource_group.sylo.id]
}

resource "azurerm_role_assignment" "plan_list_secrets" {
  scope              = azurerm_resource_group.sylo.id
  role_definition_id = azurerm_role_definition.container_apps_list_secrets.role_definition_resource_id
  principal_id       = "c2778101-309c-4b04-97a0-9392d6bd1fac"
  principal_type     = "ServicePrincipal"
}

resource "azurerm_user_assigned_identity" "build" {
  name                = "id-${local.project}-sylo-build-${local.suffix}"
  resource_group_name = azurerm_resource_group.sylo.name
  location            = azurerm_resource_group.sylo.location
  tags                = local.tags
}

resource "azurerm_federated_identity_credential" "build" {
  name                      = "github-sylo-main"
  user_assigned_identity_id = azurerm_user_assigned_identity.build.id
  issuer                    = "https://token.actions.githubusercontent.com"
  audience                  = ["api://AzureADTokenExchange"]
  subject                   = "repo:${var.app_repository}:ref:refs/heads/main"
}

resource "azurerm_role_assignment" "build_acr_push" {
  scope                = azurerm_container_registry.sylo.id
  role_definition_name = "AcrPush"
  principal_id         = azurerm_user_assigned_identity.build.principal_id
  principal_type       = "ServicePrincipal"
}

resource "azurerm_user_assigned_identity" "portfolio" {
  name                = "id-${local.project}-sylo-portfolio-${local.suffix}"
  resource_group_name = azurerm_resource_group.sylo.name
  location            = azurerm_resource_group.sylo.location
  tags                = local.tags
}

resource "azurerm_federated_identity_credential" "portfolio" {
  name                      = "github-portfolio-sylo"
  user_assigned_identity_id = azurerm_user_assigned_identity.portfolio.id
  issuer                    = "https://token.actions.githubusercontent.com"
  audience                  = ["api://AzureADTokenExchange"]
  subject                   = "repo:${var.portfolio_repository}:environment:sylo"
}

resource "azurerm_role_assignment" "portfolio_swa" {
  scope                = "${azurerm_resource_group.sylo.id}/providers/Microsoft.Web/staticSites/${var.portfolio_static_web_app}"
  role_definition_name = "Contributor"
  principal_id         = azurerm_user_assigned_identity.portfolio.principal_id
  principal_type       = "ServicePrincipal"
}
