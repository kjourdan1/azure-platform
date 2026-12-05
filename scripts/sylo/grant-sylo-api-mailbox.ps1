<#
.SYNOPSIS
  Donne à l'identité managée de l'API Sylo l'accès Graph à la seule boîte Sylo (ADR-007 amendé le 03/12).

.DESCRIPTION
  « RBAC for Applications » d'Exchange Online : les droits sont attribués par Exchange, limités à une
  étendue de gestion qui ne contient que la boîte Sylo. Aucune permission Graph Mail.* ni Calendars.*
  au niveau du tenant (NFR-003), donc rien à consentir dans Entra.
    - Application Mail.ReadWrite : création de brouillons (story 4.6). Jamais Mail.Send.
    - Application Calendars.Read : absences pour le CRA (story 4.1).
    - Application Calendars.ReadWrite : échéances écrites dans le calendrier Sylo (story 4.7),
      puis variable Terraform calendar_write_enabled à true.

  Ensuite : passer la variable Terraform sylo_mailbox_enabled à true (infra/sylo).
  À lancer une fois par un administrateur Exchange (module ExchangeOnlineManagement, PowerShell 7).
  Idempotent : relançable sans effet de bord.

.EXAMPLE
  ./grant-sylo-api-mailbox.ps1 -Mailbox <adresse de la boîte Sylo>
#>
[CmdletBinding(SupportsShouldProcess)]
param(
  [Parameter(Mandatory)] [string] $Mailbox,
  [string] $IdentityName  = "id-azpl-sylo-api-prd-frc-001",
  [string] $ResourceGroup = "rg-azpl-sylo-prd-frc-001",
  [string] $ScopeName     = "sylo-boite-sylo",
  [string] $KeyVault      = "kv-azpl-sylo-prd-frc-001"
)
$ErrorActionPreference = "Stop"

# 1. Identifiants de l'identité managée (appId = clientId, objectId du principal de service).
$mi = az identity show --name $IdentityName --resource-group $ResourceGroup --query "{appId:clientId, objectId:principalId}" -o json | ConvertFrom-Json
if (-not $mi.appId) { throw "Identité $IdentityName introuvable dans $ResourceGroup" }

# 1 bis. Adresse de la boîte lue par l'API (secret Key Vault, jamais dans ce dépôt public).
az keyvault secret set --vault-name $KeyVault --name sylo-mailbox --value $Mailbox --content-type text/plain --output none

Connect-ExchangeOnline -ShowBanner:$false

# 2. Principal de service connu d'Exchange.
$sp = Get-ServicePrincipal -Identity $mi.appId -ErrorAction SilentlyContinue
if (-not $sp) {
  $sp = New-ServicePrincipal -AppId $mi.appId -ObjectId $mi.objectId -DisplayName $IdentityName
}

# 3. Étendue de gestion : uniquement la boîte Sylo.
$recipient = Get-Recipient -Identity $Mailbox
$filter = "PrimarySmtpAddress -eq '$($recipient.PrimarySmtpAddress)'"
if (-not (Get-ManagementScope -Identity $ScopeName -ErrorAction SilentlyContinue)) {
  New-ManagementScope -Name $ScopeName -RecipientRestrictionFilter $filter | Out-Null
}

# 4. Rôles d'application limités à cette étendue.
foreach ($role in "Application Mail.ReadWrite", "Application Calendars.Read", "Application Calendars.ReadWrite") {
  $name = "sylo-api - $role"
  if (-not (Get-ManagementRoleAssignment -Identity $name -ErrorAction SilentlyContinue)) {
    New-ManagementRoleAssignment -Name $name -Role $role -App $sp.AppId -CustomResourceScope $ScopeName | Out-Null
  }
}

# 5. Contrôle : accès accordé sur la boîte Sylo, refusé sur une autre boîte.
Test-ServicePrincipalAuthorization -Identity $sp.AppId -Resource $Mailbox | Format-Table RoleName, InScope
Write-Host "Vérifier aussi qu'une autre boîte répond InScope = False :"
Write-Host "  Test-ServicePrincipalAuthorization -Identity $($sp.AppId) -Resource <autre boîte>"
