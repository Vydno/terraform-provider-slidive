# Shop: an online shop on AWS behind Cloudflare, in four levels.
#
#   platform                     this file
#   ├── edge                     edge.tf         Cloudflare
#   ├── storefront               storefront.tf   the web app
#   ├── orders-api               orders-api.tf   one Go service
#   │   └── order-service        order-service.tf
#   │       └── payments         payments.tf
#   ├── events                   events.tf       Kafka and who reads from it
#   │   └── fulfilment           fulfilment.tf
#   ├── orders-data              data.tf         the database and its copies
#   └── delivery                 delivery.tf     CI/CD
#
# A thing that stands on several slides is drawn in full on one of them. The
# others show a block with a `link` to it.

terraform {
  required_providers {
    slidive = { source = "vydno/slidive", version = "~> 0.1" }
    local   = { source = "hashicorp/local", version = "~> 2.5" }
  }
}

# Own element types + overrides of the built-in catalog (AWS, Azure, GCP,
# Cloudflare, Kubernetes). Custom entries win and may override single fields.
provider "slidive" {
  catalog = file("${path.module}/catalog.json")
}

# Stand-ins for real resource identifiers. In a real stack you would write
#   ref = aws_db_instance.orders.arn / aws_nat_gateway.main.id / azurerm_subnet.app.id ...
# and kind, cloud, service, title and meta (region, account, ...) are derived.
locals {
  ids = {
    account       = "arn:aws:organizations::111122223333:account/o-a1b2c3d4e5/111122223333"
    vpc           = "arn:aws:ec2:eu-central-1:111122223333:vpc/vpc-0a1b2c3d4e5f60718"
    public        = "arn:aws:ec2:eu-central-1:111122223333:subnet/subnet-0a1b2c3d4e5f60711"
    app           = "arn:aws:ec2:eu-central-1:111122223333:subnet/subnet-0a1b2c3d4e5f60722"
    data          = "arn:aws:ec2:eu-central-1:111122223333:subnet/subnet-0a1b2c3d4e5f60733"
    igw           = "igw-0a1b2c3d4e5f60718"
    nat           = "nat-0a1b2c3d4e5f60718"
    alb           = "arn:aws:elasticloadbalancing:eu-central-1:111122223333:loadbalancer/app/shop-alb/50dc6c495c0c9188"
    web           = "arn:aws:ecs:eu-central-1:111122223333:service/shop/web"
    api           = "arn:aws:ecs:eu-central-1:111122223333:service/shop/orders-api"
    pricing       = "arn:aws:ecs:eu-central-1:111122223333:service/shop/pricing"
    notifications = "arn:aws:ecs:eu-central-1:111122223333:service/shop/notifications"
    loader        = "arn:aws:ecs:eu-central-1:111122223333:service/shop/analytics-loader"
    db            = "arn:aws:rds:eu-central-1:111122223333:db:orders"
    replica       = "arn:aws:rds:eu-central-1:111122223333:db:orders-replica"
    bus           = "arn:aws:kafka:eu-central-1:111122223333:cluster/events/6f1c2a7e-1"
    search        = "arn:aws:es:eu-central-1:111122223333:domain/products"
    baskets       = "arn:aws:elasticache:eu-central-1:111122223333:replicationgroup:baskets"
    importer      = "arn:aws:lambda:eu-central-1:111122223333:function:catalog-import"
    shipping      = "arn:aws:states:eu-central-1:111122223333:stateMachine:shipping"
    parcels       = "arn:aws:dynamodb:eu-central-1:111122223333:table/parcels"
    mail_settings = "arn:aws:dynamodb:eu-central-1:111122223333:table/mail-settings"
    dead_letters  = "arn:aws:sqs:eu-central-1:111122223333:failed-events"
    gateway_keys  = "arn:aws:secretsmanager:eu-central-1:111122223333:secret:shop/payment-gateway-a1b2c3"
    assets        = "arn:aws:s3:::shop-prod-assets"
    labels        = "arn:aws:s3:::shop-prod-shipping-labels"
    history       = "arn:aws:s3:::shop-analytics-order-history"
  }
}

# A red accent for the blocks where a failure costs orders or money.
data "slidive_style" "critical" {
  name = "critical"
  css  = "--accent: #fb7185;"
}

