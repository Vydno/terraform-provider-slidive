# ================================================ level 3: one Go package

data "slidive_component" "order_service_http" {
  id          = "http"
  title       = "HTTP layer"
  type        = "acme_go_package"
  description = <<-MD
    Hands over requests that are already checked.

    It turns errors from here into answers a browser understands.
  MD
  link        = { layout = "orders-api", component = "http" }
  x           = 0
  y           = 0
  sources     = [{ kind = "code", ref = "orders-api:internal/http/orders.go:30", note = "handlers" }]
}

data "slidive_component" "order_service_order_timer" {
  id          = "order-timer"
  title       = "Order timer"
  type        = "acme_go_package"
  kind        = "function"
  description = <<-MD
    Plays the customer who walked away from the checkout.

    It uses the same cancel code as a real customer, so there is one path to test.
  MD
  link        = { layout = "orders-api", component = "order-timer" }
  x           = 0
  y           = 1
  sources     = [{ kind = "code", ref = "orders-api:internal/timer/timer.go:38", note = "call" }]
}

data "slidive_component" "order_service_place_order" {
  id          = "place-order"
  title       = "Place order"
  type        = "acme_go_package"
  description = <<-MD
    Creates an order from a basket. Safe to repeat.

    The same key always gives the same order, so a retry on a bad network costs nothing.
  MD
  meta        = { target = "95 % under 400 ms" }
  x           = 1
  y           = 0
  sources     = [{ kind = "code", ref = "orders-api:internal/order/place.go:17", note = "steps" }]
}

data "slidive_component" "order_service_cancel_order" {
  id          = "cancel-order"
  title       = "Cancel order"
  type        = "acme_go_package"
  description = <<-MD
    Stops an order that has not left the warehouse.

    A paid order gets its money back by itself; after shipping it becomes a return.
  MD
  x           = 1
  y           = 1
  sources     = [{ kind = "code", ref = "orders-api:internal/order/cancel.go:12", note = "conditions" }]
}

data "slidive_component" "order_service_confirm_payment" {
  id          = "confirm-payment"
  title       = "Confirm payment"
  type        = "acme_go_package"
  description = <<-MD
    Marks an order as paid when the money is certain.

    Only this step releases the parcel. It ignores a result that arrives twice.
  MD
  x           = 1
  y           = 2
  sources     = [{ kind = "code", ref = "orders-api:internal/order/confirm.go:15", note = "checks" }]
}

data "slidive_component" "order_service_basket_check" {
  id          = "basket-check"
  title       = "Basket check"
  type        = "acme_go_package"
  kind        = "security"
  description = <<-MD
    Compares items, stock and prices with the truth.

    The browser cannot be trusted: people do edit prices before they press Buy.
  MD
  x           = 2
  y           = 0
  sources     = [{ kind = "code", ref = "orders-api:internal/order/check.go:21", note = "rules" }]
}

data "slidive_component" "order_service_order_states" {
  id          = "order-states"
  title       = "Order states"
  type        = "acme_go_package"
  description = <<-MD
    Decides which change is allowed next.

    New, unpaid, paid, shipped, cancelled. Anything else is refused and logged.
  MD
  meta        = { states = "5" }
  style       = data.slidive_style.critical.spec
  x           = 2
  y           = 1
  sources     = [{ kind = "code", ref = "orders-api:internal/order/states.go:9", note = "the table of changes" }]
}

data "slidive_component" "order_service_payment_step" {
  id          = "payment-step"
  title       = "Payment step"
  type        = "acme_go_package"
  description = <<-MD
    Asks for the money and waits for the answer.

    It is a step of its own because it is slow and can fail halfway. Open it for the details.
  MD
  style       = data.slidive_style.critical.spec
  detail      = data.slidive_layout.payments.spec
  x           = 2
  y           = 2
  sources     = [{ kind = "code", ref = "orders-api:internal/payment/README.md", note = "failure cases" }]
}

data "slidive_component" "order_service_pricing_client" {
  id          = "pricing-client"
  title       = "PricingClient"
  type        = "acme_grpc_client"
  description = <<-MD
    Gives the price the customer really pays.

    No answer means no order: the customer sees "try again".
  MD
  link        = { layout = "orders-api", component = "pricing-client" }
  x           = 3
  y           = 0
  sources     = [{ kind = "code", ref = "orders-api:internal/pricing/client.go:19", note = "retries and limits" }]
}

data "slidive_component" "order_service_order_repo" {
  id          = "order-repo"
  title       = "OrderRepository"
  kind        = "storage"
  type        = "acme_go_package"
  description = <<-MD
    Saves the new state and its event together.

    If two requests change one order at once, the second gets an error and starts again.
  MD
  link        = { layout = "orders-api", component = "order-repo" }
  x           = 3
  y           = 1
  sources     = [{ kind = "code", ref = "orders-api:internal/store/orders.go:52", note = "version check" }]
}

