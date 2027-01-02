# ================================================ level 4: one step of an order

data "slidive_component" "payments_gateway_keys" {
  id          = "gateway-keys"
  title       = "Gateway keys"
  ref         = local.ids.gateway_keys
  description = <<-MD
    The password for the gateway, changed every 90 days.

    Only the Orders API can read it, and every read is logged.
  MD
  x           = 2
  y           = 0
  sources = [
    { kind = "live", ref = "aws secretsmanager describe-secret --secret-id shop/payment-gateway", note = "last change" },
    { kind = "iac", ref = "shop-infra:apps/secrets.tf:8", note = "who may read" },
  ]
}

data "slidive_component" "payments_order_states" {
  id          = "order-states"
  title       = "Order states"
  type        = "acme_go_package"
  description = <<-MD
    Starts a payment when an order is complete.

    The order stays unpaid until a result comes back.
  MD
  link        = { layout = "order-service", component = "order-states" }
  x           = 0
  y           = 1
  sources     = [{ kind = "code", ref = "orders-api:internal/order/service.go:88", note = "call" }]
}

data "slidive_component" "payments_confirm_payment" {
  id          = "confirm-payment"
  title       = "Confirm payment"
  type        = "acme_go_package"
  description = <<-MD
    Hears the result and moves the order on.

    It gets the same result again after a crash, and that is fine.
  MD
  link        = { layout = "order-service", component = "confirm-payment" }
  x           = 0
  y           = 2
  sources     = [{ kind = "code", ref = "orders-api:internal/order/confirm.go:15", note = "checks" }]
}

data "slidive_component" "payments_http" {
  id          = "http"
  title       = "HTTP layer"
  type        = "acme_go_package"
  description = <<-MD
    Receives webhooks on `/v1/webhooks/payment`.

    This path has no customer token, so the signature check comes next.
  MD
  link        = { layout = "orders-api", component = "http" }
  x           = 0
  y           = 3
  sources     = [{ kind = "code", ref = "orders-api:internal/http/webhook.go:12", note = "handler" }]
}

data "slidive_component" "payments_charge" {
  id          = "charge"
  title       = "Charge"
  type        = "acme_go_package"
  description = <<-MD
    Saves the try, then asks for the money.

    In this order, because a crash in between must leave a trace.
  MD
  style       = data.slidive_style.critical.spec
  x           = 1
  y           = 1
  sources     = [{ kind = "code", ref = "orders-api:internal/payment/charge.go:20", note = "order of steps" }]
}

data "slidive_component" "payments_webhook_check" {
  id          = "webhook-check"
  title       = "Webhook check"
  type        = "acme_go_package"
  kind        = "security"
  description = <<-MD
    Trusts a result only if the gateway signed it.

    Otherwise anyone could tell us that an order is paid.
  MD
  meta        = { max_age = "5 min" }
  x           = 1
  y           = 2
  sources     = [{ kind = "code", ref = "orders-api:internal/payment/webhook.go:18", note = "signature, age" }]
}

data "slidive_component" "payments_reconciliation" {
  id          = "reconciliation"
  title       = "Nightly comparison"
  type        = "acme_go_package"
  kind        = "function"
  description = <<-MD
    Finds payments that we and the gateway see differently.

    About three a week. It fixes lost webhooks and mails the rest to finance.
  MD
  meta        = { schedule = "03:30 UTC" }
  x           = 1
  y           = 3
  sources     = [{ kind = "code", ref = "orders-api:internal/payment/reconcile.go:26", note = "rules" }]
}

data "slidive_component" "payments_gateway_client" {
  id          = "gateway-client"
  title       = "Gateway client"
  type        = "acme_go_package"
  description = <<-MD
    Sends the charge with a key that makes it safe to repeat.

    On a timeout it tries again with the same key, and the gateway charges only once.
  MD
  meta        = { timeout = "10 s", retries = "3" }
  x           = 2
  y           = 1
  sources     = [{ kind = "code", ref = "orders-api:internal/payment/client.go:33", note = "retries" }]
}

data "slidive_component" "payments_payment_records" {
  id          = "payment-records"
  title       = "Payment records"
  type        = "acme_go_package"
  kind        = "storage"
  description = <<-MD
    Every try and every answer, never changed afterwards.

    This is what we show when a customer or a bank asks about a charge.
  MD
  x           = 2
  y           = 2
  sources     = [{ kind = "code", ref = "orders-api:internal/payment/store.go:14", note = "table" }]
}

data "slidive_component" "payments_settlement_reader" {
  id          = "settlement-reader"
  title       = "Settlement reader"
  type        = "acme_go_package"
  description = <<-MD
    Reads the daily list of what was really paid out.

    It waits up to six hours for a late file before it raises an alarm.
  MD
  x           = 2
  y           = 3
  sources     = [{ kind = "code", ref = "orders-api:internal/payment/settlement.go:11", note = "format" }]
}

data "slidive_component" "payments_payment_gateway" {
  id          = "payment-gateway"
  title       = "Payment gateway"
  service     = "Card payments"
  kind        = "external"
  description = <<-MD
    Talks to the banks and keeps the card numbers.

    It promises 99.95 % uptime. When it fails, orders stay unpaid and customers can try again.
  MD
  x           = 3
  y           = 1
  sources = [
    { kind = "doc", ref = "https://docs.example.com/shop/partners/payments", note = "contract and contacts" },
    { kind = "live", ref = "curl -s https://status.payments.example.com/api/status", note = "current state" },
  ]
}