# ================================================ level 1: the whole platform
#
# Grid coordinates (x = column, y = row). With groups every component needs
# x/y; group frames are sized from their members automatically.
#
#        x=0        x=1          x=2   x=3          x=4          x=5
#  y=0              ┌cloudflare┐  ┌ AWS account ┌ VPC ─────────────────────────┐
#                   │ Worker   │  │             │ [public]  [app]     [data]   │
#                   │          │  │             │  ALB       Web       Replica │
#  y=1  Customers ──│ Zone ────│──│──────── IGW ┤  .         Orders API Orders DB│
#  y=2              │ WAF      │  │             │  NAT       .         Event bus│
#                   └──────────┘  │             └──────────────────────────────┘
#  y=3                            │                          Assets bucket       │
#                                 └──────────────────────────────────────────────┘
#  y=4                     ┌ partners ──────────────┐
#                          │ CI/CD   Payment gateway│

data "slidive_component" "platform_users" {
  id          = "users"
  title       = "Customers"
  kind        = "user"
  description = <<-MD
    Browse, pay and track orders, mostly on a phone.

    Busiest from 18:00 to 22:00 and on sale days, when traffic is eight times higher.
  MD
  x           = 0
  y           = 1
  sources     = [{ kind = "doc", ref = "https://docs.example.com/shop/audience", note = "traffic by hour and device" }]
}

# --- Cloudflare: ids are opaque, so `type` (the Terraform resource type) is used

data "slidive_component" "platform_edge_worker" {
  id          = "edge-worker"
  title       = "Edge worker"
  type        = "cloudflare_workers_script"
  description = <<-MD
    Picks country, currency and test variant for a visitor.

    It runs before the cache, so a page can be cached once per variant.
  MD
  link        = { layout = "edge", component = "edge-worker" }
  x           = 1
  y           = 0
  sources     = [{ kind = "code", ref = "shop-edge:src/worker.ts:14", note = "routes" }]
}

data "slidive_component" "platform_zone" {
  id          = "zone"
  title       = "shop.example.com"
  type        = "cloudflare_zone"
  description = <<-MD
    The only public name of the shop; hides the AWS address.

    Open it to see what happens to a request before it reaches AWS.
  MD
  meta        = { plan = "Business", tls = "1.2 or newer" }
  detail      = data.slidive_layout.edge.spec
  x           = 1
  y           = 1
  sources = [
    { kind = "live", ref = "dig +short shop.example.com", note = "the record resolves" },
    { kind = "iac", ref = "shop-infra:cloudflare/dns.tf:6", note = "proxied record" },
  ]
}

data "slidive_component" "platform_waf" {
  id          = "waf"
  title       = "Firewall rules"
  type        = "cloudflare_ruleset"
  description = <<-MD
    Stop attacks and card testing before they cost us money.

    A wrong rule here blocks real customers, so new rules only log for a week.
  MD
  link        = { layout = "edge", component = "waf" }
  x           = 1
  y           = 2
  sources     = [{ kind = "iac", ref = "shop-infra:cloudflare/waf.tf:11", note = "rule expressions" }]
}

# --- AWS: `ref` only; kind, cloud and service come from the built-in catalog

data "slidive_component" "platform_igw" {
  id          = "igw"
  title       = "Internet gateway"
  ref         = local.ids.igw
  description = <<-MD
    The only way into the network from the internet.

    The network rules accept Cloudflare addresses only, so nobody can go around the firewall.
  MD
  x           = 2
  y           = 1
  sources     = [{ kind = "iac", ref = "shop-infra:network/vpc.tf:22", note = "gateway and routes" }]
}

data "slidive_component" "platform_alb" {
  id          = "alb"
  title       = "Load balancer"
  ref         = local.ids.alb
  description = <<-MD
    Ends TLS, sends `/` to Web and `/api` to Orders API.

    It checks every task each 10 seconds and stops using one after two failures.
  MD
  meta        = { idle_timeout = "60 s" }
  x           = 3
  y           = 0
  sources = [
    { kind = "live", ref = "aws elbv2 describe-target-health --target-group-arn <arn>", note = "healthy tasks" },
    { kind = "iac", ref = "shop-infra:network/alb.tf:9", note = "listener rules" },
  ]
}

data "slidive_component" "platform_nat" {
  id          = "nat"
  title       = "NAT gateway"
  ref         = local.ids.nat
  description = <<-MD
    Lets private tasks call partners from fixed addresses.

    The payment gateway accepts calls from these addresses only. If NAT fails, nobody can pay.
  MD
  x           = 3
  y           = 2
  sources     = [{ kind = "iac", ref = "shop-infra:network/nat.tf:3", note = "one per zone" }]
}

