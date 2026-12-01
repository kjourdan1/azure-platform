#!/usr/bin/env bash
# Lance une exécution du job de migration avec la commande d'import, attend sa fin, puis
# recopie dans le résumé du run la sortie (des nombres seulement : --counts-only).
# Usage : sylo-import-run.sh [--dry-run]
#         sylo-import-run.sh --relire <exécution>...   (relit le journal d'exécutions passées)
# JOB_ID, LAW_ID et template.json sont préparés par le workflow.
set -euo pipefail

api="api-version=2024-03-01"

# Journal de la console d'une exécution, lu par l'API Log Analytics (l'extension az
# log-analytics n'existe qu'en préversion).
lire_journal() {
  local query="ContainerAppConsoleLogs_CL | where ContainerGroupName_s startswith '$1' | order by TimeGenerated asc | project Log_s"
  jq -nc --arg q "$query" '{query: $q}' > query.json
  az rest --method post --resource "https://api.loganalytics.io" \
    --url "https://api.loganalytics.io/v1/workspaces/${LAW_ID}/query" --body @query.json \
    --query "tables[0].rows[].[0]" -o tsv 2>/dev/null || true
}

# Garde-fou (dépôt public) : seuls les nombres et les libellés fixes sortent, tout le reste est masqué.
filtrer() {
  grep -E '^[[:space:]]*[{}]|^[[:space:]]*"[a-z_]+": [0-9]+,?$|^[[:space:]]*"[a-z_]+": \{$|^[[:space:]]*\},?$|^Simulation|^Import terminé|^Aucun document'
}

resumer() { # titre, journal
  {
    echo "### $1"
    echo '```'
    filtrer <<< "$2" || echo "(journal indisponible)"
    echo '```'
  } | tee -a "$GITHUB_STEP_SUMMARY"
}

if [ "${1:-}" = "--relire" ]; then
  shift
  for exec_name in "$@"; do
    resumer "Journal de $exec_name" "$(lire_journal "$exec_name")"
  done
  exit 0
fi

mode="copie"
extra='[]'
if [ "${1:-}" = "--dry-run" ]; then
  mode="simulation"
  extra='["--dry-run"]'
fi

# Le conteneur du job tel quel (image, variables, identité), avec la commande d'import.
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

# Quelques minutes d'ingestion dans Log Analytics.
out=""
for _ in $(seq 1 20); do
  out=$(lire_journal "$exec_name")
  [ -n "$out" ] && grep -q "Simulation\|Import terminé\|rien à importer\|Error\|Traceback" <<< "$out" && break
  sleep 30
done
resumer "${mode^} ($status)" "$out"

[ "$status" = "Succeeded" ] || { echo "::error::l'exécution $exec_name s'est terminée en $status"; exit 1; }
