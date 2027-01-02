# ================================================ level 2: the web app

data "slidive_component" "storefront_alb" {
  id          = "alb"
  title       = "Load balancer"
  type        = "aws_lb"
  description = <<-MD
    Sends page requests to a healthy task.

    During a rollout it drains old tasks for 30 seconds, so nobody loses a page.
  MD
  link        = { layout = "platform", component = "alb" }
  x           = 0
  y           = 1
  sources     = [{ kind = "iac", ref = "shop-infra:network/alb.tf:52", note = "rule for `/`" }]
}

data "slidive_component" "storefront_page_server" {
  id          = "page-server"
  title       = "Page server"
  type        = "acme_ts_module" # a type of our own, from catalog.json
  description = <<-MD
    Builds the HTML, so pages show up before scripts load.

    It asks the modules on the right in parallel and leaves out a part that does not answer in 800 ms.
  MD
  meta        = { framework = "Next.js", port = "3000" }
  x           = 1
  y           = 1
  sources = [
    { kind = "code", ref = "shop-web:app/layout.tsx:1", note = "pages" },
    { kind = "live", ref = "aws logs tail /shop/web", note = "errors" },
  ]
}

data "slidive_component" "storefront_sign_in" {
  id          = "sign-in"
  title       = "Sign-in"
  type        = "acme_ts_module"
  description = <<-MD
    Keeps a customer signed in with a secure cookie.

    Guests can buy too, so a failure here hides the account page but not the checkout.
  MD
  x           = 1
  y           = 2
  sources     = [{ kind = "code", ref = "shop-web:lib/session.ts:16", note = "cookie settings" }]
}

data "slidive_component" "storefront_catalog_reader" {
  id          = "catalog-reader"
  title       = "Catalog reader"
  type        = "acme_ts_module"
  description = <<-MD
    Finds products by text, category and price.

    It remembers popular searches for 30 seconds to protect the search cluster.
  MD
  x           = 2
  y           = 0
  sources     = [{ kind = "code", ref = "shop-web:lib/catalog.ts:12", note = "queries" }]
}

data "slidive_component" "storefront_basket" {
  id          = "basket"
  title       = "Basket"
  type        = "acme_ts_module"
  description = <<-MD
    Adds, removes and counts items before the checkout.

    Prices in the basket are only for display. The Orders API checks them again.
  MD
  x           = 2
  y           = 1
  sources     = [{ kind = "code", ref = "shop-web:lib/basket.ts:8", note = "limits and merge rules" }]
}

data "slidive_component" "storefront_checkout" {
  id          = "checkout"
  title       = "Checkout"
  type        = "acme_ts_module"
  description = <<-MD
    Turns a basket into one order request.

    It sends a unique key with it, so a double click does not buy twice.
  MD
  style       = data.slidive_style.critical.spec
  x           = 2
  y           = 2
  sources     = [{ kind = "code", ref = "shop-web:lib/checkout.ts:31", note = "idempotency key" }]
}

data "slidive_component" "storefront_product_search" {
  id          = "product-search"
  title       = "Product search"
  ref         = local.ids.search
  description = <<-MD
    40,000 products with stock and price, ready to search.

    It can be rebuilt from the product file in 20 minutes, so it has no backup.
  MD
  meta        = { nodes = "3" }
  x           = 3
  y           = 0
  sources = [
    { kind = "live", ref = "aws opensearch describe-domain --domain-name products", note = "nodes, version" },
    { kind = "iac", ref = "shop-infra:data/opensearch.tf:3", note = "size" },
  ]
}

data "slidive_component" "storefront_basket_store" {
  id          = "basket-store"
  title       = "Basket store"
  ref         = local.ids.baskets
  description = <<-MD
    Baskets for 14 days, also for guests.

    If it is lost, baskets are empty but no order is lost.
  MD
  meta        = { engine = "valkey", expiry = "14 days" }
  x           = 3
  y           = 1
  sources     = [{ kind = "iac", ref = "shop-infra:data/valkey.tf:2", note = "nodes, expiry" }]
}

data "slidive_component" "storefront_orders_api" {
  id          = "orders-api"
  title       = "Orders API"
  type        = "aws_ecs_service"
  description = <<-MD
    Takes over as soon as the customer presses Buy.

    The storefront never writes an order itself.
  MD
  link        = { layout = "platform", component = "orders-api" }
  x           = 3
  y           = 2
  sources     = [{ kind = "code", ref = "orders-api:api/openapi.yaml:1", note = "contract" }]
}

data "slidive_component" "storefront_accounts" {
  id          = "accounts"
  title       = "Customer accounts"
  type        = "aws_cognito_user_pool"
  description = <<-MD
    Holds emails and passwords, so our apps do not have to.

    If it is down, customers can still buy as guests.
  MD
  meta        = { mfa = "optional" }
  x           = 1
  y           = 3
  sources = [
    { kind = "live", ref = "aws cognito-idp describe-user-pool --user-pool-id <id>", note = "sign-in rules" },
    { kind = "iac", ref = "shop-infra:apps/cognito.tf:4", note = "clients" },
  ]
}

