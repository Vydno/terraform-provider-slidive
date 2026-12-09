terraform {
  required_providers {
    diagram = { source = "proto/diagram", version = "~> 0.1" }
    local   = { source = "hashicorp/local", version = "~> 2.5" }
  }
}

# Own element types + overrides of the built-in catalog (AWS, Azure, GCP,
# Cloudflare, Kubernetes). Custom entries win and may override single fields.
provider "diagram" {
  catalog = file("${path.module}/catalog.json")
}

# Stand-ins for real resource identifiers. In a real stack you would write
#   ref = aws_db_instance.orders.arn / aws_nat_gateway.main.id / azurerm_subnet.app.id ...
# and kind, cloud, service, title and meta (region, account, ...) are derived.
locals {
  ids = {
    account = "arn:aws:organizations::111122223333:account/o-a1b2c3d4e5/111122223333"
    vpc     = "arn:aws:ec2:eu-central-1:111122223333:vpc/vpc-0a1b2c3d4e5f60718"
    public  = "arn:aws:ec2:eu-central-1:111122223333:subnet/subnet-0a1b2c3d4e5f60711"
    app     = "arn:aws:ec2:eu-central-1:111122223333:subnet/subnet-0a1b2c3d4e5f60722"
    data    = "arn:aws:ec2:eu-central-1:111122223333:subnet/subnet-0a1b2c3d4e5f60733"
    igw     = "igw-0a1b2c3d4e5f60718"
    nat     = "nat-0a1b2c3d4e5f60718"
    alb     = "arn:aws:elasticloadbalancing:eu-central-1:111122223333:loadbalancer/app/shop-alb/50dc6c495c0c9188"
    web     = "arn:aws:ecs:eu-central-1:111122223333:service/shop/web"
    api     = "arn:aws:ecs:eu-central-1:111122223333:service/shop/orders-api"
    db      = "arn:aws:rds:eu-central-1:111122223333:db:orders"
    replica = "arn:aws:rds:eu-central-1:111122223333:db:orders-replica"
    bus     = "arn:aws:kafka:eu-central-1:111122223333:cluster/events/6f1c2a7e-1"
    assets  = "arn:aws:s3:::shop-prod-assets"
  }
}

data "diagram_style" "critical" {
  name = "critical"
  css  = "--accent: #fb7185;"
}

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
#  y=4                                         ┌ third parties ──────────────────┐
#                                              │ Payment gateway       CI/CD     │

# ============================================== level 2: Orders API

data "diagram_component" "http" {
  id          = "http"
  title       = "HTTP layer"
  type        = "acme_go_package" # custom catalog type
  description = "REST endpoints `/v1/orders`, auth middleware, request validation."
  meta        = { framework = "go-chi", port = "8080" }
  x           = 2
  y           = 0
}

data "diagram_component" "order_service" {
  id          = "order-service"
  title       = "OrderService"
  type        = "acme_go_package"
  description = <<-MD
    Domain logic: place, pay and cancel orders.

    - validates prices with the pricing client
    - writes order + outbox row in **one** transaction
  MD
  style       = data.diagram_style.critical.spec
  x           = 3
  y           = 0
}

data "diagram_component" "pricing" {
  id          = "pricing-client"
  title       = "PricingClient"
  type        = "acme_grpc_client"
  description = "gRPC client to the Pricing service with retries and circuit breaker."
  x           = 4
  y           = 0
}

data "diagram_component" "repo" {
  id          = "order-repo"
  title       = "OrderRepository"
  type        = "acme_go_package"
  kind        = "storage" # explicit kind beats the catalog
  description = "SQL access via `pgx`; owns migrations."
  x           = 4
  y           = 1
}

data "diagram_component" "outbox" {
  id          = "outbox-relay"
  title       = "Outbox relay"
  type        = "acme_go_package"
  kind        = "queue"
  description = "Polls the outbox table and publishes events exactly once."
  x           = 4
  y           = 2
}

