<#
.SYNOPSIS
  Crée l'application Entra « sylo-claude-connector » : client OAuth du connecteur Sylo dans l'app Claude (brique 1, dépôt sylo).

.DESCRIPTION
  Idempotent, lancé une fois par Killian (pas de fournisseur azuread dans ce dépôt) :
    1. Scope délégué « mcp.access » exposé par sylo-api (ajouté s'il manque).
    2. Application confidentielle mono-tenant « sylo-claude-connector », redirections claude.ai
       (https://claude.com/docs/connectors/building/authentication), permission déléguée mcp.access + consentement admin.
    3. Secret client 12 mois rangé dans Key Vault (claude-connector-secret) ; jamais affiché.
    4. Vérifie que l'utilisateur a le rôle Owner de sylo-api (le jeton délégué porte les rôles de l'utilisateur).
  Prérequis : $env:AZURE_CONFIG_DIR = "$env:USERPROFILE\.azure-sylo" ; az connecté au tenant Sylo.

.EXAMPLE
  ./create-claude-connector-app.ps1
#>
[CmdletBinding()]
param(
  [string] $DisplayName = "sylo-claude-connector",
  [string] $ApiAppId    = "87a494c0-f9bc-4801-86d0-048805513bb0",  # sylo-api (infra/sylo/variables.tf)
  [string] $ScopeValue  = "mcp.access",
  [string] $VaultName   = "kv-azpl-sylo-prd-frc-001",
  [string] $SecretName  = "claude-connector-secret",
  [string] $OwnerUpn    = "kjourdan@sylo.sh",
  [string[]] $RedirectUris = @("https://claude.ai/api/mcp/auth_callback", "https://claude.com/api/mcp/auth_callback")
)
$ErrorActionPreference = "Stop"

function Invoke-GraphPatch([string] $Url, $Body) {
  # Corps passé par fichier : Windows PowerShell 5.1 retire les guillemets d'un JSON donné en argument.
  $f = New-TemporaryFile
  try {
    $Body | ConvertTo-Json -Depth 10 -Compress | Set-Content -Path $f -Encoding utf8
    az rest --method PATCH --url $Url --headers "Content-Type=application/json" --body "@$f" --output none
  } finally { Remove-Item $f -Force -ErrorAction SilentlyContinue }
}

# 1. Scope mcp.access sur sylo-api.
$api = az ad app show --id $ApiAppId -o json | ConvertFrom-Json
$scope = $api.api.oauth2PermissionScopes | Where-Object value -eq $ScopeValue
if (-not $scope) {
  $scope = [pscustomobject]@{
    id = [guid]::NewGuid().ToString(); value = $ScopeValue; type = "User"; isEnabled = $true
    adminConsentDisplayName = "Accès MCP à Sylo"; adminConsentDescription = "Le connecteur Claude appelle le serveur MCP de Sylo au nom de l'utilisateur."
    userConsentDisplayName  = "Accès MCP à Sylo"; userConsentDescription  = "Claude appelle Sylo en votre nom."
  }
  $scopes = @($api.api.oauth2PermissionScopes) + $scope
  Invoke-GraphPatch "https://graph.microsoft.com/v1.0/applications/$($api.id)" @{ api = @{ oauth2PermissionScopes = $scopes } }
}

# 2. Application du connecteur.
$appId = az ad app list --display-name $DisplayName --query "[0].appId" -o tsv
if (-not $appId) { $appId = az ad app create --display-name $DisplayName --sign-in-audience AzureADMyOrg --query appId -o tsv }
$app = az ad app show --id $appId -o json | ConvertFrom-Json
Invoke-GraphPatch "https://graph.microsoft.com/v1.0/applications/$($app.id)" @{
  web = @{ redirectUris = $RedirectUris }
  requiredResourceAccess = @(@{ resourceAppId = $ApiAppId; resourceAccess = @(@{ id = $scope.id; type = "Scope" }) })
}
$spId = az ad sp list --filter "appId eq '$appId'" --query "[0].id" -o tsv
if (-not $spId) { $spId = az ad sp create --id $appId --query id -o tsv }
az ad app permission admin-consent --id $appId --only-show-errors

# 3. Secret dans Key Vault seulement (--append : la rotation garde l'ancien valable jusqu'au retrait).
$secret = az ad app credential reset --id $appId --display-name "claude.ai" --years 1 --append --only-show-errors --query password -o tsv
az keyvault secret set --vault-name $VaultName --name $SecretName --value $secret --expires ((Get-Date).AddYears(1).ToString("yyyy-MM-ddTHH:mm:ssZ")) --output none
Remove-Variable secret

# 4. Rôle Owner de l'utilisateur sur sylo-api (vérification seule).
$apiSp = az ad sp list --filter "appId eq '$ApiAppId'" --query "[0].{id:id, roleId:appRoles[?value=='Owner'] | [0].id}" -o json | ConvertFrom-Json
$userId = az ad user show --id $OwnerUpn --query id -o tsv
$has = az rest --method GET --url "https://graph.microsoft.com/v1.0/users/$userId/appRoleAssignments" `
  --query "value[?resourceId=='$($apiSp.id)' && appRoleId=='$($apiSp.roleId)'] | length(@)" -o tsv
if ([int]$has -eq 0) { Write-Warning "$OwnerUpn n'a pas le rôle Owner de sylo-api : le connecteur sera refusé (403)." }

Write-Host "Client ID du connecteur (à coller dans claude.ai) : $appId"
Write-Host "Secret : Key Vault $VaultName / $SecretName  (az keyvault secret show --vault-name $VaultName -n $SecretName --query value -o tsv)"
