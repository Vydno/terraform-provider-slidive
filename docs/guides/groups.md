---
page_title: "Groups"
subcategory: ""
description: |-
  Draw accounts, networks and subnets as nested frames, put gateways on their edge, and place blocks on the grid.
---

# Groups

A [`slidive_group`](../data-sources/group.md) is a frame around blocks: an account, a
VPC, a subnet, a Kubernetes cluster, a trust boundary. A group owns its blocks, so a
block belongs to at most one group, and groups nest: account, then network, then subnet.

## Example

Four blocks with their cells on the grid:

```terraform
data "slidive_component" "igw" {
  id    = "igw"
  title = "Internet gateway"
  type  = "aws_internet_gateway"
  x     = 0
  y     = 0
}

data "slidive_component" "alb" {
  id    = "alb"
  title = "Load balancer"
  type  = "aws_lb"
  x     = 1
  y     = 0
}

data "slidive_component" "api" {
  id    = "orders-api"
  title = "Orders API"
  type  = "aws_ecs_service"
  x     = 2
  y     = 0
}

data "slidive_component" "ci" {
  id    = "ci"
  title = "CI/CD"
  kind  = "external"
  x     = 1
  y     = 2
}
```

A VPC with two subnets, and the internet gateway on its edge:

```terraform
data "slidive_group" "public" {
  id         = "public"
  title      = "10.20.0.0/24"
  type       = "aws_subnet"
  exposure   = "public"
  components = [data.slidive_component.alb.spec]
}

data "slidive_group" "app" {
  id         = "app"
  title      = "10.20.10.0/24"
  type       = "aws_subnet"
  exposure   = "private"
  components = [data.slidive_component.api.spec]
}

data "slidive_group" "vpc" {
  id       = "vpc"
  title    = "10.20.0.0/16"
  ref      = "arn:aws:ec2:eu-central-1:111122223333:vpc/vpc-0a1b2c3d4e5f60718" # e.g. aws_vpc.main.arn
  groups   = [data.slidive_group.public.spec, data.slidive_group.app.spec]
  boundary = [data.slidive_component.igw.spec] # drawn on the VPC frame
}
```

The slide lists only the outermost group and the blocks that are in no group:

```terraform
data "slidive_relation" "deploy" {
  from  = data.slidive_component.ci.id
  to    = data.slidive_group.vpc.id # the arrow ends at the frame
  label = "deploys"
  kind  = "control"
}

data "slidive_layout" "platform" {
  id         = "platform"
  title      = "Shop platform"
  groups     = [data.slidive_group.vpc.spec] # nested groups come in through their parent
  components = [data.slidive_component.ci.spec]
  relations  = [data.slidive_relation.deploy.spec]
}
```

Clicking the label of a group opens a panel with its `description`, `meta` and members.

## How a frame looks

`kind` sets the look: `account`, `region`, `zone`, `network`, `subnet`, `resource_group`,
`cluster`, `boundary` (a trust boundary), `external` (outside your perimeter) or
`generic`. It can be derived from `ref` or `type`, as for a block; see
[Cloud-neutral types and the catalog](types-and-catalog.md).

`exposure = "public"` colours the frame green, `exposure = "private"` blue.

## Placing blocks

- `x` is the column and `y` the row. Both are whole numbers.
- When a slide has groups, **every** block on it needs `x` and `y`. Automatic placement
  works only on slides without groups.
- You never set the size of a frame. It is computed from the cells of the group's
  members, and the gaps between columns and rows widen with the number of nested frames.
- The position belongs to the block. A block reused on several slides stands in the same
  cell on each of them.

## Blocks on the edge

Gateways, load balancers and VPN endpoints often belong to the border of a network rather
than its inside. List them in `boundary` instead of `components`, and give them a cell
next to the group: the frame then passes through the centre of the block. A group needs at
least one member or nested group; `boundary` alone is not enough.

`boundary` blocks are not counted in the area of their group. The frame still stretches to
reach them, so keep the cells between a group and its `boundary` blocks empty: the provider
does not check them, and a block or another group placed there is drawn inside the frame.

## Arrows to a group

`from` and `to` of a [relation](relation-kinds.md) accept the `id` of a group, as in
`deploy` above. The arrow then ends at the frame. An arrow between a group and a block
inside it is not drawn.

## Errors

The provider checks the grid for these mistakes:

| Rule | Error |
|---|---|
| With groups, every block has `x` and `y` | `layout "l" uses groups, so every component needs x and y; missing on: b` |
| Two blocks do not share a cell | `components "a" and "b" are both placed at x=0, y=0 in layout "l"` |
| Ids are unique across blocks and groups | `id "a" is used twice in layout "l" (ids are unique across components and groups of a layout)` |
| Only members stand inside a group's area | `component "assets" (x=4, y=2) is inside the area of group "vpc" (x 3..5, y 0..2) but is not its member; move it or add it to the group` |
| Neighbouring groups do not overlap | `groups "g" (x 0..2, y 0..2) and "h" (x 1..1, y 1..1) overlap; sibling groups need separate areas of the grid` |
| A `boundary` block stands outside the group's inner area | `boundary component "b" (x=1, y=0) is inside group "g" (x 0..2, y 0..0); put it in a cell next to the group so the frame can run through it` |

The area of a group is the rectangle that spans all its members, empty cells included.

These errors appear on `terraform plan`. If the diagram uses values that are only known
after apply, such as the ARN of a resource that does not exist yet, Terraform runs the
checks during `apply` instead.
