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

variable "enable_custom_domains" {
  description = "Lie les domaines et crée les certificats gérés. À activer une fois les enregistrements DNS en place."
  type        = bool
  default     = true
}

locals {
  custom_domains = {
    web = var.app_hostname
    api = var.api_hostname
  }
}

resource "azurerm_container_app_custom_domain" "domain" {
  for_each = var.enable_custom_domains ? local.custom_domains : {}

  name             = each.value
  container_app_id = azurerm_container_app.app[each.key].id

  lifecycle {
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

variable "vps_ip_cidr" {
  description = "IP publique de l'hôte d'automatisation autorisée à appeler l'API (MCP)."
  type        = string
  default     = "137.74.170.209/32"
}

variable "aca_subnet_cidr" {
  description = "Sous-réseau de l'environnement Container Apps (cidrsubnet(address_space, 3, 0) de lz-sylo)."
  type        = string
  default     = "10.51.0.0/27"
}

variable "anthropic_egress_cidrs" {
  description = "Plages IPv4 sortantes d'Anthropic (connecteur MCP). Source : https://platform.claude.com/docs/en/api/ip-addresses"
  type        = map(string)
  default = {
    anthropic-1 = "160.79.104.0/21"
    anthropic-2 = "153.61.208.0/20"
  }
}

locals {
  api_allowed_cidrs = merge(
    {
      vps = var.vps_ip_cidr
      aca = var.aca_subnet_cidr
    },
    var.anthropic_egress_cidrs,
  )
}
