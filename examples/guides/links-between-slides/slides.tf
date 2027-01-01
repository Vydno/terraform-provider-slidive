data "slidive_component" "event_bus" {
  id    = "event-bus"
  title = "Event bus"
  type  = "aws_msk_cluster"
}

data "slidive_layout" "orders_api" {
  id    = "orders-api"
  title = "Orders API internals"
  components = [
    data.slidive_component.event_bus.spec,
    data.slidive_component.analytics_link.spec,
  ]
}

data "slidive_layout" "analytics" {
  id         = "analytics"
  title      = "Analytics internals"
  components = [data.slidive_component.event_bus_link.spec]
}