data "slidive_component" "platform_web" {
  id          = "web"
  title       = "Web storefront"
  ref         = local.ids.web
  description = <<-MD
    Renders product pages, the basket and the checkout.

    It holds no data of its own, so tasks can come and go with the traffic.
  MD
  meta        = { owner = "team-storefront", runtime = "Node.js 24" }
  detail      = data.slidive_layout.storefront.spec
  x           = 4
  y           = 0
  sources = [
    { kind = "live", ref = "aws ecs describe-services --cluster shop --services web", note = "running tasks" },
    { kind = "code", ref = "shop-web:README.md", note = "how pages are built" },
  ]
}

data "slidive_component" "platform_orders_api" {
  id          = "orders-api"
  title       = "Orders API"
  ref         = local.ids.api
  description = <<-MD
    Takes an order from basket to paid. No API, no sales.

    Open it to see the service, then the order logic, then the payment step.
  MD
  meta        = { owner = "team-orders", runtime = "Go 1.25" }
  detail      = data.slidive_layout.orders_api.spec
  x           = 4
  y           = 1
  sources = [
    { kind = "live", ref = "aws ecs describe-services --cluster shop --services orders-api", note = "running tasks" },
    { kind = "code", ref = "orders-api:README.md", note = "how the service is built" },
  ]
}

data "slidive_component" "platform_orders_db_replica" {
  id          = "orders-db-replica"
  ref         = local.ids.replica # no title: "orders-replica" is taken from the ARN
  description = <<-MD
    Serves reports, so they never slow down a checkout.

    It can be a few seconds behind the primary.
  MD
  link        = { layout = "orders-data", component = "replica" }
  x           = 5
  y           = 0
  sources     = [{ kind = "iac", ref = "shop-infra:data/rds.tf:48", note = "replica settings" }]
}

data "slidive_component" "platform_orders_db" {
  id          = "orders-db"
  title       = "Orders DB"
  ref         = local.ids.db # -> AWS, RDS, database; region and account in meta
  description = <<-MD
    Every order and payment. The one store we cannot lose.

    Open it to see the standby, the replica and the backups.
  MD
  meta        = { engine = "postgres", engine_version = "17.6", instance_class = "db.r8g.large" }
  detail      = data.slidive_layout.orders_data.spec
  x           = 5
  y           = 1
  sources = [
    { kind = "live", ref = "aws rds describe-db-instances --db-instance-identifier orders", note = "class, version, state" },
    { kind = "iac", ref = "shop-infra:data/rds.tf:5", note = "size and backups" },
  ]
}

data "slidive_component" "platform_event_bus" {
  id          = "event-bus"
  title       = "Event bus"
  ref         = local.ids.bus # service "Kafka (MSK)" comes from catalog.json
  description = <<-MD
    Tells the rest of the shop that an order has changed.

    Orders still work when a reader is down: it catches up later from the topic.
  MD
  detail      = data.slidive_layout.events.spec
  x           = 5
  y           = 2
  sources = [
    { kind = "live", ref = "aws kafka describe-cluster-v2 --cluster-arn <arn>", note = "brokers, version" },
    { kind = "iac", ref = "shop-infra:data/msk.tf:4", note = "topics and retention" },
  ]
}

data "slidive_component" "platform_assets" {
  id          = "assets"
  ref         = local.ids.assets # title "shop-prod-assets" comes from the ARN
  description = <<-MD
    Product photos and PDF invoices, kept outside the VPC.

    Photos are public through the edge. Invoices need a signed link that lasts 10 minutes.
  MD
  x           = 4
  y           = 3
  sources = [
    { kind = "live", ref = "aws s3api get-bucket-versioning --bucket shop-prod-assets", note = "versioning" },
    { kind = "iac", ref = "shop-infra:data/s3.tf:2", note = "access rules" },
  ]
}

data "slidive_component" "platform_ci" {
  id          = "ci"
  title       = "CI/CD pipeline"
  service     = "CI/CD"
  kind        = "external"
  description = <<-MD
    Builds every change and rolls it out to production.

    Nobody has write access to production by hand, so this is also the way to fix it.
  MD
  detail      = data.slidive_layout.delivery.spec
  x           = 2
  y           = 4
  sources     = [{ kind = "deploy", ref = "orders-api:.ci/pipeline.yml:1", note = "stages" }]
}