# Shared with level 1 (same cells there), so they are defined once.
data "diagram_component" "db" {
  id          = "orders-db"
  title       = "Orders DB"
  ref         = local.ids.db # -> AWS · RDS · database, region/account in meta
  description = "Primary store for orders and the transactional outbox."
  meta        = { engine = "postgres", engine_version = "16.4", instance_class = "db.r6g.large" }
  x           = 5
  y           = 1
}

data "diagram_component" "bus" {
  id          = "event-bus"
  title       = "Event bus"
  ref         = local.ids.bus # label overridden by the custom catalog: "Kafka (MSK)"
  description = "Domain events consumed by fulfilment and analytics."
  meta        = { topics = "orders.placed, orders.paid" }
  x           = 5
  y           = 2
}

data "diagram_group" "pod" {
  id          = "orders-api-pod"
  title       = "orders-api"
  type        = "kubernetes_deployment_v1" # -> K8s · Deployment · cluster
  description = "Everything in this frame runs in one process (3 replicas)."
  meta        = { namespace = "orders", replicas = "3" }
  components = [
    data.diagram_component.http.spec,
    data.diagram_component.order_service.spec,
    data.diagram_component.pricing.spec,
    data.diagram_component.repo.spec,
    data.diagram_component.outbox.spec,
  ]
}

data "diagram_relation" "http_svc" {
  from  = data.diagram_component.http.id
  to    = data.diagram_component.order_service.id
  label = "calls"
}
data "diagram_relation" "svc_pricing" {
  from  = data.diagram_component.order_service.id
  to    = data.diagram_component.pricing.id
  label = "gRPC"
}
data "diagram_relation" "svc_repo" {
  from  = data.diagram_component.order_service.id
  to    = data.diagram_component.repo.id
  kind  = "dependency"
  label = "uses"
}
data "diagram_relation" "repo_db" {
  from  = data.diagram_component.repo.id
  to    = data.diagram_component.db.id
  kind  = "data"
  label = "SQL"
}
data "diagram_relation" "outbox_db" {
  from  = data.diagram_component.outbox.id
  to    = data.diagram_component.db.id
  kind  = "data"
  label = "poll"
}
data "diagram_relation" "outbox_bus" {
  from  = data.diagram_component.outbox.id
  to    = data.diagram_component.bus.id
  kind  = "async"
  label = "publish"
}

data "diagram_layout" "orders_api" {
  id          = "orders-api"
  title       = "Orders API — internals"
  description = "Go service. Hexagonal layout: transport → domain → adapters."
  tilt        = 0 # straight top-down view for this level
  groups      = [data.diagram_group.pod.spec]
  components  = [data.diagram_component.db.spec, data.diagram_component.bus.spec]
  relations = [
    data.diagram_relation.http_svc.spec,
    data.diagram_relation.svc_pricing.spec,
    data.diagram_relation.svc_repo.spec,
    data.diagram_relation.repo_db.spec,
    data.diagram_relation.outbox_db.spec,
    data.diagram_relation.outbox_bus.spec,
  ]
}

# ================================================ level 1: platform

data "diagram_component" "users" {
  id    = "users"
  title = "Customers"
  kind  = "user"
  x     = 0
  y     = 1
}

# --- Cloudflare: ids are opaque, so `type` (the terraform resource type) is used

data "diagram_component" "cf_worker" {
  id          = "edge-worker"
  title       = "Edge worker"
  type        = "cloudflare_workers_script"
  description = "A/B tests and geo redirects at the edge."
  x           = 1
  y           = 0
}

data "diagram_component" "cf_zone" {
  id          = "zone"
  title       = "shop.example.com"
  type        = "cloudflare_zone"
  description = "DNS + proxy (orange cloud) in front of the AWS load balancer."
  x           = 1
  y           = 1
}

data "diagram_component" "cf_waf" {
  id          = "waf"
  title       = "WAF rules"
  type        = "cloudflare_ruleset"
  description = "Managed rules + rate limiting on `/api/*`."
  x           = 1
  y           = 2
}

# --- AWS: `ref` only; kind/cloud/service come from the built-in catalog

data "diagram_component" "igw" {
  id          = "igw"
  title       = "Internet gateway"
  ref         = local.ids.igw
  description = "Sits on the VPC edge: the only way in from the internet."
  x           = 2
  y           = 1
}

