# ================================================ level 2: Kubernetes on GKE

data "slidive_component" "pipeline_readings" {
  id          = "readings"
  title       = "Gauge readings"
  type        = "google_pubsub_topic"
  description = "Raw readings from the edge."
  link        = { layout = "floodwatch", component = "readings" }
  x           = 0
  y           = 1
  sources     = [{ kind = "live", ref = "gcloud pubsub subscriptions describe streams-readings", note = "backlog, ack deadline" }]
}

data "slidive_component" "pipeline_gap_filler" {
  id          = "gap-filler"
  title       = "Gap filler"
  type        = "kubernetes_cron_job_v1"
  description = "Marks windows in which no reading arrived."
  meta        = { schedule = "*/15 * * * *" }
  x           = 3
  y           = 0
  sources = [
    { kind = "live", ref = "kubectl -n platform get cronjob gap-filler", note = "last run" },
    { kind = "deploy", ref = "floodwatch-streams:deploy/gap-filler.yaml:6", note = "schedule" },
  ]
}

data "slidive_component" "pipeline_autoscaler" {
  id          = "autoscaler"
  title       = "Autoscaler"
  type        = "helm_release"
  description = "Adds pods when the river, and the load, rises."
  meta        = { min = "2", max = "24" }
  x           = 2
  y           = 0
  sources     = [{ kind = "live", ref = "helm -n platform get values autoscaler", note = "thresholds" }]
}

data "slidive_component" "pipeline_consumer" {
  id          = "consumer"
  title       = "Consumer"
  type        = "kubernetes_deployment_v1"
  description = "Pulls batches and removes duplicates."
  x           = 1
  y           = 1
  sources = [
    { kind = "live", ref = "kubectl -n readings get deployment consumer", note = "replicas, image" },
    { kind = "code", ref = "floodwatch-streams:consumer/main.py:12", note = "batch size" },
  ]
}

data "slidive_component" "pipeline_quality_control" {
  id          = "quality-control"
  title       = "Quality control"
  type        = "kubernetes_deployment_v1"
  description = "Throws out readings that cannot be true."
  detail      = data.slidive_layout.quality_control.spec
  x           = 2
  y           = 1
  sources = [
    { kind = "live", ref = "kubectl -n readings get deployment quality-control", note = "replicas, image" },
    { kind = "code", ref = "floodwatch-streams:quality/main.py:1", note = "the checks" },
  ]
}

data "slidive_component" "pipeline_aggregator" {
  id          = "aggregator"
  title       = "Aggregator"
  type        = "kubernetes_stateful_set_v1"
  description = "Five-minute averages per station."
  x           = 3
  y           = 1
  sources = [
    { kind = "live", ref = "kubectl -n readings get statefulset aggregator", note = "replicas, volumes" },
    { kind = "code", ref = "floodwatch-streams:aggregator/window.py:20", note = "window size" },
  ]
}

data "slidive_component" "pipeline_warehouse" {
  id          = "warehouse"
  title       = "Level history"
  type        = "google_bigquery_dataset"
  description = "Clean averages, one row per window."
  link        = { layout = "floodwatch", component = "warehouse" }
  x           = 4
  y           = 1
  sources     = [{ kind = "live", ref = "bq show levels.five_minutes", note = "schema, row count" }]
}

data "slidive_component" "pipeline_rejected" {
  id          = "rejected"
  title       = "Rejected readings"
  type        = "google_pubsub_topic"
  description = "Bad readings with the reason attached."
  x           = 2
  y           = 2
  sources = [
    { kind = "live", ref = "gcloud pubsub topics describe rejected-readings", note = "retention" },
    { kind = "iac", ref = "floodwatch-gcp:pubsub.tf:19", note = "topic" },
  ]
}

data "slidive_component" "pipeline_last_levels" {
  id          = "last-levels"
  title       = "Last levels"
  type        = "google_redis_instance"
  description = "Latest accepted level of every station."
  x           = 3
  y           = 2
  sources = [
    { kind = "live", ref = "gcloud redis instances describe last-levels --region europe-west1", note = "memory, version" },
    { kind = "iac", ref = "floodwatch-gcp:redis.tf:2", note = "size" },
  ]
}

data "slidive_group" "pipeline_platform" {
  id          = "platform"
  title       = "platform"
  type        = "kubernetes_namespace_v1"
  description = "Helpers that are not on the path of a reading."
  components = [
    data.slidive_component.pipeline_gap_filler.spec,
    data.slidive_component.pipeline_autoscaler.spec,
  ]
  sources = [{ kind = "deploy", ref = "floodwatch-streams:deploy/platform/namespace.yaml", note = "labels, quotas" }]
}

