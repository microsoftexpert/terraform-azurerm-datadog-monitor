###############################################################################
# Primary identity
###############################################################################

output "id" {
  description = "The Azure Resource ID of the Datadog Monitor (/subscriptions/.../resourceGroups/.../providers/Microsoft.Datadog/monitors/<name>). Use this as the scope for diagnostic settings, management locks and role assignments on the monitor itself."
  value       = azurerm_datadog_monitor.this.id
}

output "name" {
  description = "The name of the Datadog Monitor."
  value       = azurerm_datadog_monitor.this.name
}


output "location" {
  description = "Azure region the resource is deployed in, in the canonical form Azure uses. Read from the resource rather than echoed back from var.location: the provider normalises region names, so a caller writing East US and a caller writing eastus both get eastus here. Emitted so a composition can place dependent resources in the same region without re-deriving it."
  value       = azurerm_datadog_monitor.this.location
}
###############################################################################
# The Datadog side of the association
###############################################################################

output "datadog_organization_id" {
  description = <<-EOT
    The id of the Datadog organization this monitor is associated with, as
    reported by Azure. Read this rather than inferring the organization from the
    inputs: on the "Linked" plan the organization is chosen by the credentials in
    `datadog_organization`, and nothing in the configuration names it.
  EOT
  value       = try(azurerm_datadog_monitor.this.datadog_organization[0].id, null)
}

output "datadog_organization_name" {
  description = <<-EOT
    The name of the Datadog organization created or linked by this monitor, as
    reported by Azure. This is the single most useful check that a link landed
    where it was meant to: the configuration carries only keys, not an
    organization name, so an apply against the wrong Datadog organization
    succeeds silently and looks identical in the plan.
  EOT
  value       = try(azurerm_datadog_monitor.this.datadog_organization[0].name, null)
}

output "effective_sku_name" {
  description = <<-EOT
    The Marketplace plan SKU actually in force, as returned by Azure and stored
    in state. This is NOT necessarily what was configured. Creating with
    `sku_name = "Linked"` sends the literal string "Linked" and Azure resolves it
    to the concrete plan of the organization that was linked, which is what lands
    here. This output is the only place the concrete plan is visible.
  EOT
  value       = azurerm_datadog_monitor.this.sku_name
}

output "sku_changes_are_suppressed" {
  description = <<-EOT
    True while the configured `sku_name` is exactly "Linked".

    The provider attaches a diff-suppression function to `sku_name` that returns
    "no change" for any plan in which the newly configured value is "Linked".
    While that is the case, Terraform will never plan a SKU change and will never
    report a plan change made outside Terraform as drift, however far the billed
    plan moves. `terraform plan` stays clean and says nothing.

    This is a plan-time fact that is invisible in the plan itself, which is why
    it is emitted rather than documented. Compare `effective_sku_name` against
    what you expect to be paying for, on a schedule, while this is true.
  EOT
  value       = var.sku_name == "Linked"
}

output "marketplace_subscription_status" {
  description = <<-EOT
    Marketplace subscription status of the monitor, as reported by Azure. The
    documented values are "Active", "Provisioning", "Suspended" and
    "Unsubscribed"; the provider passes any other value through unchanged rather
    than failing, so treat this as an open set.

    Anything other than "Active" means the Datadog offer behind this monitor has
    a billing or subscription problem. A monitor whose Marketplace subscription
    is Suspended or Unsubscribed still exists as an Azure resource and still
    plans cleanly -- the status is the only signal.
  EOT
  value       = azurerm_datadog_monitor.this.marketplace_subscription_status
}

###############################################################################
# Managed identity
###############################################################################

output "identity_principal_id" {
  description = <<-EOT
    Principal ID of the monitor's system-assigned managed identity, or null when
    no identity is configured. Bind a Monitoring Reader role assignment to this
    principal, at the scope you want monitored, or Azure platform metrics never
    reach Datadog.
  EOT
  value       = try(azurerm_datadog_monitor.this.identity[0].principal_id, null)
}

