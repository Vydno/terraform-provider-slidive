data "slidive_component" "worker" {
  id    = "worker"
  title = "Order worker"
  type  = "acme_go_package" # service = "Go package", kind = "service"
  x     = 0
  y     = 1
}

data "slidive_component" "bus" {
  id  = "events"
  ref = "arn:aws:kafka:eu-central-1:111122223333:cluster/events/6f1c2a7e-1" # service = "Kafka (MSK)"
  x   = 1
  y   = 1
}

data "slidive_component" "monitor" {
  id    = "monitor"
  title = "Error rate"
  type  = "datadog_monitor" # cloud = "datadog"
  kind  = "external"        # the catalog entry gives no kind
  x     = 2
  y     = 1
}
