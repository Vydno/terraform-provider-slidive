# ================================================ level 2: the database and its copies

data "slidive_component" "orders_data_migrate" {
  id          = "migrate"
  title       = "Schema migrations"
  type        = "aws_ecs_task_definition"
  kind        = "function"
  service     = "ECS task"
  description = <<-MD
    Changes tables during a release, before the new code runs.

    Each step must also work with the old code, so a release can go back.
  MD
  link        = { layout = "delivery", component = "migrate" }
  x           = 2
  y           = 0
  sources     = [{ kind = "code", ref = "orders-api:migrations/README.md", note = "rules for a change" }]
}

data "slidive_component" "orders_data_orders_api" {
  id          = "orders-api"
  title       = "Orders API"
  type        = "aws_ecs_service"
  description = <<-MD
    The only service that may write here.

    Others learn about orders from events, so tables can change freely.
  MD
  link        = { layout = "platform", component = "orders-api" }
  x           = 0
  y           = 1
  sources     = [{ kind = "code", ref = "orders-api:internal/store/db.go:12", note = "connection settings" }]
}

data "slidive_component" "orders_data_finance" {
  id          = "finance"
  title       = "Finance team"
  kind        = "user"
  description = <<-MD
    Closes the month and answers the tax office.

    Long queries are fine for them, as they run on a copy.
  MD
  x           = 0
  y           = 2
  sources     = [{ kind = "doc", ref = "https://docs.example.com/shop/teams/finance", note = "reports and dates" }]
}

data "slidive_component" "orders_data_db_proxy" {
  id          = "db-proxy"
  title       = "Connection pool"
  type        = "aws_db_proxy"
  kind        = "gateway"
  service     = "RDS Proxy"
  description = <<-MD
    Shares 80 connections between all tasks.

    During a failover it holds requests for a few seconds instead of failing them.
  MD
  meta        = { max_connections = "80" }
  x           = 1
  y           = 1
  sources     = [{ kind = "iac", ref = "shop-infra:data/rds-proxy.tf:2", note = "limits" }]
}

data "slidive_component" "orders_data_primary" {
  id          = "primary"
  title       = "Primary"
  ref         = local.ids.db
  description = <<-MD
    Takes every write and every read that must be fresh.

    If it dies, the standby takes over in about a minute and the address stays the same.
  MD
  meta        = { storage = "500 GB", zone = "eu-central-1a" }
  style       = data.slidive_style.critical.spec
  x           = 2
  y           = 1
  sources = [
    { kind = "live", ref = "aws rds describe-db-instances --db-instance-identifier orders", note = "zone, state" },
    { kind = "iac", ref = "shop-infra:data/rds.tf:5", note = "size, parameters" },
  ]
}

data "slidive_component" "orders_data_standby" {
  id          = "standby"
  title       = "Standby"
  type        = "aws_db_instance"
  description = <<-MD
    An exact copy in another zone, waiting to take over.

    A write is done only when both have it, so a failover loses nothing. It answers no queries.
  MD
  meta        = { zone = "eu-central-1b" }
  x           = 3
  y           = 1
  sources     = [{ kind = "iac", ref = "shop-infra:data/rds.tf:19", note = "multi_az" }]
}

data "slidive_component" "orders_data_replica" {
  id          = "replica"
  title       = "Reporting replica"
  ref         = local.ids.replica
  description = <<-MD
    Takes the heavy queries away from the checkout.

    Usually under 2 seconds behind. An alarm goes off at 60.
  MD
  meta        = { alarm = "60 s behind" }
  x           = 1
  y           = 2
  sources = [
    { kind = "live", ref = "aws rds describe-db-instances --db-instance-identifier orders-replica", note = "lag, state" },
    { kind = "iac", ref = "shop-infra:data/rds.tf:48", note = "replica settings" },
  ]
}

data "slidive_component" "orders_data_restore_test" {
  id          = "restore-test"
  title       = "Weekly restore test"
  type        = "aws_lambda_function"
  description = <<-MD
    Restores a snapshot every Sunday and counts the orders.

    A backup that was never restored is only a hope.
  MD
  meta        = { takes = "35 min" }
  x           = 2
  y           = 3
  sources     = [{ kind = "code", ref = "shop-infra:scripts/restore_test.py:18", note = "checks" }]
}

data "slidive_component" "orders_data_snapshots" {
  id          = "snapshots"
  title       = "Daily snapshots"
  type        = "aws_backup_vault"
  kind        = "storage"
  service     = "AWS Backup"
  description = <<-MD
    The way back after a bad release or a wrong DELETE.

    With the change log on top, we can return to any second of the last 14 days.
  MD
  meta        = { retention = "14 days" }
  x           = 3
  y           = 3
  sources = [
    { kind = "live", ref = "aws rds describe-db-snapshots --db-instance-identifier orders", note = "latest snapshot" },
    { kind = "iac", ref = "shop-infra:data/backup.tf:6", note = "schedule" },
  ]
}

data "slidive_component" "orders_data_backup_key" {
  id          = "backup-key"
  title       = "Backup key"
  type        = "aws_kms_key"
  description = <<-MD
    Without it, a stolen copy cannot be read.

    It lives in the second region, or the copies would be useless when the first is gone.
  MD
  x           = 4
  y           = 2
  sources     = [{ kind = "iac", ref = "shop-infra:data/backup.tf:41", note = "who may use it" }]
}

