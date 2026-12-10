# AKS

## Problème résolu
Un cluster Kubernetes qui se reconstruit seul depuis Git : à chaque `lab-up`, Flux
réinstalle la plateforme et les applications décrites dans `gitops/`, sans credential stocké
et sans étape manuelle, puis `lab-down` détruit tout le soir pour tenir le budget.

## Approche retenue
Cluster dans son propre resource group (subscription `azpl-lz-aks`), raccordé au subnet,
au registre et au coffre de la couche `lz-aks`, qui restent permanents.

## Décisions et alternatives écartées
- **Identités sans secret** : OIDC + Workload Identity pour les pods, Entra ID + Azure RBAC
  pour les humains, comptes locaux désactivés, AcrPull sur l'identité kubelet.
- **Azure CNI Overlay + Cilium** : les pods ne consomment pas d'IP du VNet ; politiques
  réseau eBPF sans composant à installer.
- **Add-on Azure Policy** : les policies AKS de la landing zone s'appliquent dans le cluster.
- **Tier Free, un nœud `Standard_D4as_v7`** (4 vCPU AMD, 16 Go) : environ 0,25 € par heure avec le load
  balancer. Un B2s (4 Go) ne tient pas Flux, les contrôleurs, Prometheus et l'application ;
  un seul nœud 4 vCPU plutôt que deux petits, pour moins de surcoût système par nœud.
- **Choisir une taille, c'est passer trois filtres**, découverts dans cet ordre :
  1. la policy FinOps (`infra/landing-zone/finops.tf`) ;
  2. les tailles qu'AKS propose dans la région pour cette subscription : le B4ms (B-series v1)
     a été refusé à la création du cluster ;
  3. le quota de vCPU par famille : les familles Bsv2, Dsv5 et Dasv5 sont à 0 sur cette
     subscription (à crédit), et la hausse est refusée. Le B4s_v2 a laissé le cluster bloqué
     en création, sans nœud. Les familles v6/v7 ont 10 vCPU.
  Vérification avant tout changement de taille :
  `az vm list-usage -l francecentral -o table` (quota par famille, total régional).
  Le D4as_v7 (≈ 0,21 $/h) est la moins chère des tailles 16 Go qui passent les trois ; avec
  le nœud de surge des mises à jour, le cluster consomme au plus 8 des 10 vCPU régionaux.
- **KEDA en add-on AKS** : scaling sur événements (file RabbitMQ), géré par Microsoft.
- **Flux en extension AKS** (`gitops.tf`) plutôt que `flux bootstrap` : le bootstrap exige un
  jeton GitHub en écriture stocké ; ici le dépôt public est lu sans credential. Argo CD
  écarté : hors intégration native AKS, UI à sécuriser en plus.
- **Trois Kustomizations ordonnées** : `infra-controllers` → `infra-configs` → `apps`, avec
  `wait` : les CRD existent avant les ressources qui les utilisent.
- **Valeurs d'environnement par post-build substitution** : tenant, subscription, zone DNS,
  coffre et client IDs arrivent dans `gitops/` sous forme de `${VAR}`, jamais committés.
  Marquées sensibles : le plan publié n'affiche pas le contenu des Kustomizations.
- **Date d'expiration des secrets** (`secrets.tf`) : la policy ALZ refuse un secret Key Vault
  valide plus de 90 jours. `time_rotating` (30 jours) + 60 jours donne une date stable entre
  deux rotations, injectée dans `gitops/` ; une date recalculée à chaque plan changerait la
  configuration Flux à chaque PR.
- **Credentials fédérés ici, identités dans `lz-aks`** : l'URL de l'émetteur OIDC change à
  chaque création de cluster ; l'identité et son rôle, eux, sont stables.
- **Pas de Container Insights** : ingestion payante ; observabilité par kube-prometheus-stack.
- **Cluster public** : un cluster privé exige un runner dans le VNet (cible self-hosted).

- **Cycle de vie lab** : `lab-up` (manuel, approbation `prd`) applique cette couche ;
  `lab-down` (chaque soir à 22 h UTC) supprime le cluster avec une identité qui ne sait faire
  que ça. Un merge n'applique jamais cette couche, pour ne pas relancer la facture.
- **`az aks delete` plutôt que `terraform destroy`** : le destroy exigerait l'identité apply
  et donc une approbation chaque soir. Le state se réaligne au plan suivant.

- **APIM Developer qui suit le lab** (`apim.tf`) : le tier le moins cher qui a les policies IA
  (`llm-token-limit` n'existe pas en Consumption ; Basic v2 coûte ~3 fois plus). 0,06 €/h,
  contre ~44 €/mois s'il restait allumé : créé par `lab-up` en parallèle du cluster (30 à
  45 min), supprimé puis purgé par `lab-down` (la suppression réversible de 48 h bloquerait
  son nom). Flux attend APIM avant de déployer la console.
- **Passerelle managée seule** : une passerelle auto-hébergée dans le cluster n'apporterait
  que la localité du trafic (scénario hybride), au prix d'un jeton et d'un déploiement de plus.
- **APIM devant Foundry, sans droit sur Foundry** : chat-api appelle APIM en HTTPS ; APIM
  vérifie son jeton Entra (`validate-azure-ad-token`), applique `llm-token-limit` puis le
  transmet à Foundry. Foundry voit toujours l'identité ai-chat ; aucune clé.

## Limites connues
- Pas de SLA (tier Free), pool unique système et applications.
- Les exceptions checkov sont justifiées dans `cluster.tf`.

- L'attribution AcrPull de l'ancienne identité kubelet reste orpheline jusqu'au `lab-up`
  suivant, qui la remplace.
- GitHub désactive les workflows planifiés après 60 jours sans activité sur le dépôt.
- `lab-up` dure aussi longtemps que la création d'APIM (30 à 45 min).
- APIM est joignable depuis Internet (pas de VNet en Developer sans coût réseau) : seul un
  jeton d'ai-chat passe la policy.

## Installation
PR → plan commenté → merge → `lab-up` avec approbation. `lab-down` tourne seul chaque soir.
Accès : `az aks get-credentials -g <rg> -n <cluster>` puis `kubelogin convert-kubeconfig -l azurecli`.
Convergence après `lab-up` : `kubectl get kustomizations -n flux-system` (trois `Ready=True`) ;
`kubectl get cm cluster-info -n flux-system -o jsonpath='{.data.dnsZone}'` prouve que la
substitution fonctionne.