output "identity_tenant_id" {
  description = "Tenant ID of the monitor's system-assigned managed identity, or null when no identity is configured."
  value       = try(azurerm_datadog_monitor.this.identity[0].tenant_id, null)
}

output "requires_monitoring_reader_role_assignment" {
  description = <<-EOT
    Always true. The monitor's managed identity grants nothing on its own. Azure
    platform metrics only flow once that principal holds the Monitoring Reader
    role at the scope being monitored, and this module does not create that role
    assignment.

    The failure mode is silent: the monitor provisions successfully, its status
    reads Active, `terraform plan` is clean, and no metrics ever appear in
    Datadog. Microsoft's own troubleshooting guide lists a missing Monitoring
    Reader assignment as the cause of "metrics aren't appearing in Datadog".
  EOT
  value       = true
}

output "identity_is_fixed_at_create" {
  description = <<-EOT
    Always true. `identity` is not marked force-new, but the ARM update payload
    the provider builds carries no identity section at all -- only SKU,
    monitoring status and tags can be updated.

    So a change to `identity` after creation plans as an in-place update, sends
    nothing to Azure, and comes back on the next plan and every plan after it.
    It never converges and it never errors. The only way to change the identity
    is to replace the monitor.
  EOT
  value       = true
}

###############################################################################
# Facts that are consequential, invisible in state, and inferable from nothing
###############################################################################

output "api_keys_are_not_refreshed_from_azure" {
  description = <<-EOT
    Always true. The provider's read function does not fetch `api_key`,
    `application_key`, `linking_auth_code` or `linking_client_id` back from
    Azure. It copies them out of the prior state and writes them straight back.

    Two consequences. First, rotating those keys inside Datadog produces no
    drift, no diff and no warning here -- Terraform will keep asserting the old
    values are current indefinitely. Second, a Terraform refresh does not need
    permission to read the keys from Azure, so plan access is not itself
    credential access on this resource; read access to the STATE FILE is. The
    keys are in state in plaintext, because marking a value sensitive redacts it
    from plan output and does not encrypt state.

    Rotating the keys through this module is a force-new operation: every field
    of `datadog_organization` replaces the monitor.
  EOT
  value       = true
}

output "user_contact_is_not_read_back" {
  description = <<-EOT
    Always true. The provider's read function never writes the `user` block to
    state. Two consequences, both real.

    The admin contact cannot drift: changing it in Datadog produces no diff here.

    And after `terraform import`, state holds no `user` block at all, so the
    first plan against an imported monitor shows a full REPLACEMENT rather than
    an in-place correction -- every field of `user` is force-new. Importing an
    existing Datadog monitor into this module is not a no-op plan.
  EOT
  value       = true
}

output "billing_continues_when_monitoring_disabled" {
  description = <<-EOT
    Always true. Setting `monitoring_enabled = false` stops the flow of Azure
    platform metrics and logs into Datadog. It does not stop the bill.

    Microsoft documents that billing continues for Datadog services unrelated to
    Azure metric and log collection -- APM, infrastructure agents, and log
    indexing inside Datadog. Nothing in Terraform state or plan output reflects
    that ongoing charge. To stop being charged through Azure Marketplace,
    destroy the resource.
  EOT
  value       = true
}

output "destroy_leaves_datadog_organization_intact" {
  description = <<-EOT
    Always true. Destroying this resource stops Azure data forwarding and stops
    billing through Azure Marketplace. It does NOT delete the Datadog
    organization or any data already stored in Datadog -- that lives on the
    Datadog SaaS platform, which Terraform does not manage.

    This matters most on a REPLACEMENT rather than a destroy. Nearly every input
    on this module is force-new, and on the pay-as-you-go SKU a replacement
    creates a brand new Datadog organization while leaving the previous one
    behind, unmanaged and unreferenced. The plan shows one resource being
    replaced; it does not show the orphan. Deleting the leftover organization,
    and anything retained under a data-retention agreement, is a manual step in
    the Datadog portal.
  EOT
  value       = true
}
