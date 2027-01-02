# ================================================ level 3: one reader of the event bus

data "slidive_component" "fulfilment_orders_paid" {
  id          = "orders-paid"
  title       = "orders.paid"
  type        = "acme_kafka_topic"
  description = <<-MD
    The signal to start packing.

    Kept for 30 days, so a whole month can be replayed.
  MD
  link        = { layout = "events", component = "orders-paid" }
  x           = 0
  y           = 1
  sources     = [{ kind = "code", ref = "events:schemas/order_paid.avsc:1", note = "fields" }]
}

data "slidive_component" "fulfilment_orders_shipped" {
  id          = "orders-shipped"
  title       = "orders.shipped"
  type        = "acme_kafka_topic"
  description = <<-MD
    Tells the shop that the parcel has left.

    The customer gets the tracking link a minute later.
  MD
  link        = { layout = "events", component = "orders-shipped" }
  x           = 0
  y           = 2
  sources     = [{ kind = "code", ref = "events:schemas/order_shipped.avsc:1", note = "fields" }]
}

data "slidive_component" "fulfilment_listener" {
  id          = "listener"
  title       = "Order listener"
  type        = "aws_lambda_function"
  description = <<-MD
    Starts one workflow for each paid order.

    The order number is the name of the run, so the same event cannot start it twice.
  MD
  meta        = { batch = "10" }
  x           = 1
  y           = 1
  sources     = [{ kind = "code", ref = "fulfilment:listener/handler.py:12", note = "batch handling" }]
}

data "slidive_component" "fulfilment_publisher" {
  id          = "publisher"
  title       = "Shipped notice"
  type        = "aws_lambda_function"
  description = <<-MD
    Sends the event when the carrier has the parcel.

    It is the last step, so a customer never hears of a parcel that is still here.
  MD
  x           = 1
  y           = 2
  sources     = [{ kind = "code", ref = "fulfilment:publisher/handler.py:18", note = "event" }]
}

data "slidive_component" "fulfilment_manual_review" {
  id          = "manual-review"
  title       = "Needs a person"
  type        = "aws_sqs_queue"
  description = <<-MD
    Orders that a program cannot decide, about 20 a day.

    An address that does not exist, or an item that is missing on the shelf.
  MD
  meta        = { answer_within = "4 h" }
  x           = 2
  y           = 0
  sources = [
    { kind = "iac", ref = "shop-infra:apps/fulfilment.tf:58", note = "queue" },
    { kind = "doc", ref = "https://docs.example.com/shop/runbooks/manual-review", note = "how to decide" },
  ]
}

data "slidive_component" "fulfilment_shipping_workflow" {
  id          = "shipping-workflow"
  title       = "Shipping workflow"
  ref         = local.ids.shipping
  description = <<-MD
    Pick, book, label, hand over, with retries for each step.

    If booking fails, it puts the items back on the shelf and asks a person.
  MD
  meta        = { max_duration = "3 days" }
  style       = data.slidive_style.critical.spec
  x           = 2
  y           = 1
  sources = [
    { kind = "live", ref = "aws stepfunctions list-executions --state-machine-arn <arn> --status-filter FAILED", note = "failed runs" },
    { kind = "code", ref = "fulfilment:workflow.asl.json:1", note = "steps" },
  ]
}

data "slidive_component" "fulfilment_parcels" {
  id          = "parcels"
  title       = "Parcels"
  ref         = local.ids.parcels
  description = <<-MD
    Where each parcel is, and who touched it last.

    Support reads it while the customer is on the phone.
  MD
  x           = 2
  y           = 2
  sources     = [{ kind = "iac", ref = "shop-infra:apps/fulfilment.tf:33", note = "table, backups" }]
}

data "slidive_component" "fulfilment_warehouse_adapter" {
  id          = "warehouse-adapter"
  title       = "Warehouse adapter"
  type        = "aws_lambda_function"
  description = <<-MD
    Speaks the old file format of the warehouse for us.

    Only this part changes when the warehouse gets its new system next year.
  MD
  x           = 3
  y           = 0
  sources     = [{ kind = "code", ref = "fulfilment:warehouse/handler.py:25", note = "file format" }]
}

data "slidive_component" "fulfilment_carrier_adapter" {
  id          = "carrier-adapter"
  title       = "Carrier adapter"
  type        = "aws_lambda_function"
  description = <<-MD
    Books a pick-up and gets the label.

    A second carrier can be added here without a change to the workflow.
  MD
  meta        = { timeout = "20 s", retries = "5" }
  x           = 3
  y           = 1
  sources     = [{ kind = "code", ref = "fulfilment:carrier/handler.py:20", note = "retries" }]
}

data "slidive_component" "fulfilment_labels" {
  id          = "labels"
  title       = "Shipping labels"
  ref         = local.ids.labels
  description = <<-MD
    The PDF that is printed and put on the parcel.

    Deleted after 60 days, because it shows a name and an address.
  MD
  meta        = { retention = "60 days" }
  x           = 3
  y           = 2
  sources     = [{ kind = "iac", ref = "shop-infra:apps/fulfilment.tf:71", note = "lifecycle, encryption" }]
}

