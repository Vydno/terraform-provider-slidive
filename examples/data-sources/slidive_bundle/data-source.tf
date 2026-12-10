# Builds the static site (viewer + diagram) from the top-level slide.
data "slidive_bundle" "site" {
  root  = data.slidive_layout.platform.spec
  title = "Orders platform"
}

resource "local_file" "site" {
  for_each = data.slidive_bundle.site.files
  filename = "${path.module}/site/${each.key}"
  content  = each.value
}
