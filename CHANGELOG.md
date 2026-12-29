## Unreleased

FEATURES:

* Built-in catalog: BigQuery datasets and tables, and about 50 more analytics and data services of AWS, Azure and GCP (Redshift, Athena, Glue, EMR, Synapse, Data Factory, Event Grid, Bigtable, Spanner, Dataflow and others), get their kind, cloud and service from `type`, and from `ref` where the id names the service. A BigQuery dataset or table is recognised by `type`, by its `self_link` and by its `id`.
* Built-in catalog: some references that showed the badge of a parent or of another service now show their own. Azure blob container ids show "Blob container" and storage queue ids show "Storage queue", with kind `queue`, instead of "Storage account". Self links of AlloyDB, Dataproc, Managed Kafka and Redis Cluster no longer show GKE, and those of Dataproc Metastore no longer show Cloud Run.

BUG FIXES:

* Built-in catalog: a bare GCP id gets a badge only if no other service has ids of the same form. **Blocks that set only such a `ref` can lose their badge** and become `generic` with a warning: `projects/p/locations/l/clusters/c` (showed GKE, also for AlloyDB, Managed Kafka and Redis Cluster) and `projects/p/locations/l/services/s` (showed Cloud Run, also for Dataproc Metastore). Set `type`, for example `google_container_cluster` or `google_cloud_run_v2_service`, or use the `self_link` of a GKE cluster. Ids of Service Directory services and namespaces, Managed Kafka topics, Bigtable clusters, Pub/Sub Lite, Analytics Hub subscriptions and Integration Connectors managed zones no longer show the badge of another service either.
* Built-in catalog: more bare GCP ids are recognised by their parent collection or place: BigQuery datasets and tables, Bigtable tables, Firestore databases, Compute Engine instances, Datastream streams, and Dataproc clusters (which showed GKE).
* `meta.project` of a GCP id with a `namespaces` segment is the project, not the namespace; the namespace has its own key, `meta.namespace`.

## 0.1.0 (Unreleased)

FEATURES:

* **New Data Source:** `slidive_component`: a block of a slide; `ref` or `type` derives kind, cloud, service, title and meta (AWS, Azure, GCP, Cloudflare, Kubernetes).
* **New Data Source:** `slidive_group`: a frame around components (account, region, VPC, cluster, ...), can be nested.
* **New Data Source:** `slidive_relation`: an arrow between components or groups of a slide.
* **New Data Source:** `slidive_layout`: one slide (a level of the diagram); `detail` links slides into a zoomable tree.
* **New Data Source:** `slidive_style`: CSS for cards, frames, slides and arrows.
* **New Data Source:** `slidive_bundle`: builds the static site (viewer + diagram) as a map of files.
* Viewer: drill-down and expand-in-place, zoom/pan, minimap, collapsible slide tree, search, links between slides, `sources` in the details panel, presentation pointer.