data "slidive_group" "pipeline_readings_ns" {
  id          = "readings-ns"
  title       = "readings"
  type        = "kubernetes_namespace_v1"
  description = "The path of a reading."
  components = [
    data.slidive_component.pipeline_consumer.spec,
    data.slidive_component.pipeline_quality_control.spec,
    data.slidive_component.pipeline_aggregator.spec,
  ]
  sources = [{ kind = "deploy", ref = "floodwatch-streams:deploy/readings/namespace.yaml", note = "labels, quotas" }]
}

data "slidive_group" "pipeline_cluster" {
  id          = "cluster"
  title       = "streams"
  ref         = "${local.gcp_region}/clusters/streams"
  type        = "google_container_cluster"
  description = "Regional cluster on three zones."
  groups = [
    data.slidive_group.pipeline_platform.spec,
    data.slidive_group.pipeline_readings_ns.spec,
  ]
  sources = [{ kind = "live", ref = "gcloud container clusters describe streams --region europe-west1", note = "version, node pools" }]
}

data "slidive_group" "pipeline_network" {
  id          = "network"
  title       = "data-network"
  ref         = "${local.gcp}/global/networks/data-network"
  description = "Private nodes, no public addresses."
  groups = [
    data.slidive_group.pipeline_cluster.spec,
  ]
  sources = [{ kind = "iac", ref = "floodwatch-gcp:network.tf:1", note = "ranges, peering" }]
}

locals {
  pipeline_relations = {
    readings_to_consumer           = { from = "readings", to = "consumer", kind = "async", label = "pull", src = "floodwatch-streams:consumer/main.py:12" }
    gap_filler_to_aggregator       = { from = "gap-filler", to = "aggregator", kind = "control", label = "mark gaps", src = "floodwatch-streams:gapfiller/main.py:29" }
    autoscaler_to_quality_control  = { from = "autoscaler", to = "quality-control", kind = "control", label = "scale", src = "floodwatch-streams:deploy/platform/autoscaler.yaml:11" }
    consumer_to_quality_control    = { from = "consumer", to = "quality-control", label = "gRPC", src = "floodwatch-streams:consumer/client.py:8" }
    quality_control_to_aggregator  = { from = "quality-control", to = "aggregator", label = "accepted", src = "floodwatch-streams:quality/main.py:35" }
    aggregator_to_warehouse        = { from = "aggregator", to = "warehouse", kind = "data", label = "append", src = "floodwatch-streams:aggregator/sink.py:41" }
    quality_control_to_rejected    = { from = "quality-control", to = "rejected", kind = "async", label = "rejected", src = "floodwatch-streams:quality/quarantine.py:25" }
    quality_control_to_last_levels = { from = "quality-control", to = "last-levels", kind = "data", label = "compare", src = "floodwatch-streams:quality/neighbours.py:44" }
  }
}

data "slidive_relation" "pipeline" {
  for_each = local.pipeline_relations
  from     = each.value.from
  to       = each.value.to
  kind     = try(each.value.kind, null)
  label    = each.value.label
  sources  = [{ kind = "code", ref = each.value.src }]
}

data "slidive_layout" "pipeline" {
  id          = "pipeline"
  title       = "Reading pipeline: the streams cluster"
  description = "From raw readings to trusted five-minute averages, usually within ten seconds."
  components = [
    data.slidive_component.pipeline_readings.spec,
    data.slidive_component.pipeline_warehouse.spec,
    data.slidive_component.pipeline_rejected.spec,
    data.slidive_component.pipeline_last_levels.spec,
  ]
  groups    = [data.slidive_group.pipeline_network.spec]
  relations = values(data.slidive_relation.pipeline)[*].spec
  sources   = [{ kind = "deploy", ref = "floodwatch-streams:deploy/kustomization.yaml", note = "everything that is deployed" }]
}

# ================================================ level 3: one pod

data "slidive_component" "quality_control_consumer" {
  id          = "consumer"
  title       = "Consumer"
  type        = "kubernetes_deployment_v1"
  description = "Hands over one batch at a time."
  link        = { layout = "pipeline", component = "consumer" }
  x           = 0
  y           = 0
  sources     = [{ kind = "code", ref = "floodwatch-streams:consumer/main.py:12", note = "batch size" }]
}

data "slidive_component" "quality_control_decoder" {
  id          = "decoder"
  title       = "Decoder"
  kind        = "function"
  service     = "Python module"
  description = "Unpacks a batch and converts the units."
  x           = 1
  y           = 0
  sources     = [{ kind = "code", ref = "floodwatch-streams:quality/decode.py:9", note = "payload versions" }]
}

data "slidive_component" "quality_control_range_check" {
  id          = "range-check"
  title       = "Range check"
  kind        = "function"
  service     = "Python module"
  description = "Is this level possible at this station?"
  x           = 2
  y           = 0
  sources     = [{ kind = "code", ref = "floodwatch-streams:quality/range.py:22", note = "limits per station" }]
}

