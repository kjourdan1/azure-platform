resource "azurerm_federated_identity_credential" "workload" {
  for_each = local.workload_identity_subjects

  name                      = "aks-${replace(each.key, "_", "-")}"
  user_assigned_identity_id = local.lz_aks.workload_identities[each.key].id
  issuer                    = azurerm_kubernetes_cluster.main.oidc_issuer_url
  audience                  = ["api://AzureADTokenExchange"]
  subject                   = "system:serviceaccount:${each.value}"
}
