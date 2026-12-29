# Not part of the docs: puts the blocks of the guide on one slide.
data "slidive_layout" "platform" {
  id     = "platform"
  title  = "Types and the catalog"
  groups = [data.slidive_group.app.spec]
  components = [
    data.slidive_component.db.spec,
    data.slidive_component.zone.spec,
    data.slidive_component.bus.spec,
    data.slidive_component.monitor.spec,
  ]
}
