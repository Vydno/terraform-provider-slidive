# ================================================ level 2: Cloudflare
# Blocks with a `link` stand for something drawn on another slide.

data "slidive_component" "edge_gauges" {
  id          = "gauges"
  title       = "River gauges"
  kind        = "external"
  service     = "Water sensors"
  description = "Post signed readings over a cellular uplink."
  link        = { layout = "floodwatch", component = "gauges" }
  x           = 0
  y           = 0
  sources     = [{ kind = "doc", ref = "https://docs.example.com/floodwatch/gauges", note = "signature format" }]
}

data "slidive_component" "edge_zone" {
  id          = "zone"
  title       = "gauges.example.com"
  type        = "cloudflare_zone"
  description = "Proxied hostname the gauges are flashed with."
  x           = 1
  y           = 0
  sources = [
    { kind = "live", ref = "dig +short gauges.example.com", note = "the record resolves" },
    { kind = "iac", ref = "floodwatch-cloudflare:dns.tf:8", note = "proxied record" },
  ]
}

data "slidive_component" "edge_waf" {
  id          = "waf"
  title       = "Gauge rules"
  type        = "cloudflare_ruleset"
  description = "Drops clients without a known certificate."
  meta        = { mode = "block" }
  x           = 1
  y           = 1
  sources     = [{ kind = "iac", ref = "floodwatch-cloudflare:waf.tf:14", note = "rule expressions" }]
}

data "slidive_component" "edge_gateway" {
  id          = "gateway"
  title       = "Gateway worker"
  type        = "cloudflare_workers_script"
  description = "Checks the signature, answers within 50 ms."
  x           = 2
  y           = 0
  sources = [
    { kind = "code", ref = "floodwatch-edge:src/gateway.ts:18", note = "routes" },
    { kind = "live", ref = "wrangler tail gauge-gateway", note = "live requests" },
  ]
}

data "slidive_component" "edge_gauge_keys" {
  id          = "gauge-keys"
  title       = "Gauge keys"
  type        = "cloudflare_workers_kv_namespace"
  description = "Public key and status of every gauge."
  x           = 2
  y           = 1
  sources = [
    { kind = "live", ref = "wrangler kv key list --binding GAUGE_KEYS", note = "registered gauges" },
    { kind = "iac", ref = "floodwatch-cloudflare:kv.tf:1", note = "namespace" },
  ]
}

data "slidive_component" "edge_buffer" {
  id          = "buffer"
  title       = "Reading buffer"
  type        = "cloudflare_queue"
  description = "Holds readings if Google Cloud is slow."
  meta        = { max_batch = "100", max_retries = "10" }
  x           = 3
  y           = 0
  sources     = [{ kind = "live", ref = "wrangler queues info reading-buffer", note = "backlog, consumers" }]
}

data "slidive_component" "edge_forwarder" {
  id          = "forwarder"
  title       = "Forwarder worker"
  type        = "cloudflare_workers_script"
  description = "Sends batches on and keeps a raw copy."
  x           = 3
  y           = 1
  sources     = [{ kind = "code", ref = "floodwatch-edge:src/forwarder.ts:33", note = "batching and retries" }]
}

data "slidive_component" "edge_raw_archive" {
  id          = "raw-archive"
  title       = "Raw archive"
  type        = "cloudflare_r2_bucket"
  description = "Every batch as received, for replays."
  meta        = { retention = "400 days" }
  x           = 3
  y           = 2
  sources = [
    { kind = "live", ref = "wrangler r2 bucket info raw-readings", note = "size" },
    { kind = "iac", ref = "floodwatch-cloudflare:r2.tf:5", note = "lifecycle rules" },
  ]
}

data "slidive_component" "edge_field_crew" {
  id          = "field-crew"
  title       = "Field crew"
  kind        = "user"
  description = "Installs and replaces gauges on site."
  x           = 0
  y           = 2
  sources     = [{ kind = "doc", ref = "https://docs.example.com/floodwatch/field-work", note = "replacement procedure" }]
}

data "slidive_component" "edge_crew_access" {
  id          = "crew-access"
  title       = "Crew sign-in"
  type        = "cloudflare_zero_trust_access_application"
  description = "Single sign-on in front of the crew tool."
  x           = 1
  y           = 2
  sources     = [{ kind = "iac", ref = "floodwatch-cloudflare:access.tf:3", note = "who may sign in" }]
}

