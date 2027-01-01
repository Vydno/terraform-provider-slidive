# ================================================ level 2: Azure
# Azure resource IDs carry the type, the name and the resource group, so `ref`
# is enough: kind, cloud, service and meta come from the catalog.

data "slidive_component" "alerting_duty_officers" {
  id          = "duty-officers"
  title       = "Duty officers"
  kind        = "user"
  description = "Sign in with a hardware key."
  link        = { layout = "floodwatch", component = "duty-officers" }
  x           = 0
  y           = 0
  sources     = [{ kind = "doc", ref = "https://docs.example.com/floodwatch/on-call", note = "rota" }]
}

data "slidive_component" "alerting_forecast" {
  id          = "forecast"
  title       = "Threshold watch"
  type        = "google_cloudfunctions2_function"
  description = "Reports a river that will pass its limit."
  link        = { layout = "forecast", component = "watch" }
  x           = 0
  y           = 1
  sources     = [{ kind = "code", ref = "floodwatch-forecast:watch/main.py:58", note = "event format" }]
}

data "slidive_component" "alerting_app_gateway" {
  id          = "app-gateway"
  title       = "App gateway"
  ref         = "${local.azure}/providers/Microsoft.Network/applicationGateways/agw-duty"
  description = "TLS and a firewall for duty.example.com."
  x           = 1
  y           = 0
  sources = [
    { kind = "live", ref = "az network application-gateway show -g rg-alerting -n agw-duty", note = "listeners, rules" },
    { kind = "iac", ref = "floodwatch-azure:gateway.tf:31", note = "firewall mode" },
  ]
}

data "slidive_component" "alerting_alert_bus" {
  id          = "alert-bus"
  title       = "Alert bus"
  ref         = "${local.azure}/providers/Microsoft.ServiceBus/namespaces/sb-alerts"
  description = "Risk events, delivered at least once."
  x           = 1
  y           = 1
  sources = [
    { kind = "live", ref = "az servicebus queue list -g rg-alerting --namespace-name sb-alerts", note = "queue length" },
    { kind = "iac", ref = "floodwatch-azure:servicebus.tf:3", note = "queues" },
  ]
}

data "slidive_component" "alerting_vault" {
  id          = "vault"
  title       = "Signing keys"
  ref         = "${local.azure}/providers/Microsoft.KeyVault/vaults/kv-alerts"
  description = "Keys that prove a warning is genuine."
  x           = 1
  y           = 2
  sources     = [{ kind = "iac", ref = "floodwatch-azure:vault.tf:2", note = "access policy" }]
}

data "slidive_component" "alerting_duty_portal" {
  id          = "duty-portal"
  title       = "Duty portal"
  ref         = "${local.azure}/providers/Microsoft.Web/sites/duty-portal"
  description = "Shows the forecast, asks for a decision."
  x           = 2
  y           = 0
  sources = [
    { kind = "live", ref = "az webapp show -g rg-alerting -n duty-portal", note = "state, plan" },
    { kind = "code", ref = "floodwatch-alerting:portal/approve.go:52", note = "the decision" },
  ]
}

data "slidive_component" "alerting_dispatcher" {
  id          = "dispatcher"
  title       = "Dispatcher"
  ref         = "${local.azure}/providers/Microsoft.App/containerApps/dispatcher"
  description = "Decides who gets which message, and when."
  detail      = data.slidive_layout.dispatcher.spec
  x           = 2
  y           = 1
  sources = [
    { kind = "live", ref = "az containerapp show -g rg-alerting -n dispatcher", note = "revision, replicas" },
    { kind = "code", ref = "floodwatch-alerting:dispatcher/main.go:1", note = "the steps" },
  ]
}

data "slidive_component" "alerting_sessions" {
  id          = "sessions"
  title       = "Portal sessions"
  ref         = "${local.azure}/providers/Microsoft.Cache/redis/redis-duty"
  description = "Sign-ins and drafts of the officers."
  x           = 3
  y           = 0
  sources     = [{ kind = "live", ref = "az redis show -g rg-alerting -n redis-duty", note = "size" }]
}

data "slidive_component" "alerting_contacts" {
  id          = "contacts"
  title       = "Contacts"
  ref         = "${local.azure}/providers/Microsoft.DBforPostgreSQL/flexibleServers/psql-contacts"
  description = "Who to warn, by area and language."
  meta        = { engine_version = "16" }
  x           = 3
  y           = 1
  sources = [
    { kind = "live", ref = "az postgres flexible-server show -g rg-alerting -n psql-contacts", note = "version, backups" },
    { kind = "code", ref = "floodwatch-alerting:schema.sql:3", note = "tables" },
  ]
}

