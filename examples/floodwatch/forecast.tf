# ================================================ level 2: Google Cloud

data "slidive_component" "forecast_public_map" {
  id          = "public-map"
  title       = "Public flood map"
  type        = "cloudflare_pages_project"
  description = "Asks for tiles as people pan around."
  link        = { layout = "floodwatch", component = "public-map" }
  x           = 0
  y           = 0
  sources     = [{ kind = "code", ref = "floodwatch-map:src/api.ts:9", note = "API calls" }]
}

data "slidive_component" "forecast_warehouse" {
  id          = "warehouse"
  title       = "Level history"
  type        = "google_bigquery_dataset"
  description = "Measured levels, the past the model learns from."
  link        = { layout = "floodwatch", component = "warehouse" }
  x           = 0
  y           = 1
  sources     = [{ kind = "live", ref = "bq show levels.five_minutes", note = "schema" }]
}

data "slidive_component" "forecast_balancer" {
  id          = "balancer"
  title       = "API balancer"
  type        = "google_compute_url_map"
  description = "TLS and caching for api.example.com."
  x           = 1
  y           = 0
  sources = [
    { kind = "live", ref = "gcloud compute url-maps describe forecast-api", note = "routes" },
    { kind = "iac", ref = "floodwatch-gcp:lb.tf:10", note = "certificate, backends" },
  ]
}

data "slidive_component" "forecast_api" {
  id          = "api"
  title       = "Forecast API"
  type        = "google_cloud_run_v2_service"
  description = "Serves map tiles and levels by place."
  x           = 2
  y           = 0
  sources = [
    { kind = "live", ref = "gcloud run services describe forecast-api --region europe-west1", note = "revision, scaling" },
    { kind = "code", ref = "floodwatch-forecast:api/routes.py:15", note = "endpoints" },
  ]
}

data "slidive_component" "forecast_tiles" {
  id          = "tiles"
  title       = "Tile cache"
  type        = "google_redis_instance"
  description = "Tiles that were drawn in the last hour."
  x           = 3
  y           = 0
  sources     = [{ kind = "live", ref = "gcloud redis instances describe tile-cache --region europe-west1", note = "memory" }]
}

data "slidive_component" "forecast_features" {
  id          = "features"
  title       = "Feature builder"
  type        = "google_cloudfunctions2_function"
  description = "Joins levels with rain and soil data."
  x           = 1
  y           = 1
  sources = [
    { kind = "live", ref = "gcloud functions describe feature-builder --region europe-west1", note = "trigger" },
    { kind = "code", ref = "floodwatch-forecast:features/main.py:14", note = "feature list" },
  ]
}

data "slidive_component" "forecast_model" {
  id          = "model"
  title       = "Model runner"
  type        = "google_compute_instance"
  description = "Simulates the rivers for 48 hours ahead."
  meta        = { machine_type = "c3-highcpu-44" }
  detail      = data.slidive_layout.model_run.spec
  x           = 2
  y           = 1
  sources = [
    { kind = "live", ref = "gcloud compute instances describe model-runner --zone europe-west1-b", note = "machine type, state" },
    { kind = "code", ref = "floodwatch-model:run.py:1", note = "the steps" },
  ]
}

data "slidive_component" "forecast_store" {
  id          = "store"
  title       = "Forecast store"
  type        = "google_sql_database_instance"
  description = "The last thirty forecasts."
  meta        = { engine = "PostgreSQL 16" }
  x           = 3
  y           = 1
  sources = [
    { kind = "live", ref = "gcloud sql instances describe forecasts", note = "version, tier" },
    { kind = "code", ref = "floodwatch-forecast:schema.sql:12", note = "tables" },
  ]
}

data "slidive_component" "forecast_weather_key" {
  id          = "weather-key"
  title       = "Weather API key"
  type        = "google_secret_manager_secret"
  description = "Credential of the rain forecast provider."
  x           = 1
  y           = 2
  sources     = [{ kind = "iac", ref = "floodwatch-gcp:secrets.tf:4", note = "who can read it" }]
}

data "slidive_component" "forecast_terrain" {
  id          = "terrain"
  title       = "Terrain model"
  type        = "google_storage_bucket"
  description = "Ground height on a two-metre grid."
  x           = 2
  y           = 2
  sources     = [{ kind = "live", ref = "gcloud storage ls gs://terrain.example.com", note = "survey dates" }]
}

data "slidive_component" "forecast_watch" {
  id          = "watch"
  title       = "Threshold watch"
  type        = "google_cloudfunctions2_function"
  description = "Compares a forecast with warning levels."
  x           = 3
  y           = 2
  sources     = [{ kind = "code", ref = "floodwatch-forecast:watch/main.py:58", note = "levels and hysteresis" }]
}

