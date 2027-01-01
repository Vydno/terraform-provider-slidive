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
- GCP ids (`projects/…` and `locations/…` paths) and self links. Some ids do not say which
  service they belong to; see [GCP ids](#gcp-ids).

What the identifier contains goes into `meta`: the region, the account, subscription or
project, the resource name. The name is also the default `title`. A short EC2 id contains
nothing but itself, so there the title is the id unless you set one. Values you put in
`meta` win over the parsed ones.

**`type`** is a Terraform resource type, or a type of your own. Use it where ids are
opaque (Cloudflare, Kubernetes), where several services share one form of id (some GCP
ids) or where there is no resource to refer to.

You can set both. `title` and `meta` then still come from `ref`. For `kind`, `service` and
`cloud`, each on its own, the first of these that gives a value wins:

1. the value you set;
2. the catalog entry for exactly this `type`;
3. the catalog entries for the `ref`, a subnet before its network; some GCP ids have
   [an order of their own](#how-entries-combine);
4. a catalog entry whose key ends in `*`, for `type` and then for `ref`;
5. for `cloud` only, the `ref` itself.

So when `type` and `ref` name different clouds, each field that the exact entry for `type`
gives comes from it, `cloud` included: a `kubernetes_deployment_v1` whose `ref` is an EKS
cluster shows `k8s` and "Deployment". A `kubernetes_config_map` with the same `ref` shows
`aws` and "EKS", because only the pattern `type:kubernetes_*` matches its type.

When nothing gives a `kind`, it is `generic`, with a warning that says what to set:

```text
Warning: Unrecognised resource in slidive_component b

No catalog entry gives a kind for slidive_component "b", so it is drawn as
"generic". Set type to a Terraform resource type that the catalog knows, or
set kind, cloud and service directly, or add an entry to the provider's
catalog matching one of: type:datadog_monitor.
```

A block with neither `ref` nor `type` nor `kind` is `generic` without a warning.

### GCP ids

The `id` of a GCP resource has no service name in it, only collections such as `clusters`.
Where the collections and the place tell the services apart, the id is enough:
`projects/p/datasets/d/tables/t` is a BigQuery table, and `projects/p/regions/r/clusters/c`
is a Dataproc cluster. Other forms are shared by several services. A block with only such a
`ref` keeps its title, `meta` and the `gcp` badge, but is `generic`, with the warning above,
until you set `type`:

| `ref` | Shared by, for example | `type` to set |
|---|---|---|
| `projects/p/locations/l/clusters/c` | GKE, AlloyDB, Managed Kafka | `google_container_cluster` for GKE |
| `projects/p/locations/l/services/s` | Cloud Run v2, Dataproc Metastore | `google_cloud_run_v2_service` for Cloud Run |
| `projects/p/instances/i` | Spanner, Bigtable, Cloud SQL | `google_bigtable_instance` for Bigtable |

A self link names the service, in its host or, for `www.googleapis.com`, at the start of its
path. So `ref = google_container_cluster.main.self_link` shows GKE without a `type`.

## The built-in catalog

The provider ships with about 150 entries for AWS, Azure, GCP, Cloudflare and
Kubernetes (including `helm_release`). For any other resource type of these five it
still knows the cloud, and warns that it has no `kind`. All entries, with their keys,
are in
[`internal/provider/catalog.json`](https://github.com/Vydno/terraform-provider-slidive/blob/main/internal/provider/catalog.json).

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

- For the same key, your entry is checked before the built-in one.
- Among the exact keys of an AWS or Azure `ref`, the more specific one goes first, no matter
  who wrote it. Your `aws:rds` does not relabel a database instance, because the built-in
  catalog has `aws:rds:db`. Use that key, `aws:rds:db`, to change it.
- For GCP it depends on the form of the `ref`. For a bare id, and for a self link whose host
  contains a location, such as `us-central1-run.googleapis.com`, `gcp:<collection>` goes before
  `gcp:<api>:<collection>`. For any other self link it is the other way round. So your
  `gcp:datasets` relabels the BigQuery dataset `projects/p/datasets/d`, but not the self link
  of the same dataset.
- Fields are merged one by one. The "Kafka (MSK)" entry replaces only the label; `kind`
  and `cloud` still come from the built-in entry for MSK.
- An exact key always beats a pattern. Your `type:aws_*` does not override the built-in
  entry for `type:aws_db_instance`.
- Patterns are not ordered by length. They are tried for the `type` first, then for the keys
  of the `ref` in the order above. For the same key, yours go first, in the order you list
  them, then the built-in ones. So list `type:acme_job_*` before `type:acme_*`.
- An exact `type:` key beats a key taken from `ref`. To change the label for blocks declared
  either way, list both keys in `match`, as the MSK entry does.
- `cloud` in an entry works like the other fields: it wins over the cloud that `ref`
  contains. An entry with only `match` and `cloud` changes the badge and keeps the built-in
  label and kind.
- `gcp:clusters` matches every bare id that ends in `clusters/…`, whichever service it
  belongs to. For the shared forms no built-in entry adds a kind, so give yours a `kind`
  or `group_kind` as well as a `service`.

### The catalog must be known during plan

Build the catalog from literals, variables or `file()`. If it uses an attribute that is known
only after apply, every block and group that needs it during `plan` is refused:

```text
Error: Slidive catalog is not available
```

A block or group needs the catalog when it has a `ref` or `type` and leaves at least one of
`kind`, `cloud` and `service` unset. One that sets all three is not affected.

If the catalog has to use such an attribute, there are two ways:

- add `depends_on` with that resource to the block or group. Terraform then reads it during
  `apply` whenever the resource has changes, and the site is unknown during `plan`, so
  [list the file names](publishing.md#why-the-file-names-are-listed);
- apply that resource first, with `-target`.

`terraform destroy` can stop with the same error when the resource has a pending change or is
gone from the state. Run it with `-refresh=false`.

### Errors

Mistakes in the catalog stop the plan. All of them are reported together, each with the
number of its entry, counted from 0:

```text
Error: Invalid slidive catalog

catalog entry 0: unknown field "servise", did you mean "service"? The fields
of an entry are match, cloud, service, kind, group_kind
catalog entry 1: match "cloudflare:zone" can never apply: it does not start
with type:, aws:, azure: or gcp:. A key must look like type:<resource type>,
aws:<service>[:<resource type>], azure:<namespace>/<type>[/<child type>] or
gcp:[<api>:]<collection>
catalog entry 1: kind "nope" must be one of: service, function, database, …
```

- An unknown field is an error, so an entry cannot carry a comment in a field of its own.
- A key that no `type` and no `ref` can ever give is an error too: a wrong prefix, a `*`
  before the end, or too many parts, as in `aws:rds:db:orders`. Only the form is checked, not
  whether the cloud has such a service.

Invalid JSON is reported as `catalog must be a JSON array of {match, cloud, service,
kind, group_kind} objects`, followed by the parser's message.
