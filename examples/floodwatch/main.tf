# Floodwatch: a fictional river-flood warning service that runs on three clouds.
# Cloudflare receives the gauge readings and serves the public map, Google Cloud
# checks the readings and forecasts water levels, Azure warns people.
#
#   floodwatch                 this file
#   ├── edge                   edge.tf       Cloudflare
#   ├── pipeline               pipeline.tf   Kubernetes on GKE
#   │   └── quality-control
#   ├── forecast               forecast.tf   Google Cloud
#   │   └── model-run
#   └── alerting               alerting.tf   Azure
#       └── dispatcher

terraform {
  required_providers {
    slidive = { source = "vydno/slidive", version = "~> 0.1" }
    local   = { source = "hashicorp/local", version = "~> 2.5" }
  }
}

# The built-in catalog has no entry for BigQuery; catalog.json adds one, so the
# warehouse below needs nothing but its `ref`.
provider "slidive" {
  catalog = file("${path.module}/catalog.json")
}

# Stand-ins for real identifiers. In a real stack you would write
#   ref = google_pubsub_topic.readings.id / azurerm_container_app.dispatcher.id ...
locals {
  gcp        = "projects/floodwatch-111111"
  gcp_region = "${local.gcp}/locations/europe-west1"
  azure_sub  = "/subscriptions/11111111-1111-1111-1111-111111111111"
  azure      = "${local.azure_sub}/resourceGroups/rg-alerting"
}

# ================================================ level 1: the whole platform
#
#        x=0           x=1               x=2              x=3
#                    ┌ Cloudflare ───┐ ┌ Google Cloud ────────────────┐
#  y=0  Gauges ──────│ Gauge gateway │─│ Readings ─────── Pipeline    │
#  y=1                │ Public map    │─│ Forecast ─────── Warehouse   │
#                    └───────────────┘ └──────────────────────────────┘
#                    ┌ Azure ──────────────────────────┐
#  y=2  Residents    │ Alerting ──────── Alert bus     │
#  y=3  Duty officers│ Duty portal ───── Contacts      │  Platform CI
#                    └─────────────────────────────────┘

data "slidive_component" "gauges" {
  id          = "gauges"
  title       = "River gauges"
  kind        = "external"
  service     = "Water sensors"
  description = <<-MD
    1,200 gauges report the water level every minute.

    Each gauge signs its readings with its own key.
  MD
  x           = 0
  y           = 0
  sources     = [{ kind = "doc", ref = "https://docs.example.com/floodwatch/gauges", note = "models, reporting interval" }]
}

data "slidive_component" "residents" {
  id          = "residents"
  title       = "Residents"
  kind        = "user"
  description = "Check the map, get a text when water rises."
  x           = 0
  y           = 2
  sources     = [{ kind = "doc", ref = "https://docs.example.com/floodwatch/audience", note = "who is warned and how" }]
}

data "slidive_component" "duty_officers" {
  id          = "duty-officers"
  title       = "Duty officers"
  kind        = "user"
  description = "Approve every severe warning, day and night."
  x           = 0
  y           = 3
  sources     = [{ kind = "doc", ref = "https://docs.example.com/floodwatch/on-call", note = "rota and approval rules" }]
}

data "slidive_component" "gauge_gateway" {
  id          = "gauge-gateway"
  title       = "Gauge gateway"
  type        = "cloudflare_workers_script" # Cloudflare ids are opaque, so `type` names the resource
  description = "Authenticates gauges and buffers their readings."
  meta        = { route = "gauges.example.com/v1/*" }
  detail      = data.slidive_layout.edge.spec
  x           = 1
  y           = 0
  sources = [
    { kind = "live", ref = "wrangler deployments list --name gauge-gateway", note = "deployed version" },
    { kind = "code", ref = "floodwatch-edge:src/gateway.ts:18", note = "routes" },
  ]
}

data "slidive_component" "public_map" {
  id          = "public-map"
  title       = "Public flood map"
  type        = "cloudflare_pages_project"
  description = "Static map; tiles come from the forecast API."
  meta        = { url = "map.example.com" }
  x           = 1
  y           = 1
  sources = [
    { kind = "live", ref = "wrangler pages deployment list --project-name flood-map", note = "current build" },
    { kind = "code", ref = "floodwatch-map:src/layers.ts:27", note = "which layers are drawn" },
  ]
}

data "slidive_component" "readings" {
  id          = "readings"
  title       = "Gauge readings"
  ref         = "${local.gcp}/topics/gauge-readings" # -> GCP, Pub/Sub topic, queue
  description = "Raw readings, kept for seven days."
  x           = 2
  y           = 0
  sources = [
    { kind = "live", ref = "gcloud pubsub topics describe gauge-readings", note = "retention, schema" },
    { kind = "iac", ref = "floodwatch-gcp:pubsub.tf:4", note = "topic and publishers" },
  ]
}

