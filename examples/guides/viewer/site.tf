data "slidive_bundle" "site" {
  root = data.slidive_layout.platform.spec
  tilt = 20 # every level without its own tilt
}
