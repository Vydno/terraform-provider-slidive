data "slidive_style" "deprecated" {
  name = "deprecated"
  css  = "stroke: #f43f5e; stroke-dasharray: 2 6;"
}

data "slidive_relation" "web_db" {
  from  = data.slidive_component.web.id
  to    = data.slidive_component.db.id
  label = "to be removed"
  kind  = "data"
  style = data.slidive_style.deprecated.spec
}
