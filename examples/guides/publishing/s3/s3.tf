locals {
  content_types = {
    html = "text/html; charset=utf-8"
    js   = "text/javascript; charset=utf-8"
    css  = "text/css; charset=utf-8"
    json = "application/json"
  }
}

resource "aws_s3_object" "site" {
  for_each     = toset(["index.html", "viewer.js", "viewer.css", "spec.js", "spec.json"])
  bucket       = aws_s3_bucket.diagram.id
  key          = each.key
  content      = data.slidive_bundle.site.files[each.key]
  content_type = local.content_types[regex("[^.]+$", each.key)]
}
