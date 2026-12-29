## Unreleased

BUG FIXES:

* Provider `catalog`: a value that is unknown at plan time is no longer silently replaced by the built-in catalog, which gave a diagram that changed on the next plan. A `slidive_component` or `slidive_group` that has `ref` or `type` and is read during plan now fails. **A configuration that applied on 0.1.0 can now fail**, on its first apply and whenever the resource used in `catalog` changes: build the catalog from literals, variables or `file()`, or add `depends_on` with that resource to the data source.

## 0.1.0 (Unreleased)

FEATURES:

* **New Data Source:** `slidive_component`: a block of a slide; `ref` or `type` derives kind, cloud, service, title and meta (AWS, Azure, GCP, Cloudflare, Kubernetes).
* **New Data Source:** `slidive_group`: a frame around components (account, region, VPC, cluster, ...), can be nested.
* **New Data Source:** `slidive_relation`: an arrow between components or groups of a slide.
* **New Data Source:** `slidive_layout`: one slide (a level of the diagram); `detail` links slides into a zoomable tree.
* **New Data Source:** `slidive_style`: CSS for cards, frames, slides and arrows.
* **New Data Source:** `slidive_bundle`: builds the static site (viewer + diagram) as a map of files.
* Viewer: drill-down and expand-in-place, zoom/pan, minimap, collapsible slide tree, search, links between slides, `sources` in the details panel, presentation pointer.