data "slidive_component" "alerting_nat" {
  id          = "nat"
  title       = "Outbound gateway"
  ref         = "${local.azure}/providers/Microsoft.Network/natGateways/ng-alerting"
  description = "One fixed address the provider trusts."
  x           = 2
  y           = 2
  sources     = [{ kind = "live", ref = "az network nat gateway show -g rg-alerting -n ng-alerting", note = "public address" }]
}

data "slidive_component" "alerting_residents" {
  id          = "residents"
  title       = "Residents"
  kind        = "user"
  description = "Get the text, usually within a minute."
  link        = { layout = "floodwatch", component = "residents" }
  x           = 1
  y           = 3
  sources     = [{ kind = "doc", ref = "https://docs.example.com/floodwatch/audience", note = "who is warned" }]
}

data "slidive_component" "alerting_sms" {
  id          = "sms"
  title       = "SMS provider"
  kind        = "external"
  description = "Third party that delivers the texts."
  x           = 2
  y           = 3
  sources     = [{ kind = "doc", ref = "https://docs.example.com/floodwatch/sms", note = "contract, limits" }]
}

data "slidive_group" "alerting_apps" {
  id          = "apps"
  title       = "apps"
  ref         = "${local.azure}/providers/Microsoft.Network/virtualNetworks/vnet-alerting/subnets/apps"
  exposure    = "private"
  description = "Portal and dispatcher."
  components = [
    data.slidive_component.alerting_duty_portal.spec,
    data.slidive_component.alerting_dispatcher.spec,
  ]
  sources = [{ kind = "iac", ref = "floodwatch-azure:network.tf:12", note = "range, delegation" }]
}

data "slidive_group" "alerting_data" {
  id          = "data"
  title       = "data"
  ref         = "${local.azure}/providers/Microsoft.Network/virtualNetworks/vnet-alerting/subnets/data"
  exposure    = "private"
  description = "Reachable from the apps subnet only."
  components = [
    data.slidive_component.alerting_sessions.spec,
    data.slidive_component.alerting_contacts.spec,
  ]
  sources = [{ kind = "iac", ref = "floodwatch-azure:network.tf:26", note = "range, rules" }]
}

data "slidive_group" "alerting_vnet" {
  id          = "vnet"
  title       = "vnet-alerting"
  ref         = "${local.azure}/providers/Microsoft.Network/virtualNetworks/vnet-alerting"
  description = "The outbound gateway sits on its edge."
  groups = [
    data.slidive_group.alerting_apps.spec,
    data.slidive_group.alerting_data.spec,
  ]
  boundary = [
    data.slidive_component.alerting_nat.spec,
  ]
  sources = [{ kind = "live", ref = "az network vnet show -g rg-alerting -n vnet-alerting", note = "address space" }]
}

data "slidive_group" "alerting_rg" {
  id          = "rg"
  title       = "rg-alerting"
  ref         = local.azure
  description = "One resource group for the whole service."
  groups = [
    data.slidive_group.alerting_vnet.spec,
  ]
  components = [
    data.slidive_component.alerting_app_gateway.spec,
    data.slidive_component.alerting_alert_bus.spec,
    data.slidive_component.alerting_vault.spec,
  ]
  sources = [{ kind = "live", ref = "az resource list -g rg-alerting --output table", note = "what exists" }]
}