data "diagram_component" "alb" {
  id          = "alb"
  title       = "Load balancer"
  ref         = local.ids.alb
  description = "TLS termination, routes `/` to Web and `/api` to Orders API."
  x           = 3
  y           = 0
}

data "diagram_component" "nat" {
  id          = "nat"
  title       = "NAT gateway"
  ref         = local.ids.nat
  description = "Outbound internet access for private subnets."
  x           = 3
  y           = 2
}

data "diagram_component" "web" {
  id          = "web"
  title       = "Web storefront"
  ref         = local.ids.web
  description = "Next.js app."
  x           = 4
  y           = 0
}

data "diagram_component" "api" {
  id          = "orders-api"
  title       = "Orders API"
  ref         = local.ids.api
  description = "Places and tracks orders. Click to zoom into its internals."
  meta        = { owner = "team-orders", runtime = "Go 1.23" }
  detail      = data.diagram_layout.orders_api.spec # <- drill-down to level 2
  x           = 4
  y           = 1
}

data "diagram_component" "replica" {
  id          = "orders-db-replica"
  ref         = local.ids.replica # no title: "orders-replica" is taken from the ARN
  description = "Async replica for reporting queries."
  x           = 5
  y           = 0
}

data "diagram_component" "assets" {
  id          = "assets"
  ref         = local.ids.assets # title "shop-prod-assets" from the ARN
  description = "Invoices and product images. Regional service, outside the VPC."
  x           = 4
  y           = 3
}

data "diagram_component" "payments" {
  id          = "payments"
  title       = "Payment gateway"
  kind        = "external"
  description = "Third-party card processing."
  x           = 3
  y           = 4
}

data "diagram_component" "ci" {
  id          = "ci"
  title       = "CI/CD pipeline"
  kind        = "external"
  description = "Builds images and deploys to the production account."
  x           = 5
  y           = 4
}

# ------------------------------------------------------------- groups
# Nesting: account > network > subnets. The IGW is a boundary member of the
# VPC, so the frame runs through it.

data "diagram_group" "cloudflare" {
  id    = "cloudflare"
  title = "shop"
  type  = "cloudflare_account" # -> account
  components = [
    data.diagram_component.cf_worker.spec,
    data.diagram_component.cf_zone.spec,
    data.diagram_component.cf_waf.spec,
  ]
}

data "diagram_group" "public" {
  id         = "public-subnets"
  title      = "Public subnets"
  ref        = local.ids.public # -> subnet
  exposure   = "public"
  components = [data.diagram_component.alb.spec, data.diagram_component.nat.spec]
}

data "diagram_group" "app" {
  id         = "app-subnets"
  title      = "App subnets"
  ref        = local.ids.app
  exposure   = "private"
  components = [data.diagram_component.web.spec, data.diagram_component.api.spec]
}

data "diagram_group" "data" {
  id       = "data-subnets"
  title    = "Data subnets"
  ref      = local.ids.data
  exposure = "private"
  components = [
    data.diagram_component.replica.spec,
    data.diagram_component.db.spec,
    data.diagram_component.bus.spec,
  ]
}

data "diagram_group" "vpc" {
  id       = "vpc"
  title    = "10.20.0.0/16"
  ref      = local.ids.vpc # -> network, label "VPC"
  meta     = { cidr = "10.20.0.0/16" }
  groups   = [data.diagram_group.public.spec, data.diagram_group.app.spec, data.diagram_group.data.spec]
  boundary = [data.diagram_component.igw.spec]
}

data "diagram_group" "account" {
  id          = "prod-account"
  title       = "shop-prod"
  ref         = local.ids.account # -> account
  description = "Production cloud account."
  groups      = [data.diagram_group.vpc.spec]
  components  = [data.diagram_component.assets.spec]
}

data "diagram_group" "third_parties" {
  id         = "third-parties"
  title      = "Third parties"
  kind       = "external"
  components = [data.diagram_component.payments.spec, data.diagram_component.ci.spec]
}

