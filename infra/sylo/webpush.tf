resource "tls_private_key" "webpush_vapid" {
  algorithm   = "ECDSA"
  ecdsa_curve = "P256"

  lifecycle {
    prevent_destroy = true
  }
}

resource "azurerm_key_vault_secret" "webpush_vapid" {
  #checkov:skip=CKV_AZURE_41:Signing key without expiry.
  name         = "webpush-vapid-private-key"
  value        = tls_private_key.webpush_vapid.private_key_pem_pkcs8
  key_vault_id = local.lz.key_vault.id
  content_type = "application/x-pem-file"

  lifecycle {
    prevent_destroy = true
  }
}
