# ================================================ level 2: Kafka and who reads from it

data "slidive_component" "events_orders_api" {
  id          = "orders-api"
  title       = "Orders API"
  type        = "aws_ecs_service"
  description = <<-MD
    Writes an event for every change of an order.

    Events of one order keep their sequence, because the order number is the key.
  MD
  link        = { layout = "platform", component = "orders-api" }
  x           = 0
  y           = 1
  sources     = [{ kind = "code", ref = "orders-api:internal/outbox/relay.go:27", note = "topics and keys" }]
}

data "slidive_component" "events_mail_settings" {
  id          = "mail-settings"
  title       = "Mail settings"
  ref         = local.ids.mail_settings
  description = <<-MD
    Who wants which mail, and in which language.

    If it cannot be read, only mail required by law is sent.
  MD
  x           = 1
  y           = 0
  sources     = [{ kind = "iac", ref = "shop-infra:apps/notifications.tf:22", note = "table" }]
}

data "slidive_component" "events_notifications" {
  id          = "notifications"
  title       = "Notifications"
  ref         = local.ids.notifications
  description = <<-MD
    Writes to the customer at each step of an order.

    Most calls to support are "where is my parcel?". This keeps them away.
  MD
  meta        = { owner = "team-customer-care" }
  x           = 2
  y           = 0
  sources = [
    { kind = "code", ref = "notifications:src/handlers.ts:10", note = "event to template" },
    { kind = "iac", ref = "shop-infra:apps/notifications.tf:1", note = "service" },
  ]
}

data "slidive_component" "events_mail_provider" {
  id          = "mail-provider"
  title       = "Mail provider"
  service     = "Email"
  kind        = "external"
  description = <<-MD
    Delivers our mail and reports addresses that bounce.

    When it is down, messages wait in Kafka and go out later.
  MD
  x           = 3
  y           = 0
  sources     = [{ kind = "doc", ref = "https://docs.example.com/shop/partners/mail", note = "contract and limits" }]
}

data "slidive_component" "events_orders_placed" {
  id          = "orders-placed"
  title       = "orders.placed"
  type        = "acme_kafka_topic" # a type of our own, from catalog.json
  description = <<-MD
    A customer pressed Buy. Not paid yet.

    Good for the confirmation mail and for counting, never for shipping.
  MD
  meta        = { partitions = "12", retention = "7 days" }
  x           = 1
  y           = 1
  sources     = [{ kind = "code", ref = "events:schemas/order_placed.avsc:1", note = "fields" }]
}

data "slidive_component" "events_orders_paid" {
  id          = "orders-paid"
  title       = "orders.paid"
  type        = "acme_kafka_topic"
  description = <<-MD
    The money is certain. Work can start.

    The most important topic: a lost message here is a parcel that never leaves.
  MD
  meta        = { partitions = "12", retention = "30 days" }
  style       = data.slidive_style.critical.spec
  x           = 2
  y           = 1
  sources     = [{ kind = "code", ref = "events:schemas/order_paid.avsc:1", note = "fields" }]
}

data "slidive_component" "events_orders_shipped" {
  id          = "orders-shipped"
  title       = "orders.shipped"
  type        = "acme_kafka_topic"
  description = <<-MD
    The parcel is with the carrier, tracking number inside.

    Written by Fulfilment, not by the Orders API.
  MD
  meta        = { partitions = "6", retention = "7 days" }
  x           = 3
  y           = 1
  sources     = [{ kind = "code", ref = "events:schemas/order_shipped.avsc:1", note = "fields" }]
}

data "slidive_component" "events_schema_registry" {
  id          = "schema-registry"
  title       = "Event schemas"
  type        = "aws_glue_registry"
  kind        = "security"
  service     = "Glue registry"
  description = <<-MD
    Refuses an event that old readers could not understand.

    So one team cannot break the others with a renamed field.
  MD
  x           = 4
  y           = 1
  sources     = [{ kind = "code", ref = "events:README.md", note = "rules for changes" }]
}

data "slidive_component" "events_analytics_loader" {
  id          = "analytics-loader"
  title       = "Analytics loader"
  ref         = local.ids.loader
  description = <<-MD
    Packs events into files for the reports.

    Up to five minutes late on purpose: a few big files are cheaper than many small ones.
  MD
  meta        = { batch = "5 min" }
  x           = 1
  y           = 2
  sources     = [{ kind = "code", ref = "shop-analytics:loader/main.py:15", note = "batching" }]
}

