[CmdletBinding(SupportsShouldProcess)]
param(
  [Parameter(Mandatory)] [string] $CertificatePem,
  [string] $DisplayName = "sylo-vps-routines",
  [string] $ApiAppId    = "87a494c0-f9bc-4801-86d0-048805513bb0",
  [string] $RoleValue   = "Integration"
)
$ErrorActionPreference = "Stop"
if (-not (Test-Path $CertificatePem)) { throw "Certificat introuvable : $CertificatePem" }
if ((Get-Content $CertificatePem -Raw) -match "PRIVATE KEY") { throw "Fichier avec clé privée : fournir le certificat public seul." }

$appId = az ad app list --display-name $DisplayName --query "[0].appId" -o tsv
if (-not $appId) { $appId = az ad app create --display-name $DisplayName --sign-in-audience AzureADMyOrg --query appId -o tsv }
$spId = az ad sp list --filter "appId eq '$appId'" --query "[0].id" -o tsv
if (-not $spId) { $spId = az ad sp create --id $appId --query id -o tsv }

az ad app credential reset --id $appId --cert "@$CertificatePem" --append --only-show-errors --output none

$api = az ad sp list --filter "appId eq '$ApiAppId'" --query "[0].{id:id, roleId:appRoles[?value=='$RoleValue'] | [0].id}" -o json | ConvertFrom-Json
if (-not $api.roleId) { throw "Rôle $RoleValue introuvable sur sylo-api" }
$already = az rest --method GET --url "https://graph.microsoft.com/v1.0/servicePrincipals/$spId/appRoleAssignments" `
  --query "value[?resourceId=='$($api.id)' && appRoleId=='$($api.roleId)'] | length(@)" -o tsv
if ([int]$already -eq 0) {
  $bodyFile = New-TemporaryFile
  try {
    @{ principalId = $spId; resourceId = $api.id; appRoleId = $api.roleId } | ConvertTo-Json -Compress | Set-Content -Path $bodyFile -Encoding ascii
    az rest --method POST --url "https://graph.microsoft.com/v1.0/servicePrincipals/$spId/appRoleAssignments" `
      --headers "Content-Type=application/json" --body "@$bodyFile" --output none
  } finally { Remove-Item $bodyFile -Force -ErrorAction SilentlyContinue }
}

Write-Host "Application $DisplayName : ROUTINES_CLIENT_ID = $appId"
Write-Host "Principal de service (objet) pour Terraform vps_routines_principal_id : $spId"
