# SCOPE — terraform-azurerm-datadog-monitor

## Design intent
Manages a single Azure Datadog Monitor (`Microsoft.Datadog/monitors`) — the resource that
subscribes an Azure subscription to a Datadog organization and lets platform metrics and logs flow
to Datadog. The keystone `azurerm_datadog_monitor` is named `this`. This is a standalone module: it
owns only the monitor and its inline blocks (`datadog_organization`, `user`, `identity`). Tag rules
and single sign-on are separate catalog modules and are composed against this monitor's `id`.
Secure by default: the empty call prefers a system-assigned managed identity over embedded
credentials, keeps monitoring active, and treats the organization API/application keys as secrets.

## In scope
- `azurerm_datadog_monitor` — keystone `this` (single), with its inline `datadog_organization`,
  `user`, and `identity` blocks.

## Out of scope / consumed by id
- The resource group (consumed via `resource_group_name` and `location`; this module does not create it).
- Tag rules — owned by the sibling `terraform-azurerm-datadog-monitor-tag-rule` module; composed against
  this monitor's `id` to select which resources are monitored.
- Single sign-on — owned by the sibling `terraform-azurerm-datadog-monitor-sso-configuration` module;
  composed against this monitor's `id`.
- RBAC role assignments — compose `terraform-azurerm-role-assignments` against this monitor's identity
  `principal_id` (a `Monitoring Reader` assignment enables metrics flow).
- Diagnostic settings — compose `terraform-azurerm-monitor-diagnostic-setting` against this monitor's `id`.

## Consumes
| Input | Type | From |
|---|---|---|
| `resource_group_name` | `string` | `terraform-azurerm-resource-group` output `name` |
| `location` | `string` | caller / resource group `location` |
| `datadog_organization.api_key` / `application_key` | `string` (sensitive) | out of band (e.g. a Key Vault secret) |

## 🔑 Required Azure RBAC Roles / Permissions
- `Owner` on the target subscription, **or** `Contributor` **plus** `User Access Administrator`. Owner-level
  access is required because provisioning the integration also creates a `Monitoring Reader` role
  assignment on the monitor's managed identity and diagnostic settings across monitored resources
  (`Microsoft.Authorization/roleAssignments/write`), beyond `Microsoft.Datadog/monitors/write` itself.

## Azure Prerequisites
- An existing resource group in a Datadog-supported Azure region (this library targets US regions, e.g.
  `westus2`; confirm regional availability for the Datadog offering).
- An active subscription to the Azure Marketplace offer **Datadog – An Azure Native ISV Service**
  (offer ID `dd_liftr_v2`) on the target subscription. Azure free credits cannot purchase this offer.
- The `Microsoft.Datadog` resource provider registered on the subscription (Azure registers it on first
  create, but restricted tenants must register it manually).
- For `sku_name = "Linked"`, an existing Datadog organization on the US3 site with admin access.
- The caller configures the `provider "azurerm" { features {} }` block, auth, and subscription; the module
  declares none of these.

## Emits
| Output | Description | Consumed by |
|---|---|---|
| `id` | Datadog Monitor Resource ID (first) | the tag-rule and SSO siblings; diagnostic settings at this scope |
| `name` | Datadog Monitor name | diagnostics / tagging |
| `location` | Azure region, in the canonical form Azure uses. | compositions placing dependent resources |
| `identity_principal_id` | managed identity principal ID (null when identity omitted) | `role-assignments` (Monitoring Reader) |
| `identity_tenant_id` | managed identity tenant ID (null when identity omitted) | downstream |
| `marketplace_subscription_status` | marketplace subscription status of the monitor | operational checks |

> No plaintext secret is emitted; the `api_key` / `application_key` inputs are accepted as `sensitive` and
> never surfaced as outputs.

## Provider gotchas
- `name`, `resource_group_name`, and `location` are immutable — changing any of them forces replacement.
- The entire `datadog_organization` block is immutable (every field, including the keys, is force-new);
  the entire `user` block is likewise force-new. Re-keying an org or changing the contact replaces the monitor.
- `sku_name`, `monitoring_enabled` and `tags` are updatable in place.
- `identity` is NOT updatable, despite carrying no force-new marker: the provider's update payload contains no identity field, so a change plans in place, sends nothing, and recurs on every subsequent plan. It is effectively fixed at create.
- `identity.type` accepts only `SystemAssigned` for this resource; `principal_id` and `tenant_id` are
  populated only after create.
- The provider will not initialize without a caller-side `features {}` block; that is expected and belongs to
  the root module, not here.

## Design decisions
- Per this module suite's single-primary-resource convention, the keystone is named `this`; the required
  `datadog_organization` and `user` blocks render directly (they are single-instance and one carries secrets),
  and the optional `identity` and `timeouts` blocks render as dynamic blocks.
- Per this suite's secure-by-default convention, the empty call keeps `monitoring_enabled = true` and attaches
  a `SystemAssigned` managed identity, and the organization keys are marked `sensitive` and documented for
  out-of-band provisioning; each relaxation is an explicit caller opt-out.
- Cross-cutting concerns (tag rules, SSO, diagnostics, RBAC) are deliberately left to sibling modules and
  composed by `id`, keeping this module composable.
- These are this module suite's conventions; all argument facts are confirmed against the live provider schema.
