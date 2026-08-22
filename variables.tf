###############################################################################
# Primary identity
###############################################################################

variable "name" {
  description = <<-EOT
    Name of the Datadog Monitor (the `Microsoft.Datadog/monitors` ARM resource).

    Immutable: changing this forces a new Datadog Monitor to be created. A
    replacement is not a rename -- the old monitor is destroyed and a new one is
    created, and on the pay-as-you-go SKU that means a NEW Datadog organization
    while the old one is left behind (destroying the Azure resource stops Azure
    data forwarding and Marketplace billing, but does not delete the Datadog
    organization or anything already stored in it).

    The provider enforces `^[a-zA-Z0-9_-]{2,32}$`: 2 to 32 characters, ASCII
    letters, digits, underscore and hyphen only. The regex is case-sensitive but
    accepts both cases, so mixed case is legal. No dots, no spaces, no unicode --
    a fully-qualified name or a resource ID is rejected. This is a schema
    validator, so it refuses a bad value at `terraform plan` with no credentials and no
    Azure call.
  EOT
  type        = string

  validation {
    condition     = can(regex("^[a-zA-Z0-9_-]{2,32}$", var.name))
    error_message = "name must match ^[a-zA-Z0-9_-]{2,32}$ -- 2 to 32 characters, ASCII letters, digits, underscore and hyphen only. This mirrors the check the provider applies to azurerm_datadog_monitor.name."
  }
}

###############################################################################
# Required placement
###############################################################################

variable "resource_group_name" {
  description = <<-EOT
    Name of the existing Resource Group the Datadog Monitor is created in.
    This module does not create the resource group; supply an existing one.

    Immutable: changing this forces a new Datadog Monitor to be created. The
    force-new flag does not come from the resource file -- it comes from the
    shared resource-group-name schema helper, which also applies Azure's own
    name rules: 1 to 90 characters, only letters, digits, hyphen, underscore,
    period and parentheses, and no trailing period.

    Pass the resource group NAME, not its resource ID. An ID contains `/`, which
    the character rule rejects.
  EOT
  type        = string

  validation {
    condition     = length(var.resource_group_name) > 0 && length(var.resource_group_name) <= 90
    error_message = "resource_group_name must be between 1 and 90 characters long."
  }

  validation {
    condition     = can(regex("^[-0-9A-Za-z_.()]+$", var.resource_group_name)) && !endswith(var.resource_group_name, ".")
    error_message = "resource_group_name may contain only letters, digits, hyphen, underscore, period and parentheses, and may not end with a period. A value containing \"/\" is a resource ID, not a name."
  }
}

variable "location" {
  description = <<-EOT
    Azure Region for the Datadog Monitor.

    Microsoft documents ONE supported deployment region for the Azure Native
    Datadog integration: West US 2. That is a platform constraint this module
    cannot see and deliberately does not enforce, because published region
    availability changes and a hard rejection here would also block
    `terraform destroy` for anyone who already owns a monitor elsewhere. If you
    pick another region the create call fails at apply, not at plan.

    Case and spacing do not matter: the provider normalizes the value by
    lowercasing it and stripping spaces, so "West US 2" and "westus2" are the
    same value and produce no diff.

    The provider's region validator only has a list to check against once it has
    queried the subscription, so an invalid region is NOT caught by
    `terraform validate`.

    Immutable: changing this forces a new Datadog Monitor to be created.
  EOT
  type        = string

  validation {
    condition     = length(trimspace(var.location)) > 0 && !strcontains(var.location, "/")
    error_message = "location must be a non-empty Azure region name such as \"westus2\" or \"West US 2\". A value containing \"/\" is a resource ID, not a region."
  }
}