data "slidive_component" "forecast_alert_bus" {
  id          = "alert-bus"
  title       = "Alert bus"
  type        = "azurerm_servicebus_namespace"
  description = "Takes risk events over to Azure."
  link        = { layout = "alerting", component = "alert-bus" }
  x           = 4
  y           = 2
  sources     = [{ kind = "iac", ref = "floodwatch-azure:servicebus.tf:3", note = "queues" }]
}

data "slidive_group" "forecast_model_subnet" {
  id          = "model-subnet"
  title       = "model-subnet"
  ref         = "${local.gcp}/regions/europe-west1/subnetworks/model-subnet"
  exposure    = "private"
  description = "No route to the internet."
  components = [
    data.slidive_component.forecast_model.spec,
    data.slidive_component.forecast_store.spec,
  ]
  sources = [{ kind = "iac", ref = "floodwatch-gcp:network.tf:24", note = "range, firewall" }]
}

data "slidive_group" "forecast_project" {
  id          = "project"
  title       = "floodwatch"
  ref         = local.gcp
  description = "The same project as the reading pipeline."
  groups = [
    data.slidive_group.forecast_model_subnet.spec,
  ]
  components = [
    data.slidive_component.forecast_balancer.spec,
    data.slidive_component.forecast_api.spec,
    data.slidive_component.forecast_tiles.spec,
    data.slidive_component.forecast_features.spec,
    data.slidive_component.forecast_weather_key.spec,
    data.slidive_component.forecast_terrain.spec,
    data.slidive_component.forecast_watch.spec,
  ]
  sources = [{ kind = "live", ref = "gcloud projects describe floodwatch-111111", note = "labels, state" }]
}

locals {
  forecast_relations = {
    public_map_to_balancer  = { from = "public-map", to = "balancer", kind = "network", label = "HTTPS", src = "floodwatch-map:src/api.ts:9" }
    balancer_to_api         = { from = "balancer", to = "api", label = "route", src = "floodwatch-gcp:lb.tf:27" }
    api_to_tiles            = { from = "api", to = "tiles", kind = "data", label = "tiles", src = "floodwatch-forecast:api/cache.py:8" }
    api_to_store            = { from = "api", to = "store", kind = "data", label = "SQL", src = "floodwatch-forecast:api/levels.py:19" }
    warehouse_to_features   = { from = "warehouse", to = "features", kind = "data", label = "history", src = "floodwatch-forecast:features/levels.sql:1" }
    weather_key_to_features = { from = "weather-key", to = "features", kind = "dependency", label = "key", src = "floodwatch-forecast:features/rain.py:6" }
    features_to_model       = { from = "features", to = "model", kind = "async", label = "start", src = "floodwatch-forecast:features/main.py:62" }
    terrain_to_model        = { from = "terrain", to = "model", kind = "data", label = "heights", src = "floodwatch-model:loader.py:44" }
    model_to_store          = { from = "model", to = "store", kind = "data", label = "insert", src = "floodwatch-model:merge.py:51" }
    store_to_watch          = { from = "store", to = "watch", kind = "async", label = "new run", src = "floodwatch-forecast:watch/main.py:21" }
    watch_to_alert_bus      = { from = "watch", to = "alert-bus", kind = "async", label = "risk", src = "floodwatch-forecast:watch/main.py:58" }
  }
}

data "slidive_relation" "forecast" {
  for_each = local.forecast_relations
  from     = each.value.from
  to       = each.value.to
  kind     = try(each.value.kind, null)
  label    = each.value.label
  sources  = [{ kind = "code", ref = each.value.src }]
}

data "slidive_layout" "forecast" {
  id          = "forecast"
  title       = "Flood forecast on Google Cloud"
  description = "The middle row makes a forecast, the top row serves it, the bottom row acts on it."
  components = [
    data.slidive_component.forecast_public_map.spec,
    data.slidive_component.forecast_warehouse.spec,
    data.slidive_component.forecast_alert_bus.spec,
  ]
  groups    = [data.slidive_group.forecast_project.spec]
  relations = values(data.slidive_relation.forecast)[*].spec
  sources   = [{ kind = "iac", ref = "floodwatch-gcp:main.tf:1", note = "all resources of the project" }]
}

# ================================================ level 3: one model run

data "slidive_component" "model_run_features" {
  id          = "features"
  title       = "Feature builder"
  type        = "google_cloudfunctions2_function"
  description = "Levels, rain and soil for each catchment."
  link        = { layout = "forecast", component = "features" }
  x           = 0
  y           = 0
  sources     = [{ kind = "code", ref = "floodwatch-forecast:features/main.py:14", note = "feature list" }]
}

data "slidive_component" "model_run_terrain" {
  id          = "terrain"
  title       = "Terrain model"
  type        = "google_storage_bucket"
  description = "Ground height on a two-metre grid."
  link        = { layout = "forecast", component = "terrain" }
  x           = 0
  y           = 2
  sources     = [{ kind = "live", ref = "gcloud storage ls gs://terrain.example.com", note = "survey dates" }]
}