data "slidive_component" "platform_payment_gateway" {
  id          = "payment-gateway"
  title       = "Payment gateway"
  service     = "Card payments"
  kind        = "external"
  description = <<-MD
    Charges cards, so card numbers never touch our systems.

    When it is down, orders are kept as unpaid and customers can try again.
  MD
  link        = { layout = "payments", component = "payment-gateway" }
  x           = 3
  y           = 4
  sources     = [{ kind = "doc", ref = "https://docs.example.com/shop/partners/payments", note = "contract and contacts" }]
}

# Zones nest: account > network > subnets. The internet gateway is a boundary
# member of the VPC, so the frame runs through it.

data "slidive_group" "platform_cloudflare" {
  id          = "cloudflare"
  title       = "shop"
  type        = "cloudflare_account"
  description = <<-MD
    Everything a visitor touches first.

    It hides the servers, caches pages and stops bad traffic, so AWS sees about a fifth of the requests.
  MD
  components = [
    data.slidive_component.platform_edge_worker.spec,
    data.slidive_component.platform_zone.spec,
    data.slidive_component.platform_waf.spec,
  ]
  sources = [{ kind = "iac", ref = "shop-infra:cloudflare/account.tf:1", note = "zones and members" }]
}

data "slidive_group" "platform_public_subnets" {
  id          = "public-subnets"
  title       = "Public subnets"
  ref         = local.ids.public
  exposure    = "public"
  description = <<-MD
    The only subnets with a route to the internet.

    Nothing of ours runs here, only managed entry and exit points.
  MD
  components = [
    data.slidive_component.platform_alb.spec,
    data.slidive_component.platform_nat.spec,
  ]
  sources = [{ kind = "iac", ref = "shop-infra:network/subnets.tf:4", note = "ranges and routes" }]
}

data "slidive_group" "platform_app_subnets" {
  id          = "app-subnets"
  title       = "App subnets"
  ref         = local.ids.app
  exposure    = "private"
  description = <<-MD
    Where our own code runs, spread over three zones.

    No public addresses: traffic comes in through the load balancer and leaves through NAT.
  MD
  components = [
    data.slidive_component.platform_web.spec,
    data.slidive_component.platform_orders_api.spec,
  ]
  sources = [{ kind = "iac", ref = "shop-infra:network/subnets.tf:21", note = "ranges and routes" }]
}

data "slidive_group" "platform_data_subnets" {
  id          = "data-subnets"
  title       = "Data subnets"
  ref         = local.ids.data
  exposure    = "private"
  description = <<-MD
    State lives here, apart from code.

    Only the app subnets may connect, and there is no route to the internet at all.
  MD
  components = [
    data.slidive_component.platform_orders_db_replica.spec,
    data.slidive_component.platform_orders_db.spec,
    data.slidive_component.platform_event_bus.spec,
  ]
  sources = [{ kind = "iac", ref = "shop-infra:network/subnets.tf:38", note = "ranges and rules" }]
}

data "slidive_group" "platform_vpc" {
  id          = "vpc"
  title       = "10.20.0.0/16"
  ref         = local.ids.vpc
  description = <<-MD
    The private network of production.

    Test environments have networks of their own and no connection to this one.
  MD
  meta        = { cidr = "10.20.0.0/16" }
  groups = [
    data.slidive_group.platform_public_subnets.spec,
    data.slidive_group.platform_app_subnets.spec,
    data.slidive_group.platform_data_subnets.spec,
  ]
  boundary = [
    data.slidive_component.platform_igw.spec,
  ]
  sources = [
    { kind = "live", ref = "aws ec2 describe-vpcs --filters Name=tag:env,Values=prod", note = "range, tags" },
    { kind = "iac", ref = "shop-infra:network/vpc.tf:1", note = "network" },
  ]
}

data "slidive_group" "platform_prod_account" {
  id          = "prod-account"
  title       = "shop-prod"
  ref         = local.ids.account
  description = <<-MD
    Production only, so a mistake in a test cannot reach it.

    People can read here. Changes come from the pipeline.
  MD
  groups = [
    data.slidive_group.platform_vpc.spec,
  ]
  components = [
    data.slidive_component.platform_assets.spec,
  ]
  sources = [{ kind = "iac", ref = "shop-infra:accounts/prod.tf:1", note = "account and guard rails" }]
}

