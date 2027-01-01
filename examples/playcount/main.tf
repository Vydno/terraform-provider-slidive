# Playcount: a fictional music service that counts plays and pays royalties for
# them, in the middle of a migration. A streaming path on AWS replaces a night
# batch in the old data centre, one market (country) at a time: 36 of 40 markets
# have moved. The styles below tell the story on every slide.
#
#   playcount                  this file
#   ├── counting               counting.tf      the new path
#   │   └── count-check        counting.tf      decides when a market may move
#   ├── night-batch            night-batch.tf   the old path, off on 30 June
#   └── statements             statements.tf    a legacy consumer that reads both

terraform {
  required_providers {
    slidive = { source = "vydno/slidive", version = "~> 0.1" }
    local   = { source = "hashicorp/local", version = "~> 2.5" }
  }
}

# Stand-ins for real identifiers. In a real stack you would write
#   ref = aws_msk_cluster.plays.arn / aws_ecs_service.counting.id ...
locals {
  region  = "eu-west-1"
  account = "111122223333"
}

# ===================================================================== styles
#
# One style per status, used for cards, group frames and arrows alike:
#
#              card and frame     arrow     meaning
#   deprecated dashed, hatched    thin      being switched off, do not build on it
#   legacy     double line        medium    old but in use, stays for now
#   new        thick solid line   thick     where the traffic is going
#
# The status is also written in the group titles and descriptions, so nobody has
# to tell red from amber. --accent, --gc and --rc are the colours the viewer
# draws a card, a group frame and an arrow with; mixing them with --ink keeps
# them readable on a dark and on a light background. The second line of "legacy"
# is a box-shadow: an outline would draw a box around the arrows too.

data "slidive_style" "deprecated" {
  name = "deprecated"
  css  = file("${path.module}/deprecated.css")
}

