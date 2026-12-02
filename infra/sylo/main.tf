data "azurerm_client_config" "current" {}

# --- PostgreSQL Flexible Server : Burstable B1ms, PostgreSQL 16, accès privé (ADR-010).
# Authentification Entra pour l'API et les jobs. L'unique exception est le rôle PostgreSQL
# « n8n » à mot de passe (ADR-027) : son mot de passe est généré hors Terraform, stocké dans le
# Key Vault (n8n-db-password), et il n'a aucun droit sur la base sylo. Le mot de passe du compte
# administrateur, lui, n'est jamais utilisé par une charge.

resource "random_password" "pg_admin" {
  length  = 40
  special = false
}

resource "azurerm_postgresql_flexible_server" "sylo" {
  #checkov:skip=CKV_AZURE_136:Géo-réplication des sauvegardes : coût évité, sauvegardes locales 7 jours (ADR-010).
  #checkov:skip=CKV2_AZURE_57:Accès privé via sous-réseau délégué, pas de private endpoint.
  name                = local.names.postgres
  resource_group_name = local.lz.resource_group.name
  location            = local.lz.network.pg_location # northeurope : B1ms refusé en France Central
  version             = "16"

  sku_name   = "B_Standard_B1ms"
  storage_mb = 32768

  backup_retention_days = 7

  delegated_subnet_id           = local.lz.network.pg_subnet_id
  private_dns_zone_id           = local.lz.network.pg_dns_zone_id
  public_network_access_enabled = false

  administrator_login    = "syloadmin"
  administrator_password = random_password.pg_admin.result

  authentication {
    active_directory_auth_enabled = true
    password_auth_enabled         = true
    tenant_id                     = data.azurerm_client_config.current.tenant_id
  }

  tags = local.tags

  lifecycle {
    prevent_destroy = true
    # Zone de disponibilité choisie par Azure à la création (zone 1) : ne pas la remettre à vide.
    ignore_changes = [zone]
  }
}

# L'API et les jobs s'authentifient par jeton Entra : l'identité de l'API administre la base sylo.
resource "azurerm_postgresql_flexible_server_active_directory_administrator" "api" {
  server_name         = azurerm_postgresql_flexible_server.sylo.name
  resource_group_name = local.lz.resource_group.name
  tenant_id           = data.azurerm_client_config.current.tenant_id
  object_id           = local.lz.workload_identities.api.principal_id
  principal_name      = "id-${local.project}-sylo-api-${local.suffix}"
  principal_type      = "ServicePrincipal"
}

resource "azurerm_postgresql_flexible_server_database" "sylo" {
  name      = "sylo"
  server_id = azurerm_postgresql_flexible_server.sylo.id
  charset   = "UTF8"
  collation = "en_US.utf8"

  lifecycle {
    prevent_destroy = true
  }
}

resource "azurerm_postgresql_flexible_server_database" "n8n" {
  name      = "n8n"
  server_id = azurerm_postgresql_flexible_server.sylo.id
  charset   = "UTF8"
  collation = "en_US.utf8"

  lifecycle {
    prevent_destroy = true
  }
}

# --- Storage : Blob audio (cycle de vie 30 jours) et Queue agent-events. Clés partagées
# désactivées : accès par managed identity uniquement. Pare-feu de la queue : ADR-025, à ajouter
# avec l'IP du VPS une fois celle-ci confirmée.

