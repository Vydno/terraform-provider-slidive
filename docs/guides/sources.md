---
page_title: "Sources"
subcategory: ""
description: |-
  Record where each fact on the diagram can be checked, for the person or agent who updates it.
---

# Sources

A diagram describes a system that keeps changing. `sources` records where to verify the
facts a block, a group, an arrow or a whole slide shows. A person or an agent who updates
the diagram then knows where to look and does not have to search through the code again.

## Example

A block with three sources, the most reliable one first:

```terraform
data "slidive_component" "orders_api" {
  id    = "orders-api"
  title = "Orders API"
  type  = "aws_ecs_service"
  meta  = { cpu = "512", desired_count = "3" }

  sources = [
    {
      kind = "live"
      ref  = "aws ecs describe-services --cluster shop --services orders-api"
      note = "desired count, task definition"
    },
    { kind = "code", ref = "orders-api:src/routes.py:40", note = "routing rules" },
    { kind = "iac", ref = "terraform-aws-shop@2.3.0:ecs.tf:12", note = "CPU, memory, env vars" },
  ]
}
```

An arrow and a slide take the same list:

```terraform
data "slidive_relation" "api_db" {
  from    = data.slidive_component.orders_api.id
  to      = data.slidive_component.db.id
  kind    = "data"
  sources = [{ kind = "code", ref = "orders-api:src/db.py:12", note = "connection settings" }]
}

data "slidive_layout" "platform" {
  id         = "platform"
  title      = "Shop platform"
  components = [data.slidive_component.orders_api.spec, data.slidive_component.db.spec]
  relations  = [data.slidive_relation.api_db.spec]
  sources    = [{ kind = "doc", ref = "https://wiki.example.com/shop/architecture" }]
}
```

## Fields

`kind` says what the source is:

| `kind` | Meaning |
|---|---|
| `live` | the running resource: a read-only command or API call |
| `code` | application code |
| `deploy` | Helm, manifests, CI |
| `iac` | Terraform or other infrastructure code |
| `doc` | a document or a URL |

`ref` says where to look: a command, `repo[@version]:path[:line]` or a URL. It is required
and cannot be empty.

`note` is optional: what exactly to check there.

The provider does not run the commands or open the links. It checks only `kind` and that
`ref` is not empty:

```text
sources[0].kind "wiki" must be one of: live, code, deploy, iac, doc
```

## Where they show up

- The sources of a block or group are at the bottom of its details panel (the `i` button
  of a block, the label of a group).
- The sources of the slide and of its arrows open with the "Slide sources" button under
  the slide title. The button appears when there are any.
- A `ref` that starts with `http://` or `https://` becomes a link; anything else is shown
  as code.
- Everything is in `spec.json`, one of the files of
  [the generated site](publishing.md#the-files). An agent can walk the whole diagram
  there without parsing `.tf` files.

Sources are published with the site, so do not put secrets in a command or a URL.
