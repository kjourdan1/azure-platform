# Migration du portfolio vers le tenant Sylo

Objectif : servir `www.killianjourdan.com` depuis la subscription Sylo, sans coupure.
Une Static Web App ne change pas de tenant : on recrée, on valide, puis on bascule le DNS.

1. Apply `infra/sylo` : crée `swa-azpl-portfolio-prd-frc-001` (sortie `portfolio` = nom d'hôte par défaut).
2. Récupérer le jeton de déploiement du nouveau site (portail ou
   `az staticwebapp secrets list`) et le poser dans le secret
   `AZURE_STATIC_WEB_APPS_API_TOKEN` du dépôt `portfolio-kj`, puis relancer son workflow.
3. Valider le site sur son nom d'hôte par défaut (`*.azurestaticapps.net`).
4. Ajouter le domaine `www.killianjourdan.com` au nouveau site en validation TXT (jeton fourni
   par le portail), à poser chez IONOS : valide le domaine sans toucher au trafic.
5. Quand la validation est verte, basculer le CNAME `www` vers le nom d'hôte du nouveau site
   (TTL court posé la veille). Rollback : remettre l'ancien CNAME.
6. Après une semaine sans incident : supprimer l'ancienne Static Web App et la stack `lz-web`.

L'apex `killianjourdan.com` ne résout plus vers le site : décision séparée.
