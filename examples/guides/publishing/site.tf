data "slidive_bundle" "site" {
  root  = data.slidive_layout.platform.spec
  title = "Shop platform"
}

resource "local_file" "site" {
  for_each = toset(["index.html", "viewer.js", "viewer.css", "spec.js", "spec.json"])
  filename = "${path.module}/site/${each.key}"
  content  = data.slidive_bundle.site.files[each.key]
}