data "slidive_component" "edge_registry" {
  id          = "registry"
  title       = "Gauge registry"
  type        = "cloudflare_workers_script"
  description = "Registers a new gauge or retires an old one."
  x           = 2
  y           = 2
  sources     = [{ kind = "code", ref = "floodwatch-edge:src/registry.ts:11", note = "forms and checks" }]
}

data "slidive_component" "edge_readings" {
  id          = "readings"
  title       = "Gauge readings"
  type        = "google_pubsub_topic"
  description = "Topic on Google Cloud."
  link        = { layout = "floodwatch", component = "readings" }
  x           = 4
  y           = 1
  sources     = [{ kind = "live", ref = "gcloud pubsub topics describe gauge-readings", note = "retention, schema" }]
}

data "slidive_group" "edge_account" {
  id          = "account"
  title       = "edge"
  type        = "cloudflare_account"
  description = "One account, two zones."
  components = [
    data.slidive_component.edge_zone.spec,
    data.slidive_component.edge_waf.spec,
    data.slidive_component.edge_gateway.spec,
    data.slidive_component.edge_gauge_keys.spec,
    data.slidive_component.edge_buffer.spec,
    data.slidive_component.edge_forwarder.spec,
    data.slidive_component.edge_raw_archive.spec,
    data.slidive_component.edge_crew_access.spec,
    data.slidive_component.edge_registry.spec,
  ]
  sources = [{ kind = "iac", ref = "floodwatch-cloudflare:account.tf:1", note = "zones and members" }]
}

locals {
  edge_relations = {
    gauges_to_zone            = { from = "gauges", to = "zone", kind = "network", label = "HTTPS", src = "floodwatch-cloudflare:dns.tf:8" }
    zone_to_waf               = { from = "zone", to = "waf", kind = "dependency", label = "filter", src = "floodwatch-cloudflare:waf.tf:14" }
    zone_to_gateway           = { from = "zone", to = "gateway", label = "route", src = "floodwatch-cloudflare:workers.tf:20" }
    gateway_to_gauge_keys     = { from = "gateway", to = "gauge-keys", kind = "data", label = "read key", src = "floodwatch-edge:src/verify.ts:12" }
    gateway_to_buffer         = { from = "gateway", to = "buffer", kind = "async", label = "enqueue", src = "floodwatch-edge:src/gateway.ts:47" }
    buffer_to_forwarder       = { from = "buffer", to = "forwarder", kind = "async", label = "batch", src = "floodwatch-edge:wrangler.toml:19" }
    forwarder_to_raw_archive  = { from = "forwarder", to = "raw-archive", kind = "data", label = "store", src = "floodwatch-edge:src/forwarder.ts:21" }
    forwarder_to_readings     = { from = "forwarder", to = "readings", kind = "async", label = "publish", src = "floodwatch-edge:src/forwarder.ts:33" }
    field_crew_to_crew_access = { from = "field-crew", to = "crew-access", kind = "network", label = "HTTPS", src = "floodwatch-cloudflare:access.tf:3" }
    crew_access_to_registry   = { from = "crew-access", to = "registry", label = "allow", src = "floodwatch-cloudflare:access.tf:18" }
    registry_to_gauge_keys    = { from = "registry", to = "gauge-keys", kind = "data", label = "write", src = "floodwatch-edge:src/registry.ts:36" }
  }
}

data "slidive_relation" "edge" {
  for_each = local.edge_relations
  from     = each.value.from
  to       = each.value.to
  kind     = try(each.value.kind, null)
  label    = each.value.label
  sources  = [{ kind = "code", ref = each.value.src }]
}

data "slidive_layout" "edge" {
  id          = "edge"
  title       = "Gauge gateway: the Cloudflare edge"
  description = "A reading is accepted at the nearest edge location, buffered, then forwarded in batches."
  components = [
    data.slidive_component.edge_gauges.spec,
    data.slidive_component.edge_field_crew.spec,
    data.slidive_component.edge_readings.spec,
  ]
  groups    = [data.slidive_group.edge_account.spec]
  relations = values(data.slidive_relation.edge)[*].spec
  sources   = [{ kind = "iac", ref = "floodwatch-cloudflare:main.tf:1", note = "all edge resources" }]
}