resource "azurerm_storage_account" "sylo" {
  #checkov:skip=CKV_AZURE_59:Endpoint public conservé pour la queue lue depuis le VPS ; accès Entra uniquement, pare-feu à l'IP du VPS ensuite (ADR-025).
  #checkov:skip=CKV2_AZURE_33:Pas de private endpoint au MVP : coût fixe évité.
  #checkov:skip=CKV_AZURE_206:LRS par coût ; données reconstructibles.
  #checkov:skip=CKV2_AZURE_1:Clés gérées par Microsoft ; pas de CMK au MVP.
  #checkov:skip=CKV_AZURE_33:Journalisation de la queue : reportée.
  name                     = local.names.storage
  resource_group_name      = local.lz.resource_group.name
  location                 = local.lz.resource_group.location
  account_kind             = "StorageV2"
  account_tier             = "Standard"
  account_replication_type = "LRS"

  shared_access_key_enabled       = false
  default_to_oauth_authentication = true
  local_user_enabled              = false
  min_tls_version                 = "TLS1_2"
  allow_nested_items_to_be_public = false

  # Suppression récupérable 7 jours : couvre l'effacement accidentel sans versioning (coût évité).
  blob_properties {
    delete_retention_policy {
      days = 7
    }

    container_delete_retention_policy {
      days = 7
    }
  }

  tags = local.tags

  lifecycle {
    prevent_destroy = true
  }
}

resource "azurerm_storage_container" "audio" {
  #checkov:skip=CKV2_AZURE_21:Journalisation des lectures : reportée.
  name                  = "audio"
  storage_account_id    = azurerm_storage_account.sylo.id
  container_access_type = "private"

  lifecycle {
    prevent_destroy = true
  }
}

resource "azurerm_storage_queue" "agent_events" {
  name               = "agent-events"
  storage_account_id = azurerm_storage_account.sylo.id

  lifecycle {
    prevent_destroy = true
  }
}

resource "azurerm_storage_management_policy" "audio" {
  storage_account_id = azurerm_storage_account.sylo.id

  rule {
    name    = "audio-30-jours"
    enabled = true

    filters {
      blob_types   = ["blockBlob"]
      prefix_match = ["audio/"]
    }

    actions {
      base_blob {
        delete_after_days_since_modification_greater_than = 30
      }
    }
  }
}

# Droits de l'API sur le storage : données blob et queue, sans clé.
resource "azurerm_role_assignment" "api_blob" {
  scope                = azurerm_storage_account.sylo.id
  role_definition_name = "Storage Blob Data Contributor"
  principal_id         = local.lz.workload_identities.api.principal_id
  principal_type       = "ServicePrincipal"
}

resource "azurerm_role_assignment" "api_queue" {
  scope                = azurerm_storage_account.sylo.id
  role_definition_name = "Storage Queue Data Contributor"
  principal_id         = local.lz.workload_identities.api.principal_id
  principal_type       = "ServicePrincipal"
}

# --- Container Apps : environnement Consumption intégré au VNet, trois applications.
# Les images sont construites et poussées dans l'ACR par la CI du dépôt sylo ; la révision
# déployée est fixée ici par son tag (variables *_image_tag) : un déploiement = une PR.

resource "azurerm_container_app_environment" "sylo" {
  name                       = local.names.environment
  resource_group_name        = local.lz.resource_group.name
  location                   = local.lz.resource_group.location
  logs_destination           = "log-analytics"
  log_analytics_workspace_id = local.lz.log_analytics_workspace_id
  infrastructure_subnet_id   = local.lz.network.aca_subnet_id

  workload_profile {
    name                  = "Consumption"
    workload_profile_type = "Consumption"
  }

  tags = local.tags
}

