---
page_title: "Quick start"
subcategory: ""
description: |-
  Describe two slides in Terraform, apply, and open the zoomable diagram in a browser.
---

# Quick start

This guide builds a small diagram with two levels: a platform slide, and a second
slide that opens when you click one of its blocks. The result is a static site on
your disk. Nothing is created in a cloud, and no credentials are needed.

You need Terraform 1.5 or newer.

## 1. Require the providers

`slidive` builds the site; `local` writes it to disk.

```terraform
terraform {
  required_providers {
    slidive = {
      source  = "vydno/slidive"
      version = "~> 0.1"
    }
    local = {
      source  = "hashicorp/local"
      version = "~> 2.5"
    }
  }
}
```

## 2. Describe the top-level slide

```terraform
data "slidive_component" "web" {
  id          = "web"
  title       = "Web storefront"
  type        = "aws_ecs_service"
  description = "Serves the shop's pages."
}

data "slidive_component" "db" {
  id  = "orders-db"
  ref = "arn:aws:rds:eu-central-1:111122223333:db:orders" # e.g. aws_db_instance.orders.arn
}

data "slidive_relation" "web_db" {
  from  = data.slidive_component.web.id
  to    = data.slidive_component.db.id
  label = "SQL"
  kind  = "data"
}

data "slidive_layout" "platform" {
  id          = "platform"
  title       = "Shop platform"
  description = "Production, eu-central-1."
  components = [
    data.slidive_component.web.spec,
    data.slidive_component.checkout.spec,
    data.slidive_component.db.spec,
  ]
  relations = [data.slidive_relation.web_db.spec]
}
```

The `checkout` block in the list is described in the next step.

A block needs only an `id`. The rest can be set or derived: from `type` (a Terraform
resource type) or `ref` (an ARN or id of a real resource) the provider works out the
colour and icon of the card, its service label and its cloud. See
[Cloud-neutral types and the catalog](types-and-catalog.md).

## 3. Describe the slide behind a block

`detail` takes the `spec` of another layout. That layout becomes the next level:
clicking the block flies the camera into it.

```terraform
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
```

A layout used as a `detail` can have blocks with a `detail` of their own. The
nesting limit is 32 levels below the top one.

## 4. Build the site and write it to disk

```terraform
data "slidive_bundle" "site" {
  root = data.slidive_layout.platform.spec
}

resource "local_file" "site" {
  for_each = data.slidive_bundle.site.files
  filename = "${path.module}/site/${each.key}"
  content  = each.value
}
```

When a `ref` or `meta` comes from a resource that Terraform has yet to create, this
`for_each` fails; [Publishing the site](publishing.md#why-the-file-names-are-listed) has the
variant that works.

## 5. Apply and open it

```shell
terraform init
terraform apply
open site/index.html      # macOS; on Linux: xdg-open site/index.html
```

Click **Checkout** to go one level down and press `Esc` to come back.
[The viewer](viewer.md) lists everything else the page can do.

## The data sources

| Data source | What it is |
|---|---|
| [`slidive_component`](../data-sources/component.md) | a block on a slide |
| [`slidive_group`](../data-sources/group.md) | a frame that owns blocks and can be nested |
| [`slidive_relation`](../data-sources/relation.md) | an arrow between two blocks or groups of one slide |
| [`slidive_layout`](../data-sources/layout.md) | a slide: one level of the diagram |
| [`slidive_style`](../data-sources/style.md) | CSS for a card, a group frame, a slide or an arrow |
| [`slidive_bundle`](../data-sources/bundle.md) | the site, as a map of file path to content |

All of them except `slidive_bundle` return a `spec`, and that is what you pass on:
`components = [data.slidive_component.web.spec]`. The spec knows what it describes,
so a mix-up is an error:

```text
expected the .spec of a slidive_component, got the .spec of a slidive_relation
```

`from` and `to` of a relation are the exception: they take an `id`, not a `spec`.

## Rules for ids

- An `id` starts with a lowercase letter or a digit, contains only lowercase letters,
  digits, `-` and `_`, and is at most 64 characters long.
- Within one slide, ids are unique across blocks and groups.
- Both ends of a relation are on the slide that lists the relation. Otherwise the
  error names the ids that exist:

  ```text
  relation a -> zz: "zz" is not a component or group of layout "l" (has: a)
  ```

## Where blocks stand

Without `x` and `y`, as above, blocks are placed on a grid automatically, in the
order in which the layout lists them. To choose a cell, set `x` (column) and `y` (row).
You can do that for some blocks only: they keep their cells, a block with just one of the
two takes the first free cell of that column or row, and the rest fill the free cells row by
row. On a slide with groups every block needs both. See [Groups](groups.md#placing-blocks).

## Next steps

- [Cloud-neutral types and the catalog](types-and-catalog.md)
- [Relation kinds](relation-kinds.md)
- [Groups](groups.md)
- [Links between slides](links-between-slides.md)
- [Sources](sources.md)
- [The viewer](viewer.md)
- [Publishing the site](publishing.md)
