# ☁️ Azure **Datadog Monitor** Terraform Module

> Provisions a hardened Azure Datadog Monitor (`Microsoft.Datadog/monitors`) — the resource that links an Azure subscription to a Datadog organization and streams platform metrics and logs into Datadog. Targets `hashicorp/azurerm ~> 4.0`.

[![Terraform](https://img.shields.io/badge/Terraform-%3E%3D%201.12.0-7B42BC?logo=terraform&logoColor=white)](https://developer.hashicorp.com/terraform)
[![azurerm](https://img.shields.io/badge/azurerm-~%3E%204.0-0078D4?logo=microsoftazure&logoColor=white)](https://registry.terraform.io/providers/hashicorp/azurerm/latest)
[![Module Version](https://img.shields.io/badge/module-v1.0.0-1F6FEB)](#)
[![Type](https://img.shields.io/badge/type-standalone-8957E5)](#)
[![Resources](https://img.shields.io/badge/resources-1%20resource%20%C2%B7%204%20blocks-2E7D32)](#)

---

## 🧩 Overview

- 🛰️ Creates a single **Datadog Monitor** (`azurerm_datadog_monitor`) that connects an Azure subscription to a Datadog organization.
- 🔗 Supports both **linking** an existing Datadog organization (`sku_name = "Linked"`) and **creating** a new pay-as-you-go organization (`sku_name = "payg_v3_Monthly"`).
- 🔐 Accepts the Datadog **API key** and **application key** as `sensitive` inputs and never emits them.
- 🆔 Attaches a **system-assigned managed identity** by default — the principal that a `Monitoring Reader` role assignment binds to for metrics flow.
- 📇 Carries the required organization **contact** (`user`) and standard Azure **tags**.
- 🧱 Leaves tag rules and single sign-on to sibling modules, composed against this monitor's `id`.

> 💡 **Why it matters:** the Datadog Monitor is the marketplace-billed control point for Azure-native observability. Getting its identity, secret handling, and immutability right up front avoids a forced replacement (and a re-linked organization) later.

---

## ❤️ Support this project

If this module saves you time, please consider supporting continued development:

- ⭐ **Star** the repository.
- 🤝 **Connect** on LinkedIn: [linkedin.com/in/microsoftexpert](https://linkedin.com/in/microsoftexpert)
- ☕ **Buy me a coffee**: [buymeacoffee.com/microsoftexpert](https://buymeacoffee.com/microsoftexpert)

---

## 🗺️ Where this fits in the family

```mermaid
flowchart LR
  rg["terraform-azurerm-resource-group"]
  ddm["terraform-azurerm-datadog-monitor"]
  org["Datadog organization (SaaS)"]
  tagrule["datadog-monitor-tag-rule (sibling)"]
  sso["datadog-monitor-sso-configuration (sibling)"]
  ra["role-assignments (sibling)"]
  diag["monitor-diagnostic-setting (sibling)"]

  rg -->|"resource_group_name + location"| ddm
  ddm -->|"links or creates"| org
  ddm -->|"monitor id"| tagrule
  ddm -->|"monitor id"| sso
  ddm -->|"identity principal_id"| ra
  ddm -->|"monitor id"| diag

  classDef me fill:#0078D4,stroke:#004578,color:#fff;
  classDef target fill:#004578,stroke:#001f3d,color:#fff;
  classDef sib fill:#eef2f7,stroke:#b8c4d0,color:#1b2a3a;
  class ddm me;
  class org target;
  class rg,tagrule,sso,ra,diag sib;
```

---

## 🧬 What this module builds

```mermaid
flowchart TB
  azres["Azure resources (metrics and logs)"]
  ddorg["Datadog organization (SaaS)"]
  tagrule["tag rule (sibling) selects monitored resources"]

  subgraph mod["terraform-azurerm-datadog-monitor"]
    ddm["azurerm_datadog_monitor.this (keystone)"]
    orgb["datadog_organization block (required, sensitive keys)"]
    userb["user block (required contact)"]
    idb["identity block (SystemAssigned, default on)"]
    ddm --- orgb
    ddm --- userb
    ddm --- idb
  end

  azres -->|"telemetry via managed identity"| ddm
  ddm -->|"marketplace offer to org"| ddorg
  tagrule -.->|"filters what flows"| ddm

  classDef me fill:#0078D4,stroke:#004578,color:#fff;
  classDef keystone fill:#004578,stroke:#001f3d,color:#fff;
  classDef neutral fill:#eef2f7,stroke:#b8c4d0,color:#1b2a3a;
  class ddm keystone;
  class orgb,userb,idb,azres,ddorg,tagrule neutral;
  style mod fill:#0078D4,stroke:#004578,color:#fff;
```

**Resource inventory**

| Resource | Cardinality | Role |
|---|---|---|
| `azurerm_datadog_monitor.this` | 1 (keystone) | The Datadog Monitor. |
| `datadog_organization {}` | 1 (required, inline) | Organization association / linking; carries the secret keys. |
| `user {}` | 1 (required, inline) | Organization admin contact. |
| `identity {}` | 0–1 (inline, default on) | System-assigned managed identity. |
| `timeouts {}` | 0–1 (inline) | Optional operation timeouts. |

---

## ✅ Provider / Versions

| Requirement | Value |
|---|---|
| Terraform | `>= 1.12.0` |
| Provider | `hashicorp/azurerm ~> 4.0` |
| Provider block | **None in this module** — the caller configures `provider "azurerm" { features {} }`, auth, and subscription. |

**Schema notes that bite** (verified against the live provider schema):

- `name`, `resource_group_name`, and `location` are **force-new** — changing any of them replaces the monitor.
- The **entire `datadog_organization` block is force-new** (every field, including `api_key` / `application_key`), and the **entire `user` block is force-new**. A key rotation or contact change performed by editing these fields **replaces the monitor** and re-links the organization.
- `sku_name`, `monitoring_enabled` and `tags` are **updatable in place**.
- 🔴 **`identity` is NOT — and changing it produces a plan that never converges.** The field carries no force-new marker, so Terraform plans an ordinary in-place update; but the provider's update payload has no identity field at all, so nothing is sent. The apply succeeds, the old value reads back, and the same change is planned again on every subsequent run. Set the identity at creation.
- `identity.type` accepts **only `SystemAssigned`** for this resource. `principal_id` / `tenant_id` are populated only **after** creation.
- The provider will not initialize without a caller-side `features {}` block — expected, and owned by the root module.

---

## 🔑 Required Azure RBAC Roles / Permissions

- **`Owner`** on the target subscription, **or** **`Contributor`** plus **`User Access Administrator`**. Owner-level access is required because provisioning the integration also creates a `Monitoring Reader` role assignment on the monitor's managed identity and diagnostic settings across monitored resources (`Microsoft.Authorization/roleAssignments/write`), in addition to `Microsoft.Datadog/monitors/write` on the monitor itself.

---

## Azure Prerequisites

- An existing resource group in a Datadog-supported Azure region (this library targets US regions such as `westus2`; confirm regional availability for the Datadog offering).
- An active subscription to the Azure Marketplace offer **Datadog – An Azure Native ISV Service** (offer ID `dd_liftr_v2`) on the target subscription. Azure free credits cannot purchase this offer.
- The **`Microsoft.Datadog`** resource provider registered on the subscription (Azure registers it on first create; restricted tenants must register it manually).
- For `sku_name = "Linked"`, an existing Datadog organization on the **US3** site with admin access.
- The caller configures the `provider "azurerm" { features {} }` block, auth, and subscription; this module declares none of them.

---

## 📁 Module Structure

```text
terraform-azurerm-datadog-monitor/
├── providers.tf   # required_version >= 1.12.0; azurerm ~> 4.0; no provider block
├── variables.tf   # deeply-typed object() schemas + tags/timeouts tail
├── main.tf        # keystone azurerm_datadog_monitor.this + inline/dynamic blocks
├── outputs.tf     # id first, then name, then identity + marketplace status
├── README.md      # this document
├── SCOPE.md        # the cross-module contract
├── LICENSE        # MIT
└── .gitignore     # canonical library ignore set
```

---

## ⚙️ Quick Start

```hcl
provider "azurerm" {
  features {}
}

module "datadog" {
  source = "git::https://github.com/microsoftexpert/terraform-azurerm-datadog-monitor.git?ref=v1.0.0"

  name                = "obs-datadog-prod"
  resource_group_name = "rg-observability-prod"
  location            = "westus2"
  sku_name            = "Linked"

  datadog_organization = {
    api_key         = var.datadog_api_key         # provisioned out of band
    application_key = var.datadog_application_key  # provisioned out of band
  }

  user = {
    name  = "Observability Team"
    email = "observability@example.com"
  }

  tags = {
    environment = "prod"
    owner       = "platform"
  }
}
```

> ℹ️ The caller owns provider configuration, authentication, and the mandatory `features {}` block. This module never declares a `provider` block.
> 🔒 Pass `api_key` / `application_key` by reference (e.g. a Key Vault secret) — never commit their values.

---

## 🔌 Cross-Module Contract

**Consumes**

| Input | Type | From |
|---|---|---|
| `resource_group_name` | `string` | `terraform-azurerm-resource-group` (`name`) |
| `location` | `string` | caller / resource group `location` |
| `datadog_organization.api_key` / `application_key` | `string` (sensitive) | out of band (e.g. a Key Vault secret) |

**Emits**

| Output | Description | Consumed by |
|---|---|---|
| `id` | Datadog Monitor Resource ID (first) | tag-rule / SSO siblings, diagnostics, downstream |
| `name` | Datadog Monitor name | diagnostics / tagging |
| `identity_principal_id` | managed identity principal ID (null when identity omitted) | `role-assignments` (Monitoring Reader) |
| `identity_tenant_id` | managed identity tenant ID (null when identity omitted) | downstream |
| `marketplace_subscription_status` | marketplace subscription status | operational checks |

---

## 📚 Example Library

<details><summary><strong>1 · Minimal call — link an existing Datadog organization</strong></summary>

```hcl
module "datadog" {
  source = "git::https://github.com/microsoftexpert/terraform-azurerm-datadog-monitor.git?ref=v1.0.0"

  name                = "obs-datadog"
  resource_group_name = "rg-observability"
  location            = "westus2"
  sku_name            = "Linked"

  datadog_organization = {
    api_key         = var.datadog_api_key
    application_key = var.datadog_application_key
  }

  user = {
    name  = "Observability Team"
    email = "observability@example.com"
  }
}
```

> 💡 The empty-ish call already attaches a system-assigned identity and keeps `monitoring_enabled = true`. Linking requires the target Datadog organization to be on the **US3** site.

</details>

<details><summary><strong>2 · Create a new pay-as-you-go Datadog organization</strong></summary>

```hcl
module "datadog" {
  source = "git::https://github.com/microsoftexpert/terraform-azurerm-datadog-monitor.git?ref=v1.0.0"

  name                = "obs-datadog-new-org"
  resource_group_name = "rg-observability"
  location            = "westus2"
  sku_name            = "payg_v3_Monthly"

  datadog_organization = {
    api_key         = var.datadog_api_key
    application_key = var.datadog_application_key
  }

  user = {
    name         = "Observability Team"
    email        = "observability@example.com"
    phone_number = "+1-555-0100"
  }
}
```

> ⚠️ The `payg_v3_Monthly` plan bills through your Azure invoice. Confirm the Datadog Marketplace offer is subscribed to before applying.

</details>

<details><summary><strong>3 · Monitoring active vs provisioned-but-quiet</strong></summary>

```hcl
# Default: monitoring is active.
module "datadog_active" {
  source              = "git::https://github.com/microsoftexpert/terraform-azurerm-datadog-monitor.git?ref=v1.0.0"
  name                = "obs-active"
  resource_group_name = "rg-observability"
  location            = "westus2"
  sku_name            = "Linked"
  monitoring_enabled  = true

  datadog_organization = { api_key = var.datadog_api_key, application_key = var.datadog_application_key }
  user                 = { name = "Team", email = "team@example.com" }
}

# Provision the monitor but pause telemetry collection.
module "datadog_quiet" {
  source              = "git::https://github.com/microsoftexpert/terraform-azurerm-datadog-monitor.git?ref=v1.0.0"
  name                = "obs-quiet"
  resource_group_name = "rg-observability"
  location            = "westus2"
  sku_name            = "Linked"
  monitoring_enabled  = false

  datadog_organization = { api_key = var.datadog_api_key, application_key = var.datadog_application_key }
  user                 = { name = "Team", email = "team@example.com" }
}
```

> ℹ️ `monitoring_enabled` is updatable in place, so you can toggle collection without replacing the monitor.

</details>

<details><summary><strong>4 · System-assigned managed identity (default)</strong></summary>

```hcl
module "datadog" {
  source = "git::https://github.com/microsoftexpert/terraform-azurerm-datadog-monitor.git?ref=v1.0.0"

  name                = "obs-datadog"
  resource_group_name = "rg-observability"
  location            = "westus2"
  sku_name            = "Linked"

  identity = { type = "SystemAssigned" } # this is the default; shown for clarity

  datadog_organization = { api_key = var.datadog_api_key, application_key = var.datadog_application_key }
  user                 = { name = "Team", email = "team@example.com" }
}
```

> 🔒 The identity is the principal a `Monitoring Reader` role assignment binds to for metrics flow. Prefer this over embedded credentials. `SystemAssigned` is the only type this resource accepts.

</details>

<details><summary><strong>5 · Opt out of the managed identity (not recommended)</strong></summary>

```hcl
module "datadog" {
  source = "git::https://github.com/microsoftexpert/terraform-azurerm-datadog-monitor.git?ref=v1.0.0"

  name                = "obs-datadog"
  resource_group_name = "rg-observability"
  location            = "westus2"
  sku_name            = "Linked"

  identity = null # removes the identity block entirely

  datadog_organization = { api_key = var.datadog_api_key, application_key = var.datadog_application_key }
  user                 = { name = "Team", email = "team@example.com" }
}
```

> ⚠️ Without an identity there is no principal to grant `Monitoring Reader`, so metrics flow will not work. Only omit the identity when a downstream process supplies observability another way.

</details>

<details><summary><strong>6 · Secrets from a Key Vault reference (out of band)</strong></summary>

```hcl
data "azurerm_key_vault_secret" "datadog_api_key" {
  name         = "datadog-api-key"
  key_vault_id = var.key_vault_id
}

data "azurerm_key_vault_secret" "datadog_app_key" {
  name         = "datadog-application-key"
  key_vault_id = var.key_vault_id
}

module "datadog" {
  source = "git::https://github.com/microsoftexpert/terraform-azurerm-datadog-monitor.git?ref=v1.0.0"

  name                = "obs-datadog"
  resource_group_name = "rg-observability"
  location            = "westus2"
  sku_name            = "Linked"

  datadog_organization = {
    api_key         = data.azurerm_key_vault_secret.datadog_api_key.value
    application_key  = data.azurerm_key_vault_secret.datadog_app_key.value
  }

  user = { name = "Team", email = "team@example.com" }
}
```

> 🔒 Resolve secrets at plan time from Key Vault; never store the raw keys in source or state files you commit. The whole `datadog_organization` input is `sensitive`, so its values do not appear in plan output.

</details>

<details><summary><strong>7 · Linking with an enterprise application and linking codes</strong></summary>

```hcl
module "datadog" {
  source = "git::https://github.com/microsoftexpert/terraform-azurerm-datadog-monitor.git?ref=v1.0.0"

  name                = "obs-datadog"
  resource_group_name = "rg-observability"
  location            = "westus2"
  sku_name            = "Linked"

  datadog_organization = {
    api_key           = var.datadog_api_key
    application_key   = var.datadog_application_key
    enterprise_app_id = var.datadog_enterprise_app_id
    linking_auth_code = var.datadog_linking_auth_code
    linking_client_id = var.datadog_linking_client_id
    redirect_uri      = "https://portal.azure.com"
  }

  user = { name = "Team", email = "team@example.com" }
}
```

> ⚠️ Every field of `datadog_organization` is force-new. Set the linking fields once at creation; changing them later replaces the monitor.

</details>

<details><summary><strong>8 · Full organization contact (with phone number)</strong></summary>

```hcl
module "datadog" {
  source = "git::https://github.com/microsoftexpert/terraform-azurerm-datadog-monitor.git?ref=v1.0.0"

  name                = "obs-datadog"
  resource_group_name = "rg-observability"
  location            = "westus2"
  sku_name            = "Linked"

  datadog_organization = { api_key = var.datadog_api_key, application_key = var.datadog_application_key }

  user = {
    name         = "Platform On-Call"
    email        = "platform-oncall@example.com"
    phone_number = "+1-555-0142"
  }
}
```

> ℹ️ Datadog uses the `user` contact for organization notifications. The whole `user` block is force-new — changing the contact replaces the monitor.

</details>

<details><summary><strong>9 · Tagging for cost and ownership</strong></summary>

```hcl
module "datadog" {
  source = "git::https://github.com/microsoftexpert/terraform-azurerm-datadog-monitor.git?ref=v1.0.0"

  name                = "obs-datadog"
  resource_group_name = "rg-observability"
  location            = "westus2"
  sku_name            = "Linked"

  datadog_organization = { api_key = var.datadog_api_key, application_key = var.datadog_application_key }
  user                 = { name = "Team", email = "team@example.com" }

  tags = {
    environment = "prod"
    cost_center = "1234"
    owner       = "platform-observability"
  }
}
```

> 💡 `tags` are updatable in place — refine them without replacing the monitor.

</details>

<details><summary><strong>10 · Custom operation timeouts</strong></summary>

```hcl
module "datadog" {
  source = "git::https://github.com/microsoftexpert/terraform-azurerm-datadog-monitor.git?ref=v1.0.0"

  name                = "obs-datadog"
  resource_group_name = "rg-observability"
  location            = "westus2"
  sku_name            = "Linked"

  datadog_organization = { api_key = var.datadog_api_key, application_key = var.datadog_application_key }
  user                 = { name = "Team", email = "team@example.com" }

  timeouts = {
    create = "45m"
    delete = "45m"
  }
}
```

> ℹ️ Marketplace provisioning can be slow. The provider defaults are create/update/delete 30m and read 5m; raise them for constrained subscriptions.

</details>

<details><summary><strong>11 · Multiple monitors at scale with <code>for_each</code></strong></summary>

```hcl
locals {
  datadog_monitors = {
    prod = { location = "westus2", email = "prod-obs@example.com" }
    dev  = { location = "eastus2", email = "dev-obs@example.com" }
  }
}

module "datadog" {
  source   = "git::https://github.com/microsoftexpert/terraform-azurerm-datadog-monitor.git?ref=v1.0.0"
  for_each = local.datadog_monitors

  name                = "obs-datadog-${each.key}"
  resource_group_name = "rg-observability-${each.key}"
  location            = each.value.location
  sku_name            = "Linked"

  datadog_organization = { api_key = var.datadog_api_key, application_key = var.datadog_application_key }
  user                 = { name = "Observability", email = each.value.email }

  tags = { environment = each.key }
}
```

> 💡 Keying the map by a stable identifier (`prod`, `dev`) means adding or removing an environment never re-indexes the others.

</details>

<details><summary><strong>12 · Single sign-on note (sibling module)</strong></summary>

```hcl
module "datadog" {
  source = "git::https://github.com/microsoftexpert/terraform-azurerm-datadog-monitor.git?ref=v1.0.0"

  name                = "obs-datadog"
  resource_group_name = "rg-observability"
  location            = "westus2"
  sku_name            = "Linked"

  datadog_organization = { api_key = var.datadog_api_key, application_key = var.datadog_application_key }
  user                 = { name = "Team", email = "team@example.com" }
}

# Single sign-on (azurerm_datadog_monitor_sso_configuration) is a SEPARATE catalog module.
# Compose it against this monitor's name / resource group:
#
# module "datadog_sso" {
#   source              = "git::https://github.com/microsoftexpert/terraform-azurerm-datadog-monitor-sso-configuration.git?ref=v1.0.0"
#   datadog_monitor_name = module.datadog.name
#   resource_group_name  = "rg-observability"
#   ...
# }
```

> ℹ️ This module deliberately does not own the SSO configuration. Configuring SSO also requires an enterprise application and one of the Cloud Application Administrator / Application Administrator roles.

</details>

<details><summary><strong>13 · Tag-rule note (sibling module)</strong></summary>

```hcl
module "datadog" {
  source = "git::https://github.com/microsoftexpert/terraform-azurerm-datadog-monitor.git?ref=v1.0.0"

  name                = "obs-datadog"
  resource_group_name = "rg-observability"
  location            = "westus2"
  sku_name            = "Linked"

  datadog_organization = { api_key = var.datadog_api_key, application_key = var.datadog_application_key }
  user                 = { name = "Team", email = "team@example.com" }
}

# Tag rules (azurerm_datadog_monitor_tag_rule) are a SEPARATE catalog module that
# decides WHICH Azure resources are monitored, keyed off this monitor's id:
#
# module "datadog_tag_rules" {
#   source            = "git::https://github.com/microsoftexpert/terraform-azurerm-datadog-monitor-tag-rule.git?ref=v1.0.0"
#   datadog_monitor_id = module.datadog.id
#   ...
# }
```

> 💡 Keeping tag rules in their own module lets you iterate on monitoring scope without touching the (mostly immutable) monitor.

</details>

<details><summary><strong>14 · Grant Monitoring Reader to the monitor identity</strong></summary>

```hcl
module "datadog" {
  source = "git::https://github.com/microsoftexpert/terraform-azurerm-datadog-monitor.git?ref=v1.0.0"

  name                = "obs-datadog"
  resource_group_name = "rg-observability"
  location            = "westus2"
  sku_name            = "Linked"

  datadog_organization = { api_key = var.datadog_api_key, application_key = var.datadog_application_key }
  user                 = { name = "Team", email = "team@example.com" }
}

data "azurerm_subscription" "primary" {}

resource "azurerm_role_assignment" "datadog_metrics" {
  scope                = data.azurerm_subscription.primary.id
  role_definition_name = "Monitoring Reader"
  principal_id         = module.datadog.identity_principal_id
}
```

> 🔒 Least privilege: `Monitoring Reader` is the exact role Datadog needs to read platform metrics — do not over-grant. In a full library, wrap this in `terraform-azurerm-role-assignments`.

</details>

<details><summary><strong>15 · 🏗️ End-to-end composition</strong></summary>

```hcl
provider "azurerm" {
  features {}
}

module "resource_group" {
  source   = "git::https://github.com/microsoftexpert/terraform-azurerm-resource-group.git?ref=v1.0.0"
  name     = "rg-observability-prod"
  location = "westus2"
  tags     = { environment = "prod" }
}

data "azurerm_key_vault_secret" "datadog_api_key" {
  name         = "datadog-api-key"
  key_vault_id = var.key_vault_id
}

data "azurerm_key_vault_secret" "datadog_app_key" {
  name         = "datadog-application-key"
  key_vault_id = var.key_vault_id
}

module "datadog" {
  source = "git::https://github.com/microsoftexpert/terraform-azurerm-datadog-monitor.git?ref=v1.0.0"

  name                = "obs-datadog-prod"
  resource_group_name = module.resource_group.name
  location            = module.resource_group.location
  sku_name            = "Linked"

  datadog_organization = {
    api_key         = data.azurerm_key_vault_secret.datadog_api_key.value
    application_key = data.azurerm_key_vault_secret.datadog_app_key.value
  }

  user = {
    name  = "Observability Team"
    email = "observability@example.com"
  }

  tags = { environment = "prod", owner = "platform" }
}

# Grant the monitor identity the exact role Datadog needs for metrics flow.
data "azurerm_subscription" "primary" {}

resource "azurerm_role_assignment" "datadog_metrics" {
  scope                = data.azurerm_subscription.primary.id
  role_definition_name = "Monitoring Reader"
  principal_id         = module.datadog.identity_principal_id
}

# Scope which resources are monitored — a SEPARATE tag-rule catalog module:
#
# module "datadog_tag_rules" {
#   source             = "git::https://github.com/microsoftexpert/terraform-azurerm-datadog-monitor-tag-rule.git?ref=v1.0.0"
#   datadog_monitor_id = module.datadog.id
#   ...
# }

output "datadog_monitor_id" {
  value = module.datadog.id
}
```

> 💡 Resource group → Datadog Monitor → role assignment on its identity is the full observability wiring. Tag rules and SSO are composed as siblings against `module.datadog.id` / `module.datadog.name`.

</details>

---

## 📥 Inputs

**Required**

| Name | Type | Description |
|---|---|---|
| `name` | `string` | Monitor name (force-new). |
| `resource_group_name` | `string` | Existing resource group (force-new). |
| `location` | `string` | Azure region (force-new). |
| `sku_name` | `string` | Marketplace plan SKU (`Linked`, `payg_v3_Monthly`, or a private-offer SKU). |
| `datadog_organization` | `object` (sensitive) | Organization association; carries the secret keys. |
| `user` | `object` | Organization admin contact. |

**Optional**

| Name | Type | Default | Description |
|---|---|---|---|
| `monitoring_enabled` | `bool` | `true` | Whether telemetry collection is active. |
| `identity` | `object` | `{ type = "SystemAssigned" }` | Managed identity; set `null` to omit. |
| `tags` | `map(string)` | `{}` | Resource tags. |
| `timeouts` | `object` | `null` | Create/read/update/delete timeouts. |

<details><summary><strong>Full <code>object()</code> schemas</strong></summary>

```hcl
variable "datadog_organization" {
  type = object({
    api_key           = string           # secret, required, force-new
    application_key   = string           # secret, required, force-new
    enterprise_app_id = optional(string) # force-new
    linking_auth_code = optional(string) # secret, force-new
    linking_client_id = optional(string) # secret, force-new
    redirect_uri      = optional(string) # force-new
  })
  sensitive = true
}

variable "user" {
  type = object({
    name         = string           # force-new
    email        = string           # force-new
    phone_number = optional(string) # force-new
  })
}

variable "identity" {
  type = object({
    type = optional(string, "SystemAssigned") # only "SystemAssigned" is accepted
  })
  default = { type = "SystemAssigned" }
}

variable "timeouts" {
  type = object({
    create = optional(string)
    read   = optional(string)
    update = optional(string)
    delete = optional(string)
  })
  default = null
}
```

</details>

---

## 🧾 Outputs

| Output | Description | Notes |
|---|---|---|
| `id` | Datadog Monitor Resource ID. | Emitted first. |
| `name` | Datadog Monitor name. | |
| `location` | Azure region, in the canonical form Azure uses. | Read from the resource, not `var.location`. |
| `identity_principal_id` | Managed identity principal ID. | `null` when `identity = null`. |
| `identity_tenant_id` | Managed identity tenant ID. | `null` when `identity = null`. |
| `marketplace_subscription_status` | Marketplace subscription status. | A non-active status indicates a billing/subscription problem. |

> 🔒 No secret is emitted. The `api_key` / `application_key` inputs are accepted as `sensitive` and never surfaced as outputs.

---

## 🧠 Architecture Notes

- **Immutability dominates this resource.** `name`, `resource_group_name`, `location`, the whole `datadog_organization` block, and the whole `user` block are force-new. Treat the monitor as effectively fixed once linked; rotate keys and change contacts through Datadog/marketplace tooling rather than by editing these fields, which would replace the monitor.
- **Required single blocks are rendered directly.** Because `datadog_organization` and `user` are required, single-instance blocks — and `datadog_organization` carries secrets that must not pass through a `for_each` — `main.tf` renders them as static blocks with `try()` on their optional fields. `identity` and `timeouts` are optional, so they render as `dynamic` blocks keyed off their nullable variables.
- **Identity is computed after create.** `identity_principal_id` / `identity_tenant_id` resolve only once the monitor exists, so a role assignment that references `identity_principal_id` naturally orders after the monitor via the implicit reference — no `depends_on` needed.
- **Secrets are sensitive end to end.** The entire `datadog_organization` input is marked `sensitive`, so its values are redacted in plan output and never leave the module as outputs.
- **`features {}` dependence.** The provider requires a caller-side `features {}` block. If the configuration will not initialize in isolation, that is the expected cause — the block belongs to the root module.

---

## 🧱 Design Principles

| Concern | Secure default (empty call) | Opt-out (caller must type it) |
|---|---|---|
| Managed identity | `identity = { type = "SystemAssigned" }` (platform-managed, no embedded credentials) | `identity = null` |
| Telemetry collection | `monitoring_enabled = true` | `monitoring_enabled = false` |
| Organization secrets | `api_key` / `application_key` accepted as `sensitive`, provisioned out of band | supply raw values inline (discouraged) |
| Secret outputs | never emitted | — |

---

## 🚀 Runbook

```bash
terraform init -backend=false
terraform validate
terraform fmt -check
```

- Pin the module with `?ref=v1.0.0` — never a branch.
- Plan-only during authoring; a human runs `terraform apply` from CI against real credentials.
- Ensure the Datadog Marketplace offer is subscribed to and `Microsoft.Datadog` is registered before an apply.

---

## 🧪 Testing

- `terraform validate` proves the configuration is internally consistent and type-correct against the pinned `azurerm ~> 4.0` schema — every `object()` typing mistake surfaces here, offline.
- `terraform fmt -check` enforces canonical formatting.
- Neither command calls Azure. Only `terraform plan` (run by a human, from CI, with credentials) exercises the ARM and marketplace APIs. This module is authored plan-only.

---

## 💬 Example Output

```text
Outputs:

id                              = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/rg-observability-prod/providers/Microsoft.Datadog/monitors/obs-datadog-prod"
identity_principal_id           = "11111111-2222-3333-4444-555555555555"
identity_tenant_id              = "66666666-7777-8888-9999-000000000000"
marketplace_subscription_status = "Subscribed"
name                            = "obs-datadog-prod"
```

---

## 🔍 Troubleshooting

| Symptom | Cause | Fix |
|---|---|---|
| `ResourceCreationValidateFailed` on apply | `Microsoft.Datadog` resource provider not registered | Register it: `az provider register --namespace Microsoft.Datadog`. |
| Marketplace purchase / plan error | Datadog offer not subscribed to, or purchases disabled on the subscription | Subscribe to **Datadog – An Azure Native ISV Service** (`dd_liftr_v2`); a paid (non-free) subscription with a valid payment method is required. |
| Linking to an existing org fails | Existing organization is not on the **US3** Datadog site | Linking only works with US3-hosted organizations; otherwise create a new organization (`payg_v3_Monthly`). |
| Plan shows the monitor being **replaced** after a small edit | You changed a force-new field (`name`, `location`, any `datadog_organization` or `user` field) | Revert the edit, or accept replacement deliberately; rotate keys via Datadog/marketplace tooling instead. |
| Metrics not flowing into Datadog | No `Monitoring Reader` assignment on the identity, or `identity = null` | Keep the managed identity and assign `Monitoring Reader` to `identity_principal_id`. |
| `identity.type` validation error | A type other than `SystemAssigned` was supplied | Use `SystemAssigned` — the only value this resource accepts. |
| Provider fails to initialize | Missing caller-side `features {}` block | Add `provider "azurerm" { features {} }` to the root module. |

---

## 🔗 Related Docs

- Provider resource: [`azurerm_datadog_monitor`](https://registry.terraform.io/providers/hashicorp/azurerm/latest/docs/resources/datadog_monitor)
- Microsoft Learn: [What is Datadog on Azure?](https://learn.microsoft.com/azure/partner-solutions/datadog/overview)
- Microsoft Learn: [Configure your environment for Datadog](https://learn.microsoft.com/azure/partner-solutions/datadog/prerequisites)
- Sibling modules: `terraform-azurerm-resource-group`, `terraform-azurerm-datadog-monitor-tag-rule`, `terraform-azurerm-datadog-monitor-sso-configuration`, `terraform-azurerm-role-assignments`, `terraform-azurerm-monitor-diagnostic-setting`
- This module's `SCOPE.md`

---

> 💙 *"Infrastructure as Code should be standardized, consistent, and secure."*
