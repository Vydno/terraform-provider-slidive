# ================================================== level 2: the path that goes
#
# Everything here is deprecated, so the slide and the frame carry a style and the
# blocks in the frame do not. The one thick line is the history moving out.
#
#        x=0               x=1              x=2             x=3
#                        ┌ batch hosts ────────────────┐
#  y=0  Log collector ───│ File loader ─── Shared disk │    Play store
#  y=1                   │ Scheduler ───── Count job   │─── Old warehouse
#                        └─────────────────────────────┘

data "slidive_component" "batch_collector" {
  id          = "log-collector"
  title       = "Log collector"
  kind        = "gateway"
  service     = "Log server"
  description = "Deprecated: takes play logs from 4 markets."
  link        = { layout = "playcount", component = "log-collector" }
  style       = data.slidive_style.deprecated.spec
  x           = 0
  y           = 0
  sources     = [{ kind = "deploy", ref = "playcount-batch:puppet/collector.pp:9", note = "ports, log folders" }]
}

data "slidive_component" "batch_loader" {
  id          = "file-loader"
  title       = "File loader"
  kind        = "function"
  service     = "Python script"
  description = "Unpacks the logs and drops broken lines."
  x           = 1
  y           = 0
  sources     = [{ kind = "code", ref = "playcount-batch:jobs/load.py:12", note = "file names, checks" }]
}

data "slidive_component" "batch_disk" {
  id          = "shared-disk"
  title       = "Shared disk"
  kind        = "storage"
  service     = "NFS"
  description = "One folder per night, kept for a week."
  x           = 2
  y           = 0
  sources     = [{ kind = "live", ref = "ssh batch-1.example.com df -h /srv/plays", note = "free space" }]
}

data "slidive_component" "batch_scheduler" {
  id          = "scheduler"
  title       = "Scheduler"
  kind        = "service"
  service     = "cron"
  description = "Starts both jobs by the clock, ready or not."
  x           = 1
  y           = 1
  sources     = [{ kind = "deploy", ref = "playcount-batch:puppet/cron.pp:4", note = "start times" }]
}

data "slidive_component" "batch_count" {
  id          = "count-job"
  title       = "Count job"
  kind        = "function"
  service     = "SQL script"
  description = "Counts the whole day again after any error."
  x           = 2
  y           = 1
  sources     = [{ kind = "code", ref = "playcount-batch:jobs/count.sql:1", note = "how plays are counted" }]
}

data "slidive_group" "batch_hosts" {
  id          = "batch-hosts"
  title       = "deprecated: batch hosts"
  kind        = "cluster"
  service     = "Servers"
  description = "Two servers that are returned after the switch-off."
  meta        = { status = "deprecated" }
  style       = data.slidive_style.deprecated.spec
  components = [
    data.slidive_component.batch_loader.spec,
    data.slidive_component.batch_disk.spec,
    data.slidive_component.batch_scheduler.spec,
    data.slidive_component.batch_count.spec,
  ]
  sources = [{ kind = "deploy", ref = "playcount-batch:puppet/site.pp:1", note = "what is installed" }]
}

locals {
  batch_relations = {
    collector_loader  = { from = "log-collector", to = "file-loader", kind = "data", label = "log files", style = "deprecated", src = { kind = "code", ref = "playcount-batch:jobs/load.py:12" } }
    loader_disk       = { from = "file-loader", to = "shared-disk", kind = "data", label = "clean files", style = "deprecated", src = { kind = "code", ref = "playcount-batch:jobs/load.py:58" } }
    scheduler_loader  = { from = "scheduler", to = "file-loader", kind = "control", label = "at 1:00", style = "deprecated", src = { kind = "deploy", ref = "playcount-batch:puppet/cron.pp:4" } }
    scheduler_count   = { from = "scheduler", to = "count-job", kind = "control", label = "at 3:00", style = "deprecated", src = { kind = "deploy", ref = "playcount-batch:puppet/cron.pp:11" } }
    count_disk        = { from = "count-job", to = "shared-disk", kind = "data", label = "read", style = "deprecated", src = { kind = "code", ref = "playcount-batch:jobs/count.sql:6" } }
    count_warehouse   = { from = "count-job", to = "old-warehouse", kind = "data", label = "load", style = "deprecated", src = { kind = "code", ref = "playcount-batch:jobs/count.sql:40" } }
    warehouse_history = { from = "old-warehouse", to = "play-store", kind = "stream", label = "history", style = "new", src = { kind = "iac", ref = "playcount-infra:history-copy.tf:7" } }
  }
}

data "slidive_relation" "batch" {
  for_each = local.batch_relations
  from     = each.value.from
  to       = each.value.to
  kind     = each.value.kind
  label    = each.value.label
  style    = try(local.styles[each.value.style], null)
  sources  = [{ kind = each.value.src.kind, ref = each.value.src.ref }]
}

data "slidive_layout" "night_batch" {
  id          = "night-batch"
  title       = "Night batch: off on 30 June"
  description = "Deprecated as a whole. The totals since 2009 are being copied to the play store."
  style       = data.slidive_style.retiring_slide.spec
  components = [
    data.slidive_component.batch_collector.spec,
    data.slidive_component.play_store_link["night_batch"].spec,
    data.slidive_component.old_warehouse_link["night_batch"].spec,
  ]
  groups    = [data.slidive_group.batch_hosts.spec]
  relations = values(data.slidive_relation.batch)[*].spec
  sources   = [{ kind = "doc", ref = "https://docs.example.com/playcount/switch-off", note = "date, checklist" }]
}
