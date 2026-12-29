# On the "analytics" slide: stands for the block "event-bus" that is drawn on
# the slide of the layout "orders-api".
data "slidive_component" "event_bus_link" {
  id    = "events"
  title = "Event bus"
  type  = "aws_msk_cluster"
  link  = { layout = "orders-api", component = "event-bus" }
}

# On the "orders-api" slide: opens the "analytics" slide, no particular block.
data "slidive_component" "analytics_link" {
  id    = "consumers"
  title = "Analytics"
  kind  = "external"
  link  = { layout = "analytics" }
}
