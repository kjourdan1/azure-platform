resource "azurerm_resource_group" "web" {
  name     = "rg-${local.project}-web-${local.suffix}"
  location = var.location
  tags     = local.tags
}

import {
  to = azapi_resource.portfolio
  id = "${azurerm_resource_group.web.id}/providers/Microsoft.Web/staticSites/portfolio-kj"
}

resource "azapi_resource" "portfolio" {
  type      = "Microsoft.Web/staticSites@2025-03-01"
  name      = "portfolio-kj"
  parent_id = azurerm_resource_group.web.id
  location  = "westeurope"

  body = {
    sku = {
      name = "Free"
      tier = "Free"
    }
    properties = {
      provider                 = "GitHub"
      repositoryUrl            = "https://github.com/kjourdan1/portfolio-kj"
      branch                   = "main"
      stagingEnvironmentPolicy = "Enabled"
      allowConfigFileUpdates   = true
      enterpriseGradeCdnStatus = "Disabled"
    }
  }

  lifecycle {
    ignore_changes = [tags]
  }
}

resource "azapi_update_resource" "portfolio_tags" {
  type        = "Microsoft.Resources/tags@2021-04-01"
  resource_id = "${azapi_resource.portfolio.id}/providers/Microsoft.Resources/tags/default"
  body = {
    properties = {
      tags = local.tags
    }
  }
}

import {
  to = azapi_resource.portfolio_www
  id = "${azurerm_resource_group.web.id}/providers/Microsoft.Web/staticSites/portfolio-kj/customDomains/www.killianjourdan.com"
}

resource "azapi_resource" "portfolio_www" {
  type      = "Microsoft.Web/staticSites/customDomains@2024-04-01"
  name      = "www.killianjourdan.com"
  parent_id = azapi_resource.portfolio.id
  body = {
    properties = {}
  }
}