locals {
  alerting_relations = {
    duty_officers_to_app_gateway = { from = "duty-officers", to = "app-gateway", kind = "network", label = "HTTPS", src = "floodwatch-azure:gateway.tf:31" }
    app_gateway_to_duty_portal   = { from = "app-gateway", to = "duty-portal", kind = "network", label = "route", src = "floodwatch-azure:gateway.tf:52" }
    duty_portal_to_sessions      = { from = "duty-portal", to = "sessions", kind = "data", label = "session", src = "floodwatch-alerting:portal/session.go:10" }
    duty_portal_to_contacts      = { from = "duty-portal", to = "contacts", kind = "data", label = "SQL", src = "floodwatch-alerting:portal/contacts.go:15" }
    duty_portal_to_dispatcher    = { from = "duty-portal", to = "dispatcher", kind = "control", label = "approve", src = "floodwatch-alerting:portal/approve.go:52" }
    forecast_to_alert_bus        = { from = "forecast", to = "alert-bus", kind = "async", label = "risk", src = "floodwatch-forecast:watch/main.py:58" }
    alert_bus_to_dispatcher      = { from = "alert-bus", to = "dispatcher", kind = "async", label = "deliver", src = "floodwatch-alerting:dispatcher/listener.go:24" }
    dispatcher_to_contacts       = { from = "dispatcher", to = "contacts", kind = "data", label = "SQL", src = "floodwatch-alerting:dispatcher/areas.go:17" }
    dispatcher_to_vault          = { from = "dispatcher", to = "vault", kind = "dependency", label = "sign", src = "floodwatch-alerting:dispatcher/sign.go:14" }
    dispatcher_to_nat            = { from = "dispatcher", to = "nat", kind = "network", label = "outbound", src = "floodwatch-azure:network.tf:40" }
    nat_to_sms                   = { from = "nat", to = "sms", kind = "network", label = "HTTPS", src = "floodwatch-alerting:dispatcher/sender.go:40" }
    sms_to_residents             = { from = "sms", to = "residents", kind = "async", label = "SMS", src = "floodwatch-alerting:docs/sms.md:5" }
  }
}

data "slidive_relation" "alerting" {
  for_each = local.alerting_relations
  from     = each.value.from
  to       = each.value.to
  kind     = try(each.value.kind, null)
  label    = each.value.label
  sources  = [{ kind = "code", ref = each.value.src }]
}

data "slidive_layout" "alerting" {
  id          = "alerting"
  title       = "Alerting on Azure"
  description = "A person approves every severe warning before it goes out."
  components = [
    data.slidive_component.alerting_duty_officers.spec,
    data.slidive_component.alerting_forecast.spec,
    data.slidive_component.alerting_residents.spec,
    data.slidive_component.alerting_sms.spec,
  ]
  groups    = [data.slidive_group.alerting_rg.spec]
  relations = values(data.slidive_relation.alerting)[*].spec
  sources   = [{ kind = "iac", ref = "floodwatch-azure:main.tf:1", note = "everything in the resource group" }]
}

# ================================================ level 3: one container

data "slidive_component" "dispatcher_alert_bus" {
  id          = "alert-bus"
  title       = "Alert bus"
  type        = "azurerm_servicebus_namespace"
  description = "Risk events, at least once."
  link        = { layout = "alerting", component = "alert-bus" }
  x           = 0
  y           = 0
  sources     = [{ kind = "iac", ref = "floodwatch-azure:servicebus.tf:3", note = "queue settings" }]
}

data "slidive_component" "dispatcher_listener" {
  id          = "listener"
  title       = "Listener"
  kind        = "queue"
  service     = "Go package"
  description = "Completes an event only after it is sent."
  x           = 1
  y           = 0
  sources     = [{ kind = "code", ref = "floodwatch-alerting:dispatcher/listener.go:24", note = "lock renewal" }]
}

data "slidive_component" "dispatcher_dedup" {
  id          = "dedup"
  title       = "De-duplicator"
  kind        = "function"
  service     = "Go package"
  description = "One warning per area and severity."
  x           = 2
  y           = 0
  sources     = [{ kind = "code", ref = "floodwatch-alerting:dispatcher/dedup.go:13", note = "time window" }]
}

data "slidive_component" "dispatcher_areas" {
  id          = "areas"
  title       = "Area matcher"
  kind        = "function"
  service     = "Go package"
  description = "Finds the people inside the flooded area."
  x           = 3
  y           = 0
  sources     = [{ kind = "code", ref = "floodwatch-alerting:dispatcher/areas.go:17", note = "spatial query" }]
}

data "slidive_component" "dispatcher_contacts" {
  id          = "contacts"
  title       = "Contacts"
  type        = "azurerm_postgresql_flexible_server"
  description = "Phone numbers by area."
  link        = { layout = "alerting", component = "contacts" }
  x           = 4
  y           = 0
  sources     = [{ kind = "code", ref = "floodwatch-alerting:schema.sql:3", note = "tables" }]
}

data "slidive_component" "dispatcher_approval" {
  id          = "approval"
  title       = "Approval gate"
  kind        = "security"
  service     = "Go package"
  description = "Severe warnings wait here for a person."
  x           = 3
  y           = 1
  sources     = [{ kind = "code", ref = "floodwatch-alerting:dispatcher/approval.go:20", note = "what counts as severe" }]
}

