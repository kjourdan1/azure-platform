data "azurerm_client_config" "current" {}

resource "random_password" "pg_admin" {
  length  = 40
  special = false
}

resource "azurerm_postgresql_flexible_server" "sylo" {
  #checkov:skip=CKV_AZURE_136:Géo-réplication des sauvegardes : coût évité, sauvegardes locales 7 jours.
  #checkov:skip=CKV2_AZURE_57:Accès privé via sous-réseau délégué, pas de private endpoint.
  name                = local.names.postgres
  resource_group_name = local.lz.resource_group.name
  location            = local.lz.network.pg_location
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
    ignore_changes  = [zone]
  }
}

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

resource "azurerm_storage_account" "sylo" {
  #checkov:skip=CKV_AZURE_59:Endpoint public conservé pour la queue lue depuis un hôte externe ; accès Entra uniquement.
  #checkov:skip=CKV2_AZURE_33:Pas de private endpoint : coût fixe évité.
  #checkov:skip=CKV_AZURE_206:LRS par coût ; données reconstructibles.
  #checkov:skip=CKV2_AZURE_1:Clés gérées par Microsoft ; pas de CMK.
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

  depends_on = [azurerm_key_vault_secret.brief_recipient, azurerm_key_vault_secret.webpush_vapid]

  identity {
    type         = "UserAssigned"
    identity_ids = [local.lz.workload_identities[each.key].id]
  }

  registry {
    server   = local.lz.container_registry.login_server
    identity = local.lz.workload_identities[each.key].id
  }

  dynamic "secret" {
    for_each = { for k, v in local.app_secrets[each.key] : k => v if local.images[each.key].tagged }
    content {
      name                = lower(replace(secret.key, "_", "-"))
      key_vault_secret_id = "${local.lz.key_vault.vault_uri}secrets/${secret.value}"
      identity            = local.lz.workload_identities[each.key].id
    }
  }

  ingress {
    external_enabled = true
    target_port      = local.images[each.key].port
    transport        = "auto"

    dynamic "ip_security_restriction" {
      for_each = each.key == "api" ? local.api_allowed_cidrs : {}
      content {
        name             = ip_security_restriction.key
        ip_address_range = ip_security_restriction.value
        action           = "Allow"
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
        excludedPaths               = ["/manifest.webmanifest", "/apple-icon.png", "/icons/*", "/sw.js"]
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
