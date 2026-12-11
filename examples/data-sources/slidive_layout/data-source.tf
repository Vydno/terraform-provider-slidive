# Top-level slide.
data "slidive_layout" "platform" {
  id          = "platform"
  title       = "Orders platform"
  description = "Production, eu-central-1."
  groups      = [data.slidive_group.vpc.spec]
  relations   = [data.slidive_relation.api_db.spec]
}

# The slide behind data.slidive_component.orders_api (its detail).
data "slidive_layout" "orders_api" {
  id         = "orders-api"
  title      = "Orders API internals"
  components = [data.slidive_component.db_link.spec]
  tilt       = 30 # this level only; 0 = top-down
}
