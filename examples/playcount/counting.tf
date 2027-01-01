# ================================================== level 2: the new path on ECS
#
# The frame says that everything in it is new; inside it only the exceptions,
# what goes away with the old path, are marked.
#
#        x=0           x=1            x=2            x=3               x=4
#                    ┌ VPC ──────────────────────────┐
#                    │ ┌ ECS cluster ─────────────┐  │
#  y=0  Play stream ─┼─│ Reader ─────── Counter   │─ S3 endpoint ──── Play store
#  y=1               │ │ Track cache    Count check│─ VPN gateway ──── Old warehouse
#                    │ └──────────────────────────┘  │
#                    └───────────────────────────────┘
#  y=2                               Market switch

data "slidive_component" "counting_stream" {
  id          = "play-stream"
  title       = "Play stream"
  type        = "aws_msk_cluster"
  description = "One event per play, kept for seven days."
  link        = { layout = "playcount", component = "play-stream" }
  style       = data.slidive_style.new.spec
  x           = 0
  y           = 0
  sources     = [{ kind = "iac", ref = "playcount-infra:kafka.tf:8", note = "topics, retention" }]
}

data "slidive_component" "counting_reader" {
  id          = "reader"
  title       = "Reader"
  type        = "aws_ecs_service"
  description = "Drops repeated plays and adds the track's owner."
  x           = 1
  y           = 0
  sources = [
    { kind = "live", ref = "aws ecs describe-services --cluster plays --services reader", note = "tasks, image" },
    { kind = "code", ref = "playcount-stream:reader/dedupe.go:19", note = "what a repeated play is" },
  ]
}

data "slidive_component" "counting_counter" {
  id          = "counter"
  title       = "Counter"
  type        = "aws_ecs_service"
  description = "Adds plays up per track, market and hour."
  x           = 2
  y           = 0
  sources = [
    { kind = "live", ref = "aws ecs describe-services --cluster plays --services counter", note = "tasks, image" },
    { kind = "code", ref = "playcount-stream:counter/window.go:33", note = "late plays" },
  ]
}

data "slidive_component" "counting_cache" {
  id          = "track-cache"
  title       = "Track cache"
  type        = "aws_elasticache_replication_group"
  description = "Who owns a track, refreshed every hour."
  x           = 1
  y           = 1
  sources     = [{ kind = "iac", ref = "playcount-infra:redis.tf:3", note = "size, eviction" }]
}

data "slidive_component" "counting_check" {
  id          = "count-check"
  title       = "Count check"
  type        = "aws_ecs_service"
  description = "Compares old and new totals before a market moves."
  detail      = data.slidive_layout.count_check.spec
  x           = 2
  y           = 1
  sources = [
    { kind = "live", ref = "aws ecs describe-services --cluster plays --services count-check", note = "tasks, image" },
    { kind = "code", ref = "playcount-stream:check/main.go:14", note = "when it runs" },
  ]
}

data "slidive_component" "counting_s3_endpoint" {
  id          = "s3-endpoint"
  title       = "S3 endpoint"
  type        = "aws_vpc_endpoint"
  description = "Keeps traffic to S3 off the internet."
  x           = 3
  y           = 0
  sources     = [{ kind = "iac", ref = "playcount-infra:network.tf:44", note = "endpoint policy" }]
}

data "slidive_component" "counting_vpn" {
  id          = "vpn"
  title       = "VPN gateway"
  type        = "aws_vpn_gateway"
  kind        = "gateway"
  service     = "VPN gateway"
  description = "Deprecated: goes when the data centre does."
  meta        = { status = "deprecated" }
  style       = data.slidive_style.deprecated.spec
  x           = 3
  y           = 1
  sources = [
    { kind = "live", ref = "aws ec2 describe-vpn-connections", note = "tunnel state" },
    { kind = "iac", ref = "playcount-infra:vpn.tf:1", note = "routes" },
  ]
}

data "slidive_group" "counting_cluster" {
  id          = "cluster"
  title       = "plays"
  type        = "aws_ecs_cluster"
  description = "Everything that counts plays."
  components = [
    data.slidive_component.counting_reader.spec,
    data.slidive_component.counting_counter.spec,
    data.slidive_component.counting_cache.spec,
    data.slidive_component.counting_check.spec,
  ]
  sources = [{ kind = "iac", ref = "playcount-infra:ecs.tf:2", note = "capacity" }]
}

