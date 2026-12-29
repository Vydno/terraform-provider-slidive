data "slidive_component" "routes" {
  id    = "routes"
  title = "Routes"
  kind  = "service"
}

data "slidive_component" "cart" {
  id    = "cart"
  title = "Cart"
  kind  = "service"
}

data "slidive_relation" "routes_cart" {
  from = data.slidive_component.routes.id
  to   = data.slidive_component.cart.id
}

data "slidive_layout" "checkout" {
  id         = "checkout"
  title      = "Checkout internals"
  components = [data.slidive_component.routes.spec, data.slidive_component.cart.spec]
  relations  = [data.slidive_relation.routes_cart.spec]
}

data "slidive_component" "checkout" {
  id     = "checkout"
  title  = "Checkout"
  type   = "aws_ecs_service"
  detail = data.slidive_layout.checkout.spec # the slide behind this block
}