data "slidive_component" "pipeline" {
  id          = "pipeline"
  title       = "Reading pipeline"
  ref         = "${local.gcp_region}/clusters/streams" # -> GCP, GKE
  description = "Rejects bad readings, averages the rest."
  detail      = data.slidive_layout.pipeline.spec
  x           = 3
  y           = 0
  sources = [
    { kind = "live", ref = "gcloud container clusters describe streams --region europe-west1", note = "version, node pools" },
    { kind = "deploy", ref = "floodwatch-streams:deploy/kustomization.yaml", note = "what runs in the cluster" },
  ]
}

data "slidive_component" "warehouse" {
  id          = "warehouse"
  title       = "Level history"
  ref         = "${local.gcp}/datasets/levels" # -> the entry in catalog.json
  description = "Ten years of water levels per station."
  x           = 3
  y           = 1
  sources = [
    { kind = "live", ref = "bq show --format=prettyjson levels", note = "location, access" },
    { kind = "iac", ref = "floodwatch-gcp:bigquery.tf:1", note = "tables and partitions" },
  ]
}

data "slidive_component" "forecast" {
  id          = "forecast"
  title       = "Flood forecast"
  ref         = "${local.gcp_region}/services/forecast-api" # -> GCP, Cloud Run
  description = "Predicts levels for the next 48 hours."
  detail      = data.slidive_layout.forecast.spec
  x           = 2
  y           = 1
  sources = [
    { kind = "live", ref = "gcloud run services describe forecast-api --region europe-west1", note = "revision, scaling" },
    { kind = "code", ref = "floodwatch-forecast:README.md", note = "how a forecast is made" },
  ]
}

data "slidive_component" "alerting" {
  id          = "alerting"
  title       = "Alerting"
  ref         = "${local.azure}/providers/Microsoft.App/containerApps/dispatcher" # -> Azure, Container Apps
  description = "Turns a forecast into messages to people."
  detail      = data.slidive_layout.alerting.spec
  x           = 1
  y           = 2
  sources = [
    { kind = "live", ref = "az containerapp show -g rg-alerting -n dispatcher", note = "revision, replicas" },
    { kind = "iac", ref = "floodwatch-azure:main.tf:1", note = "everything in the resource group" },
  ]
}

# These three are drawn in full on the "alerting" slide; here they are links.
data "slidive_component" "root_alert_bus" {
  id          = "alert-bus"
  title       = "Alert bus"
  type        = "azurerm_servicebus_namespace"
  description = "Risk events arriving from Google Cloud."
  link        = { layout = "alerting", component = "alert-bus" }
  x           = 2
  y           = 2
  sources     = [{ kind = "iac", ref = "floodwatch-azure:servicebus.tf:3", note = "queues" }]
}

data "slidive_component" "root_duty_portal" {
  id          = "duty-portal"
  title       = "Duty portal"
  type        = "azurerm_linux_web_app"
  description = "Where officers approve or stop a warning."
  link        = { layout = "alerting", component = "duty-portal" }
  x           = 1
  y           = 3
  sources     = [{ kind = "iac", ref = "floodwatch-azure:portal.tf:9", note = "app settings" }]
}

data "slidive_component" "root_contacts" {
  id          = "contacts"
  title       = "Contacts"
  type        = "azurerm_postgresql_flexible_server"
  description = "Who to warn, by area and language."
  link        = { layout = "alerting", component = "contacts" }
  x           = 2
  y           = 3
  sources     = [{ kind = "iac", ref = "floodwatch-azure:postgres.tf:2", note = "size, backups" }]
}

data "slidive_component" "ci" {
  id          = "ci"
  title       = "Platform CI"
  kind        = "external"
  service     = "CI/CD"
  description = "One Terraform repository per cloud."
  x           = 3
  y           = 3
  sources     = [{ kind = "deploy", ref = "floodwatch-ci:workflows/apply.yml:22", note = "order of the applies" }]
}

data "slidive_group" "cloudflare" {
  id          = "cloudflare"
  title       = "edge"
  type        = "cloudflare_account"
  description = "Everything that faces the public internet."
  components  = [data.slidive_component.gauge_gateway.spec, data.slidive_component.public_map.spec]
  sources     = [{ kind = "iac", ref = "floodwatch-cloudflare:account.tf:1", note = "zones and members" }]
}

data "slidive_group" "gcp" {
  id          = "gcp"
  title       = "floodwatch"
  ref         = local.gcp # -> GCP project, account
  description = "Data and forecasting."
  components = [
    data.slidive_component.readings.spec,
    data.slidive_component.pipeline.spec,
    data.slidive_component.warehouse.spec,
    data.slidive_component.forecast.spec,
  ]
  sources = [{ kind = "live", ref = "gcloud projects describe floodwatch-111111", note = "labels, state" }]
}