data "slidive_style" "legacy" {
  name = "legacy"
  css  = <<-CSS
    --accent: color-mix(in srgb, #d97706 78%, var(--ink));
    --gc: color-mix(in srgb, #d97706 78%, var(--ink));
    --rc: color-mix(in srgb, #d97706 78%, var(--ink));
    border: 2px solid var(--accent);
    box-shadow: 0 0 0 2px var(--bg-mid), 0 0 0 4px var(--accent);
    stroke-width: 2.2;
  CSS
}

data "slidive_style" "new" {
  name = "new"
  css  = <<-CSS
    --accent: color-mix(in srgb, #0d9f8c 78%, var(--ink));
    --gc: color-mix(in srgb, #0d9f8c 78%, var(--ink));
    --rc: color-mix(in srgb, #0d9f8c 78%, var(--ink));
    border: 3px solid var(--accent);
    stroke-width: 3.2;
  CSS
}

# For a slide on which everything is deprecated: a dashed line around the slide
# instead of a mark on every block.
data "slidive_style" "retiring_slide" {
  name = "retiring-slide"
  css  = <<-CSS
    --edge: color-mix(in srgb, #e5484d 45%, transparent);
    border-radius: 28px;
    outline: 3px dashed color-mix(in srgb, #e5484d 78%, var(--ink));
    outline-offset: -14px;
  CSS
}

# ================================================= level 1: old and new at once
#
#        x=0                x=1               x=2               x=3
#                         ┌ new ──────────────────────────────────────────┐
#  y=0                    │ Play stream ──── Counting ──────── Play store │
#                         └───────────────────────────────────────────────┘
#                                           ┌ legacy ─────────────────────┐
#  y=1  Market switch      Record labels ───│ Statement files ─ Statements │
#                                           └─────────────────────────────┘
#                         ┌ deprecated ───────────────────────────────────┐
#  y=2  Playback servers ─│ Log collector ── Night batch ── Old warehouse │
#                         └───────────────────────────────────────────────┘

data "slidive_component" "playback" {
  id          = "playback"
  title       = "Playback servers"
  kind        = "service"
  service     = "Audio delivery"
  description = "Report a play after 30 seconds of music."
  x           = 0
  y           = 2
  sources     = [{ kind = "code", ref = "playback:internal/plays/report.go:52", note = "what counts as a play" }]
}

data "slidive_component" "market_switch" {
  id          = "market-switch"
  title       = "Market switch"
  kind        = "service"
  service     = "Feature flags"
  description = "Sends each market down the old or the new path."
  meta        = { moved = "36 of 40 markets" }
  x           = 0
  y           = 1
  sources = [
    { kind = "live", ref = "curl -s https://flags.example.com/v1/flags/plays-path", note = "which markets have moved" },
    { kind = "doc", ref = "https://docs.example.com/playcount/migration", note = "order of the markets" },
  ]
}

data "slidive_component" "labels" {
  id          = "labels"
  title       = "Record labels"
  kind        = "user"
  description = "Collect a statement every month."
  x           = 1
  y           = 1
  sources     = [{ kind = "doc", ref = "https://docs.example.com/statements/recipients", note = "who receives what" }]
}

# ---------------------------------------------------------------- the new path

data "slidive_component" "play_stream" {
  id          = "play-stream"
  title       = "Play stream"
  ref         = "arn:aws:kafka:${local.region}:${local.account}:cluster/plays/11111111-2222-3333-4444-555555555555-1"
  description = "One event per play, kept for seven days."
  style       = data.slidive_style.new.spec
  x           = 1
  y           = 0
  sources = [
    { kind = "live", ref = "aws kafka list-clusters-v2 --cluster-name-filter plays", note = "version, brokers" },
    { kind = "iac", ref = "playcount-infra:kafka.tf:8", note = "topics, retention" },
  ]
}

data "slidive_component" "counting" {
  id          = "counting"
  title       = "Counting"
  ref         = "arn:aws:ecs:${local.region}:${local.account}:service/plays/counting"
  description = "Counts plays within a minute."
  detail      = data.slidive_layout.counting.spec
  style       = data.slidive_style.new.spec
  x           = 2
  y           = 0
  sources = [
    { kind = "live", ref = "aws ecs describe-services --cluster plays --services counting", note = "tasks, image" },
    { kind = "code", ref = "playcount-stream:README.md", note = "how a play is counted" },
  ]
}

data "slidive_component" "play_store" {
  id          = "play-store"
  title       = "Play store"
  ref         = "arn:aws:s3:::example-play-store"
  description = "Plays and totals as tables on S3."
  style       = data.slidive_style.new.spec
  x           = 3
  y           = 0
  sources = [
    { kind = "live", ref = "aws s3api get-bucket-lifecycle-configuration --bucket example-play-store", note = "how long plays are kept" },
    { kind = "iac", ref = "terraform-aws-tables@3.1.0:bucket.tf:5", note = "pinned module: layout, encryption" },
  ]
}

data "slidive_group" "new" {
  id          = "new-path"
  title       = "new: takes over all markets"
  type        = "aws_organizations_account"
  description = "The streaming path. 36 of 40 markets are counted here."
  meta        = { status = "new", account = local.account }
  style       = data.slidive_style.new.spec
  components = [
    data.slidive_component.play_stream.spec,
    data.slidive_component.counting.spec,
    data.slidive_component.play_store.spec,
  ]
  sources = [{ kind = "live", ref = "aws sts get-caller-identity", note = "account" }]
}

# --------------------------------------------------------- the legacy consumer

data "slidive_component" "statement_files" {
  id          = "statement-files"
  title       = "Statement files"
  kind        = "storage"
  service     = "SFTP server"
  description = "Legacy: some labels only take files."
  meta        = { status = "legacy" }
  style       = data.slidive_style.legacy.spec
  x           = 2
  y           = 1
  sources     = [{ kind = "deploy", ref = "statements:ansible/sftp.yml:14", note = "folders, accounts" }]
}

data "slidive_component" "statements" {
  id          = "statement-app"
  title       = "Statement app"
  kind        = "service"
  service     = "Java on VMs"
  description = "Legacy: works out what we owe each label."
  meta        = { status = "legacy" }
  detail      = data.slidive_layout.statements.spec
  style       = data.slidive_style.legacy.spec
  x           = 3
  y           = 1
  sources = [
    { kind = "live", ref = "curl -s https://statements.example.com/actuator/info", note = "running version" },
    { kind = "code", ref = "statements:README.md", note = "monthly run" },
  ]
}

data "slidive_group" "legacy" {
  id          = "legacy"
  title       = "legacy: in use, no new features"
  kind        = "cluster"
  service     = "VM cluster"
  description = "Stays after the migration. It only changes where it reads from."
  meta        = { status = "legacy" }
  style       = data.slidive_style.legacy.spec
  components  = [data.slidive_component.statement_files.spec, data.slidive_component.statements.spec]
  sources     = [{ kind = "deploy", ref = "statements:ansible/inventory.yml:3", note = "hosts" }]
}

# --------------------------------------------------------- the deprecated path

data "slidive_component" "log_collector" {
  id          = "log-collector"
  title       = "Log collector"
  kind        = "gateway"
  service     = "Log server"
  description = "Deprecated: takes play logs from 4 markets."
  meta        = { status = "deprecated" }
  style       = data.slidive_style.deprecated.spec
  x           = 1
  y           = 2
  sources     = [{ kind = "deploy", ref = "playcount-batch:puppet/collector.pp:9", note = "ports, log folders" }]
}

data "slidive_component" "night_batch" {
  id          = "night-batch"
  title       = "Night batch"
  kind        = "function"
  service     = "Batch jobs"
  description = "Deprecated: counts yesterday's plays by 6:00."
  meta        = { status = "deprecated" }
  detail      = data.slidive_layout.night_batch.spec
  style       = data.slidive_style.deprecated.spec
  x           = 2
  y           = 2
  sources     = [{ kind = "code", ref = "playcount-batch:jobs/README.md", note = "order of the jobs" }]
}

data "slidive_component" "old_warehouse" {
  id          = "old-warehouse"
  title       = "Old warehouse"
  kind        = "database"
  service     = "PostgreSQL"
  description = "Deprecated: daily totals since 2009."
  meta        = { status = "deprecated" }
  style       = data.slidive_style.deprecated.spec
  x           = 3
  y           = 2
  sources = [
    { kind = "live", ref = "psql -h warehouse.example.com -c '\\dt+ totals.*'", note = "tables and sizes" },
    { kind = "doc", ref = "https://docs.example.com/playcount/switch-off", note = "who still reads it" },
  ]
}

data "slidive_group" "deprecated" {
  id          = "old-path"
  title       = "deprecated: off on 30 June"
  kind        = "network"
  service     = "Data centre"
  description = "The night batch. 4 of 40 markets are still counted here."
  meta        = { status = "deprecated" }
  style       = data.slidive_style.deprecated.spec
  components = [
    data.slidive_component.log_collector.spec,
    data.slidive_component.night_batch.spec,
    data.slidive_component.old_warehouse.spec,
  ]
  sources = [{ kind = "doc", ref = "https://docs.example.com/playcount/switch-off", note = "date, checklist" }]
}

# One data block per slide draws all of its arrows. `src` is where to verify the
# arrow; its kind says what the reference points at.
locals {
  root_relations = {
    switch_playback   = { from = "market-switch", to = "playback", kind = "control", label = "path per market", src = { kind = "code", ref = "playback:internal/plays/path.go:21" } }
    playback_stream   = { from = "playback", to = "play-stream", kind = "async", label = "36 markets", style = "new", src = { kind = "code", ref = "playback:internal/plays/kafka.go:30" } }
    playback_logs     = { from = "playback", to = "log-collector", kind = "data", label = "4 markets", style = "deprecated", src = { kind = "code", ref = "playback:internal/plays/logfile.go:17" } }
    stream_counting   = { from = "play-stream", to = "counting", kind = "async", label = "plays", style = "new", src = { kind = "code", ref = "playcount-stream:reader/consumer.go:25" } }
    counting_store    = { from = "counting", to = "play-store", kind = "data", label = "append", style = "new", src = { kind = "code", ref = "playcount-stream:counter/sink.go:48" } }
    logs_batch        = { from = "log-collector", to = "night-batch", kind = "data", label = "log files", style = "deprecated", src = { kind = "code", ref = "playcount-batch:jobs/load.py:12" } }
    batch_warehouse   = { from = "night-batch", to = "old-warehouse", kind = "data", label = "load", style = "deprecated", src = { kind = "code", ref = "playcount-batch:jobs/count.sql:1" } }
    statements_store  = { from = "statement-app", to = "play-store", kind = "data", label = "36 markets", style = "new", src = { kind = "deploy", ref = "statements:config/production.yml:31" } }
    statements_old    = { from = "statement-app", to = "old-warehouse", kind = "data", label = "4 markets", style = "deprecated", src = { kind = "deploy", ref = "statements:config/production.yml:38" } }
    statements_files  = { from = "statement-app", to = "statement-files", kind = "data", label = "CSV", style = "legacy", src = { kind = "code", ref = "statements:src/main/java/Export.java:66" } }
    labels_statements = { from = "labels", to = "statement-files", kind = "network", label = "SFTP", style = "legacy", src = { kind = "deploy", ref = "statements:ansible/sftp.yml:22" } }
  }

  # The styles by name, for the `style` of the arrows.
  styles = {
    deprecated = data.slidive_style.deprecated.spec
    legacy     = data.slidive_style.legacy.spec
    new        = data.slidive_style.new.spec
  }
}

data "slidive_relation" "root" {
  for_each = local.root_relations
  from     = each.value.from
  to       = each.value.to
  kind     = each.value.kind
  label    = each.value.label
  style    = try(local.styles[each.value.style], null)
  sources  = [{ kind = each.value.src.kind, ref = each.value.src.ref }]
}

data "slidive_layout" "root" {
  id          = "playcount"
  title       = "Playcount"
  description = "Moving off the night batch: 36 of 40 markets are on the new path already."
  components = [
    data.slidive_component.playback.spec,
    data.slidive_component.market_switch.spec,
    data.slidive_component.labels.spec,
  ]
  groups    = [data.slidive_group.new.spec, data.slidive_group.legacy.spec, data.slidive_group.deprecated.spec]
  relations = values(data.slidive_relation.root)[*].spec
  sources   = [{ kind = "doc", ref = "https://docs.example.com/playcount/migration", note = "plan and current state" }]
}

# ========================================================= links to this slide
#
# These blocks also stand on the slides below, each time in another cell: one
# data block per block, one instance per slide.

data "slidive_component" "play_store_link" {
  for_each = {
    counting    = { x = 4, y = 0 }
    count_check = { x = 0, y = 0 }
    night_batch = { x = 3, y = 0 }
    statements  = { x = 0, y = 0 }
  }
  id          = "play-store"
  title       = "Play store"
  type        = "aws_s3_bucket"
  description = "Plays and totals as tables on S3."
  link        = { layout = "playcount", component = "play-store" }
  style       = data.slidive_style.new.spec
  x           = each.value.x
  y           = each.value.y
  sources     = [{ kind = "iac", ref = "terraform-aws-tables@3.1.0:bucket.tf:5", note = "pinned module: layout, encryption" }]
}

data "slidive_component" "old_warehouse_link" {
  for_each = {
    counting    = { x = 4, y = 1 }
    count_check = { x = 0, y = 1 }
    night_batch = { x = 3, y = 1 }
    statements  = { x = 0, y = 1 }
  }
  id          = "old-warehouse"
  title       = "Old warehouse"
  kind        = "database"
  service     = "PostgreSQL"
  description = "Deprecated: daily totals since 2009."
  link        = { layout = "playcount", component = "old-warehouse" }
  style       = data.slidive_style.deprecated.spec
  x           = each.value.x
  y           = each.value.y
  sources     = [{ kind = "doc", ref = "https://docs.example.com/playcount/switch-off", note = "who still reads it" }]
}

data "slidive_component" "market_switch_link" {
  for_each = {
    counting    = { x = 2, y = 2 }
    count_check = { x = 3, y = 0 }
  }
  id          = "market-switch"
  title       = "Market switch"
  kind        = "service"
  service     = "Feature flags"
  description = "Sends each market down the old or the new path."
  link        = { layout = "playcount", component = "market-switch" }
  x           = each.value.x
  y           = each.value.y
  sources     = [{ kind = "live", ref = "curl -s https://flags.example.com/v1/flags/plays-path", note = "which markets have moved" }]
}

# ==================================================================== publish

data "slidive_bundle" "site" {
  root = data.slidive_layout.root.spec
}

resource "local_file" "site" {
  for_each = data.slidive_bundle.site.files
  filename = "${path.module}/site/${each.key}"
  content  = each.value
}

output "open" {
  value = "file://${abspath(path.module)}/site/index.html"
}