data "slidive_component" "storefront_catalog_import" {
  id          = "catalog-import"
  title       = "Catalog import"
  ref         = local.ids.importer
  description = <<-MD
    Checks the nightly product file and updates the search.

    A file with over 5 % fewer products is refused: last time that was a broken export.
  MD
  x           = 4
  y           = 0
  sources = [
    { kind = "code", ref = "catalog-import:handler.py:20", note = "checks" },
    { kind = "iac", ref = "shop-infra:apps/catalog-import.tf:1", note = "trigger" },
  ]
}

data "slidive_component" "storefront_assets" {
  id          = "assets"
  title       = "shop-prod-assets"
  type        = "aws_s3_bucket"
  description = <<-MD
    Receives the product file and the photos every night.

    The stock system of the warehouse writes them here at 02:00.
  MD
  link        = { layout = "platform", component = "assets" }
  x           = 4
  y           = 1
  sources     = [{ kind = "iac", ref = "shop-infra:data/s3.tf:31", note = "event rule" }]
}

data "slidive_group" "storefront_web_tasks" {
  id          = "web-tasks"
  title       = "web"
  kind        = "cluster"
  cloud       = "aws"
  service     = "ECS tasks"
  description = <<-MD
    One task holds all of these modules.

    Between 4 and 30 copies run, depending on the traffic. Each can be stopped at any time.
  MD
  meta        = { min = "4", max = "30" }
  components = [
    data.slidive_component.storefront_page_server.spec,
    data.slidive_component.storefront_sign_in.spec,
    data.slidive_component.storefront_catalog_reader.spec,
    data.slidive_component.storefront_basket.spec,
    data.slidive_component.storefront_checkout.spec,
  ]
  sources = [{ kind = "iac", ref = "shop-infra:apps/web.tf:1", note = "CPU, memory, scaling" }]
}

data "slidive_group" "storefront_stores" {
  id          = "stores"
  title       = "Data"
  ref         = local.ids.data
  exposure    = "private"
  description = <<-MD
    Fast copies, made for reading.

    Everything here can be rebuilt, unlike the Orders DB in the same subnets.
  MD
  components = [
    data.slidive_component.storefront_product_search.spec,
    data.slidive_component.storefront_basket_store.spec,
  ]
  sources = [{ kind = "iac", ref = "shop-infra:network/subnets.tf:38", note = "ranges and rules" }]
}

locals {
  storefront_relations = {
    alb_to_page_server               = { from = "alb", to = "page-server", kind = "network", label = "port 3000", src = "shop-infra:network/alb.tf:52" }
    page_server_to_catalog_reader    = { from = "page-server", to = "catalog-reader", kind = "dependency", label = "products", src = "shop-web:app/search/page.tsx:7" }
    page_server_to_basket            = { from = "page-server", to = "basket", kind = "dependency", label = "basket", src = "shop-web:app/basket/page.tsx:5" }
    page_server_to_checkout          = { from = "page-server", to = "checkout", kind = "dependency", label = "buy", src = "shop-web:app/checkout/page.tsx:9" }
    page_server_to_sign_in           = { from = "page-server", to = "sign-in", kind = "dependency", label = "session", src = "shop-web:middleware.ts:4" }
    sign_in_to_accounts              = { from = "sign-in", to = "accounts", label = "OIDC", src = "shop-web:lib/session.ts:30" }
    catalog_reader_to_product_search = { from = "catalog-reader", to = "product-search", kind = "data", label = "query", src = "shop-web:lib/catalog.ts:25" }
    basket_to_basket_store           = { from = "basket", to = "basket-store", kind = "data", label = "read, write", src = "shop-web:lib/basket.ts:19" }
    checkout_to_basket               = { from = "checkout", to = "basket", kind = "dependency", label = "empty it", src = "shop-web:lib/checkout.ts:58" }
    checkout_to_orders_api           = { from = "checkout", to = "orders-api", label = "REST", src = "shop-web:lib/orders.ts:9" }
    assets_to_catalog_import         = { from = "assets", to = "catalog-import", kind = "async", label = "new file", src = "shop-infra:data/s3.tf:31" }
    catalog_import_to_product_search = { from = "catalog-import", to = "product-search", kind = "data", label = "index", src = "catalog-import:handler.py:64" }
  }
}

data "slidive_relation" "storefront" {
  for_each = local.storefront_relations
  from     = each.value.from
  to       = each.value.to
  kind     = try(each.value.kind, null)
  label    = each.value.label
  sources  = [{ kind = "code", ref = each.value.src }]
}

data "slidive_layout" "storefront" {
  id          = "storefront"
  title       = "Web storefront: one page request"
  description = "A Next.js app. It reads products and baskets itself and leaves everything about orders to the Orders API."
  components = [
    data.slidive_component.storefront_alb.spec,
    data.slidive_component.storefront_orders_api.spec,
    data.slidive_component.storefront_accounts.spec,
    data.slidive_component.storefront_catalog_import.spec,
    data.slidive_component.storefront_assets.spec,
  ]
  groups = [
    data.slidive_group.storefront_web_tasks.spec,
    data.slidive_group.storefront_stores.spec,
  ]
  relations = values(data.slidive_relation.storefront)[*].spec
  sources = [
    { kind = "code", ref = "shop-web:README.md", note = "structure of the app" },
    { kind = "iac", ref = "shop-infra:apps/web.tf:1", note = "service and scaling" },
  ]
}
