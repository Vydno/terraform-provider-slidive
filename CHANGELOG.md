## Unreleased

FEATURES:

* Built-in catalog: BigQuery datasets and tables, and about 50 more analytics and data services of AWS, Azure and GCP (Redshift, Athena, Glue, EMR, Synapse, Data Factory, Event Grid, Bigtable, Spanner, Dataflow and others), get their kind, cloud and service from `type`, and from `ref` where the id names the service. A BigQuery dataset or table is recognised by `type`, by its `self_link` and by its `id`.
* Built-in catalog: some references that showed the badge of a parent or of another service now show their own. Azure blob container ids show "Blob container" and storage queue ids show "Storage queue", with kind `queue`, instead of "Storage account". Self links of AlloyDB, Dataproc, Managed Kafka and Redis Cluster no longer show GKE, and those of Dataproc Metastore no longer show Cloud Run. The same holds for a block that sets `type` next to a `ref` of a shared form: DocumentDB and Neptune types with their ARN no longer show Aurora, AlloyDB, Dataproc, Managed Kafka and Redis Cluster types with a bare id no longer show GKE, and a Dataproc Metastore type with a bare id no longer shows Cloud Run. **Badges can also change with a custom `catalog`**: a custom entry with a broad key or a pattern, such as `aws:glue` or `type:aws_glue_*`, now loses its service, kind and cloud to a new built-in entry with a more specific key, so a Glue job shows "Glue job". To keep the old badge, add the exact keys to the `match` of your entry, both for `type` and for `ref` (`type:aws_glue_job` and `aws:glue:job`): for the same key a custom entry still wins, but when a block sets both, the key of `type` comes first.

BUG FIXES:

* `slidive_bundle`: two different layouts with the same `id` in one diagram are now an error. Such a diagram used to build, but search in the viewer found the blocks of only one of the two layouts. If you get this error, give one of the layouts another `id`, and update any `link` that should point to it. The same layout used as `detail` of several components still builds.
* `slidive_layout`: when only some blocks of a layout have `x`/`y`, the others no longer land on top of them. Blocks with both coordinates keep their cell, a block with only one takes the first free cell of that column or row, and the rest fill the free cells row by row in declaration order. Blocks without both coordinates may move in such layouts; layouts where every block has coordinates, or none has, do not change.
* Provider `catalog`: mistakes in custom entries that were silently ignored are now errors at plan time, reported together, each with the number of its entry: an unknown field (`servise`) and a `match` key that can never apply (`cloudflare:zone`, `aws:rds:db:orders`, `type:aws_*_table`). **A catalog that applied on 0.1.0 can now fail**: remove or correct what the error names. This includes extra fields used as comments.
* `sources` accepts a source passed as a whole object, e.g. `sources = [each.value.src]` in a `for_each` block; `terraform validate` no longer reports its `kind` and `ref` as missing.
* Viewer: a layout, block or cloud named like a built-in property of JavaScript objects (`constructor`, for example) no longer breaks the diagram.
* Provider `catalog`: a value that is unknown at plan time is no longer silently replaced by the built-in catalog, which gave a diagram that changed on the next plan. A `slidive_component` or `slidive_group` that has `ref` or `type`, leaves at least one of `kind`, `cloud` and `service` to the catalog and is read during plan now fails. A block that sets all three still works, because the catalog cannot change it. **A configuration that applied on 0.1.0 can now fail**, on its first apply and whenever the resource used in `catalog` changes: build the catalog from literals, variables or `file()`, or add `depends_on` with that resource to the data source. `terraform destroy` can fail in the same way when that resource has a pending change or is gone from the state: run it with `-refresh=false`. In `terraform test`, a mock of that resource needs `override_during = plan`.
* `slidive_bundle`: a `meta` entry with the key `__proto__` no longer disappears from the built site.
* `slidive_component`, `slidive_group`: the `cloud` of a catalog entry, custom or built-in, now takes precedence over the cloud parsed from `ref`, in the same order as `kind` and `service`. Before, it was ignored whenever `ref` was recognised. **Badges can change without a custom catalog** when `type` and `ref` name different clouds: a `kubernetes_deployment_v1` whose `ref` is an EKS cluster now shows `k8s`, not `aws`. Set `cloud` to keep the old badge.
* Built-in catalog: a bare GCP id gets a badge only if no other service has ids of the same form. **Blocks that set only such a `ref` can lose their badge** and become `generic` with a warning: `projects/p/locations/l/clusters/c` (showed GKE, also for AlloyDB, Managed Kafka and Redis Cluster) and `projects/p/locations/l/services/s` (showed Cloud Run, also for Dataproc Metastore). **Such a block now needs `type`**: next to `ref = google_container_cluster.main.id` write `type = "google_container_cluster"`, and for Cloud Run `type = "google_cloud_run_v2_service"`. For a GKE cluster, `ref = google_container_cluster.main.self_link` works without `type`. The warning now says to set `type`, or `kind`, `cloud` and `service` directly. Ids of Service Directory services and namespaces, Managed Kafka topics, Bigtable clusters, Pub/Sub Lite, Analytics Hub subscriptions and Integration Connectors managed zones no longer show the badge of another service either.
* Built-in catalog: more bare GCP ids are recognised by their parent collection or place: BigQuery datasets and tables, Bigtable tables, Firestore databases, Compute Engine instances, Datastream streams, and Dataproc clusters (which showed GKE).
* `meta.project` of a GCP id with a `namespaces` segment is the project, not the namespace; the namespace has its own key, `meta.namespace`.

ENHANCEMENTS:

* Releases carry `slidive-demo_<version>.zip`: the viewer and the built examples with their source, for serving the demo on a website without Terraform.
* The `shop` example has ten slides on four levels instead of two slides: the edge, the storefront, the Orders API down to one payment, the event bus, fulfilment, the database and its copies, and delivery. Every block and zone says why it is there, and blocks link to the slide where the same thing is drawn in full.

## 0.1.0 (Unreleased)

FEATURES:

* **New Data Source:** `slidive_component`: a block of a slide; `ref` or `type` derives kind, cloud, service, title and meta (AWS, Azure, GCP, Cloudflare, Kubernetes).
* **New Data Source:** `slidive_group`: a frame around components (account, region, VPC, cluster, ...), can be nested.
* **New Data Source:** `slidive_relation`: an arrow between components or groups of a slide.
* **New Data Source:** `slidive_layout`: one slide (a level of the diagram); `detail` links slides into a zoomable tree.
* **New Data Source:** `slidive_style`: CSS for cards, frames, slides and arrows.
* **New Data Source:** `slidive_bundle`: builds the static site (viewer + diagram) as a map of files.
* Viewer: drill-down and expand-in-place, zoom/pan, minimap, collapsible slide tree, search, links between slides, `sources` in the details panel, presentation pointer.
