resource "azurerm_api_management" "lab" {
  #checkov:skip=CKV_AZURE_107:Pas d'injection VNet (coût réseau hors budget de lab)
  #checkov:skip=CKV_AZURE_174:Accès public nécessaire : chat-api l'appelle en HTTPS avec un jeton Entra vérifié
  name                = "apim-${local.project}-lab-${local.suffix}"
  resource_group_name = azurerm_resource_group.cluster.name
  location            = azurerm_resource_group.cluster.location
  publisher_name      = "azure-platform"
  publisher_email     = var.apim_publisher_email
  sku_name            = "Developer_1"

  tags = local.tags
}

resource "azurerm_api_management_api" "foundry" {
  name                  = "foundry"
  resource_group_name   = azurerm_api_management.lab.resource_group_name
  api_management_name   = azurerm_api_management.lab.name
  revision              = "1"
  display_name          = "Foundry (OpenAI v1)"
  path                  = "foundry"
  protocols             = ["https"]
  service_url           = var.foundry_endpoint
  subscription_required = false
}

resource "azurerm_api_management_api_operation" "chat_completions" {
  operation_id        = "chat-completions"
  api_name            = azurerm_api_management_api.foundry.name
  api_management_name = azurerm_api_management.lab.name
  resource_group_name = azurerm_api_management.lab.resource_group_name
  display_name        = "Chat completions"
  method              = "POST"
  url_template        = "/openai/v1/chat/completions"
}

resource "azurerm_api_management_api_policy" "foundry" {
  api_name            = azurerm_api_management_api.foundry.name
  api_management_name = azurerm_api_management.lab.name
  resource_group_name = azurerm_api_management.lab.resource_group_name

  xml_content = <<-XML
    <policies>
      <inbound>
        <base />
        <validate-azure-ad-token tenant-id="${data.azurerm_client_config.current.tenant_id}" header-name="Authorization" failed-validation-httpcode="401" output-token-variable-name="jwt">
          <client-application-ids>
            <application-id>${local.lz_aks.workload_identities.ai_chat.client_id}</application-id>
          </client-application-ids>
          <audiences>
            <audience>https://cognitiveservices.azure.com</audience>
          </audiences>
        </validate-azure-ad-token>
        <llm-token-limit counter-key="@(((Jwt)context.Variables[&quot;jwt&quot;]).Claims.GetValueOrDefault(&quot;appid&quot;, &quot;inconnu&quot;))" tokens-per-minute="${var.apim_tokens_per_minute}" estimate-prompt-tokens="true" remaining-tokens-header-name="x-ratelimit-remaining-tokens" />
      </inbound>
      <backend>
        <base />
      </backend>
      <outbound>
        <base />
      </outbound>
      <on-error>
        <base />
      </on-error>
    </policies>
  XML
}