variable "sku_name" {
  description = <<-EOT
    Marketplace plan SKU for the Datadog Monitor.

      - "Linked"          -> link to an existing Datadog organization.
      - "payg_v3_Monthly" -> create a new pay-as-you-go Datadog organization.
      - For a private offer, use the SKU name provided by your Datadog account team.

    The matching Datadog offer must already be subscribed to in Azure Marketplace;
    an unsubscribed offer fails at apply. Azure free credits and most free-trial
    offers cannot pay for Marketplace third-party offers, so a subscription with
    only free credit cannot create this resource at all.

    This field is NOT force-new. It is one of only three things the provider's
    update path can change (the others are `monitoring_enabled` and `tags`), and
    it is sent as a plan change on the existing monitor.

    THE TRAP: the provider attaches a diff-suppression function to this field
    whose first rule is "if the newly configured value is exactly `Linked`,
    suppress the diff". At create the API accepts `Linked` and then returns the
    concrete plan it resolved to, which is what lands in state. So while your
    configuration says `Linked`:

      - no SKU change is ever planned, whatever the API reports;
      - a plan change made outside Terraform is never surfaced as drift;
      - `terraform plan` looks clean even when the billed plan has moved.

    Read the `effective_sku_name` output to see the concrete plan actually in
    force, and `sku_changes_are_suppressed` to see whether you are in this state.

    There is no closed value set: the provider applies NO validation to this
    field, so this module does not either -- private-offer SKU names are
    account-specific and are not published anywhere this module can read.
  EOT
  type        = string

  validation {
    condition     = length(trimspace(var.sku_name)) > 0
    error_message = "sku_name must not be empty. Use \"Linked\" to link an existing Datadog organization, \"payg_v3_Monthly\" for the public pay-as-you-go plan, or the SKU name supplied with your private offer."
  }

  validation {
    condition     = var.sku_name == "Linked" || lower(trimspace(var.sku_name)) != "linked"
    error_message = "sku_name for the linked plan must be spelled exactly \"Linked\". The provider's diff-suppression compares this value literally, so a differently-cased spelling would silently lose the suppression and produce a permanent plan diff."
  }
}

###############################################################################
# Required blocks
###############################################################################

variable "datadog_organization" {
  description = <<-EOT
    Datadog organization association (a required, single `datadog_organization` block).

    EVERY field in this block is force-new: `api_key`, `application_key`,
    `enterprise_app_id`, `linking_auth_code`, `linking_client_id` and
    `redirect_uri`. Rotating a key by editing this block REPLACES the monitor;
    it does not update it in place. The ARM update payload has no organization
    section at all, so there is no in-place path even in principle.

    SECURITY: `api_key`, `application_key`, `linking_auth_code` and
    `linking_client_id` are marked sensitive by the provider. This whole variable
    is marked sensitive so the values do not surface in plan output or CLI logs.
    Marking a value sensitive REDACTS IT FROM PLAN OUTPUT AND DOES NOT ENCRYPT
    STATE -- these keys are written to the state file in plaintext. The control
    that matters is an encrypted, access-controlled remote backend, never a local
    state file in a repository. Provision the keys out of band and pass them by
    reference (for example a Key Vault secret resolved in the root module).

    DRIFT: the provider's read function does NOT fetch these four secrets back
    from Azure. It copies them out of the prior state and writes them straight
    back, so rotating the keys inside Datadog produces no drift, no diff and no
    warning here. Only `enterprise_app_id`, `redirect_uri` and the computed
    organization name and id are genuinely read from the API. Because the values
    are never re-read, a Terraform plan does not need permission to read them
    from Azure -- but anyone who can read the state file has the keys.

    Linking an existing organization only works against the Datadog US3 site
    (us3.datadoghq.com). An organization on US1, US5, EU1, AP1 or any other site
    cannot be linked to an Azure subscription through this integration; create a
    new organization instead. A subscription that is already linked to an
    organization cannot be linked to that same organization again through a
    second Datadog resource.

      api_key           = Datadog API key (secret, required, force-new).
      application_key   = Datadog application key (secret, required, force-new).
      enterprise_app_id = ID of the Microsoft Entra enterprise application used for
                          single sign-on (optional, force-new). The provider applies
                          no format check to this field. Configuring SSO also needs a
                          directory role (Cloud Application Administrator, Application
                          Administrator, or ownership of the service principal) that
                          no Azure RBAC role on this resource grants.
      linking_auth_code = Auth code used to link an existing organization (secret,
                          optional, force-new).
      linking_client_id = Client ID used to link an existing organization (secret,
                          optional, force-new).
      redirect_uri      = Redirect URI used for linking (optional, force-new). The
                          provider applies no format check, so a malformed URI is
                          accepted here and rejected (or ignored) downstream.

    The provider does not require `linking_auth_code` and `linking_client_id` to
    be supplied together, and does not document a pairing rule, so this module
    does not invent one. Supplying one without the other is accepted at plan.
  EOT
  type = object({
    api_key           = string
    application_key   = string
    enterprise_app_id = optional(string)
    linking_auth_code = optional(string)
    linking_client_id = optional(string)
    redirect_uri      = optional(string)
  })
  sensitive = true

  validation {
    condition     = length(trimspace(var.datadog_organization.api_key)) > 0
    error_message = "datadog_organization.api_key must not be empty. The provider applies no check to this field, so an empty value (a Key Vault lookup that resolved to nothing, for example) reaches the Datadog API and fails there instead of at plan."
  }

  validation {
    condition     = length(trimspace(var.datadog_organization.application_key)) > 0
    error_message = "datadog_organization.application_key must not be empty. The provider applies no check to this field, so an empty value reaches the Datadog API and fails there instead of at plan."
  }
}

