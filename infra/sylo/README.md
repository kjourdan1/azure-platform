# sylo

## Problème résolu
Déploie l'application Sylo sur Azure Container Apps avec sa base et son stockage (ADR-010,
ADR-024 ; n8n, ADR-027, retiré le 07/12 au profit des routines du VPS, ADR-039 du dépôt sylo).

## Approche retenue
Environnement Container Apps (profil Consumption) intégré au VNet de `lz-sylo`, deux
applications (`ca-sylo-api`, `ca-sylo-web`), PostgreSQL Flexible Server 16
Burstable B1ms en accès privé (base `sylo`), Storage Account (blob `audio` avec cycle de
vie de 30 jours, queue `agent-events`).

## Décisions et alternatives écartées
- **Terraform ignore l'image et le port** des conteneurs (ADR-011) : la CI applicative Azure
  DevOps publie les révisions. Image de démarrage : `quickstart`, port 80.
- **API et jobs** : authentification Entra uniquement, l'identité de l'API est administrateur
  Entra du serveur.

## Limites connues
- Domaines personnalisés (`app.sylo.sh`, `api.sylo.sh`) et pare-feu du storage (IP du VPS,
  ADR-025) : à ajouter dans une étape suivante.
- Mot de passe administrateur PostgreSQL généré par Terraform, donc présent dans le state (privé,
  accès Entra) ; jamais utilisé par une charge.
- Estimation ≈ 35 à 55 €/mois (ADR-027), à confirmer par la calculatrice Azure.