data "slidive_component" "order_service_payment_gateway" {
  id          = "payment-gateway"
  title       = "Payment gateway"
  service     = "Card payments"
  kind        = "external"
  description = <<-MD
    Talks to the banks for us.

    Its answer can take a minute when the bank asks the customer to confirm.
  MD
  link        = { layout = "payments", component = "payment-gateway" }
  x           = 3
  y           = 2
  sources     = [{ kind = "doc", ref = "https://docs.example.com/shop/partners/payments", note = "contract and contacts" }]
}

data "slidive_group" "order_service_order_package" {
  id          = "order-package"
  title       = "internal/order"
  kind        = "boundary"
  service     = "Go package"
  description = <<-MD
    The heart of the shop, free of web and database code.

    It can be tested in memory in two seconds, which is why the rules live here.
  MD
  components = [
    data.slidive_component.order_service_place_order.spec,
    data.slidive_component.order_service_cancel_order.spec,
    data.slidive_component.order_service_confirm_payment.spec,
    data.slidive_component.order_service_basket_check.spec,
    data.slidive_component.order_service_order_states.spec,
    data.slidive_component.order_service_payment_step.spec,
  ]
  sources = [
    { kind = "code", ref = "orders-api:internal/order/service.go:1", note = "package" },
    { kind = "code", ref = "orders-api:internal/order/service_test.go:1", note = "tests" },
  ]
}

locals {
  order_service_relations = {
    http_to_place_order             = { from = "http", to = "place-order", label = "buy", src = "orders-api:internal/http/orders.go:30" }
    http_to_cancel_order            = { from = "http", to = "cancel-order", label = "cancel", src = "orders-api:internal/http/orders.go:62" }
    order_timer_to_cancel_order     = { from = "order-timer", to = "cancel-order", kind = "control", label = "time is up", src = "orders-api:internal/timer/timer.go:38" }
    place_order_to_basket_check     = { from = "place-order", to = "basket-check", kind = "dependency", label = "check first", src = "orders-api:internal/order/place.go:28" }
    place_order_to_order_states     = { from = "place-order", to = "order-states", label = "create", src = "orders-api:internal/order/place.go:46" }
    cancel_order_to_order_states    = { from = "cancel-order", to = "order-states", label = "cancel", src = "orders-api:internal/order/cancel.go:25" }
    confirm_payment_to_order_states = { from = "confirm-payment", to = "order-states", label = "mark paid", src = "orders-api:internal/order/confirm.go:33" }
    order_states_to_payment_step    = { from = "order-states", to = "payment-step", label = "ask for money", src = "orders-api:internal/order/service.go:88" }
    payment_step_to_confirm_payment = { from = "payment-step", to = "confirm-payment", kind = "async", label = "result", src = "orders-api:internal/payment/webhook.go:49" }
    basket_check_to_pricing_client  = { from = "basket-check", to = "pricing-client", kind = "dependency", label = "get price", src = "orders-api:internal/order/check.go:21" }
    order_states_to_order_repo      = { from = "order-states", to = "order-repo", kind = "dependency", label = "save", src = "orders-api:internal/order/service.go:71" }
    payment_step_to_payment_gateway = { from = "payment-step", to = "payment-gateway", label = "charge", src = "orders-api:internal/payment/client.go:33" }
  }
}

data "slidive_relation" "order_service" {
  for_each = local.order_service_relations
  from     = each.value.from
  to       = each.value.to
  kind     = try(each.value.kind, null)
  label    = each.value.label
  sources  = [{ kind = "code", ref = each.value.src }]
}

data "slidive_layout" "order_service" {
  id          = "order-service"
  title       = "OrderService: the life of an order"
  description = "Three use cases change an order. All of them go through one list of allowed states, so an order cannot be shipped unpaid or paid twice."
  components = [
    data.slidive_component.order_service_http.spec,
    data.slidive_component.order_service_order_timer.spec,
    data.slidive_component.order_service_pricing_client.spec,
    data.slidive_component.order_service_order_repo.spec,
    data.slidive_component.order_service_payment_gateway.spec,
  ]
  groups = [
    data.slidive_group.order_service_order_package.spec,
  ]
  relations = values(data.slidive_relation.order_service)[*].spec
  sources = [
    { kind = "code", ref = "orders-api:internal/order/service.go:25", note = "entry points" },
    { kind = "doc", ref = "https://docs.example.com/shop/orders/states", note = "states and who may change them" },
  ]
}