data "slidive_component" "quality_control_neighbour_check" {
  id          = "neighbour-check"
  title       = "Neighbour check"
  kind        = "function"
  service     = "Python module"
  description = "Do gauges up and down the river agree?"
  x           = 3
  y           = 0
  sources     = [{ kind = "code", ref = "floodwatch-streams:quality/neighbours.py:31", note = "distance and tolerance" }]
}

data "slidive_component" "quality_control_quarantine" {
  id          = "quarantine"
  title       = "Quarantine"
  kind        = "security"
  service     = "Python module"
  description = "Labels a bad reading with the reason."
  x           = 2
  y           = 1
  sources     = [{ kind = "code", ref = "floodwatch-streams:quality/quarantine.py:7", note = "reason codes" }]
}

data "slidive_component" "quality_control_aggregator" {
  id          = "aggregator"
  title       = "Aggregator"
  type        = "kubernetes_stateful_set_v1"
  description = "Gets accepted readings only."
  link        = { layout = "pipeline", component = "aggregator" }
  x           = 4
  y           = 0
  sources     = [{ kind = "deploy", ref = "floodwatch-streams:deploy/aggregator.yaml:1", note = "replicas" }]
}

data "slidive_component" "quality_control_last_levels" {
  id          = "last-levels"
  title       = "Last levels"
  type        = "google_redis_instance"
  description = "Latest level of every station."
  link        = { layout = "pipeline", component = "last-levels" }
  x           = 4
  y           = 1
  sources     = [{ kind = "iac", ref = "floodwatch-gcp:redis.tf:2", note = "size" }]
}

data "slidive_component" "quality_control_rejected" {
  id          = "rejected"
  title       = "Rejected readings"
  type        = "google_pubsub_topic"
  description = "Kept for the field crew to look at."
  link        = { layout = "pipeline", component = "rejected" }
  x           = 2
  y           = 2
  sources     = [{ kind = "iac", ref = "floodwatch-gcp:pubsub.tf:19", note = "topic" }]
}

data "slidive_group" "quality_control_pod" {
  id          = "pod"
  title       = "quality-control"
  type        = "kubernetes_deployment_v1"
  description = "One process per pod, six pods."
  components = [
    data.slidive_component.quality_control_decoder.spec,
    data.slidive_component.quality_control_range_check.spec,
    data.slidive_component.quality_control_neighbour_check.spec,
    data.slidive_component.quality_control_quarantine.spec,
  ]
  sources = [{ kind = "deploy", ref = "floodwatch-streams:deploy/quality.yaml:1", note = "replicas, limits" }]
}

locals {
  quality_control_relations = {
    consumer_to_decoder            = { from = "consumer", to = "decoder", label = "gRPC", src = "floodwatch-streams:quality/server.py:16" }
    decoder_to_range_check         = { from = "decoder", to = "range-check", label = "reading", src = "floodwatch-streams:quality/main.py:28" }
    range_check_to_neighbour_check = { from = "range-check", to = "neighbour-check", label = "in range", src = "floodwatch-streams:quality/main.py:31" }
    neighbour_check_to_aggregator  = { from = "neighbour-check", to = "aggregator", label = "accepted", src = "floodwatch-streams:quality/main.py:35" }
    neighbour_check_to_last_levels = { from = "neighbour-check", to = "last-levels", kind = "data", label = "compare", src = "floodwatch-streams:quality/neighbours.py:44" }
    decoder_to_quarantine          = { from = "decoder", to = "quarantine", kind = "async", label = "corrupt", src = "floodwatch-streams:quality/decode.py:30" }
    range_check_to_quarantine      = { from = "range-check", to = "quarantine", kind = "async", label = "off scale", src = "floodwatch-streams:quality/range.py:39" }
    neighbour_check_to_quarantine  = { from = "neighbour-check", to = "quarantine", kind = "async", label = "outlier", src = "floodwatch-streams:quality/neighbours.py:58" }
    quarantine_to_rejected         = { from = "quarantine", to = "rejected", kind = "async", label = "publish", src = "floodwatch-streams:quality/quarantine.py:25" }
  }
}

data "slidive_relation" "quality_control" {
  for_each = local.quality_control_relations
  from     = each.value.from
  to       = each.value.to
  kind     = try(each.value.kind, null)
  label    = each.value.label
  sources  = [{ kind = "code", ref = each.value.src }]
}

data "slidive_layout" "quality_control" {
  id          = "quality-control"
  title       = "Quality control: inside the pod"
  description = "A reading passes two checks or leaves with a reason. Nothing is dropped silently."
  components = [
    data.slidive_component.quality_control_consumer.spec,
    data.slidive_component.quality_control_aggregator.spec,
    data.slidive_component.quality_control_last_levels.spec,
    data.slidive_component.quality_control_rejected.spec,
  ]
  groups    = [data.slidive_group.quality_control_pod.spec]
  relations = values(data.slidive_relation.quality_control)[*].spec
  sources   = [{ kind = "code", ref = "floodwatch-streams:quality/main.py:1", note = "order of the steps" }]
}