data "slidive_component" "payments_orders_db" {
  id          = "orders-db"
  title       = "Orders DB"
  type        = "aws_db_instance"
  description = <<-MD
    Keeps payments next to the orders they belong to.

    So "paid" and "there is a payment" are saved together or not at all.
  MD
  link        = { layout = "platform", component = "orders-db" }
  x           = 3
  y           = 2
  sources     = [{ kind = "code", ref = "orders-api:migrations/0031_payments.sql:1", note = "table" }]
}

data "slidive_component" "payments_settlement_files" {
  id          = "settlement-files"
  title       = "Settlement files"
  service     = "Partner files"
  kind        = "external"
  description = <<-MD
    One file a day from the gateway: the money that moved.

    It is the bank's view, so it wins when the two sides disagree.
  MD
  x           = 3
  y           = 3
  sources     = [{ kind = "doc", ref = "https://docs.example.com/shop/partners/payments/settlement", note = "columns, schedule" }]
}

data "slidive_group" "payments_payment_package" {
  id          = "payment-package"
  title       = "internal/payment"
  kind        = "boundary"
  service     = "Go package"
  description = <<-MD
    The only code that may talk about money.

    It is small on purpose: every change needs a review by two people.
  MD
  components = [
    data.slidive_component.payments_charge.spec,
    data.slidive_component.payments_webhook_check.spec,
    data.slidive_component.payments_reconciliation.spec,
    data.slidive_component.payments_gateway_client.spec,
    data.slidive_component.payments_payment_records.spec,
    data.slidive_component.payments_settlement_reader.spec,
  ]
  sources = [{ kind = "code", ref = "orders-api:CODEOWNERS:7", note = "reviewers" }]
}

locals {
  payments_relations = {
    order_states_to_charge                = { from = "order-states", to = "charge", label = "start", src = "orders-api:internal/order/service.go:88" }
    charge_to_gateway_client              = { from = "charge", to = "gateway-client", label = "send", src = "orders-api:internal/payment/charge.go:44" }
    charge_to_payment_records             = { from = "charge", to = "payment-records", kind = "dependency", label = "save try", src = "orders-api:internal/payment/charge.go:31" }
    gateway_client_to_gateway_keys        = { from = "gateway-client", to = "gateway-keys", kind = "dependency", label = "read key", src = "orders-api:internal/payment/client.go:17" }
    gateway_client_to_payment_gateway     = { from = "gateway-client", to = "payment-gateway", label = "HTTPS", src = "orders-api:internal/payment/client.go:52" }
    http_to_webhook_check                 = { from = "http", to = "webhook-check", kind = "async", label = "webhook", src = "orders-api:internal/http/webhook.go:12" }
    webhook_check_to_payment_records      = { from = "webhook-check", to = "payment-records", kind = "dependency", label = "save answer", src = "orders-api:internal/payment/webhook.go:40" }
    webhook_check_to_confirm_payment      = { from = "webhook-check", to = "confirm-payment", kind = "async", label = "result", src = "orders-api:internal/payment/webhook.go:49" }
    payment_records_to_orders_db          = { from = "payment-records", to = "orders-db", kind = "data", label = "SQL", src = "orders-api:internal/payment/store.go:14" }
    reconciliation_to_payment_records     = { from = "reconciliation", to = "payment-records", kind = "dependency", label = "compare", src = "orders-api:internal/payment/reconcile.go:39" }
    reconciliation_to_settlement_reader   = { from = "reconciliation", to = "settlement-reader", kind = "dependency", label = "read list", src = "orders-api:internal/payment/reconcile.go:31" }
    settlement_reader_to_settlement_files = { from = "settlement-reader", to = "settlement-files", kind = "data", label = "download", src = "orders-api:internal/payment/settlement.go:22" }
  }
}

data "slidive_relation" "payments" {
  for_each = local.payments_relations
  from     = each.value.from
  to       = each.value.to
  kind     = try(each.value.kind, null)
  label    = each.value.label
  sources  = [{ kind = "code", ref = each.value.src }]
}

data "slidive_layout" "payments" {
  id          = "payments"
  title       = "Payment step: charge once, and prove it"
  description = "A charge can succeed while our call fails. So every try is saved first, the gateway reports back, and a nightly job compares both sides."
  components = [
    data.slidive_component.payments_gateway_keys.spec,
    data.slidive_component.payments_order_states.spec,
    data.slidive_component.payments_confirm_payment.spec,
    data.slidive_component.payments_http.spec,
    data.slidive_component.payments_payment_gateway.spec,
    data.slidive_component.payments_orders_db.spec,
    data.slidive_component.payments_settlement_files.spec,
  ]
  groups = [
    data.slidive_group.payments_payment_package.spec,
  ]
  relations = values(data.slidive_relation.payments)[*].spec
  sources = [
    { kind = "code", ref = "orders-api:internal/payment/README.md", note = "failure cases" },
    { kind = "doc", ref = "https://docs.example.com/shop/partners/payments", note = "contract and contacts" },
  ]
}