data "slidive_component" "events_dead_letters" {
  id          = "dead-letters"
  title       = "Failed events"
  ref         = local.ids.dead_letters
  description = <<-MD
    Keeps events that a reader could not handle.

    One broken event must not block the thousands behind it.
  MD
  meta        = { retention = "14 days" }
  x           = 2
  y           = 2
  sources = [
    { kind = "live", ref = "aws sqs get-queue-attributes --queue-url <url> --attribute-names All", note = "how many wait" },
    { kind = "iac", ref = "shop-infra:data/sqs.tf:3", note = "retention" },
  ]
}

data "slidive_component" "events_fulfilment" {
  id          = "fulfilment"
  title       = "Fulfilment"
  type        = "aws_sfn_state_machine"
  description = <<-MD
    Gets a paid order packed and handed to the carrier.

    It can be down for hours: parcels leave only twice a day. Open it for the steps.
  MD
  meta        = { owner = "team-logistics" }
  detail      = data.slidive_layout.fulfilment.spec
  x           = 3
  y           = 2
  sources = [
    { kind = "code", ref = "fulfilment:README.md", note = "the workflow" },
    { kind = "iac", ref = "shop-infra:apps/fulfilment.tf:1", note = "all parts" },
  ]
}

data "slidive_component" "events_carrier" {
  id          = "carrier"
  title       = "Parcel carrier"
  service     = "Shipping"
  kind        = "external"
  description = <<-MD
    Collects parcels at 11:00 and 17:00.

    After 17:00 an order leaves on the next day, and the shop says so.
  MD
  link        = { layout = "fulfilment", component = "carrier" }
  x           = 4
  y           = 2
  sources     = [{ kind = "doc", ref = "https://docs.example.com/shop/partners/carrier", note = "pick-up times, contacts" }]
}

data "slidive_component" "events_order_history" {
  id          = "order-history"
  title       = "Order history"
  ref         = local.ids.history
  description = <<-MD
    All events since 2019, without names and addresses.

    Reports and the sales forecast read it, so they never touch production.
  MD
  x           = 0
  y           = 2
  sources     = [{ kind = "iac", ref = "shop-infra:analytics/s3.tf:5", note = "lifecycle, access" }]
}

data "slidive_component" "events_reports" {
  id          = "reports"
  title       = "Sales reports"
  type        = "aws_athena_workgroup"
  description = <<-MD
    The numbers managers look at every morning.

    Plain SQL over files. Nothing runs, and costs, when nobody asks.
  MD
  x           = 0
  y           = 3
  sources     = [{ kind = "code", ref = "shop-analytics:sql/daily_sales.sql:1", note = "main report" }]
}

data "slidive_component" "events_on_call" {
  id          = "on-call"
  title       = "On-call engineer"
  kind        = "user"
  description = <<-MD
    Gets a call when events fail, fixes the cause, replays.

    Five failed events in ten minutes are an alarm. Fewer wait until the morning.
  MD
  x           = 2
  y           = 3
  sources     = [{ kind = "doc", ref = "https://docs.example.com/shop/runbooks/failed-events", note = "how to replay" }]
}

data "slidive_group" "events_kafka" {
  id          = "kafka"
  title       = "events"
  kind        = "cluster"
  ref         = local.ids.bus
  description = <<-MD
    Three brokers in three zones, two copies must be written.

    Losing one zone loses no event. A topic per fact, so a reader takes only what it needs.
  MD
  meta        = { brokers = "3", min_in_sync = "2" }
  components = [
    data.slidive_component.events_orders_placed.spec,
    data.slidive_component.events_orders_paid.spec,
    data.slidive_component.events_orders_shipped.spec,
  ]
  sources = [
    { kind = "live", ref = "aws kafka describe-cluster-v2 --cluster-arn <arn>", note = "brokers, version" },
    { kind = "iac", ref = "shop-infra:data/msk.tf:4", note = "topics and retention" },
  ]
}

data "slidive_group" "events_analytics_account" {
  id          = "analytics-account"
  title       = "shop-analytics"
  type        = "aws_organizations_account"
  description = <<-MD
    A separate account, so analysts never need production access.

    Data goes in from production; nothing comes back.
  MD
  components = [
    data.slidive_component.events_order_history.spec,
    data.slidive_component.events_reports.spec,
  ]
  sources = [{ kind = "iac", ref = "shop-infra:accounts/analytics.tf:1", note = "account and roles" }]
}

