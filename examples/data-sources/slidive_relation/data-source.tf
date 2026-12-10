# An arrow between two components or groups of the same slide.
data "slidive_relation" "api_db" {
  from  = data.slidive_component.orders_api.id
  to    = data.slidive_component.orders_db.id
  label = "SQL"
  kind  = "data"
  style = data.slidive_style.dashed.spec
}
