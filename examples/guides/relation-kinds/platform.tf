# Not part of the docs: the blocks that the arrows of the guide connect.
data "slidive_component" "web" {
  id   = "web"
  type = "aws_ecs_service"
  x    = 0
  y    = 0
}

data "slidive_component" "api" {
  id   = "api"
  type = "aws_ecs_service"
  x    = 1
  y    = 1
}

data "slidive_component" "bus" {
  id   = "bus"
  type = "aws_msk_cluster"
  x    = 0
  y    = 2
}

data "slidive_component" "db" {
  id   = "db"
  type = "aws_db_instance"
  x    = 2
  y    = 0
}

data "slidive_component" "replica" {
  id   = "replica"
  type = "aws_db_instance"
  x    = 3
  y    = 0
}

data "slidive_layout" "platform" {
  id    = "platform"
  title = "Relation kinds"
  components = [
    data.slidive_component.web.spec,
    data.slidive_component.api.spec,
    data.slidive_component.bus.spec,
    data.slidive_component.db.spec,
    data.slidive_component.replica.spec,
  ]
  relations = [
    data.slidive_relation.web_api.spec,
    data.slidive_relation.api_db.spec,
    data.slidive_relation.api_bus.spec,
    data.slidive_relation.db_replica.spec,
    data.slidive_relation.web_db.spec,
  ]
}