data "slidive_group" "azure" {
  id          = "azure"
  title       = "civil-protection"
  ref         = local.azure_sub # -> Azure, Subscription, account
  description = "Run by the civil protection team, next to its other systems."
  components = [
    data.slidive_component.alerting.spec,
    data.slidive_component.root_alert_bus.spec,
    data.slidive_component.root_duty_portal.spec,
    data.slidive_component.root_contacts.spec,
  ]
  sources = [{ kind = "live", ref = "az account show", note = "subscription name and state" }]
}

# One data block per slide draws all of its arrows. `from` and `to` are ids on
# the slide (slidive_layout checks them); `src` is where to verify the arrow.
locals {
  platform_relations = {
    gauges_gateway     = { from = "gauges", to = "gauge-gateway", kind = "network", label = "HTTPS", src = "floodwatch-edge:src/gateway.ts:18" }
    gateway_readings   = { from = "gauge-gateway", to = "readings", kind = "async", label = "publish", src = "floodwatch-edge:src/forwarder.ts:33" }
    readings_pipeline  = { from = "readings", to = "pipeline", kind = "async", label = "pull", src = "floodwatch-streams:consumer/main.py:12" }
    pipeline_warehouse = { from = "pipeline", to = "warehouse", kind = "data", label = "append", src = "floodwatch-streams:aggregator/sink.py:41" }
    warehouse_forecast = { from = "warehouse", to = "forecast", kind = "data", label = "history", src = "floodwatch-forecast:features/levels.sql:1" }
    map_forecast       = { from = "public-map", to = "forecast", label = "tiles", src = "floodwatch-map:src/api.ts:9" }
    residents_map      = { from = "residents", to = "public-map", kind = "network", label = "HTTPS", src = "floodwatch-cloudflare:pages.tf:6" }
    forecast_bus       = { from = "forecast", to = "alert-bus", kind = "async", label = "risk", src = "floodwatch-forecast:watch/main.py:58" }
    bus_alerting       = { from = "alert-bus", to = "alerting", kind = "async", label = "deliver", src = "floodwatch-alerting:dispatcher/listener.go:24" }
    alerting_residents = { from = "alerting", to = "residents", kind = "async", label = "SMS", src = "floodwatch-alerting:dispatcher/sender.go:40" }
    alerting_contacts  = { from = "alerting", to = "contacts", kind = "data", label = "SQL", src = "floodwatch-alerting:dispatcher/areas.go:17" }
    officers_portal    = { from = "duty-officers", to = "duty-portal", kind = "network", label = "HTTPS", src = "floodwatch-azure:gateway.tf:31" }
    portal_alerting    = { from = "duty-portal", to = "alerting", kind = "control", label = "approve", src = "floodwatch-alerting:portal/approve.go:52" }
    portal_contacts    = { from = "duty-portal", to = "contacts", kind = "data", label = "SQL", src = "floodwatch-alerting:portal/contacts.go:15" }
    ci_gcp             = { from = "ci", to = "gcp", kind = "control", label = "apply", src = "floodwatch-ci:workflows/apply.yml:40" }
    ci_azure           = { from = "ci", to = "azure", kind = "control", label = "apply", src = "floodwatch-ci:workflows/apply.yml:61" }
  }
}

data "slidive_relation" "platform" {
  for_each = local.platform_relations
  from     = each.value.from
  to       = each.value.to
  kind     = try(each.value.kind, null)
  label    = each.value.label
  sources  = [{ kind = "code", ref = each.value.src }]
}

data "slidive_layout" "platform" {
  id          = "floodwatch"
  title       = "Floodwatch platform"
  description = "Readings come in through Cloudflare, become a forecast on Google Cloud and a warning on Azure."
  components = [
    data.slidive_component.gauges.spec,
    data.slidive_component.residents.spec,
    data.slidive_component.duty_officers.spec,
    data.slidive_component.ci.spec,
  ]
  groups    = [data.slidive_group.cloudflare.spec, data.slidive_group.gcp.spec, data.slidive_group.azure.spec]
  relations = values(data.slidive_relation.platform)[*].spec
  sources   = [{ kind = "doc", ref = "https://docs.example.com/floodwatch/architecture", note = "why three clouds" }]
}

# ==================================================================== publish

data "slidive_bundle" "site" {
  root = data.slidive_layout.platform.spec
}

resource "local_file" "site" {
  for_each = data.slidive_bundle.site.files
  filename = "${path.module}/site/${each.key}"
  content  = each.value
}

output "open" {
  value = "file://${abspath(path.module)}/site/index.html"
}
