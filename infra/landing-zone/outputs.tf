output "subscription_ids" {
  description = "IDs des subscriptions par clé (lz_sylo ; platform et lz_aks l'y rejoignent pour le lab)."
  value = merge(local.subscription_ids, {
    platform = local.subscription_ids.lz_sylo
    lz_aks   = local.subscription_ids.lz_sylo
  })
  sensitive = true
}