locals {
  events_relations = {
    orders_api_to_kafka               = { from = "orders-api", to = "kafka", kind = "async", label = "publish", src = "orders-api:internal/outbox/relay.go:58" }
    orders_placed_to_notifications    = { from = "orders-placed", to = "notifications", kind = "async", label = "confirmation", src = "notifications:src/handlers.ts:14" }
    orders_paid_to_notifications      = { from = "orders-paid", to = "notifications", kind = "async", label = "receipt", src = "notifications:src/handlers.ts:31" }
    orders_shipped_to_notifications   = { from = "orders-shipped", to = "notifications", kind = "async", label = "tracking link", src = "notifications:src/handlers.ts:48" }
    notifications_to_mail_settings    = { from = "notifications", to = "mail-settings", kind = "data", label = "read", src = "notifications:src/settings.ts:9" }
    notifications_to_mail_provider    = { from = "notifications", to = "mail-provider", label = "send", src = "notifications:src/mail.ts:22" }
    orders_placed_to_analytics_loader = { from = "orders-placed", to = "analytics-loader", kind = "async", label = "count", src = "shop-analytics:loader/main.py:15" }
    orders_paid_to_analytics_loader   = { from = "orders-paid", to = "analytics-loader", kind = "async", label = "revenue", src = "shop-analytics:loader/main.py:16" }
    orders_paid_to_fulfilment         = { from = "orders-paid", to = "fulfilment", kind = "async", label = "pack it", src = "fulfilment:listener/handler.py:12" }
    fulfilment_to_orders_shipped      = { from = "fulfilment", to = "orders-shipped", kind = "async", label = "publish", src = "fulfilment:publisher/handler.py:18" }
    fulfilment_to_carrier             = { from = "fulfilment", to = "carrier", label = "book", src = "fulfilment:carrier/handler.py:20" }
    kafka_to_schema_registry          = { from = "kafka", to = "schema-registry", kind = "dependency", label = "check format", src = "events:README.md:30" }
    analytics_loader_to_order_history = { from = "analytics-loader", to = "order-history", kind = "data", label = "write files", src = "shop-analytics:loader/sink.py:33" }
    reports_to_order_history          = { from = "reports", to = "order-history", kind = "data", label = "SQL", src = "shop-analytics:sql/daily_sales.sql:1" }
    analytics_loader_to_dead_letters  = { from = "analytics-loader", to = "dead-letters", kind = "async", label = "failed", src = "shop-analytics:loader/main.py:52" }
    fulfilment_to_dead_letters        = { from = "fulfilment", to = "dead-letters", kind = "async", label = "failed", src = "fulfilment:listener/handler.py:37" }
    dead_letters_to_on_call           = { from = "dead-letters", to = "on-call", kind = "async", label = "alarm", src = "shop-infra:data/sqs.tf:21" }
  }
}

data "slidive_relation" "events" {
  for_each = local.events_relations
  from     = each.value.from
  to       = each.value.to
  kind     = try(each.value.kind, null)
  label    = each.value.label
  sources  = [{ kind = "code", ref = each.value.src }]
}

data "slidive_layout" "events" {
  id          = "events"
  title       = "Event bus: who reacts to an order"
  description = "The Orders API says what happened. Each reader works at its own speed and can be down without stopping the shop."
  components = [
    data.slidive_component.events_orders_api.spec,
    data.slidive_component.events_mail_settings.spec,
    data.slidive_component.events_notifications.spec,
    data.slidive_component.events_mail_provider.spec,
    data.slidive_component.events_schema_registry.spec,
    data.slidive_component.events_analytics_loader.spec,
    data.slidive_component.events_dead_letters.spec,
    data.slidive_component.events_fulfilment.spec,
    data.slidive_component.events_carrier.spec,
    data.slidive_component.events_on_call.spec,
  ]
  groups = [
    data.slidive_group.events_kafka.spec,
    data.slidive_group.events_analytics_account.spec,
  ]
  relations = values(data.slidive_relation.events)[*].spec
  sources = [
    { kind = "iac", ref = "shop-infra:data/msk.tf:4", note = "cluster and topics" },
    { kind = "doc", ref = "https://docs.example.com/shop/events", note = "event names and fields" },
  ]
}
