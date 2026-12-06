<#
.SYNOPSIS
  Crée l'application Entra « sylo-vps-routines » (routines du VPS, ADR-039 du dépôt sylo, story 6.9).

.DESCRIPTION
  Aucune couche Terraform de ce dépôt ne gère les applications Entra (pas de fournisseur azuread) : comme
  l'identité de l'API, celle-ci est créée par un script idempotent, lancé une fois par Killian.
    1. Application mono-tenant + principal de service « sylo-vps-routines ».
    2. Certificat PUBLIC de l'application (généré sur le VPS par install-routines.sh --gen-cert) : aucun secret client.
    3. Affectation du rôle d'application « Integration » de sylo-api (proposer, jamais écrire dans le CRM).
  Le droit d'envoi ACS est posé par Terraform (infra/sylo/email.tf, variable vps_routines_principal_id).
  Le script affiche l'identifiant d'objet du principal de service : à reporter dans cette variable.
  Prérequis : az connecté au tenant Sylo avec le droit de créer des applications et d'affecter des rôles.

.EXAMPLE
  ./create-vps-routines-app.ps1 -CertificatePem ./routines.pem
#>
[CmdletBinding(SupportsShouldProcess)]
param(
  [Parameter(Mandatory)] [string] $CertificatePem,
  [string] $DisplayName = "sylo-vps-routines",
  [string] $ApiAppId    = "87a494c0-f9bc-4801-86d0-048805513bb0",  # sylo-api (infra/sylo/variables.tf)
  [string] $RoleValue   = "Integration"
)
$ErrorActionPreference = "Stop"
if (-not (Test-Path $CertificatePem)) { throw "Certificat introuvable : $CertificatePem" }
if ((Get-Content $CertificatePem -Raw) -match "PRIVATE KEY") { throw "Fichier avec clé privée : fournir le certificat public seul." }

# 1. Application et principal de service (réutilisés s'ils existent).
$appId = az ad app list --display-name $DisplayName --query "[0].appId" -o tsv
if (-not $appId) { $appId = az ad app create --display-name $DisplayName --sign-in-audience AzureADMyOrg --query appId -o tsv }
$spId = az ad sp list --filter "appId eq '$appId'" --query "[0].id" -o tsv
if (-not $spId) { $spId = az ad sp create --id $appId --query id -o tsv }

# 2. Certificat public ajouté (--append : les certificats existants, donc la rotation, restent valables).
# --only-show-errors : Windows PowerShell 5.1 traiterait l'avertissement d'az (fin de certificat ajustée) comme une erreur.
az ad app credential reset --id $appId --cert "@$CertificatePem" --append --only-show-errors --output none

# 3. Rôle d'application Integration de sylo-api.
$api = az ad sp list --filter "appId eq '$ApiAppId'" --query "[0].{id:id, roleId:appRoles[?value=='$RoleValue'] | [0].id}" -o json | ConvertFrom-Json
if (-not $api.roleId) { throw "Rôle $RoleValue introuvable sur sylo-api" }
$already = az rest --method GET --url "https://graph.microsoft.com/v1.0/servicePrincipals/$spId/appRoleAssignments" `
  --query "value[?resourceId=='$($api.id)' && appRoleId=='$($api.roleId)'] | length(@)" -o tsv
if ([int]$already -eq 0) {
  # Corps passé par fichier : Windows PowerShell 5.1 retire les guillemets d'un JSON donné en argument.
  $bodyFile = New-TemporaryFile
  try {
    @{ principalId = $spId; resourceId = $api.id; appRoleId = $api.roleId } | ConvertTo-Json -Compress | Set-Content -Path $bodyFile -Encoding ascii
    az rest --method POST --url "https://graph.microsoft.com/v1.0/servicePrincipals/$spId/appRoleAssignments" `
      --headers "Content-Type=application/json" --body "@$bodyFile" --output none
  } finally { Remove-Item $bodyFile -Force -ErrorAction SilentlyContinue }
}

Write-Host "Application $DisplayName : ROUTINES_CLIENT_ID = $appId"
Write-Host "Principal de service (objet) pour Terraform vps_routines_principal_id : $spId"
