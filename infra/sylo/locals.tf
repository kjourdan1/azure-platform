locals {
  project     = "azpl"
  region_code = "frc"
  suffix      = "${var.environment}-${local.region_code}-001"

  lz = data.terraform_remote_state.lz_sylo.outputs

  names = {
    environment = "cae-${local.project}-sylo-${local.suffix}"
    postgres    = "psql-${local.project}-sylo-${local.suffix}"
    # Storage Account : alphanumérique, 24 caractères max.
    storage = "st${local.project}sylo${var.environment}${local.region_code}001"
  }

  tags = {
    owner         = "kjourdan1"
    "cost-center" = "sylo"
    environment   = var.environment
    project       = local.project
    "managed-by"  = "terraform"
    component     = "sylo"
  }

  # Charges applicatives (ADR-010, ADR-027). minReplicas = 0 pour web et api (démarrage à froid
  # accepté, NFR-004) ; n8n garde un réplica permanent (routines déterministes).
  # 06/12 : api et web ramenés à 0,25 vCPU / 0,5 Gi (pics mesurés : api 270 Mo / 0,07 vCPU, web 340 Mo / 0,2 vCPU).
  # n8n reste à 0,5 vCPU / 1 Gi : il monte à 930 Mo.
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
      min_replicas = 0
      max_replicas = 2
      cpu          = 0.25
      memory       = "0.5Gi"
    }
    n8n = {
      name         = "ca-sylo-n8n"
      min_replicas = 1
      max_replicas = 1
      cpu          = 0.5
      memory       = "1Gi"
    }
  }

  # Image et port d'écoute de chaque application : l'image de démarrage écoute sur 80.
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
    n8n = {
      tagged = var.n8n_image_tag != ""
      image  = var.n8n_image_tag != "" ? "${local.acr}/n8n:${var.n8n_image_tag}" : var.placeholder_image
      port   = var.n8n_image_tag != "" ? 5678 : 80
    }
  }

  # Variables d'environnement de production (aucun secret : identités managées partout).
  app_env = {
    api = {
      ENVIRONMENT         = "prd"
      AUTH_MODE           = "entra"
      ENTRA_TENANT_ID     = data.azurerm_client_config.current.tenant_id
      ENTRA_API_CLIENT_ID = var.entra_api_client_id
      ENTRA_API_AUDIENCE  = var.entra_api_audience
      DB_AUTH_MODE        = "entra"
      # Utilisateur PostgreSQL = nom de l'identité de l'API, administrateur Entra du serveur.
      DATABASE_URL    = "postgresql+psycopg://id-${local.project}-sylo-api-${local.suffix}@${azurerm_postgresql_flexible_server.sylo.fqdn}:5432/sylo?sslmode=require"
      AZURE_CLIENT_ID = local.lz.workload_identities.api.client_id
      # Mémos vocaux : transcription puis extraction sur Foundry, jeton de l'identité managée.
      VOICE_PROVIDER           = "foundry"
      FOUNDRY_ENDPOINT         = trimsuffix(azurerm_cognitive_account.foundry.endpoint, "/")
      FOUNDRY_MODEL_SMALL      = azurerm_cognitive_deployment.small.name
      FOUNDRY_MODEL_TRANSCRIBE = azurerm_cognitive_deployment.transcribe.name
      # Boîte Sylo par Graph (ADR-007 amendé) : absences pour le CRA, brouillon de mail du CRA (story 4.6).
      # Accès limité à la seule boîte Sylo par Exchange (scripts/sylo/grant-sylo-api-mailbox.ps1) :
      # à lancer avant de passer cra_mail_draft_enabled à true. Jamais d'envoi (pas de Mail.Send).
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
    n8n = {
      DB_TYPE                               = "postgresdb"
      DB_POSTGRESDB_HOST                    = azurerm_postgresql_flexible_server.sylo.fqdn
      DB_POSTGRESDB_PORT                    = "5432"
      DB_POSTGRESDB_DATABASE                = "n8n"
      DB_POSTGRESDB_USER                    = "n8n"
      DB_POSTGRESDB_SSL_ENABLED             = "true"
      DB_POSTGRESDB_SSL_REJECT_UNAUTHORIZED = "false"
      N8N_PROTOCOL                          = "https"
      N8N_PORT                              = "5678"
      N8N_PROXY_HOPS                        = "1"
      N8N_HOST                              = var.n8n_hostname
      N8N_EDITOR_BASE_URL                   = "https://${var.n8n_hostname}/"
      WEBHOOK_URL                           = "https://${var.n8n_hostname}/"
      GENERIC_TIMEZONE                      = "Europe/Paris"
      TZ                                    = "Europe/Paris"
      N8N_DIAGNOSTICS_ENABLED               = "false"
      N8N_VERSION_NOTIFICATIONS_ENABLED     = "false"
      N8N_PERSONALIZATION_ENABLED           = "false"
      N8N_BLOCK_ENV_ACCESS_IN_NODE          = "false" # les workflows lisent leurs adresses dans $env
      # Appels sortants sans secret : les workflows demandent un jeton à l'identité managée de n8n
      # (IDENTITY_ENDPOINT), pour l'API Sylo (rôle d'application Integration) et pour Foundry.
      AZURE_CLIENT_ID        = local.lz.workload_identities.n8n.client_id
      SYLO_API_URL           = "https://ca-sylo-api.internal.${azurerm_container_app_environment.sylo.default_domain}"
      SYLO_API_RESOURCE      = var.entra_api_audience
      FOUNDRY_ENDPOINT       = trimsuffix(azurerm_cognitive_account.foundry.endpoint, "/")
      FOUNDRY_MODEL_SMALL    = azurerm_cognitive_deployment.small.name
      FOUNDRY_TOKEN_RESOURCE = "https://cognitiveservices.azure.com"
      # Brief du matin (email.tf) : envoi par Azure Communication Services avec l'identité managée.
      ACS_ENDPOINT       = "https://${azapi_resource.communication.output.properties.hostName}"
      ACS_TOKEN_RESOURCE = "https://communication.azure.com"
      BRIEF_FROM         = var.mail_domain_stage == "linked" ? "DoNotReply@sylo.sh" : "DoNotReply@${azurerm_email_communication_service_domain.azure_managed.mail_from_sender_domain}"
    }
  }

  # Secrets n8n lus dans le Key Vault par l'identité de n8n (rôle Key Vault Secrets User, lz-sylo).
  # Clé = nom de la variable d'environnement ; valeur = nom du secret dans le Key Vault.
  n8n_secrets = {
    DB_POSTGRESDB_PASSWORD = "n8n-db-password"
    N8N_ENCRYPTION_KEY     = "n8n-encryption-key"
    QONTO_API_LOGIN        = "qonto-api-login"
    QONTO_API_SECRET       = "qonto-api-secret"
    BRIEF_TO               = "brief-recipient"
  }

  # Secrets Key Vault par application (l'API lit Qonto en lecture seule, module finance).
  app_secrets = {
    api = merge({
      QONTO_API_LOGIN  = "qonto-api-login"
      QONTO_API_SECRET = "qonto-api-secret"
    }, var.sylo_mailbox_enabled ? { SYLO_MAILBOX = "sylo-mailbox" } : {})
    web = {}
    n8n = local.n8n_secrets
  }
}
