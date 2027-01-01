# Not part of the docs: a level without its own tilt, and the files on disk.
data "slidive_component" "routes" {
  id   = "routes"
  kind = "service"
}

data "slidive_layout" "orders_api" {
  id         = "orders-api"
  title      = "Orders API internals"
  components = [data.slidive_component.routes.spec]
}

data "slidive_component" "orders_api" {
  id     = "orders-api"
  title  = "Orders API"
  type   = "aws_ecs_service"
  detail = data.slidive_layout.orders_api.spec
}

resource "local_file" "site" {
  for_each = data.slidive_bundle.site.files
  filename = "${path.module}/site/${each.key}"
  content  = each.value
}
