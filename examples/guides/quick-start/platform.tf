data "slidive_component" "web" {
  id          = "web"
  title       = "Web storefront"
  type        = "aws_ecs_service"
  description = "Serves the shop's pages."
}

data "slidive_component" "db" {
  id  = "orders-db"
  ref = "arn:aws:rds:eu-central-1:111122223333:db:orders" # e.g. aws_db_instance.orders.arn
}

data "slidive_relation" "web_db" {
  from  = data.slidive_component.web.id
  to    = data.slidive_component.db.id
  label = "SQL"
  kind  = "data"
}

data "slidive_layout" "platform" {
  id          = "platform"
  title       = "Shop platform"
  description = "Production, eu-central-1."
  components = [
    data.slidive_component.web.spec,
    data.slidive_component.checkout.spec,
    data.slidive_component.db.spec,
  ]
  relations = [data.slidive_relation.web_db.spec]
}
