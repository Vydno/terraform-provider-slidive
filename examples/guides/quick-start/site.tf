data "slidive_bundle" "site" {
  root = data.slidive_layout.platform.spec
}

resource "local_file" "site" {
  for_each = data.slidive_bundle.site.files
  filename = "${path.module}/site/${each.key}"
  content  = each.value
}
