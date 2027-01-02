# ================================================ level 2: Cloudflare
# Blocks with a `link` stand for something drawn on another slide.

data "slidive_component" "edge_users" {
  id          = "users"
  title       = "Customers"
  kind        = "user"
  description = <<-MD
    Real people, mostly on slow mobile networks.

    A page from the edge arrives in about 40 ms instead of 300 ms from AWS.
  MD
  link        = { layout = "platform", component = "users" }
  x           = 0
  y           = 0
  sources     = [{ kind = "doc", ref = "https://docs.example.com/shop/audience", note = "traffic by hour and device" }]
}

data "slidive_component" "edge_bots" {
  id          = "bots"
  title       = "Bots and scrapers"
  service     = "Unwanted traffic"
  kind        = "external"
  description = <<-MD
    Half of all requests: price scrapers and card testers.

    Search engines are bots too, and we want them, so known good bots are let through.
  MD
  x           = 0
  y           = 1
  sources     = [{ kind = "doc", ref = "https://docs.example.com/shop/edge/bots", note = "which bots are allowed" }]
}

data "slidive_component" "edge_zone" {
  id          = "zone"
  title       = "shop.example.com"
  type        = "cloudflare_zone"
  description = <<-MD
    Receives every request and applies the steps in order.

    If Cloudflare itself fails, the shop is down. We accept that risk.
  MD
  x           = 1
  y           = 0
  sources = [
    { kind = "live", ref = "dig +short shop.example.com", note = "the record resolves" },
    { kind = "iac", ref = "shop-infra:cloudflare/dns.tf:6", note = "proxied record" },
  ]
}

data "slidive_component" "edge_waf" {
  id          = "waf"
  title       = "Firewall rules"
  type        = "cloudflare_ruleset"
  description = <<-MD
    Block known attacks such as SQL injection.

    New rules only log for a week before they start to block.
  MD
  meta        = { mode = "block", ruleset = "managed + 6 own rules" }
  x           = 1
  y           = 1
  sources     = [{ kind = "iac", ref = "shop-infra:cloudflare/waf.tf:11", note = "rule expressions" }]
}

data "slidive_component" "edge_rate_limit" {
  id          = "rate-limit"
  title       = "Checkout rate limit"
  type        = "cloudflare_ruleset"
  description = <<-MD
    Ten payment tries a minute, then a visitor must wait.

    Without it, thieves use our checkout to find out which stolen cards still work.
  MD
  meta        = { path = "/api/orders", limit = "10 per minute" }
  x           = 1
  y           = 2
  sources     = [{ kind = "iac", ref = "shop-infra:cloudflare/rate-limit.tf:3", note = "limits per path" }]
}

data "slidive_component" "edge_edge_worker" {
  id          = "edge-worker"
  title       = "Edge worker"
  type        = "cloudflare_workers_script"
  description = <<-MD
    Adds country, currency and test variant to the request.

    When it throws an error, the request goes on without them and gets the default page.
  MD
  x           = 2
  y           = 0
  sources = [
    { kind = "code", ref = "shop-edge:src/worker.ts:14", note = "routes" },
    { kind = "live", ref = "wrangler tail shop-edge", note = "live requests" },
  ]
}

data "slidive_component" "edge_experiments" {
  id          = "experiments"
  title       = "Experiments"
  type        = "cloudflare_workers_kv_namespace"
  description = <<-MD
    Which share of visitors sees which version of a page.

    A change is live in a minute, so a bad test can be stopped without a release.
  MD
  x           = 2
  y           = 1
  sources     = [{ kind = "live", ref = "wrangler kv key list --binding EXPERIMENTS", note = "running tests" }]
}

data "slidive_component" "edge_page_cache" {
  id          = "page-cache"
  title       = "Page cache"
  kind        = "cdn" # the same resource type as the firewall, so name it here
  service     = "Cache rules"
  type        = "cloudflare_ruleset"
  description = <<-MD
    Keeps product pages for 60 s, so a sale does not hit AWS.

    Basket and checkout pages are never stored. When AWS is down, old pages are still served.
  MD
  meta        = { hit_rate = "82 %" }
  x           = 3
  y           = 0
  sources     = [{ kind = "iac", ref = "shop-infra:cloudflare/cache.tf:7", note = "what is cached and for how long" }]
}

data "slidive_component" "edge_image_resizer" {
  id          = "image-resizer"
  title       = "Image resizer"
  type        = "cloudflare_workers_script"
  description = <<-MD
    Makes a photo as small as the screen that asks for it.

    Photos are 70 % of the page weight, so this is what makes the shop fast on a phone.
  MD
  x           = 3
  y           = 1
  sources     = [{ kind = "code", ref = "shop-edge:src/images.ts:22", note = "sizes and formats" }]
}

