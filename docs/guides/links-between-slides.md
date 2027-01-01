---
page_title: "Links between slides"
subcategory: ""
description: |-
  Make a block that stands for something on another slide jump to it.
---

# Links between slides

The same thing often appears on several slides: the event bus is a part of one service
and a data source for another. Draw it in full in one place, and elsewhere use a block
with a `link`. Clicking that block jumps to the place where the real one is.

A `link` differs from a `detail`: `detail` opens a level that belongs to this block,
`link` leads to a slide that already exists elsewhere in the diagram.

## Example

Two blocks that stand for something else:

```terraform
# On the "analytics" slide: stands for the block "event-bus" that is drawn on
# the slide of the layout "orders-api".
data "slidive_component" "event_bus_link" {
  id    = "events"
  title = "Event bus"
  type  = "aws_msk_cluster"
  link  = { layout = "orders-api", component = "event-bus" }
}

# On the "orders-api" slide: opens the "analytics" slide, no particular block.
data "slidive_component" "analytics_link" {
  id    = "consumers"
  title = "Analytics"
  kind  = "external"
  link  = { layout = "analytics" }
}
```

The slides they stand on. Each is the `detail` of a block on the top-level slide:

```terraform
data "slidive_component" "event_bus" {
  id    = "event-bus"
  title = "Event bus"
  type  = "aws_msk_cluster"
}

data "slidive_layout" "orders_api" {
  id    = "orders-api"
  title = "Orders API internals"
  components = [
    data.slidive_component.event_bus.spec,
    data.slidive_component.analytics_link.spec,
  ]
}

data "slidive_layout" "analytics" {
  id         = "analytics"
  title      = "Analytics internals"
  components = [data.slidive_component.event_bus_link.spec]
}
```

## What a click does

| `link` | Click on the card | Tab on the card |
|---|---|---|
| `layout` only | opens the slide | none |
| `layout` and `component`, and the target block has a `detail` | opens the target's own slide | opens the slide where the target stands and highlights it |
| `layout` and `component`, and the target has no `detail` | opens the slide where the target stands and highlights it | the same |

The tab is on the top edge of the card and names the slide where the target stands: it
shows the title of the block that opens that slide. In the example, the tab of
`events` says "Orders API".

After a jump to a block, the block pulses, the rest of the slide dims for a moment, and
the keyboard focus moves to the block. See [The viewer](viewer.md) for the keys.

## Rules

- `layout` is the layout's `id` as a string, not a reference to the data source. Slides
  that link to each other, as above, would otherwise make a dependency cycle in Terraform.
- `component` is the `id` of a block on that slide. It cannot be a group.
- A block has either a `link` or a `detail`, because a click must lead to one place:

  ```text
  component "dl" has both detail and link; a click can only open one of them
  ```

- Links work inside one diagram. There are no links to the diagram of another Terraform
  state or project.

[`slidive_bundle`](../data-sources/bundle.md) sees the whole diagram, so it is the one
that checks the targets. Its errors list what exists:

```text
component "a" in layout "l" links to layout "nope", which is not part of this
diagram (layouts: l)

component "a" in layout "l" links to "nope" in layout "l", which has no such
block (blocks: a, b)
```

A layout is part of the diagram when it is the `root` or is reached from it through
`detail`. Layout `id`s are unique within a diagram: two different layouts with one `id` are an
error, linked to or not. The same layout can still be the `detail` of several blocks.