data "slidive_component" "fulfilment_warehouse" {
  id          = "warehouse"
  title       = "Warehouse system"
  service     = "Stock control"
  kind        = "external"
  description = <<-MD
    Tells people which shelf to go to.

    It takes new work every 15 minutes, so nothing here is instant.
  MD
  x           = 4
  y           = 0
  sources     = [{ kind = "doc", ref = "https://docs.example.com/shop/partners/warehouse", note = "format, contacts" }]
}

data "slidive_component" "fulfilment_carrier" {
  id          = "carrier"
  title       = "Parcel carrier"
  service     = "Shipping"
  kind        = "external"
  description = <<-MD
    Collects parcels at 11:00 and 17:00 and tracks them.

    Slow on Mondays and before holidays: five retries cover most of it.
  MD
  x           = 4
  y           = 1
  sources     = [{ kind = "doc", ref = "https://docs.example.com/shop/partners/carrier", note = "API limits, contacts" }]
}

data "slidive_group" "fulfilment_fulfilment_service" {
  id          = "fulfilment-service"
  title       = "fulfilment"
  kind        = "boundary"
  cloud       = "aws"
  service     = "Service"
  description = <<-MD
    Small functions around one workflow, no servers.

    Work comes in two waves a day. In between it costs almost nothing.
  MD
  components = [
    data.slidive_component.fulfilment_listener.spec,
    data.slidive_component.fulfilment_publisher.spec,
    data.slidive_component.fulfilment_manual_review.spec,
    data.slidive_component.fulfilment_shipping_workflow.spec,
    data.slidive_component.fulfilment_parcels.spec,
    data.slidive_component.fulfilment_warehouse_adapter.spec,
    data.slidive_component.fulfilment_carrier_adapter.spec,
    data.slidive_component.fulfilment_labels.spec,
  ]
  sources = [
    { kind = "iac", ref = "shop-infra:apps/fulfilment.tf:1", note = "all parts" },
    { kind = "code", ref = "fulfilment:README.md", note = "local run" },
  ]
}

locals {
  fulfilment_relations = {
    orders_paid_to_listener                = { from = "orders-paid", to = "listener", kind = "async", label = "consume", src = "fulfilment:listener/handler.py:12" }
    listener_to_shipping_workflow          = { from = "listener", to = "shipping-workflow", kind = "control", label = "start", src = "fulfilment:listener/handler.py:29" }
    shipping_workflow_to_manual_review     = { from = "shipping-workflow", to = "manual-review", kind = "async", label = "problem", src = "fulfilment:workflow.asl.json:88" }
    shipping_workflow_to_warehouse_adapter = { from = "shipping-workflow", to = "warehouse-adapter", label = "pick items", src = "fulfilment:workflow.asl.json:14" }
    warehouse_adapter_to_warehouse         = { from = "warehouse-adapter", to = "warehouse", kind = "data", label = "SFTP file", src = "fulfilment:warehouse/handler.py:25" }
    shipping_workflow_to_carrier_adapter   = { from = "shipping-workflow", to = "carrier-adapter", label = "book", src = "fulfilment:workflow.asl.json:37" }
    carrier_adapter_to_carrier             = { from = "carrier-adapter", to = "carrier", label = "REST", src = "fulfilment:carrier/handler.py:20" }
    carrier_adapter_to_labels              = { from = "carrier-adapter", to = "labels", kind = "data", label = "save PDF", src = "fulfilment:carrier/labels.py:9" }
    shipping_workflow_to_parcels           = { from = "shipping-workflow", to = "parcels", kind = "data", label = "save step", src = "fulfilment:workflow.asl.json:52" }
    shipping_workflow_to_publisher         = { from = "shipping-workflow", to = "publisher", label = "last step", src = "fulfilment:workflow.asl.json:71" }
    publisher_to_orders_shipped            = { from = "publisher", to = "orders-shipped", kind = "async", label = "publish", src = "fulfilment:publisher/handler.py:18" }
  }
}

data "slidive_relation" "fulfilment" {
  for_each = local.fulfilment_relations
  from     = each.value.from
  to       = each.value.to
  kind     = try(each.value.kind, null)
  label    = each.value.label
  sources  = [{ kind = "code", ref = each.value.src }]
}

data "slidive_layout" "fulfilment" {
  id          = "fulfilment"
  title       = "Fulfilment: from paid to shipped"
  description = "A workflow that may take a day. It remembers where each parcel is, so a crash or a slow partner does not lose an order."
  components = [
    data.slidive_component.fulfilment_orders_paid.spec,
    data.slidive_component.fulfilment_orders_shipped.spec,
    data.slidive_component.fulfilment_warehouse.spec,
    data.slidive_component.fulfilment_carrier.spec,
  ]
  groups = [
    data.slidive_group.fulfilment_fulfilment_service.spec,
  ]
  relations = values(data.slidive_relation.fulfilment)[*].spec
  sources = [
    { kind = "code", ref = "fulfilment:workflow.asl.json:1", note = "steps" },
    { kind = "iac", ref = "shop-infra:apps/fulfilment.tf:1", note = "all parts" },
  ]
}