variable "user" {
  description = <<-EOT
    Contact for the Datadog organization admin (a required, single `user` block).

    Every field in this block is force-new. Changing the contact REPLACES the
    monitor, which on the pay-as-you-go SKU means a new Datadog organization.
    Bind this to a role mailbox or a distribution list rather than an individual,
    because the only supported way to change it later is to destroy and recreate.

    DRIFT: the provider's read function never writes this block back to state at
    all. Consequences, both real:
      - the contact cannot drift -- changing it in Datadog produces no diff here;
      - after `terraform import`, state holds no `user` block, so the first plan
        against an imported monitor shows a full REPLACEMENT rather than an
        in-place fix. Import this resource with care.

    Field rules, mirrored from the provider's own validators (all of which run at
    `terraform validate`, offline):
      name         = display name of the contact user (required). 1 to 50
                     characters. The provider's own error message on this check
                     says "less than 40", which is wrong -- the code checks 50.
      email        = email Datadog uses to contact the organization admin
                     (required). Must match
                     ^[A-Za-z0-9._%+-]+@(?:[A-Za-z0-9-]+[.])+[A-Za-z]{2,}$ --
                     a stricter rule than a general-purpose email parser: the
                     domain must contain at least one dot and end in two or more
                     letters, and display-name forms such as "Ops <ops@x.com>"
                     are rejected.
      phone_number = phone number Datadog uses to contact the admin (optional).
                     40 characters maximum. The provider counts BYTES; this
                     module counts characters, which is never stricter, so a
                     value this module accepts may still be refused by the
                     provider if it contains multi-byte characters.
  EOT
  type = object({
    name         = string
    email        = string
    phone_number = optional(string)
  })

  validation {
    condition     = length(var.user.name) > 0 && length(var.user.name) <= 50
    error_message = "user.name must be between 1 and 50 characters. The provider's own error message for this check misstates the limit as 40; the code enforces 50."
  }

  validation {
    condition     = can(regex("^[A-Za-z0-9._%+-]+@(?:[A-Za-z0-9-]+[.])+[A-Za-z]{2,}$", var.user.email))
    error_message = "user.email must match ^[A-Za-z0-9._%+-]+@(?:[A-Za-z0-9-]+[.])+[A-Za-z]{2,}$ -- the exact regex the provider applies. The domain needs at least one dot and a two-letter-or-longer suffix, and a display-name form such as \"Ops <ops@example.com>\" is not accepted."
  }

  validation {
    condition     = var.user.phone_number == null ? true : length(var.user.phone_number) <= 40
    error_message = "user.phone_number must be 40 characters or fewer. The provider measures this limit in bytes, so a value with multi-byte characters can pass here and still be refused by the provider."
  }
}

###############################################################################
# Optional configuration (secure defaults)
###############################################################################

