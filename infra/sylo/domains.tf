# --- Domaines personnalisés du cockpit (app), de l'API (api) et de n8n (n8n), certificats gérés par Azure.
# La zone DNS de sylo.sh reste chez le registrar (elle porte aussi le courrier) : les
# enregistrements sont à créer à la main, en deux temps.
#   1. enable_custom_domains = false : appliquer, lire la sortie custom_domain_dns_records,
#      créer les enregistrements chez le registrar.
#   2. enable_custom_domains = true : appliquer, Azure vérifie le DNS, lie les domaines et émet
#      les certificats (validation CNAME).
# Après la bascule, ajouter https://<app_hostname>/.auth/login/aad/callback aux URI de
# redirection de l'application Entra sylo-web.

variable "app_hostname" {
  description = "Nom de domaine du cockpit."
  type        = string
  default     = "app.sylo.sh"
}

variable "api_hostname" {
  description = "Nom de domaine de l'API (protégée par Entra OAuth2)."
  type        = string
  default     = "api.sylo.sh"
}

variable "n8n_hostname" {
  description = "Nom de domaine de l'interface n8n (protégée par Entra, application sylo-n8n-web)."
  type        = string
  default     = "n8n.sylo.sh"
}

variable "enable_custom_domains" {
  description = "Lie les domaines et crée les certificats gérés. À activer une fois les enregistrements DNS en place."
  type        = bool
  default     = true
}

locals {
  custom_domains = {
    web = var.app_hostname
    api = var.api_hostname
    n8n = var.n8n_hostname
  }
}

resource "azurerm_container_app_custom_domain" "domain" {
  for_each = var.enable_custom_domains ? local.custom_domains : {}

  name             = each.value
  container_app_id = azurerm_container_app.app[each.key].id

  lifecycle {
    # Le certificat géré est lié par Azure, de façon asynchrone : ne pas recréer le domaine.
    ignore_changes = [certificate_binding_type, container_app_environment_certificate_id]
  }
}

resource "azurerm_container_app_environment_managed_certificate" "domain" {
  for_each = var.enable_custom_domains ? local.custom_domains : {}

  name                         = "mc-${each.key}"
  container_app_environment_id = azurerm_container_app_environment.sylo.id
  subject_name                 = each.value
  domain_control_validation    = "CNAME"
  tags                         = local.tags

  depends_on = [azurerm_container_app_custom_domain.domain]
}

# Liaison du certificat géré au domaine : azurerm ne la fait pas (le domaine reste « Aucune
# liaison »), on la pose sur l'ingress de l'application, une fois le certificat émis.
resource "azapi_update_resource" "domain_binding" {
  for_each = var.enable_custom_domains ? local.custom_domains : {}

  type        = "Microsoft.App/containerApps@2024-03-01"
  resource_id = azurerm_container_app.app[each.key].id

  body = {
    properties = {
      configuration = {
        ingress = {
          customDomains = [{
            name          = each.value
            certificateId = azurerm_container_app_environment_managed_certificate.domain[each.key].id
            bindingType   = "SniEnabled"
          }]
        }
      }
    }
  }

  depends_on = [azurerm_container_app_custom_domain.domain]
}

output "custom_domain_dns_records" {
  description = "Enregistrements DNS à créer chez le registrar pour les domaines personnalisés."
  value = merge(
    {
      for k, host in local.custom_domains : "cname_${k}" => {
        type  = "CNAME"
        name  = host
        value = azurerm_container_app.app[k].ingress[0].fqdn
      }
    },
    {
      for k, host in local.custom_domains : "txt_${k}" => {
        type  = "TXT"
        name  = "asuid.${host}"
        value = azurerm_container_app_environment.sylo.custom_domain_verification_id
      }
    }
  )
}

# --- Restriction d'accès à l'API : le VPS, le sous-réseau de l'environnement (appels internes du
# cockpit et de n8n) et l'IP sortante de l'environnement. L'authentification Entra reste exigée.
variable "vps_ip_cidr" {
  description = "IP publique du VPS autorisée à appeler l'API (MCP)."
  type        = string
  default     = "137.74.170.209/32"
}

variable "aca_subnet_cidr" {
  description = "Sous-réseau de l'environnement Container Apps (cidrsubnet(address_space, 3, 0) de lz-sylo)."
  type        = string
  default     = "10.51.0.0/27"
}

# IP sortantes de l'environnement : les appels du cockpit vers l'URL publique de l'API en
# proviennent (lues sur l'application web existante, sans dépendance vers la ressource).
data "azapi_resource" "web_outbound" {
  type                   = "Microsoft.App/containerApps@2024-03-01"
  resource_id            = "${local.lz.resource_group.id}/providers/Microsoft.App/containerApps/${local.apps.web.name}"
  response_export_values = ["properties.outboundIpAddresses"]
}

locals {
  api_allowed_cidrs = merge(
    {
      vps = var.vps_ip_cidr
      aca = var.aca_subnet_cidr
      env = "${azurerm_container_app_environment.sylo.static_ip_address}/32"
    },
    {
      for i, ip in tolist(data.azapi_resource.web_outbound.output.properties.outboundIpAddresses) : "out${i}" => "${ip}/32"
    }
  )
}
