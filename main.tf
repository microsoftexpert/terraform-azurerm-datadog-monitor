###############################################################################
# Keystone: Datadog Monitor (Microsoft.Datadog/monitors)
#
# `datadog_organization` and `user` are required, single-instance blocks, so they
# are rendered directly; `datadog_organization` additionally carries secret values
# that must not flow through a for_each. `identity` and `timeouts` are optional, so
# they render as dynamic blocks driven by their (nullable) variables.
###############################################################################

resource "azurerm_datadog_monitor" "this" {
  name                = var.name
  resource_group_name = var.resource_group_name
  location            = var.location
  sku_name            = var.sku_name
  monitoring_enabled  = var.monitoring_enabled

  datadog_organization {
    api_key           = var.datadog_organization.api_key
    application_key   = var.datadog_organization.application_key
    enterprise_app_id = try(var.datadog_organization.enterprise_app_id, null)
    linking_auth_code = try(var.datadog_organization.linking_auth_code, null)
    linking_client_id = try(var.datadog_organization.linking_client_id, null)
    redirect_uri      = try(var.datadog_organization.redirect_uri, null)
  }

  user {
    name         = var.user.name
    email        = var.user.email
    phone_number = try(var.user.phone_number, null)
  }

  dynamic "identity" {
    for_each = var.identity != null ? [var.identity] : []
    content {
      type = identity.value.type
    }
  }

  tags = var.tags

  dynamic "timeouts" {
    for_each = var.timeouts != null ? [var.timeouts] : []
    content {
      create = try(timeouts.value.create, null)
      read   = try(timeouts.value.read, null)
      update = try(timeouts.value.update, null)
      delete = try(timeouts.value.delete, null)
    }
  }
}