data "slidive_component" "model_run_loader" {
  id          = "loader"
  title       = "Loader"
  kind        = "function"
  service     = "Model step"
  description = "Cuts the inputs into river catchments."
  x           = 1
  y           = 1
  sources     = [{ kind = "code", ref = "floodwatch-model:loader.py:18", note = "catchment list" }]
}

data "slidive_component" "model_run_dry_run" {
  id          = "dry-run"
  title       = "Dry scenario"
  kind        = "service"
  service     = "Hydraulic solver"
  description = "Less rain than the weather service expects."
  meta        = { rain = "x 0.7" }
  x           = 2
  y           = 0
  sources     = [{ kind = "code", ref = "floodwatch-model:scenarios.yaml:3", note = "rain factor" }]
}

data "slidive_component" "model_run_expected_run" {
  id          = "expected-run"
  title       = "Expected scenario"
  kind        = "service"
  service     = "Hydraulic solver"
  description = "Rain exactly as forecast."
  meta        = { rain = "x 1.0" }
  x           = 2
  y           = 1
  sources     = [{ kind = "code", ref = "floodwatch-model:scenarios.yaml:9", note = "rain factor" }]
}

data "slidive_component" "model_run_wet_run" {
  id          = "wet-run"
  title       = "Wet scenario"
  kind        = "service"
  service     = "Hydraulic solver"
  description = "More rain than the weather service expects."
  meta        = { rain = "x 1.4" }
  x           = 2
  y           = 2
  sources     = [{ kind = "code", ref = "floodwatch-model:scenarios.yaml:15", note = "rain factor" }]
}

data "slidive_component" "model_run_merger" {
  id          = "merger"
  title       = "Merger"
  kind        = "function"
  service     = "Model step"
  description = "Turns three answers into a probability."
  x           = 3
  y           = 1
  sources     = [{ kind = "code", ref = "floodwatch-model:merge.py:26", note = "weights" }]
}

data "slidive_component" "model_run_store" {
  id          = "store"
  title       = "Forecast store"
  type        = "google_sql_database_instance"
  description = "One row per river section and hour."
  link        = { layout = "forecast", component = "store" }
  x           = 4
  y           = 1
  sources     = [{ kind = "code", ref = "floodwatch-forecast:schema.sql:12", note = "tables" }]
}

data "slidive_group" "model_run_vm" {
  id          = "vm"
  title       = "model-runner"
  kind        = "cluster"
  cloud       = "gcp"
  service     = "Compute Engine"
  description = "A large machine that lives for about eight minutes."
  components = [
    data.slidive_component.model_run_loader.spec,
    data.slidive_component.model_run_dry_run.spec,
    data.slidive_component.model_run_expected_run.spec,
    data.slidive_component.model_run_wet_run.spec,
    data.slidive_component.model_run_merger.spec,
  ]
  sources = [{ kind = "iac", ref = "floodwatch-gcp:model.tf:7", note = "machine type, image" }]
}

locals {
  model_run_relations = {
    features_to_loader     = { from = "features", to = "loader", kind = "data", label = "inputs", src = "floodwatch-model:loader.py:18" }
    terrain_to_loader      = { from = "terrain", to = "loader", kind = "data", label = "heights", src = "floodwatch-model:loader.py:44" }
    loader_to_dry_run      = { from = "loader", to = "dry-run", label = "start", src = "floodwatch-model:run.py:21" }
    loader_to_expected_run = { from = "loader", to = "expected-run", label = "start", src = "floodwatch-model:run.py:22" }
    loader_to_wet_run      = { from = "loader", to = "wet-run", label = "start", src = "floodwatch-model:run.py:23" }
    dry_run_to_merger      = { from = "dry-run", to = "merger", label = "levels", src = "floodwatch-model:run.py:30" }
    expected_run_to_merger = { from = "expected-run", to = "merger", label = "levels", src = "floodwatch-model:run.py:31" }
    wet_run_to_merger      = { from = "wet-run", to = "merger", label = "levels", src = "floodwatch-model:run.py:32" }
    merger_to_store        = { from = "merger", to = "store", kind = "data", label = "insert", src = "floodwatch-model:merge.py:51" }
  }
}

data "slidive_relation" "model_run" {
  for_each = local.model_run_relations
  from     = each.value.from
  to       = each.value.to
  kind     = try(each.value.kind, null)
  label    = each.value.label
  sources  = [{ kind = "code", ref = each.value.src }]
}

data "slidive_layout" "model_run" {
  id          = "model-run"
  title       = "Model run: three scenarios, one answer"
  description = "Every hour, or every ten minutes when any river is above its warning level."
  components = [
    data.slidive_component.model_run_features.spec,
    data.slidive_component.model_run_terrain.spec,
    data.slidive_component.model_run_store.spec,
  ]
  groups    = [data.slidive_group.model_run_vm.spec]
  relations = values(data.slidive_relation.model_run)[*].spec
  sources   = [{ kind = "code", ref = "floodwatch-model:run.py:1", note = "order of the steps" }]
}
