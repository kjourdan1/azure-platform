locals {
  project     = "azpl"
  region_code = "frc"
  suffix      = "${var.environment}-${local.region_code}-001"

  lz = data.terraform_remote_state.lz_sylo.outputs

  names = {
    environment = "cae-${local.project}-sylo-${local.suffix}"
    postgres    = "psql-${local.project}-sylo-${local.suffix}"
    storage     = "st${local.project}sylo${var.environment}${local.region_code}001"
  }

  tags = {
    owner         = "kjourdan1"
    "cost-center" = "sylo"
    environment   = var.environment
    project       = local.project
    "managed-by"  = "terraform"
    component     = "sylo"
  }

  apps = {
    api = {
      name         = "ca-sylo-api"
      min_replicas = 0
      max_replicas = 2
      cpu          = 0.25
      memory       = "0.5Gi"
    }
    web = {
      name         = "ca-sylo-web"
      min_replicas = 1
      max_replicas = 2
      cpu          = 0.25
      memory       = "0.5Gi"
    }
  }

  acr = local.lz.container_registry.login_server

  images = {
    api = {
      tagged = var.api_image_tag != ""
      image  = var.api_image_tag != "" ? "${local.acr}/sylo-api:${var.api_image_tag}" : var.placeholder_image
      port   = var.api_image_tag != "" ? 8000 : 80
    }
    web = {
      tagged = var.web_image_tag != ""
      image  = var.web_image_tag != "" ? "${local.acr}/sylo-cockpit:${var.web_image_tag}" : var.placeholder_image
      port   = var.web_image_tag != "" ? 3000 : 80
    }
  }

  app_env = {
    api = {
      ENVIRONMENT            = "prd"
      AUTH_MODE              = "entra"
      ENTRA_TENANT_ID        = data.azurerm_client_config.current.tenant_id
      ENTRA_API_CLIENT_ID    = var.entra_api_client_id
      ENTRA_API_AUDIENCE     = var.entra_api_audience
      DB_AUTH_MODE           = "entra"
      DATABASE_URL           = "postgresql+psycopg://id-${local.project}-sylo-api-${local.suffix}@${azurerm_postgresql_flexible_server.sylo.fqdn}:5432/sylo?sslmode=require"
      AZURE_CLIENT_ID        = local.lz.workload_identities.api.client_id
      CALENDAR_SOURCE        = var.sylo_mailbox_enabled ? "graph" : "fake"
      CRA_MAIL_DRAFT_ENABLED = var.sylo_mailbox_enabled ? "true" : "false"
      CALENDAR_WRITE_ENABLED = var.sylo_mailbox_enabled && var.calendar_write_enabled ? "true" : "false"
    }
    web = {
      COCKPIT_STOCKAGE  = "sylo"
      COCKPIT_NOM       = "Killian Jourdan"
      SYLO_API_URL      = "https://ca-sylo-api.internal.${azurerm_container_app_environment.sylo.default_domain}"
      SYLO_API_RESOURCE = var.entra_api_audience
      AZURE_CLIENT_ID   = local.lz.workload_identities.web.client_id
    }
  }

  app_secrets = {
    api = merge({
      QONTO_API_LOGIN           = "qonto-api-login"
      QONTO_API_SECRET          = "qonto-api-secret"
      WEBPUSH_VAPID_PRIVATE_KEY = "webpush-vapid-private-key"
    }, var.sylo_mailbox_enabled ? { SYLO_MAILBOX = "sylo-mailbox" } : {})
    web = {}
  }
}
