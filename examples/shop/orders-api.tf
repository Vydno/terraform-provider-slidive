# ================================================ level 2: one Go service

data "slidive_component" "orders_api_web" {
  id          = "web"
  title       = "Web storefront"
  type        = "aws_ecs_service"
  description = <<-MD
    Sends one request per order, with a unique key.

    It shows the customer a clear message when the API answers with an error.
  MD
  link        = { layout = "platform", component = "web" }
  x           = 1
  y           = 0
  sources     = [{ kind = "code", ref = "shop-web:lib/orders.ts:9", note = "client" }]
}

data "slidive_component" "orders_api_payment_gateway" {
  id          = "payment-gateway"
  title       = "Payment gateway"
  service     = "Card payments"
  kind        = "external"
  description = <<-MD
    Reports the result of a payment, often seconds later.

    It repeats the call for three days until we answer with 200.
  MD
  link        = { layout = "payments", component = "payment-gateway" }
  x           = 1
  y           = 1
  sources     = [{ kind = "doc", ref = "https://docs.example.com/shop/partners/payments", note = "webhook format" }]
}

data "slidive_component" "orders_api_accounts" {
  id          = "accounts"
  title       = "Customer accounts"
  type        = "aws_cognito_user_pool"
  description = <<-MD
    Signs the tokens that prove who a customer is.

    We keep its public keys for an hour, so a short outage does no harm.
  MD
  link        = { layout = "storefront", component = "accounts" }
  x           = 1
  y           = 2
  sources     = [{ kind = "iac", ref = "shop-infra:apps/cognito.tf:4", note = "clients" }]
}

data "slidive_component" "orders_api_http" {
  id          = "http"
  title       = "HTTP layer"
  type        = "acme_go_package" # a type of our own, from catalog.json
  description = <<-MD
    Turns web requests into calls: `/v1/orders` and webhooks.

    No business rules here. A bad request is refused before it can touch the database.
  MD
  meta        = { port = "8080", timeout = "5 s" }
  x           = 2
  y           = 0
  sources     = [{ kind = "code", ref = "orders-api:internal/http/routes.go:18", note = "routes" }]
}

data "slidive_component" "orders_api_auth" {
  id          = "auth"
  title       = "Token check"
  type        = "acme_go_package"
  kind        = "security"
  description = <<-MD
    Makes sure customers see only their own orders.

    It works offline with cached keys and adds less than 1 ms.
  MD
  meta        = { key_cache = "1 h" }
  x           = 2
  y           = 1
  sources     = [{ kind = "code", ref = "orders-api:internal/auth/token.go:22", note = "checks" }]
}

data "slidive_component" "orders_api_order_service" {
  id          = "order-service"
  title       = "OrderService"
  type        = "acme_go_package"
  description = <<-MD
    The rules: place, pay and cancel an order.

    - checks prices with the pricing client
    - writes the order and its event in **one** transaction
  MD
  style       = data.slidive_style.critical.spec
  detail      = data.slidive_layout.order_service.spec
  x           = 3
  y           = 0
  sources = [
    { kind = "code", ref = "orders-api:internal/order/service.go:25", note = "entry points" },
    { kind = "doc", ref = "https://docs.example.com/shop/orders/rules", note = "the rules in plain words" },
  ]
}

data "slidive_component" "orders_api_order_timer" {
  id          = "order-timer"
  title       = "Order timer"
  type        = "acme_go_package"
  kind        = "function"
  description = <<-MD
    Cancels orders that are not paid after 30 minutes.

    Without it, unpaid orders would hold stock that others want to buy.
  MD
  meta        = { interval = "1 min" }
  x           = 3
  y           = 1
  sources     = [{ kind = "code", ref = "orders-api:internal/timer/timer.go:14", note = "interval" }]
}

data "slidive_component" "orders_api_pricing_client" {
  id          = "pricing-client"
  title       = "PricingClient"
  type        = "acme_grpc_client"
  description = <<-MD
    Asks for the real price, with retries and a time limit.

    After five errors it stops calling for 10 seconds, so a slow service does not block every order.
  MD
  meta        = { timeout = "300 ms", retries = "2" }
  x           = 4
  y           = 0
  sources     = [{ kind = "code", ref = "orders-api:internal/pricing/client.go:19", note = "retries and limits" }]
}

data "slidive_component" "orders_api_order_repo" {
  id          = "order-repo"
  title       = "OrderRepository"
  kind        = "storage" # an explicit kind beats the catalog
  type        = "acme_go_package"
  description = <<-MD
    The only code that knows the tables.

    Everything else asks for orders, so a table can change without touching the rules.
  MD
  x           = 4
  y           = 1
  sources     = [{ kind = "code", ref = "orders-api:internal/store/orders.go:18", note = "queries" }]
}

data "slidive_component" "orders_api_outbox_relay" {
  id          = "outbox-relay"
  title       = "Outbox relay"
  kind        = "queue"
  type        = "acme_go_package"
  description = <<-MD
    Sends saved events to Kafka, at least once.

    If Kafka is down, events wait in the database. Readers must ignore an event they have seen.
  MD
  meta        = { batch = "100", poll = "200 ms" }
  x           = 4
  y           = 2
  sources     = [{ kind = "code", ref = "orders-api:internal/outbox/relay.go:27", note = "batch size, order" }]
}

