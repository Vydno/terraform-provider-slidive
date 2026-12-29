data "slidive_layout" "platform" {
  id         = "platform"
  title      = "Shop platform"
  components = [data.slidive_component.orders_api.spec]
  tilt       = 32 # this level only
}