data "slidive_component" "orders_data_snapshot_copies" {
  id          = "snapshot-copies"
  title       = "Copies abroad"
  type        = "aws_backup_vault"
  kind        = "storage"
  service     = "AWS Backup"
  description = <<-MD
    Cannot be deleted for 35 days, not even by an admin.

    This is what is left after a lost region or a stolen admin account.
  MD
  meta        = { retention = "35 days", lock = "on" }
  x           = 4
  y           = 3
  sources     = [{ kind = "iac", ref = "shop-infra:data/backup.tf:28", note = "lock and copy rule" }]
}

data "slidive_group" "orders_data_db_subnets" {
  id          = "db-subnets"
  title       = "Data subnets"
  ref         = local.ids.data
  exposure    = "private"
  description = <<-MD
    Three zones, no way to the internet.

    Only tasks from the app subnets and the finance VPN may connect.
  MD
  components = [
    data.slidive_component.orders_data_db_proxy.spec,
    data.slidive_component.orders_data_primary.spec,
    data.slidive_component.orders_data_standby.spec,
    data.slidive_component.orders_data_replica.spec,
  ]
  sources = [{ kind = "iac", ref = "shop-infra:network/subnets.tf:38", note = "ranges and rules" }]
}

data "slidive_group" "orders_data_main_region" {
  id          = "main-region"
  title       = "eu-central-1"
  kind        = "region"
  cloud       = "aws"
  service     = "Region"
  description = <<-MD
    Frankfurt: near our customers and inside the EU.

    Everything the shop needs to work is in this one region.
  MD
  groups = [
    data.slidive_group.orders_data_db_subnets.spec,
  ]
  components = [
    data.slidive_component.orders_data_restore_test.spec,
    data.slidive_component.orders_data_snapshots.spec,
  ]
  sources = [{ kind = "doc", ref = "https://docs.example.com/shop/architecture/regions", note = "why one region" }]
}

data "slidive_group" "orders_data_backup_region" {
  id          = "backup-region"
  title       = "eu-west-1"
  kind        = "region"
  cloud       = "aws"
  service     = "Region"
  description = <<-MD
    Ireland: only backups, nothing runs here.

    Rebuilding the shop here takes about four hours. We try it once a year.
  MD
  components = [
    data.slidive_component.orders_data_backup_key.spec,
    data.slidive_component.orders_data_snapshot_copies.spec,
  ]
  sources = [{ kind = "doc", ref = "https://docs.example.com/shop/runbooks/lost-region", note = "the plan and the last try" }]
}

locals {
  orders_data_relations = {
    orders_api_to_db_proxy        = { from = "orders-api", to = "db-proxy", kind = "data", label = "SQL", src = "orders-api:internal/store/db.go:12" }
    db_proxy_to_primary           = { from = "db-proxy", to = "primary", kind = "data", label = "SQL", src = "shop-infra:data/rds-proxy.tf:20" }
    migrate_to_primary            = { from = "migrate", to = "primary", kind = "control", label = "change tables", src = "orders-api:migrations/run.sh:9" }
    primary_to_standby            = { from = "primary", to = "standby", kind = "stream", label = "every write", src = "shop-infra:data/rds.tf:19" }
    primary_to_replica            = { from = "primary", to = "replica", kind = "stream", label = "replication", src = "shop-infra:data/rds.tf:48" }
    finance_to_replica            = { from = "finance", to = "replica", kind = "data", label = "reports", src = "shop-infra:data/rds.tf:66" }
    primary_to_snapshots          = { from = "primary", to = "snapshots", kind = "data", label = "every night", src = "shop-infra:data/backup.tf:6" }
    restore_test_to_snapshots     = { from = "restore-test", to = "snapshots", kind = "control", label = "restore", src = "shop-infra:scripts/restore_test.py:18" }
    snapshots_to_snapshot_copies  = { from = "snapshots", to = "snapshot-copies", kind = "data", label = "copy", src = "shop-infra:data/backup.tf:28" }
    snapshot_copies_to_backup_key = { from = "snapshot-copies", to = "backup-key", kind = "dependency", label = "encrypt", src = "shop-infra:data/backup.tf:33" }
  }
}

data "slidive_relation" "orders_data" {
  for_each = local.orders_data_relations
  from     = each.value.from
  to       = each.value.to
  kind     = try(each.value.kind, null)
  label    = each.value.label
  sources  = [{ kind = "code", ref = each.value.src }]
}

data "slidive_layout" "orders_data" {
  id          = "orders-data"
  title       = "Orders DB: copies for every kind of trouble"
  description = "The standby covers a broken machine, the snapshots cover a broken release, and the copy in another region covers a lost region."
  components = [
    data.slidive_component.orders_data_migrate.spec,
    data.slidive_component.orders_data_orders_api.spec,
    data.slidive_component.orders_data_finance.spec,
  ]
  groups = [
    data.slidive_group.orders_data_main_region.spec,
    data.slidive_group.orders_data_backup_region.spec,
  ]
  relations = values(data.slidive_relation.orders_data)[*].spec
  sources = [
    { kind = "iac", ref = "shop-infra:data/rds.tf:5", note = "instances and backups" },
    { kind = "doc", ref = "https://docs.example.com/shop/runbooks/restore", note = "who decides, step by step" },
  ]
}