# ---------------------------------------------------------- relations
# kind: sync | async | data | stream | network | dependency | control

data "diagram_relation" "users_zone" {
  from  = data.diagram_component.users.id
  to    = data.diagram_component.cf_zone.id
  kind  = "network"
  label = "HTTPS"
}
data "diagram_relation" "zone_worker" {
  from  = data.diagram_component.cf_zone.id
  to    = data.diagram_component.cf_worker.id
  label = "routes"
}
data "diagram_relation" "zone_waf" {
  from = data.diagram_component.cf_zone.id
  to   = data.diagram_component.cf_waf.id
  kind = "dependency"
}
data "diagram_relation" "zone_igw" {
  from  = data.diagram_component.cf_zone.id
  to    = data.diagram_component.igw.id
  kind  = "network"
  label = "proxied"
}
data "diagram_relation" "igw_alb" {
  from = data.diagram_component.igw.id
  to   = data.diagram_component.alb.id
  kind = "network"
}
data "diagram_relation" "alb_web" {
  from = data.diagram_component.alb.id
  to   = data.diagram_component.web.id
}
data "diagram_relation" "web_api" {
  from  = data.diagram_component.web.id
  to    = data.diagram_component.api.id
  label = "REST"
}
data "diagram_relation" "api_db" {
  from  = data.diagram_component.api.id
  to    = data.diagram_component.db.id
  kind  = "data"
  label = "SQL"
}
data "diagram_relation" "db_replica" {
  from  = data.diagram_component.db.id
  to    = data.diagram_component.replica.id
  kind  = "stream"
  label = "replication"
}
data "diagram_relation" "api_bus" {
  from  = data.diagram_component.api.id
  to    = data.diagram_component.bus.id
  kind  = "async"
  label = "OrderPlaced"
}
data "diagram_relation" "api_assets" {
  from          = data.diagram_component.api.id
  to            = data.diagram_component.assets.id
  kind          = "data"
  label         = "invoices"
  bidirectional = true
}
data "diagram_relation" "api_nat" {
  from  = data.diagram_component.api.id
  to    = data.diagram_component.nat.id
  kind  = "network"
  label = "egress"
}
data "diagram_relation" "nat_payments" {
  from  = data.diagram_component.nat.id
  to    = data.diagram_component.payments.id
  kind  = "network"
  label = "charge"
}
data "diagram_relation" "ci_account" {
  from  = data.diagram_component.ci.id
  to    = data.diagram_group.account.id # relations can point at a whole group
  kind  = "control"
  label = "deploy"
}

data "diagram_layout" "platform" {
  id          = "platform"
  title       = "Shop platform — production"
  description = "Network view: Cloudflare edge, then what lives in which account, network and subnet."
  components  = [data.diagram_component.users.spec]
  groups = [
    data.diagram_group.cloudflare.spec,
    data.diagram_group.account.spec,
    data.diagram_group.third_parties.spec,
  ]
  relations = [
    data.diagram_relation.users_zone.spec,
    data.diagram_relation.zone_worker.spec,
    data.diagram_relation.zone_waf.spec,
    data.diagram_relation.zone_igw.spec,
    data.diagram_relation.igw_alb.spec,
    data.diagram_relation.alb_web.spec,
    data.diagram_relation.web_api.spec,
    data.diagram_relation.api_db.spec,
    data.diagram_relation.db_replica.spec,
    data.diagram_relation.api_bus.spec,
    data.diagram_relation.api_assets.spec,
    data.diagram_relation.api_nat.spec,
    data.diagram_relation.nat_payments.spec,
    data.diagram_relation.ci_account.spec,
  ]
}

# ============================================================ publish

data "diagram_bundle" "site" {
  root = data.diagram_layout.platform.spec
  # tilt = 0   # default for every level without its own tilt (default 32)
}

# Local "deployment". For S3 swap this for aws_s3_object with the same for_each.
resource "local_file" "site" {
  for_each = data.diagram_bundle.site.files
  filename = "${path.module}/site/${each.key}"
  content  = each.value
}

output "open" {
  value = "file://${abspath(path.module)}/site/index.html"
}