data "slidive_component" "dispatcher_duty_portal" {
  id          = "duty-portal"
  title       = "Duty portal"
  type        = "azurerm_linux_web_app"
  description = "An officer says yes or no."
  link        = { layout = "alerting", component = "duty-portal" }
  x           = 4
  y           = 1
  sources     = [{ kind = "code", ref = "floodwatch-alerting:portal/approve.go:52", note = "the decision" }]
}

data "slidive_component" "dispatcher_writer" {
  id          = "writer"
  title       = "Message writer"
  kind        = "function"
  service     = "Go package"
  description = "Plain words, in the language of the reader."
  x           = 2
  y           = 1
  sources     = [{ kind = "code", ref = "floodwatch-alerting:dispatcher/templates/", note = "texts and languages" }]
}

data "slidive_component" "dispatcher_sender" {
  id          = "sender"
  title       = "Sender"
  kind        = "service"
  service     = "Go package"
  description = "Nearest homes first, 200 texts a second."
  x           = 1
  y           = 1
  sources     = [{ kind = "code", ref = "floodwatch-alerting:dispatcher/sender.go:40", note = "rate and order" }]
}

data "slidive_component" "dispatcher_sms" {
  id          = "sms"
  title       = "SMS provider"
  kind        = "external"
  description = "Delivers the texts."
  link        = { layout = "alerting", component = "sms" }
  x           = 0
  y           = 1
  sources     = [{ kind = "doc", ref = "https://docs.example.com/floodwatch/sms", note = "contract, limits" }]
}

data "slidive_group" "dispatcher_app" {
  id          = "app"
  title       = "dispatcher"
  kind        = "cluster"
  cloud       = "azure"
  service     = "Container App"
  description = "One container, two to ten replicas."
  components = [
    data.slidive_component.dispatcher_listener.spec,
    data.slidive_component.dispatcher_dedup.spec,
    data.slidive_component.dispatcher_areas.spec,
    data.slidive_component.dispatcher_approval.spec,
    data.slidive_component.dispatcher_writer.spec,
    data.slidive_component.dispatcher_sender.spec,
  ]
  sources = [{ kind = "live", ref = "az containerapp show -g rg-alerting -n dispatcher", note = "revision, replicas" }]
}

locals {
  dispatcher_relations = {
    alert_bus_to_listener   = { from = "alert-bus", to = "listener", kind = "async", label = "receive", src = "floodwatch-alerting:dispatcher/listener.go:24" }
    listener_to_dedup       = { from = "listener", to = "dedup", label = "event", src = "floodwatch-alerting:dispatcher/main.go:31" }
    dedup_to_areas          = { from = "dedup", to = "areas", label = "new", src = "floodwatch-alerting:dispatcher/main.go:34" }
    areas_to_contacts       = { from = "areas", to = "contacts", kind = "data", label = "SQL", src = "floodwatch-alerting:dispatcher/areas.go:17" }
    areas_to_approval       = { from = "areas", to = "approval", label = "audience", src = "floodwatch-alerting:dispatcher/main.go:39" }
    duty_portal_to_approval = { from = "duty-portal", to = "approval", kind = "control", label = "approve", src = "floodwatch-alerting:portal/approve.go:52" }
    approval_to_writer      = { from = "approval", to = "writer", label = "approved", src = "floodwatch-alerting:dispatcher/main.go:43" }
    writer_to_sender        = { from = "writer", to = "sender", label = "texts", src = "floodwatch-alerting:dispatcher/main.go:46" }
    sender_to_sms           = { from = "sender", to = "sms", kind = "network", label = "HTTPS", src = "floodwatch-alerting:dispatcher/sender.go:40" }
  }
}

data "slidive_relation" "dispatcher" {
  for_each = local.dispatcher_relations
  from     = each.value.from
  to       = each.value.to
  kind     = try(each.value.kind, null)
  label    = each.value.label
  sources  = [{ kind = "code", ref = each.value.src }]
}

data "slidive_layout" "dispatcher" {
  id          = "dispatcher"
  title       = "Dispatcher: from risk event to text message"
  description = "Follow the top row to the right and the bottom row back."
  components = [
    data.slidive_component.dispatcher_alert_bus.spec,
    data.slidive_component.dispatcher_contacts.spec,
    data.slidive_component.dispatcher_duty_portal.spec,
    data.slidive_component.dispatcher_sms.spec,
  ]
  groups    = [data.slidive_group.dispatcher_app.spec]
  relations = values(data.slidive_relation.dispatcher)[*].spec
  sources   = [{ kind = "code", ref = "floodwatch-alerting:dispatcher/main.go:1", note = "order of the steps" }]
}
