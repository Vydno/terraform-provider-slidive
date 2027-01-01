---
page_title: "Publishing the site"
subcategory: ""
description: |-
  Write the generated site to disk or to a bucket, and what to check before others can open it.
---

# Publishing the site

[`slidive_bundle`](../data-sources/bundle.md) writes nothing itself. It returns the site as
`files`, a map of file path to content, and you decide where the files go. The provider has
only data sources, because a diagram creates nothing in the world: a change to the diagram
shows up in the plan as a change to the content of the files.

## The files

| File | Content |
|---|---|
| `index.html`, `viewer.js`, `viewer.css` | [the viewer](viewer.md), embedded in the provider |
| `spec.js` | your diagram, in the form the viewer loads |
| `spec.json` | the same data for other tools |

The viewer has the version of the provider: the same provider version and the same
configuration give the same files, and a provider upgrade can change them. The page needs no
server-side code and also opens from disk.

## On disk

```terraform
data "slidive_bundle" "site" {
  root  = data.slidive_layout.platform.spec
  title = "Shop platform"
}

resource "local_file" "site" {
  for_each = toset(["index.html", "viewer.js", "viewer.css", "spec.js", "spec.json"])
  filename = "${path.module}/site/${each.key}"
  content  = data.slidive_bundle.site.files[each.key]
}
```

`title` is the page title; without it, the title of the top-level slide is used.

## In an S3 bucket

The same `for_each` works with `aws_s3_object`. Set the content type by extension, so that
browsers display the page:

```terraform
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
```

`aws_s3_bucket.diagram` stands for your bucket. Any other resource that takes a name and a
content works the same way.

## Why the file names are listed

`for_each = data.slidive_bundle.site.files` is shorter, and it works as long as the whole
diagram is known during `plan`. It is not known when a `ref` or `meta` refers to a resource
that has yet to be created, for example on the first apply of a new stack, or when a block
has `depends_on` with a resource that is about to change. Terraform then stops with:

```text
Error: Invalid for_each argument

The "for_each" map includes keys derived from resource attributes that cannot
be determined until apply, and so Terraform cannot determine the full set of
keys that will identify the instances of this resource.
```

Listing the names avoids the error. The set is fixed for a given provider version, so
compare it with the table above when you upgrade the provider. While parts of the diagram
are unknown, the provider's own checks also run during `apply` rather than `plan`.

## Before you share it

`title`, `description`, `meta` and `sources` are in the site as plain text, and so is
everything derived from `ref`: ARNs, account ids, resource names. Attributes of real
resources in `meta` (`aws_db_instance.orders.engine_version`) keep a diagram up to date, but:

- do not put secrets in any of these fields;
- do not publish a diagram of private infrastructure openly. Put it behind the same access
  control as your internal documentation.
