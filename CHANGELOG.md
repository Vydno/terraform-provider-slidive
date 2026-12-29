## Unreleased

FEATURES:

* Built-in catalog: BigQuery datasets and tables, and about 50 more analytics and data services of AWS, Azure and GCP (Redshift, Athena, Glue, EMR, Synapse, Data Factory, Event Grid, Bigtable, Spanner, Dataflow and others), get their kind, cloud and service from `type`, and from `ref` where the id names the service. A BigQuery dataset or table is recognised by `type` or by its `self_link`; its bare `id` is shared with other services and still needs `type`.
* Built-in catalog: some references that showed the badge of a parent or of another service now show their own. Azure blob container ids show "Blob container" and storage queue ids show "Storage queue", with kind `queue`, instead of "Storage account". Self links of AlloyDB, Dataproc, Managed Kafka and Redis Cluster no longer show GKE, and those of Dataproc Metastore no longer show Cloud Run. The same holds for a block that sets `type` next to a `ref` of a shared form: DocumentDB and Neptune types with their ARN no longer show Aurora, AlloyDB, Dataproc, Managed Kafka and Redis Cluster types with a bare id no longer show GKE, and a Dataproc Metastore type with a bare id no longer shows Cloud Run.

## 0.1.0 (Unreleased)

FEATURES:

* **New Data Source:** `slidive_component`: a block of a slide; `ref` or `type` derives kind, cloud, service, title and meta (AWS, Azure, GCP, Cloudflare, Kubernetes).
* **New Data Source:** `slidive_group`: a frame around components (account, region, VPC, cluster, ...), can be nested.
* **New Data Source:** `slidive_relation`: an arrow between components or groups of a slide.
* **New Data Source:** `slidive_layout`: one slide (a level of the diagram); `detail` links slides into a zoomable tree.
* **New Data Source:** `slidive_style`: CSS for cards, frames, slides and arrows.
* **New Data Source:** `slidive_bundle`: builds the static site (viewer + diagram) as a map of files.
* Viewer: drill-down and expand-in-place, zoom/pan, minimap, collapsible slide tree, search, links between slides, `sources` in the details panel, presentation pointer.