data "slidive_group" "platform_partners" {
  id          = "partners"
  title       = "Partners"
  kind        = "external"
  description = <<-MD
    Services we buy and cannot repair ourselves.

    Each has a contract, a status page and a plan for the day it is down.
  MD
  components = [
    data.slidive_component.platform_ci.spec,
    data.slidive_component.platform_payment_gateway.spec,
  ]
  sources = [{ kind = "doc", ref = "https://docs.example.com/shop/partners", note = "contracts and status pages" }]
}

# One data block per slide draws all of its arrows. `from` and `to` are ids on the
# slide (slidive_layout checks them); `src` is where to verify the arrow.
# kind: sync (default) | async | data | stream | network | dependency | control

locals {
  platform_relations = {
    users_to_zone                  = { from = "users", to = "zone", kind = "network", label = "HTTPS", src = "shop-infra:cloudflare/dns.tf:6" }
    zone_to_edge_worker            = { from = "zone", to = "edge-worker", label = "route", src = "shop-edge:wrangler.toml:8" }
    zone_to_waf                    = { from = "zone", to = "waf", kind = "dependency", label = "filter", src = "shop-infra:cloudflare/waf.tf:11" }
    zone_to_igw                    = { from = "zone", to = "igw", kind = "network", label = "on cache miss", src = "shop-infra:cloudflare/dns.tf:6" }
    igw_to_alb                     = { from = "igw", to = "alb", kind = "network", label = "port 443", src = "shop-infra:network/alb.tf:30" }
    alb_to_web                     = { from = "alb", to = "web", label = "/", src = "shop-infra:network/alb.tf:52" }
    alb_to_orders_api              = { from = "alb", to = "orders-api", label = "/api", src = "shop-infra:network/alb.tf:61" }
    web_to_orders_api              = { from = "web", to = "orders-api", label = "REST", src = "shop-web:lib/orders.ts:9" }
    orders_api_to_orders_db        = { from = "orders-api", to = "orders-db", kind = "data", label = "SQL", src = "orders-api:internal/store/orders.go:18" }
    orders_db_to_orders_db_replica = { from = "orders-db", to = "orders-db-replica", kind = "stream", label = "replication", src = "shop-infra:data/rds.tf:48" }
    orders_api_to_event_bus        = { from = "orders-api", to = "event-bus", kind = "async", label = "order events", src = "orders-api:internal/outbox/relay.go:27" }
    orders_api_to_assets           = { from = "orders-api", to = "assets", kind = "data", label = "invoices", src = "orders-api:internal/invoice/store.go:12" }
    orders_api_to_nat              = { from = "orders-api", to = "nat", kind = "network", label = "outbound", src = "shop-infra:network/nat.tf:19" }
    nat_to_payment_gateway         = { from = "nat", to = "payment-gateway", kind = "network", label = "charge", src = "orders-api:internal/payment/client.go:33" }
    ci_to_prod_account             = { from = "ci", to = "prod-account", kind = "control", label = "deploy", src = "orders-api:.ci/pipeline.yml:64" }
  }
}

data "slidive_relation" "platform" {
  for_each = local.platform_relations
  from     = each.value.from
  to       = each.value.to
  kind     = try(each.value.kind, null)
  label    = each.value.label
  sources  = [{ kind = "code", ref = each.value.src }]
}

data "slidive_layout" "platform" {
  id          = "platform"
  title       = "Shop platform — production"
  description = "An online shop: Cloudflare takes the traffic, AWS runs the shop, partners take the money and host the pipeline."
  components = [
    data.slidive_component.platform_users.spec,
  ]
  groups = [
    data.slidive_group.platform_cloudflare.spec,
    data.slidive_group.platform_prod_account.spec,
    data.slidive_group.platform_partners.spec,
  ]
  relations = values(data.slidive_relation.platform)[*].spec
  sources = [
    { kind = "doc", ref = "https://docs.example.com/shop/architecture", note = "why it is split this way" },
    { kind = "iac", ref = "shop-infra:main.tf:1", note = "all accounts and networks" },
  ]
}

# ==================================================================== publish

data "slidive_bundle" "site" {
  root = data.slidive_layout.platform.spec
  # tilt = 32  # 3D look for every level without its own tilt (default 0 = top-down)
}

# Local "deployment". For S3 swap this for aws_s3_object with the same for_each.
resource "local_file" "site" {
  for_each = data.slidive_bundle.site.files
  filename = "${path.module}/site/${each.key}"
  content  = each.value
}

output "open" {
  value = "file://${abspath(path.module)}/site/index.html"
}
