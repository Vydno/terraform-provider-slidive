data "slidive_relation" "api_db" {
  from    = data.slidive_component.orders_api.id
  to      = data.slidive_component.db.id
  kind    = "data"
  sources = [{ kind = "code", ref = "orders-api:src/db.py:12", note = "connection settings" }]
}

data "slidive_layout" "platform" {
  id         = "platform"
  title      = "Shop platform"
  components = [data.slidive_component.orders_api.spec, data.slidive_component.db.spec]
  relations  = [data.slidive_relation.api_db.spec]
  sources    = [{ kind = "doc", ref = "https://wiki.example.com/shop/architecture" }]
}
