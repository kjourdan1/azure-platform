#!/usr/bin/env bash
# Lance une exécution du job de migration avec la commande d'import, attend sa fin, puis
# recopie dans le résumé du run la sortie (des nombres seulement : --counts-only).
# Usage : sylo-import-run.sh [--dry-run]   (JOB_ID, LAW_ID et template.json préparés par le workflow)
set -euo pipefail

api="api-version=2024-03-01"
mode="copie"
extra='[]'
if [ "${1:-}" = "--dry-run" ]; then
  mode="simulation"
  extra='["--dry-run"]'
fi

# Le conteneur du job tel quel, avec la commande d'import ; aucune donnée n'est passée en argument.
jq --argjson extra "$extra" '{
  containers: [ .containers[0] | .command = ["python", "-m", "app.cockpit.import_document", "--counts-only"] + $extra | del(.args, .probes, .volumeMounts) ],
  initContainers: (.initContainers // [])
}' template.json > start.json

exec_name=$(az rest --method post --url "${JOB_ID}/start?${api}" --body @start.json --query name -o tsv)
echo "exécution ($mode) : $exec_name"

status=""
for _ in $(seq 1 60); do
  status=$(az rest --method get --url "${JOB_ID}/executions/${exec_name}?${api}" --query properties.status -o tsv)
  case "$status" in Succeeded|Failed|Stopped|Degraded) break ;; esac
  sleep 10
done
echo "statut : $status"

# Journaux de la console : quelques minutes d'ingestion dans Log Analytics.
query="ContainerAppConsoleLogs_CL | where ContainerGroupName_s startswith '${exec_name}' | order by TimeGenerated asc | project Log_s"
out=""
for _ in $(seq 1 20); do
  # API Log Analytics par az rest : l'extension log-analytics n'a plus de version stable installable.
  out=$(az rest --method post --url "https://api.loganalytics.io/v1/workspaces/${LAW_ID}/query" \
    --resource "https://api.loganalytics.io" --body "$(jq -n --arg q "$query" '{query: $q}')" \
    --query "tables[0].rows[].[0]" -o tsv 2>/dev/null || true)
  [ -n "$out" ] && grep -q "Simulation\|Import terminé\|rien à importer\|Error\|Traceback" <<< "$out" && break
  sleep 30
done

{
  echo "### ${mode^} ($status)"
  echo '```'
  # Garde-fou : seuls les nombres et les libellés fixes sortent ; tout le reste est masqué.
  grep -E '^[[:space:]]*[{}]|^[[:space:]]*"[a-z_]+": [0-9]+,?$|^[[:space:]]*"[a-z_]+": \{$|^[[:space:]]*\},?$|^Simulation|^Import terminé|^Aucun document' <<< "$out" || echo "(journal indisponible)"
  echo '```'
} | tee -a "$GITHUB_STEP_SUMMARY"

[ "$status" = "Succeeded" ] || { echo "::error::l'exécution $exec_name s'est terminée en $status"; exit 1; }
