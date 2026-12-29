## Unreleased

BUG FIXES:

* `slidive_component`, `slidive_group`: the `cloud` of a catalog entry, custom or built-in, now takes precedence over the cloud parsed from `ref`, in the same order as `kind` and `service`. Before, it was ignored whenever `ref` was recognised.

## 0.1.0 (Unreleased)

FEATURES:

* **New Data Source:** `slidive_component`: a block of a slide; `ref` or `type` derives kind, cloud, service, title and meta (AWS, Azure, GCP, Cloudflare, Kubernetes).
* **New Data Source:** `slidive_group`: a frame around components (account, region, VPC, cluster, ...), can be nested.
* **New Data Source:** `slidive_relation`: an arrow between components or groups of a slide.
* **New Data Source:** `slidive_layout`: one slide (a level of the diagram); `detail` links slides into a zoomable tree.
* **New Data Source:** `slidive_style`: CSS for cards, frames, slides and arrows.
* **New Data Source:** `slidive_bundle`: builds the static site (viewer + diagram) as a map of files.
* Viewer: drill-down and expand-in-place, zoom/pan, minimap, collapsible slide tree, search, links between slides, `sources` in the details panel, presentation pointer.
