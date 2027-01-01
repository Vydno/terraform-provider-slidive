# kind is "sync" when omitted.
data "slidive_relation" "web_api" {
  from  = data.slidive_component.web.id
  to    = data.slidive_component.api.id
  label = "REST"
}

data "slidive_relation" "api_db" {
  from  = data.slidive_component.api.id
  to    = data.slidive_component.db.id
  label = "SQL"
  kind  = "data"
}

data "slidive_relation" "api_bus" {
  from  = data.slidive_component.api.id
  to    = data.slidive_component.bus.id
  label = "order events"
  kind  = "async"
}

data "slidive_relation" "db_replica" {
  from          = data.slidive_component.db.id
  to            = data.slidive_component.replica.id
  kind          = "stream"
  bidirectional = true
}
