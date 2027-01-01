# Not part of the docs: the top-level slide that opens the two slides of the guide.
data "slidive_component" "orders_api" {
  id     = "orders-api"
  title  = "Orders API"
  type   = "aws_ecs_service"
  detail = data.slidive_layout.orders_api.spec
}

data "slidive_component" "analytics" {
  id     = "analytics"
  title  = "Analytics"
  type   = "aws_ecs_service"
  detail = data.slidive_layout.analytics.spec
}

data "slidive_layout" "platform" {
  id    = "platform"
  title = "Shop platform"
  components = [
    data.slidive_component.orders_api.spec,
    data.slidive_component.analytics.spec,
  ]
}
