[CmdletBinding(SupportsShouldProcess)]
param(
  [Parameter(Mandatory)] [string] $Mailbox,
  [string] $IdentityName  = "id-azpl-sylo-api-prd-frc-001",
  [string] $ResourceGroup = "rg-azpl-sylo-prd-frc-001",
  [string] $ScopeName     = "sylo-boite-sylo",
  [string] $KeyVault      = "kv-azpl-sylo-prd-frc-001"
)
$ErrorActionPreference = "Stop"

$mi = az identity show --name $IdentityName --resource-group $ResourceGroup --query "{appId:clientId, objectId:principalId}" -o json | ConvertFrom-Json
if (-not $mi.appId) { throw "Identité $IdentityName introuvable dans $ResourceGroup" }

az keyvault secret set --vault-name $KeyVault --name sylo-mailbox --value $Mailbox --content-type text/plain --output none

Connect-ExchangeOnline -ShowBanner:$false

$sp = Get-ServicePrincipal -Identity $mi.appId -ErrorAction SilentlyContinue
if (-not $sp) {
  $sp = New-ServicePrincipal -AppId $mi.appId -ObjectId $mi.objectId -DisplayName $IdentityName
}

$recipient = Get-Recipient -Identity $Mailbox
$filter = "PrimarySmtpAddress -eq '$($recipient.PrimarySmtpAddress)'"
if (-not (Get-ManagementScope -Identity $ScopeName -ErrorAction SilentlyContinue)) {
  New-ManagementScope -Name $ScopeName -RecipientRestrictionFilter $filter | Out-Null
}

foreach ($role in "Application Mail.ReadWrite", "Application Mail.Send", "Application Calendars.Read", "Application Calendars.ReadWrite") {
  $name = "sylo-api - $role"
  if (-not (Get-ManagementRoleAssignment -Identity $name -ErrorAction SilentlyContinue)) {
    New-ManagementRoleAssignment -Name $name -Role $role -App $sp.AppId -CustomResourceScope $ScopeName | Out-Null
  }
}

Test-ServicePrincipalAuthorization -Identity $sp.AppId -Resource $Mailbox | Format-Table RoleName, InScope
Write-Host "Vérifier aussi qu'une autre boîte répond InScope = False :"
Write-Host "  Test-ServicePrincipalAuthorization -Identity $($sp.AppId) -Resource <autre boîte>"