data "slidive_component" "edge_resized_images" {
  id          = "resized-images"
  title       = "Resized images"
  type        = "cloudflare_r2_bucket"
  description = <<-MD
    Ready-made sizes, so each photo is resized only once.

    Safe to empty at any time: the resizer fills it again.
  MD
  meta        = { retention = "90 days" }
  x           = 3
  y           = 2
  sources     = [{ kind = "iac", ref = "shop-infra:cloudflare/r2.tf:2", note = "lifecycle rules" }]
}

data "slidive_component" "edge_alb" {
  id          = "alb"
  title       = "Load balancer"
  type        = "aws_lb"
  description = <<-MD
    The door to AWS. Opens only for Cloudflare.

    It asks for a client certificate that only our Cloudflare zone has.
  MD
  link        = { layout = "platform", component = "alb" }
  x           = 4
  y           = 0
  sources     = [{ kind = "iac", ref = "shop-infra:network/alb.tf:9", note = "listener rules" }]
}

data "slidive_component" "edge_assets" {
  id          = "assets"
  title       = "shop-prod-assets"
  type        = "aws_s3_bucket"
  description = <<-MD
    The original photos, as the product team uploaded them.

    The resizer reads them with a key that cannot write.
  MD
  link        = { layout = "platform", component = "assets" }
  x           = 4
  y           = 1
  sources     = [{ kind = "iac", ref = "shop-infra:data/s3.tf:2", note = "access rules" }]
}

data "slidive_group" "edge_account" {
  id          = "account"
  title       = "shop"
  type        = "cloudflare_account"
  description = <<-MD
    One account for the public side of the shop.

    It can be changed only through Terraform; the dashboard is for reading.
  MD
  components = [
    data.slidive_component.edge_zone.spec,
    data.slidive_component.edge_waf.spec,
    data.slidive_component.edge_rate_limit.spec,
    data.slidive_component.edge_edge_worker.spec,
    data.slidive_component.edge_experiments.spec,
    data.slidive_component.edge_page_cache.spec,
    data.slidive_component.edge_image_resizer.spec,
    data.slidive_component.edge_resized_images.spec,
  ]
  sources = [{ kind = "iac", ref = "shop-infra:cloudflare/account.tf:1", note = "zones and members" }]
}

locals {
  edge_relations = {
    users_to_zone                   = { from = "users", to = "zone", kind = "network", label = "HTTPS", src = "shop-infra:cloudflare/dns.tf:6" }
    bots_to_zone                    = { from = "bots", to = "zone", kind = "network", label = "HTTPS", src = "shop-infra:cloudflare/dns.tf:6" }
    zone_to_waf                     = { from = "zone", to = "waf", kind = "dependency", label = "filter", src = "shop-infra:cloudflare/waf.tf:11" }
    waf_to_rate_limit               = { from = "waf", to = "rate-limit", kind = "dependency", label = "then count", src = "shop-infra:cloudflare/rate-limit.tf:3" }
    zone_to_edge_worker             = { from = "zone", to = "edge-worker", label = "route", src = "shop-edge:wrangler.toml:8" }
    edge_worker_to_experiments      = { from = "edge-worker", to = "experiments", kind = "data", label = "read split", src = "shop-edge:src/variant.ts:11" }
    edge_worker_to_page_cache       = { from = "edge-worker", to = "page-cache", label = "fetch page", src = "shop-edge:src/worker.ts:41" }
    edge_worker_to_image_resizer    = { from = "edge-worker", to = "image-resizer", label = "photos", src = "shop-edge:src/worker.ts:29" }
    page_cache_to_alb               = { from = "page-cache", to = "alb", kind = "network", label = "on miss", src = "shop-infra:cloudflare/cache.tf:7" }
    image_resizer_to_resized_images = { from = "image-resizer", to = "resized-images", kind = "data", label = "store", src = "shop-edge:src/images.ts:47" }
    image_resizer_to_assets         = { from = "image-resizer", to = "assets", kind = "data", label = "original", src = "shop-edge:src/images.ts:35" }
  }
}

data "slidive_relation" "edge" {
  for_each = local.edge_relations
  from     = each.value.from
  to       = each.value.to
  kind     = try(each.value.kind, null)
  label    = each.value.label
  sources  = [{ kind = "code", ref = each.value.src }]
}

data "slidive_layout" "edge" {
  id          = "edge"
  title       = "The edge: before a request reaches AWS"
  description = "Most requests are answered here. What is left is checked, tagged and sent to the load balancer."
  components = [
    data.slidive_component.edge_users.spec,
    data.slidive_component.edge_bots.spec,
    data.slidive_component.edge_alb.spec,
    data.slidive_component.edge_assets.spec,
  ]
  groups = [
    data.slidive_group.edge_account.spec,
  ]
  relations = values(data.slidive_relation.edge)[*].spec
  sources = [
    { kind = "iac", ref = "shop-infra:cloudflare/main.tf:1", note = "all edge resources" },
    { kind = "doc", ref = "https://docs.example.com/shop/edge", note = "cache and rule policy" },
  ]
}
