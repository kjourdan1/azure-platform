resource "azurerm_kubernetes_cluster_extension" "flux" {
  name           = "flux"
  cluster_id     = azurerm_kubernetes_cluster.main.id
  extension_type = "microsoft.flux"
}

resource "azurerm_kubernetes_flux_configuration" "platform" {
  name       = "platform"
  cluster_id = azurerm_kubernetes_cluster.main.id
  namespace  = "flux-system"
  scope      = "cluster"

  git_repository {
    url             = var.gitops_repository_url
    reference_type  = "branch"
    reference_value = var.gitops_branch
  }

  kustomizations {
    name                       = "infra-controllers"
    path                       = "./gitops/infrastructure/controllers"
    wait                       = true
    garbage_collection_enabled = true

    post_build {
      substitute = local.flux_substitutions
    }
  }

  kustomizations {
    name                       = "infra-configs"
    path                       = "./gitops/infrastructure/configs"
    depends_on                 = ["infra-controllers"]
    wait                       = true
    garbage_collection_enabled = true

    post_build {
      substitute = local.flux_substitutions
    }
  }

  kustomizations {
    name                       = "apps"
    path                       = "./gitops/apps"
    depends_on                 = ["infra-configs"]
    wait                       = true
    garbage_collection_enabled = true

    post_build {
      substitute = local.flux_substitutions
    }
  }

  depends_on = [
    azurerm_kubernetes_cluster_extension.flux,
    azurerm_api_management_api_policy.foundry,
    azurerm_api_management_api_operation.chat_completions,
  ]
}
