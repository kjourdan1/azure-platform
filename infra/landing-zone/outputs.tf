# Lues par les couches suivantes via terraform_remote_state : aucun ID de subscription
# dans le code ni dans un secret supplémentaire. sensitive : les IDs ne sont pas des
# secrets GitHub, le masquage des logs ne les couvrirait pas.
#
# Lab IA (10/12/2026) : la création de subscriptions est refusée pour le compte de facturation
# Sylo (« not eligible », demande AccountReview en attente). Les clés `platform` et `lz_aks`
# pointent donc sur azpl-lz-sylo : hub, spoke AKS, ACR, Key Vault et Foundry du lab y vivent dans
# leurs propres resource groups. Quand des subscriptions dédiées existeront, déclarer les entrées
# dans local.subscriptions (subscriptions.tf) et retirer ce remplacement.
output "subscription_ids" {
  description = "IDs des subscriptions par clé (lz_sylo ; platform et lz_aks l'y rejoignent pour le lab)."
  value = merge(local.subscription_ids, {
    platform = local.subscription_ids.lz_sylo
    lz_aks   = local.subscription_ids.lz_sylo
  })
  sensitive = true
}