data "slidive_component" "orders_api_pricing_service" {
  id          = "pricing-service"
  title       = "Pricing service"
  ref         = local.ids.pricing
  description = <<-MD
    Knows today's price, discounts and VAT per country.

    Run by another team. If it is down we stop taking orders: a wrong price costs more.
  MD
  meta        = { owner = "team-pricing" }
  x           = 5
  y           = 0
  sources = [
    { kind = "code", ref = "pricing:proto/pricing.proto:1", note = "contract" },
    { kind = "doc", ref = "https://docs.example.com/shop/teams/pricing", note = "contacts and targets" },
  ]
}

data "slidive_component" "orders_api_orders_db" {
  id          = "orders-db"
  title       = "Orders DB"
  type        = "aws_db_instance"
  description = <<-MD
    Orders, payments and the events that wait to be sent.

    One database for all three, so they can never disagree.
  MD
  link        = { layout = "platform", component = "orders-db" }
  x           = 5
  y           = 1
  sources     = [{ kind = "iac", ref = "shop-infra:data/rds.tf:5", note = "size and backups" }]
}

data "slidive_component" "orders_api_event_bus" {
  id          = "event-bus"
  title       = "Event bus"
  type        = "aws_msk_cluster"
  description = <<-MD
    Passes the news on to shipping, mail and reports.

    The API does not know who listens, so a new reader needs no change here.
  MD
  link        = { layout = "platform", component = "event-bus" }
  x           = 5
  y           = 2
  sources     = [{ kind = "iac", ref = "shop-infra:data/msk.tf:4", note = "topics and retention" }]
}

data "slidive_group" "orders_api_orders_api_task" {
  id          = "orders-api-task"
  title       = "orders-api"
  kind        = "cluster"
  cloud       = "aws"
  service     = "ECS tasks"
  description = <<-MD
    Everything in this frame is one process.

    Six copies run. Each can answer any request, so losing one is not noticed.
  MD
  meta        = { copies = "6", cpu = "1 vCPU" }
  components = [
    data.slidive_component.orders_api_http.spec,
    data.slidive_component.orders_api_auth.spec,
    data.slidive_component.orders_api_order_service.spec,
    data.slidive_component.orders_api_order_timer.spec,
    data.slidive_component.orders_api_pricing_client.spec,
    data.slidive_component.orders_api_order_repo.spec,
    data.slidive_component.orders_api_outbox_relay.spec,
  ]
  sources = [{ kind = "iac", ref = "shop-infra:apps/orders-api.tf:1", note = "CPU, memory, scaling" }]
}

locals {
  orders_api_relations = {
    web_to_http                       = { from = "web", to = "http", label = "REST", src = "shop-web:lib/orders.ts:9" }
    payment_gateway_to_http           = { from = "payment-gateway", to = "http", kind = "async", label = "webhook", src = "orders-api:internal/http/webhook.go:12" }
    http_to_auth                      = { from = "http", to = "auth", kind = "dependency", label = "check token", src = "orders-api:internal/http/routes.go:24" }
    auth_to_accounts                  = { from = "auth", to = "accounts", label = "public keys", src = "orders-api:internal/auth/keys.go:15" }
    http_to_order_service             = { from = "http", to = "order-service", label = "calls", src = "orders-api:internal/http/orders.go:30" }
    order_service_to_pricing_client   = { from = "order-service", to = "pricing-client", kind = "dependency", label = "get price", src = "orders-api:internal/order/check.go:21" }
    pricing_client_to_pricing_service = { from = "pricing-client", to = "pricing-service", label = "gRPC", src = "orders-api:internal/pricing/client.go:44" }
    order_service_to_order_repo       = { from = "order-service", to = "order-repo", kind = "dependency", label = "save", src = "orders-api:internal/order/service.go:71" }
    order_timer_to_order_service      = { from = "order-timer", to = "order-service", kind = "control", label = "cancel", src = "orders-api:internal/timer/timer.go:38" }
    order_timer_to_order_repo         = { from = "order-timer", to = "order-repo", kind = "dependency", label = "find unpaid", src = "orders-api:internal/timer/timer.go:29" }
    order_repo_to_orders_db           = { from = "order-repo", to = "orders-db", kind = "data", label = "SQL", src = "orders-api:internal/store/orders.go:18" }
    outbox_relay_to_orders_db         = { from = "outbox-relay", to = "orders-db", kind = "data", label = "poll", src = "orders-api:internal/outbox/relay.go:41" }
    outbox_relay_to_event_bus         = { from = "outbox-relay", to = "event-bus", kind = "async", label = "publish", src = "orders-api:internal/outbox/relay.go:58" }
  }
}

data "slidive_relation" "orders_api" {
  for_each = local.orders_api_relations
  from     = each.value.from
  to       = each.value.to
  kind     = try(each.value.kind, null)
  label    = each.value.label
  sources  = [{ kind = "code", ref = each.value.src }]
}

data "slidive_layout" "orders_api" {
  id          = "orders-api"
  title       = "Orders API: inside the service"
  description = "One Go program in three layers: requests come in on the left, rules are in the middle, storage and events are on the right."
  components = [
    data.slidive_component.orders_api_web.spec,
    data.slidive_component.orders_api_payment_gateway.spec,
    data.slidive_component.orders_api_accounts.spec,
    data.slidive_component.orders_api_pricing_service.spec,
    data.slidive_component.orders_api_orders_db.spec,
    data.slidive_component.orders_api_event_bus.spec,
  ]
  groups = [
    data.slidive_group.orders_api_orders_api_task.spec,
  ]
  relations = values(data.slidive_relation.orders_api)[*].spec
  sources = [
    { kind = "code", ref = "orders-api:docs/layers.md", note = "who may call whom" },
    { kind = "iac", ref = "shop-infra:apps/orders-api.tf:1", note = "service and scaling" },
  ]
}
