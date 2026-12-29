---
page_title: "Relation kinds"
subcategory: ""
description: |-
  The seven kinds of arrows, what each is for, and how to restyle one.
---

# Relation kinds

An arrow can mean a request, an event, a database query or a deployment. The `kind` of a
[`slidive_relation`](../data-sources/relation.md) says which, and gives the line a look
that is the same on every slide:

| `kind` | Look | Used for |
|---|---|---|
| `sync` (default) | solid grey | request and response: HTTP, gRPC |
| `async` | yellow dashes, moving | event or message: queue, pub/sub |
| `data` | thick green | reading or writing data: SQL, S3 |
| `stream` | cyan dots, moving | replication, streaming, CDC |
| `network` | long purple dashes | network path: IGW, NAT, VPN, peering |
| `dependency` | thin grey dashes | "uses" or "depends on" |
| `control` | pink, dash and dot | deployment, management, configuration |

The legend in the top right corner of [the viewer](viewer.md) shows only the kinds
present on the current slide.

## Example

```terraform
# kind is "sync" when omitted.
data "slidive_relation" "web_api" {
  from  = data.slidive_component.web.id
  to    = data.slidive_component.api.id
  label = "REST"
}

data "slidive_relation" "api_db" {
  from  = data.slidive_component.api.id
  to    = data.slidive_component.db.id
  label = "SQL"
  kind  = "data"
}

data "slidive_relation" "api_bus" {
  from  = data.slidive_component.api.id
  to    = data.slidive_component.bus.id
  label = "order events"
  kind  = "async"
}

data "slidive_relation" "db_replica" {
  from          = data.slidive_component.db.id
  to            = data.slidive_component.replica.id
  kind          = "stream"
  bidirectional = true
}
```

`bidirectional = true` draws arrowheads at both ends. `label` is the text on the arrow;
keep it to a few words.

## Rules

- `from` and `to` are the `id`s of blocks or groups on the slide whose
  [`slidive_layout`](../data-sources/layout.md) lists the relation. They may be inside
  different groups. An arrow to a whole group ends at its frame; see
  [Groups](groups.md#arrows-to-a-group).
- An unknown kind is an error:

  ```text
  kind "http" must be one of: sync, async, data, stream, network, dependency, control
  ```

- Arrows are straight lines. Choose the cells of the blocks so that an arrow does not
  cross a card.

## Your own line style

`style` takes a [`slidive_style`](../data-sources/style.md) with CSS for the SVG line,
such as `stroke` or `stroke-dasharray`. It overrides the look of the kind:

```terraform
data "slidive_style" "deprecated" {
  name = "deprecated"
  css  = "stroke: #f43f5e; stroke-dasharray: 2 6;"
}

data "slidive_relation" "web_db" {
  from  = data.slidive_component.web.id
  to    = data.slidive_component.db.id
  label = "to be removed"
  kind  = "data"
  style = data.slidive_style.deprecated.spec
}
```

The legend still shows the standard look of the kind. The `name` of a style becomes a CSS
class shared by the whole diagram, so give every style its own name: when two different
styles have the same name, one of them is used for both.

Arrowheads take the colour of the line through SVG `context-stroke`, which needs
Chrome 124, Safari 17.2 or newer, or Firefox.
