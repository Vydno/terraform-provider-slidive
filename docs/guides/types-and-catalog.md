---
page_title: "Cloud-neutral types and the catalog"
subcategory: ""
description: |-
  How kind, service and cloud describe a block or group, how they are derived from ref and type, and how to add your own types.
---

# Cloud-neutral types and the catalog

A diagram often mixes clouds, so Slidive does not have an "RDS block" or a "VNet
block". Three independent fields describe every block and group:

| Field | Meaning | What it drives |
|---|---|---|
| `kind` | a neutral role | shape, colour, legend |
| `service` | the concrete service: "RDS", "VNet", "Worker" | the label |
| `cloud` | `aws`, `azure`, `gcp`, `cloudflare`, `k8s` or a value of your own | the cloud badge |

- Kinds of a [block](../data-sources/component.md): `service`, `function`, `database`,
  `cache`, `queue`, `storage`, `gateway`, `loadbalancer`, `cdn`, `dns`, `security`,
  `user`, `external`, `generic`.
- Kinds of a [group](../data-sources/group.md): `account`, `region`, `zone`, `network`,
  `subnet`, `resource_group`, `cluster`, `boundary`, `external`, `generic`. A group can
  also have `exposure`, `public` or `private`. [Groups](groups.md) explains the looks.

Any other `kind` is an error that lists the allowed ones.

## Deriving the fields

You can set the three fields yourself, but usually `ref` or `type` is enough:

```terraform
data "slidive_component" "db" {
  id  = "orders-db"
  ref = "arn:aws:rds:eu-central-1:111122223333:db:orders" # e.g. aws_db_instance.orders.arn
  x   = 1
  y   = 0
}

data "slidive_group" "app" {
  id       = "app"
  exposure = "private"

  # e.g. azurerm_subnet.app.id
  ref = "/subscriptions/00000000-0000-0000-0000-000000000000/resourceGroups/shop/providers/Microsoft.Network/virtualNetworks/main/subnets/app"

  components = [data.slidive_component.worker.spec]
}

# Cloudflare and Kubernetes ids are opaque, so give the resource type.
data "slidive_component" "zone" {
  id    = "zone"
  title = "shop.example.com"
  type  = "cloudflare_zone"
  x     = 0
  y     = 0
}
```

Here `db` becomes a `database` with the label "RDS" and the title "orders", and its
`meta` gets the region, the account, the name and the ARN. The group becomes a `subnet`
in Azure.

**`ref`** is the identifier of a real resource. It understands:

- AWS ARNs, and short EC2 ids such as `vpc-…`, `subnet-…`, `igw-…`, `nat-…`, `i-…`, `sg-…`;
- Azure resource IDs;
- GCP `projects/…` paths and self links.

What the identifier contains goes into `meta`: the region, the account, subscription or
project, the resource name. The name is also the default `title`. A short EC2 id contains
nothing but itself, so there the title is the id unless you set one. Values you put in
`meta` win over the parsed ones.

**`type`** is a Terraform resource type, or a type of your own. Use it where ids are
opaque (Cloudflare, Kubernetes) or where there is no resource to refer to. When both
are set, the entry for `type` is looked up first and `ref` fills in what is missing.
`cloud` is different: a recognised `ref` always decides it, unless you set `cloud` yourself.

For each field, the order is:

1. the value you set;
2. the catalog;
3. for `kind` only, `generic`, with a warning that names the keys to add to the catalog:

```text
Warning: Unrecognised resource in slidive_component b

No catalog entry gives a kind for slidive_component "b", so it is drawn as
"generic". Set kind explicitly, or add an entry to the provider's catalog
matching one of: type:datadog_monitor.
```

A block with neither `ref` nor `type` nor `kind` is `generic` without a warning.

## The built-in catalog

The provider ships with about 100 entries for AWS, Azure, GCP, Cloudflare and
Kubernetes (including `helm_release`). For any other resource type of these five it
still knows the cloud, and warns that it has no `kind`.

## Your own catalog

Pass a JSON array of entries to the [provider](../index.md):

```terraform
provider "slidive" {
  catalog = file("${path.module}/catalog.json") # or jsonencode([...])
}
```

```json
[
  {"match": ["type:acme_go_package"], "service": "Go package", "kind": "service"},
  {"match": ["type:acme_namespace"], "service": "Namespace", "group_kind": "boundary"},
  {"match": ["type:datadog_*"], "cloud": "datadog"},
  {"match": ["aws:kafka:cluster", "type:aws_msk_cluster"], "service": "Kafka (MSK)"}
]
```

The new types then work like the built-in ones:

```terraform
data "slidive_component" "worker" {
  id    = "worker"
  title = "Order worker"
  type  = "acme_go_package" # service = "Go package", kind = "service"
  x     = 0
  y     = 1
}

data "slidive_component" "bus" {
  id  = "events"
  ref = "arn:aws:kafka:eu-central-1:111122223333:cluster/events/6f1c2a7e-1" # service = "Kafka (MSK)"
  x   = 1
  y   = 1
}

data "slidive_component" "monitor" {
  id    = "monitor"
  title = "Error rate"
  type  = "datadog_monitor" # cloud = "datadog"
  kind  = "external"        # the catalog entry gives no kind
  x     = 2
  y     = 1
}
```

An entry has:

- `match`: one or more keys, required;
- `service` and `cloud`: any text;
- `kind`: the kind of a block with this type;
- `group_kind`: the kind of a group with this type. One entry can have both.

### Match keys

| Key | Matches |
|---|---|
| `type:<type>` | the `type` attribute |
| `aws:<service>[:<resource type>]` | an ARN or EC2 id in `ref` |
| `azure:<namespace>/<type>[/<child>]` | an Azure resource ID in `ref` |
| `gcp:[<api>:]<collection>` | a GCP path or self link in `ref` |

Keys are compared without regard to case. A key that ends in `*` is a fallback pattern:
it is consulted only after all exact keys, and gives whatever fields its entry has. In
the example, `type:datadog_*` gives only the cloud.

### How entries combine

- Your entries are checked before the built-in ones.
- Fields are merged one by one. The "Kafka (MSK)" entry replaces only the label; `kind`
  and `cloud` still come from the built-in entry for MSK.
- An exact key always beats a pattern. Your `type:aws_*` does not override the built-in
  entry for `type:aws_db_instance`.
- A `type:` key beats a key taken from `ref`. To change the label for blocks declared
  either way, list both keys in `match`, as the MSK entry does.
- `cloud` in an entry has no effect on elements identified by `ref`, because the `ref`
  has already decided the cloud.

### Errors

A mistake in the catalog stops the plan. The message has the number of the entry,
counted from 0:

```text
Error: Invalid slidive catalog

catalog entry 1: kind "nope" must be one of: service, function, database, …
```

Invalid JSON is reported as `catalog must be a JSON array of {match, cloud, service,
kind, group_kind} objects`, followed by the parser's message.