variable "monitoring_enabled" {
  description = <<-EOT
    Whether Azure platform metric and log collection is active for the monitor.
    Maps to the ARM monitoring status: `true` sends Enabled, `false` sends
    Disabled. Defaults to true so the empty call produces an observing monitor.

    This is NOT force-new and is one of the three fields the provider's update
    path can change in place.

    SETTING THIS TO FALSE DOES NOT STOP THE BILL. It stops the flow of Azure
    platform metrics and logs into Datadog. Microsoft documents that billing
    continues for Datadog services unrelated to Azure metric and log collection
    -- APM, infrastructure agents, and log indexing inside Datadog. If the intent
    is to stop being charged, destroy the resource; if the intent is to stop
    Azure telemetry leaving the subscription, this flag is the right control.
  EOT
  type        = bool
  default     = true
}

variable "identity" {
  description = <<-EOT
    Managed identity for the Datadog Monitor. Defaults to a system-assigned
    identity so the empty call prefers a platform-managed identity over embedded
    credentials. Set to null to omit the identity block entirely (not recommended).

      type = identity type. The provider accepts ONLY "SystemAssigned", checked
             case-sensitively, so "systemassigned" is rejected. There is no
             user-assigned option on this resource.

    THE TRAP: this field is not marked force-new, but the ARM update payload the
    provider builds has no identity section whatsoever. So a change to `identity`
    after creation plans as a benign in-place update, sends nothing to Azure,
    and reappears on the next plan and every plan after it. It never converges.
    Treat the identity as fixed at create time and decide before the first apply;
    the only way to change it is to replace the monitor.

    THE IDENTITY ALONE GRANTS NOTHING. Azure platform metrics only reach Datadog
    once this principal holds the Monitoring Reader role at the scope being
    monitored, and that role assignment is not created by this module. Without
    it, the monitor provisions cleanly, reports no error, and silently collects
    no metrics. Feed `identity_principal_id` into a role-assignment module.
  EOT
  type = object({
    type = optional(string, "SystemAssigned")
  })
  default = {
    type = "SystemAssigned"
  }
  validation {
    condition     = var.identity == null || contains(["SystemAssigned"], try(var.identity.type, ""))
    error_message = "identity.type must be \"SystemAssigned\" (the only value the provider accepts for this resource, matched case-sensitively)."
  }
}

###############################################################################
# Universal tail
###############################################################################

variable "tags" {
  description = <<-EOT
    Tags to apply to the Datadog Monitor. Updatable in place -- tags are one of
    the three fields the provider's update path can change.

    Azure's own limits, enforced by the provider's shared tag schema: at most 50
    tags, a key of at most 512 characters, and a value of at most 256 characters.
    The provider measures both lengths in bytes; this module measures characters,
    which is never stricter.
  EOT
  type        = map(string)
  default     = {}

  validation {
    condition     = length(var.tags) <= 50
    error_message = "tags may contain at most 50 entries -- the Azure Resource Manager limit the provider enforces."
  }

  validation {
    condition     = alltrue([for k, v in var.tags : length(k) <= 512 && length(v) <= 256])
    error_message = "each tags key must be 512 characters or fewer and each value 256 characters or fewer -- the Azure Resource Manager limits the provider enforces."
  }
}

variable "timeouts" {
  description = <<-EOT
    Optional create/read/update/delete timeouts (e.g. "30m"). All four are real
    on this resource -- each operation runs under its own timeout.
      create = defaults to 30 minutes when omitted.
      read   = defaults to 5 minutes when omitted.
      update = defaults to 30 minutes when omitted.
      delete = defaults to 30 minutes when omitted.

    The update timeout only ever covers a change to `sku_name`,
    `monitoring_enabled` or `tags`; every other input on this module is
    force-new and runs under the delete-then-create pair instead.

    Terraform's object type conversion SILENTLY DISCARDS keys that are not
    declared here. A misspelled key such as `deleted = "30m"` is dropped with no
    error and no warning, and the default applies.
  EOT
  type = object({
    create = optional(string)
    read   = optional(string)
    update = optional(string)
    delete = optional(string)
  })
  default = null
}