resource "azurerm_container_app" "app" {
  for_each = local.apps

  name                         = each.value.name
  resource_group_name          = local.lz.resource_group.name
  container_app_environment_id = azurerm_container_app_environment.sylo.id
  revision_mode                = "Single"
  workload_profile_name        = "Consumption"
  tags                         = local.tags

  # Les secrets Key Vault sont référencés par URI : on attend que le brief-recipient existe (email.tf).
  depends_on = [azurerm_key_vault_secret.brief_recipient]

  identity {
    type         = "UserAssigned"
    identity_ids = [local.lz.workload_identities[each.key].id]
  }

  registry {
    server   = local.lz.container_registry.login_server
    identity = local.lz.workload_identities[each.key].id
  }

  # Secrets Key Vault : référence versionless, résolue par l'identité de l'application.
  dynamic "secret" {
    for_each = { for k, v in local.app_secrets[each.key] : k => v if local.images[each.key].tagged }
    content {
      name                = lower(replace(secret.key, "_", "-"))
      key_vault_secret_id = "${local.lz.key_vault.vault_uri}secrets/${secret.value}"
      identity            = local.lz.workload_identities[each.key].id
    }
  }

  ingress {
    # L'interface n8n n'est exposée qu'une fois l'authentification Entra en place (entra_n8n_client_id) :
    # sinon le premier visiteur pourrait créer le compte propriétaire de n8n.
    external_enabled = each.key == "n8n" ? var.entra_n8n_client_id != "" : true
    target_port      = local.images[each.key].port
    transport        = "auto"

    # API : accès limité au VPS (Claude Code, MCP) et à l'intérieur de l'environnement (cockpit,
    # n8n). Les autres applications restent ouvertes, derrière l'authentification Entra.
    dynamic "ip_security_restriction" {
      for_each = each.key == "api" ? local.api_allowed_cidrs : {}
      content {
        name             = ip_security_restriction.key
        ip_address_range = ip_security_restriction.value
        action           = "Allow"
      }
    }

    # n8n : l'authentification Entra intégrée refuse (403) les POST du navigateur dont l'origine
    # n'est pas autorisée par la politique CORS de l'ingress, même en same-origin (création du
    # compte propriétaire, connexion). On autorise le domaine n8n et le FQDN par défaut.
    dynamic "cors" {
      for_each = each.key == "n8n" ? [1] : []
      content {
        allowed_origins = [
          "https://${var.n8n_hostname}",
          "https://ca-sylo-n8n.${azurerm_container_app_environment.sylo.default_domain}",
        ]
        allowed_methods           = ["GET", "POST", "PUT", "PATCH", "DELETE", "OPTIONS"]
        allowed_headers           = ["*"]
        allow_credentials_enabled = true
      }
    }

    traffic_weight {
      percentage      = 100
      latest_revision = true
    }
  }

  template {
    min_replicas = each.value.min_replicas
    max_replicas = each.value.max_replicas

    container {
      name   = each.key
      image  = local.images[each.key].image
      cpu    = each.value.cpu
      memory = each.value.memory

      dynamic "env" {
        # Aucune variable tant que l'image de démarrage tourne.
        for_each = { for k, v in local.app_env[each.key] : k => v if local.images[each.key].tagged }
        content {
          name  = env.key
          value = env.value
        }
      }

      dynamic "env" {
        for_each = { for k, v in local.app_secrets[each.key] : k => v if local.images[each.key].tagged }
        content {
          name        = env.key
          secret_name = lower(replace(env.key, "_", "-"))
        }
      }
    }
  }
}

# --- Authentification intégrée Container Apps sur le cockpit : le cockpit n'a pas de connexion
# utilisateur propre, la plateforme impose une connexion Entra (app sylo-web, affectation
# obligatoire côté Entra) avant toute requête. Activée dès que l'ID de l'app est renseigné.
resource "azapi_resource" "web_auth" {
  count = var.entra_web_client_id == "" ? 0 : 1

  type      = "Microsoft.App/containerApps/authConfigs@2024-03-01"
  name      = "current"
  parent_id = azurerm_container_app.app["web"].id

  body = {
    properties = {
      platform = {
        enabled = true
      }
      globalValidation = {
        unauthenticatedClientAction = "RedirectToLoginPage"
        redirectToProvider          = "azureactivedirectory"
        # Manifeste et icônes de la PWA : iOS les lit sans cookie de session. Aucune donnée dedans.
        excludedPaths = ["/manifest.webmanifest", "/apple-icon.png", "/icons/*"]
      }
      identityProviders = {
        azureActiveDirectory = {
          enabled = true
          registration = {
            clientId     = var.entra_web_client_id
            openIdIssuer = "https://login.microsoftonline.com/${data.azurerm_client_config.current.tenant_id}/v2.0"
          }
          validation = {
            allowedAudiences = [var.entra_web_client_id, "api://${var.entra_web_client_id}"]
          }
        }
      }
    }
  }
}