data "slidive_group" "counting_vpc" {
  id          = "vpc"
  title       = "new: plays network"
  type        = "aws_vpc"
  description = "Private subnets only."
  meta        = { status = "new", cidr = "10.40.0.0/16" }
  style       = data.slidive_style.new.spec
  groups      = [data.slidive_group.counting_cluster.spec]
  boundary = [
    data.slidive_component.counting_s3_endpoint.spec,
    data.slidive_component.counting_vpn.spec,
  ]
  sources = [{ kind = "iac", ref = "playcount-infra:network.tf:1", note = "ranges, subnets" }]
}

locals {
  counting_relations = {
    stream_reader    = { from = "play-stream", to = "reader", kind = "async", label = "plays", style = "new", src = { kind = "code", ref = "playcount-stream:reader/consumer.go:25" } }
    reader_counter   = { from = "reader", to = "counter", kind = "sync", label = "gRPC", style = "new", src = { kind = "code", ref = "playcount-stream:reader/client.go:11" } }
    reader_cache     = { from = "reader", to = "track-cache", kind = "data", label = "look up", style = "new", src = { kind = "code", ref = "playcount-stream:reader/owner.go:27" } }
    counter_check    = { from = "counter", to = "count-check", kind = "async", label = "hour closed", src = { kind = "code", ref = "playcount-stream:counter/window.go:71" } }
    counter_endpoint = { from = "counter", to = "s3-endpoint", kind = "data", label = "append", style = "new", src = { kind = "code", ref = "playcount-stream:counter/sink.go:48" } }
    endpoint_store   = { from = "s3-endpoint", to = "play-store", kind = "network", label = "private", style = "new", src = { kind = "iac", ref = "playcount-infra:network.tf:44" } }
    check_vpn        = { from = "count-check", to = "vpn", kind = "data", label = "old totals", style = "deprecated", src = { kind = "code", ref = "playcount-stream:check/old.go:16" } }
    vpn_warehouse    = { from = "vpn", to = "old-warehouse", kind = "network", label = "tunnel", style = "deprecated", src = { kind = "iac", ref = "playcount-infra:vpn.tf:18" } }
    check_switch     = { from = "count-check", to = "market-switch", kind = "control", label = "market may move", src = { kind = "code", ref = "playcount-stream:check/verdict.go:40" } }
  }
}

data "slidive_relation" "counting" {
  for_each = local.counting_relations
  from     = each.value.from
  to       = each.value.to
  kind     = each.value.kind
  label    = each.value.label
  style    = try(local.styles[each.value.style], null)
  sources  = [{ kind = each.value.src.kind, ref = each.value.src.ref }]
}

data "slidive_layout" "counting" {
  id          = "counting"
  title       = "Counting: the new path"
  description = "A play is in the store within a minute. The thin line to the old warehouse goes last."
  components = [
    data.slidive_component.counting_stream.spec,
    data.slidive_component.play_store_link["counting"].spec,
    data.slidive_component.old_warehouse_link["counting"].spec,
    data.slidive_component.market_switch_link["counting"].spec,
  ]
  groups    = [data.slidive_group.counting_vpc.spec]
  relations = values(data.slidive_relation.counting)[*].spec
  sources   = [{ kind = "iac", ref = "playcount-infra:README.md", note = "what runs where" }]
}

# ============================================= level 3: may a market move yet?
#
#        x=0               x=1              x=2             x=3
#                        ┌ ECS task ───────────────────┐
#  y=0  Play store ──────│ New totals ───── Comparer   │─── Market switch
#  y=1  Old warehouse ───│ Old totals       Limits     │    Differences
#                        └─────────────────────────────┘

data "slidive_component" "check_new_totals" {
  id          = "new-totals"
  title       = "New totals"
  kind        = "service"
  service     = "Go package"
  description = "Sums the hours of one day per track."
  x           = 1
  y           = 0
  sources     = [{ kind = "code", ref = "playcount-stream:check/new.go:12", note = "query" }]
}

