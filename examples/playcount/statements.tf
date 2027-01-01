# ============================================ level 2: a legacy app, two sources
#
#        x=0               x=1              x=2                 x=3
#                        ┌ legacy ─────────────────────────┐
#  y=0  Play store ──────│ Store reader ── Statement maker │── Statement files
#  y=1  Old warehouse ───│ Old reader      Contracts       │   Royalty team
#                        └─────────────────────────────────┘

data "slidive_component" "statements_store_reader" {
  id          = "store-reader"
  title       = "Store reader"
  kind        = "service"
  service     = "Java class"
  description = "New: totals of the 36 markets that moved."
  meta        = { status = "new" }
  style       = data.slidive_style.new.spec
  x           = 1
  y           = 0
  sources     = [{ kind = "code", ref = "statements:src/main/java/StoreReader.java:28", note = "query" }]
}

data "slidive_component" "statements_old_reader" {
  id          = "old-reader"
  title       = "Old reader"
  kind        = "service"
  service     = "Java class"
  description = "Deprecated: totals of the last 4 markets."
  meta        = { status = "deprecated" }
  style       = data.slidive_style.deprecated.spec
  x           = 1
  y           = 1
  sources     = [{ kind = "code", ref = "statements:src/main/java/WarehouseReader.java:35", note = "query" }]
}

data "slidive_component" "statements_maker" {
  id          = "statement-maker"
  title       = "Statement maker"
  kind        = "service"
  service     = "Java class"
  description = "Multiplies plays by the rate in the contract."
  x           = 2
  y           = 0
  sources     = [{ kind = "code", ref = "statements:src/main/java/StatementMaker.java:51", note = "rounding, currencies" }]
}

data "slidive_component" "statements_contracts" {
  id          = "contracts"
  title       = "Contracts"
  kind        = "database"
  service     = "MySQL"
  description = "Rates per label, market and year."
  x           = 2
  y           = 1
  sources     = [{ kind = "code", ref = "statements:db/schema.sql:12", note = "tables" }]
}

data "slidive_component" "statements_files" {
  id          = "statement-files"
  title       = "Statement files"
  kind        = "storage"
  service     = "SFTP server"
  description = "Legacy: some labels only take files."
  link        = { layout = "playcount", component = "statement-files" }
  style       = data.slidive_style.legacy.spec
  x           = 3
  y           = 0
  sources     = [{ kind = "deploy", ref = "statements:ansible/sftp.yml:14", note = "folders, accounts" }]
}

data "slidive_component" "statements_team" {
  id          = "royalty-team"
  title       = "Royalty team"
  kind        = "user"
  description = "Checks the totals and releases the month."
  x           = 3
  y           = 1
  sources     = [{ kind = "doc", ref = "https://docs.example.com/statements/monthly-close", note = "steps, deadlines" }]
}

data "slidive_group" "statements_hosts" {
  id          = "hosts"
  title       = "legacy: statement app"
  kind        = "cluster"
  service     = "VM cluster"
  description = "Three virtual machines behind one address."
  meta        = { status = "legacy" }
  style       = data.slidive_style.legacy.spec
  components = [
    data.slidive_component.statements_store_reader.spec,
    data.slidive_component.statements_old_reader.spec,
    data.slidive_component.statements_maker.spec,
    data.slidive_component.statements_contracts.spec,
  ]
  sources = [{ kind = "deploy", ref = "statements:ansible/inventory.yml:3", note = "hosts" }]
}

locals {
  statements_relations = {
    reader_store     = { from = "store-reader", to = "play-store", kind = "data", label = "totals", style = "new", src = { kind = "deploy", ref = "statements:config/production.yml:31" } }
    reader_warehouse = { from = "old-reader", to = "old-warehouse", kind = "data", label = "totals", style = "deprecated", src = { kind = "deploy", ref = "statements:config/production.yml:38" } }
    maker_store      = { from = "statement-maker", to = "store-reader", kind = "sync", label = "plays", style = "new", src = { kind = "code", ref = "statements:src/main/java/StatementMaker.java:74" } }
    maker_old        = { from = "statement-maker", to = "old-reader", kind = "sync", label = "plays", style = "deprecated", src = { kind = "code", ref = "statements:src/main/java/StatementMaker.java:79" } }
    maker_contracts  = { from = "statement-maker", to = "contracts", kind = "data", label = "rates", style = "legacy", src = { kind = "code", ref = "statements:src/main/java/Contracts.java:20" } }
    maker_files      = { from = "statement-maker", to = "statement-files", kind = "data", label = "CSV", style = "legacy", src = { kind = "code", ref = "statements:src/main/java/Export.java:66" } }
    team_maker       = { from = "royalty-team", to = "statement-maker", kind = "control", label = "release", style = "legacy", src = { kind = "code", ref = "statements:src/main/java/ReleaseController.java:18" } }
  }
}

data "slidive_relation" "statements" {
  for_each = local.statements_relations
  from     = each.value.from
  to       = each.value.to
  kind     = each.value.kind
  label    = each.value.label
  style    = try(local.styles[each.value.style], null)
  sources  = [{ kind = each.value.src.kind, ref = each.value.src.ref }]
}

data "slidive_layout" "statements" {
  id          = "statements"
  title       = "Statement app: legacy, but it stays"
  description = "It reads both paths until the last market has moved; then the old reader is deleted."
  components = [
    data.slidive_component.play_store_link["statements"].spec,
    data.slidive_component.old_warehouse_link["statements"].spec,
    data.slidive_component.statements_files.spec,
    data.slidive_component.statements_team.spec,
  ]
  groups    = [data.slidive_group.statements_hosts.spec]
  relations = values(data.slidive_relation.statements)[*].spec
  sources   = [{ kind = "code", ref = "statements:README.md", note = "monthly run" }]
}