# --- Même principe pour l'interface n8n (application Entra sylo-n8n-web, affectation obligatoire).
# L'authentification intégrée renvoie 403 sur tous les POST authentifiés par cookie vers n8n (création
# du propriétaire, connexion, sauvegarde) : l'API REST et les webhooks de n8n sont donc exclus. Ils
# restent protégés par la connexion n8n (compte propriétaire) et par l'authentification des webhooks ;
# les pages de l'éditeur restent derrière Entra.
resource "azapi_resource" "n8n_auth" {
  count = var.entra_n8n_client_id == "" ? 0 : 1

  type      = "Microsoft.App/containerApps/authConfigs@2024-03-01"
  name      = "current"
  parent_id = azurerm_container_app.app["n8n"].id

  body = {
    properties = {
      platform = {
        enabled = true
      }
      globalValidation = {
        unauthenticatedClientAction = "RedirectToLoginPage"
        redirectToProvider          = "azureactivedirectory"
        excludedPaths               = ["/rest/*", "/api/v1/*", "/webhook/*", "/webhook-test/*", "/webhook-waiting/*"]
      }
      identityProviders = {
        azureActiveDirectory = {
          enabled = true
          registration = {
            clientId     = var.entra_n8n_client_id
            openIdIssuer = "https://login.microsoftonline.com/${data.azurerm_client_config.current.tenant_id}/v2.0"
          }
          validation = {
            allowedAudiences = [var.entra_n8n_client_id, "api://${var.entra_n8n_client_id}"]
          }
        }
      }
    }
  }
}

# --- Migrations Alembic : job Container Apps à déclenchement manuel, même image et mêmes
# variables que l'API (Settings valide la configuration prd), identité de l'API (admin Entra de
# PostgreSQL). Terraform le lance après chaque changement d'image de l'API, une fois l'API déployée.
resource "azurerm_container_app_job" "migrate" {
  count = local.images.api.tagged ? 1 : 0

  name                         = "caj-sylo-migrate"
  location                     = local.lz.resource_group.location
  resource_group_name          = local.lz.resource_group.name
  container_app_environment_id = azurerm_container_app_environment.sylo.id
  workload_profile_name        = "Consumption"
  replica_timeout_in_seconds   = 600
  replica_retry_limit          = 1
  tags                         = local.tags

  manual_trigger_config {
    parallelism              = 1
    replica_completion_count = 1
  }

  identity {
    type         = "UserAssigned"
    identity_ids = [local.lz.workload_identities.api.id]
  }

  registry {
    server   = local.lz.container_registry.login_server
    identity = local.lz.workload_identities.api.id
  }

  template {
    container {
      name    = "migrate"
      image   = local.images.api.image
      cpu     = 0.5
      memory  = "1Gi"
      command = ["alembic", "upgrade", "head"]

      dynamic "env" {
        for_each = local.app_env.api
        content {
          name  = env.key
          value = env.value
        }
      }
    }
  }
}

# Relance des migrations à chaque nouveau tag d'image de l'API.
resource "terraform_data" "migrate_trigger" {
  input = var.api_image_tag
}

resource "azapi_resource_action" "migrate_start" {
  count = local.images.api.tagged ? 1 : 0

  type        = "Microsoft.App/jobs@2024-03-01"
  resource_id = azurerm_container_app_job.migrate[0].id
  action      = "start"
  method      = "POST"

  depends_on = [azurerm_container_app.app]

  lifecycle {
    replace_triggered_by = [terraform_data.migrate_trigger]
  }
}