data "slidive_component" "check_old_totals" {
  id          = "old-totals"
  title       = "Old totals"
  kind        = "service"
  service     = "Go package"
  description = "Deprecated: deleted with the old warehouse."
  meta        = { status = "deprecated" }
  style       = data.slidive_style.deprecated.spec
  x           = 1
  y           = 1
  sources     = [{ kind = "code", ref = "playcount-stream:check/old.go:16", note = "query" }]
}

data "slidive_component" "check_comparer" {
  id          = "comparer"
  title       = "Comparer"
  kind        = "service"
  service     = "Go package"
  description = "Passes a market after 14 equal days in a row."
  x           = 2
  y           = 0
  sources     = [{ kind = "code", ref = "playcount-stream:check/verdict.go:40", note = "the rule" }]
}

data "slidive_component" "check_limits" {
  id          = "limits"
  title       = "Limits"
  kind        = "storage"
  service     = "Config file"
  description = "Totals may differ by 0.1% per track."
  x           = 2
  y           = 1
  sources     = [{ kind = "deploy", ref = "playcount-stream:check/limits.yaml:1", note = "limit per market" }]
}

data "slidive_component" "check_differences" {
  id          = "differences"
  title       = "Differences"
  type        = "aws_s3_bucket"
  description = "Tracks that do not match, for a person to look at."
  x           = 3
  y           = 1
  sources     = [{ kind = "live", ref = "aws s3 ls s3://example-play-differences/", note = "last report" }]
}

data "slidive_group" "check_task" {
  id          = "task"
  title       = "count-check"
  kind        = "cluster"
  cloud       = "aws"
  service     = "ECS task"
  description = "Runs once a day for every market that has not moved."
  components = [
    data.slidive_component.check_new_totals.spec,
    data.slidive_component.check_old_totals.spec,
    data.slidive_component.check_comparer.spec,
    data.slidive_component.check_limits.spec,
  ]
  sources = [{ kind = "iac", ref = "playcount-infra:check.tf:5", note = "schedule, memory" }]
}

locals {
  check_relations = {
    new_store      = { from = "new-totals", to = "play-store", kind = "data", label = "read", style = "new", src = { kind = "code", ref = "playcount-stream:check/new.go:12" } }
    old_warehouse  = { from = "old-totals", to = "old-warehouse", kind = "data", label = "read", style = "deprecated", src = { kind = "code", ref = "playcount-stream:check/old.go:16" } }
    comparer_new   = { from = "comparer", to = "new-totals", kind = "sync", label = "one day", src = { kind = "code", ref = "playcount-stream:check/verdict.go:22" } }
    comparer_old   = { from = "comparer", to = "old-totals", kind = "sync", label = "same day", style = "deprecated", src = { kind = "code", ref = "playcount-stream:check/verdict.go:23" } }
    comparer_limit = { from = "comparer", to = "limits", kind = "dependency", label = "uses", src = { kind = "code", ref = "playcount-stream:check/verdict.go:31" } }
    comparer_diff  = { from = "comparer", to = "differences", kind = "data", label = "report", src = { kind = "code", ref = "playcount-stream:check/report.go:9" } }
    comparer_move  = { from = "comparer", to = "market-switch", kind = "control", label = "may move", src = { kind = "code", ref = "playcount-stream:check/verdict.go:40" } }
  }
}

data "slidive_relation" "check" {
  for_each = local.check_relations
  from     = each.value.from
  to       = each.value.to
  kind     = each.value.kind
  label    = each.value.label
  style    = try(local.styles[each.value.style], null)
  sources  = [{ kind = each.value.src.kind, ref = each.value.src.ref }]
}

data "slidive_layout" "count_check" {
  id          = "count-check"
  title       = "Count check: may a market move?"
  description = "A market moves when both paths have agreed for 14 days."
  components = [
    data.slidive_component.play_store_link["count_check"].spec,
    data.slidive_component.old_warehouse_link["count_check"].spec,
    data.slidive_component.market_switch_link["count_check"].spec,
    data.slidive_component.check_differences.spec,
  ]
  groups    = [data.slidive_group.check_task.spec]
  relations = values(data.slidive_relation.check)[*].spec
  sources   = [{ kind = "doc", ref = "https://docs.example.com/playcount/count-check", note = "why 14 days and 0.1%" }]
}
