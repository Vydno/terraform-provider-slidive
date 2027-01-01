# Slidive — prototype

Terraform provider `vydno/slidive` (`terraform-provider-slidive`).

Multi-level, zoomable infrastructure diagrams from Terraform code. Every block on a
diagram is clickable: the camera flies into it and shows the next level of detail.

<!-- Recorded from examples/shop by `make recording` (first time: `make recording-tools`; needs Node.js and ffmpeg). -->
<a href="docs/assets/demo.mp4">
  <picture>
    <source media="(prefers-reduced-motion: reduce)" srcset="docs/assets/demo-poster.png">
    <img src="docs/assets/demo.webp" width="960" alt="The viewer: a click on a block opens the level inside it, the same block expands in place, a search jumps to a block, and the breadcrumb leads back">
  </picture>
</a>

```
examples/shop/main.tf ──terraform──▶ provider (data sources) ──▶ files map ──local_file──▶ examples/shop/site/
                                                                     (or aws_s3_object)
```

## Quick start

Requires Go ≥ 1.25, Terraform ≥ 1.5 and make.

```bash
make demo      # build → install into the local mirror → terraform init → apply
open examples/shop/site/index.html          # macOS; Linux: xdg-open
```

Without Go and Terraform: a ready-made result is in `prebuilt-site/`. Open
`prebuilt-site/index.html` in a browser.

Other targets: `make plan`, `make test`, `make examples`, `make generate`, `make clean`.

`make` puts the built binary into `.mirror/` and generates `dev.tfrc` with a
`filesystem_mirror` (Terraform picks it up through `TF_CLI_CONFIG_FILE`), so the
local build does not depend on the registry. Your `~/.terraformrc` is not changed.

Once published in the Terraform Registry, the provider is used as usual:

```hcl
terraform {
  required_providers {
    slidive = {
      source  = "vydno/slidive"
      version = "~> 0.1"
    }
  }
}
```

The registry docs live in `docs/` (see "Development and release").

## Data sources

| Data source | Purpose | Key attributes |
|---|---|---|
| `slidive_component` | a block on the diagram | `id`, `ref`/`type` (auto-detection), `title`, `kind`, `cloud`, `service`, `description` (mini-markdown), `meta`, `x`/`y` (integers, grid), `detail` = the next-level layout, `link` = a link to another slide, `style`, `sources` |
| `slidive_group` | a container that owns blocks, can be nested | `id`, `ref`/`type`, `title`, `kind`, `cloud`, `service`, `exposure`, `components`, `groups` (nested), `boundary` (blocks on the edge), `meta`, `style`, `sources` |
| `slidive_relation` | an arrow between blocks **or groups** of one layout | `from`, `to`, `label`, `kind`, `bidirectional`, `style`, `sources` |
| `slidive_layout` | one level / "slide" | `id`, `title`, `description`, `components` (outside groups), `groups` (top level), `relations`, `style`, `tilt`, `sources` |
| `slidive_style` | CSS declarations for a card, a group frame, a layout or a line | `name`, `css` (inline or `file("x.css")`) |
| `slidive_bundle` | builds the site | `root`, `title`, `tilt` → `files` (map path ⇒ content) |

Every data source returns `spec`, a JSON value in a typed envelope that is passed
on: `components = [data.slidive_component.api.spec]`. Passing a spec of the wrong
type gives a clear error.

### Canvas tilt (`tilt`)

The tilt angle is in degrees: from `0` (looking straight down) to `75`.

The default is `tilt = 0`, so all levels are flat.

```hcl
data "slidive_layout" "platform" {
  ...
  tilt = 32           # 3D tilt for this level only
}

data "slidive_bundle" "site" {
  root = data.slidive_layout.platform.spec
  tilt = 32           # tilt for every level without its own tilt
}
```

Precedence: the level's `tilt`, then the bundle's `tilt`, then `0`. The flat view has
no parallax or perspective, so cards sit exactly in their grid cells. While presenting,
the `T` key switches all levels between flat and 3D: flat levels get a 32° tilt, and
tilted ones become flat.

### Cloud-neutral types and the catalog

Every element is described by three independent fields:

| Field | Meaning | What it drives |
|---|---|---|
| `kind` | a neutral role | shape, colour, legend |
| `service` | the concrete service ("RDS", "VNet", "Worker") | the label on the card |
| `cloud` | `aws`, `azure`, `gcp`, `cloudflare`, `k8s` or a value of your own | the cloud badge |

- Block roles: `service`, `function`, `database`, `cache`, `queue`, `storage`, `gateway`,
  `loadbalancer`, `cdn`, `dns`, `security`, `user`, `external`, `generic`.
- Group roles: `account`, `region`, `zone`, `network`, `subnet`, `resource_group`,
  `cluster`, `boundary`, `external`, `generic`, plus `exposure = public | private`.

You do not have to set these fields explicitly. They can be derived:

```hcl
data "slidive_component" "db" {
  id  = "orders-db"
  ref = aws_db_instance.orders.arn     # → kind=database, cloud=aws, service=RDS,
}                                      #   title=orders, meta: region, account, arn

data "slidive_group" "app" {
  id       = "app"
  ref      = azurerm_subnet.app.id     # → kind=subnet, cloud=azure, service=Subnet
  exposure = "private"
  ...
}

data "slidive_component" "zone" {
  id   = "zone"
  type = "cloudflare_zone"             # Cloudflare/K8s ids are opaque → give the resource type
}
```

- **`ref`** understands:
  - AWS ARNs and short EC2 ids: `vpc-`, `subnet-`, `igw-`, `nat-`, `i-`, `sg-` and so on;
  - Azure resource IDs;
  - GCP `projects/...` paths and self_links.

  `ref` also yields the region, the account, subscription or project, and the name.
  They go into `meta`, and the name is the default `title`.
- **`type`** is a Terraform resource type or any type of your own. When both `ref`
  and `type` are set, `type` wins.
- **Precedence**: an explicit value, then the catalog, then `generic` plus a warning on
  `plan` that asks for `type` and lists the keys worth adding to the catalog.
- **The built-in catalog** (`internal/provider/catalog.json`, about 150 entries)
  covers AWS, Azure, GCP, Cloudflare and Kubernetes (including `helm_release`).

**A custom catalog** is a JSON array of entries in the provider block:

```hcl
provider "slidive" {
  catalog = file("${path.module}/catalog.json")   # or jsonencode([...])
}
```

```json
[
  {"match": ["type:acme_go_package"],  "service": "Go package",  "kind": "service"},
  {"match": ["type:acme_grpc_client"], "service": "gRPC client", "kind": "external"},
  {"match": ["aws:kafka:cluster", "type:aws_msk_cluster"], "service": "Kafka (MSK)"}
]
```

- **`match` keys:**
  - `type:<type>`;
  - `aws:<service>[:<resource type>]`;
  - `azure:<namespace>/<type>[/<child>]`;
  - `gcp:[<api>:]<collection>`.

  A `*` at the end of a key makes it a fallback pattern: for example, `type:datadog_*`
  sets only the cloud.
- **Custom entries take precedence over the built-in catalog.** They are checked first.
- **Fields are merged one by one.** You can override only `service` and take `kind`
  and `cloud` from the built-in entry (the example does this for "Kafka (MSK)").
- **Catalog errors show up on `plan`**, with the entry number.

### Relation kinds (`slidive_relation.kind`)

| kind | look | used for |
|---|---|---|
| `sync` *(default)* | solid grey | request / response (HTTP, gRPC) |
| `async` | yellow dashes, "flowing" | event / message (queue, pub/sub) |
| `data` | thick green | reading / writing data (SQL, S3) |
| `stream` | blue dots, "flowing" | replication, streaming, CDC |
| `network` | purple long dashes | network path (IGW, NAT, VPN, peering) |
| `dependency` | thin grey dashes | "uses / depends on" |
| `control` | pink dash-dot | deployment, management, configuration |

`bidirectional = true` draws arrowheads at both ends. `style` overrides the line with
your own CSS (`stroke`, `stroke-dasharray`…). The legend in the top right corner shows
only the kinds present on the current level.

### Groups (`slidive_group`)

A group **owns** its blocks, so each block belongs to at most one group.
Groups nest: `account > network > subnet`.

```hcl
data "slidive_group" "vpc" {
  id       = "vpc"
  title    = "10.20.0.0/16"
  ref      = aws_vpc.main.arn                    # → kind=network, service=VPC
  groups   = [data.slidive_group.public.spec, data.slidive_group.app.spec]
  boundary = [data.slidive_component.igw.spec]   # the IGW is drawn ON the VPC frame
}
```

- **`kind`** sets the look of the frame: `account`, `region`, `zone`, `network`, `subnet`,
  `resource_group`, `cluster`, `boundary` (a trust boundary), `external` (outside our
  perimeter), `generic`. `exposure = public | private` colours the frame green or blue.
- **The frame is computed automatically** from the members' cells. The gaps between
  columns and rows widen with the number of nested frames, so frames do not overlap.
- **`boundary`** holds elements "on the edge" (IGW, NAT, LB, VPN). Put such a block in
  a cell next to the group, and the frame passes through its centre.
- **An arrow can point to a whole group**, for example `CI/CD → prod-account`.
- Clicking a group label opens a panel with its `description`, `meta` and members.

### Links between slides

When a block only stands for something drawn on another slide (a neighbouring level,
a data source or a consumer), give it a `link` and it becomes a jump:

```hcl
data "slidive_component" "event_bus" {
  id    = "events"
  title = "event bus"
  type  = "aws_msk_cluster"
  # the "event-bus" block on the slide of layout "orders-api"
  link  = { layout = "orders-api", component = "event-bus" }
}

data "slidive_component" "apps" {
  id    = "apps"
  title = "Applications"
  link  = { layout = "apps" }   # just a slide, no particular block
}
```

- `layout` is the layout's `id` as a string, not a reference to `slidive_layout`:
  slides that link to each other would make a cycle in Terraform. `slidive_bundle`
  checks that it exists.
- With `component`, a tab appears on the top edge of the card, naming the slide where
  that block lives (it shows the title of the block that opens that slide, for example
  `orders-api`). Clicking the tab opens that slide and highlights the block. Clicking the
  card or its title goes to the block's own slide if the block has a `detail`; if not,
  it opens the slide where the block stands and highlights it.
- Without `component`, clicking the card opens the slide.
- `link` and `detail` cannot be combined: a click must lead to one place.

Checked on `plan`:
- when a layout has groups, every block has `x`/`y`;
- two blocks cannot share a cell;
- `id`s are unique across blocks and groups;
- layout `id`s are unique within a diagram (`slidive_bundle`); the same layout can still be
  the `detail` of several blocks;
- a group's area contains no blocks of other groups;
- neighbouring groups do not overlap;
- a `boundary` block stands outside the group's inner area;
- a `link` points to a layout of the same diagram, and `link.component` is a block of
  that layout (`slidive_bundle`; the error lists the existing ones).

An example error:

```
component "assets" (x=4, y=2) is inside the area of group "vpc" (x 3..5, y 0..2)
but is not its member; move it or add it to the group
```

### Sources (`sources`)

A diagram describes a system that keeps changing. For a block, a group, an arrow or a
whole slide, `sources` records where to verify the facts it shows, the most reliable
source first. With it, a person or an agent updating the diagram knows where to look
and does not have to search through the Terraform code again:

```hcl
data "slidive_component" "orders_api" {
  id    = "orders-api"
  ...
  sources = [
    { kind = "live", ref = "aws ecs describe-services --cluster shop --services orders-api",
      note = "desired count, task definition" },
    { kind = "code", ref = "orders-api:src/routes.py:40", note = "routing rules" },
    { kind = "iac",  ref = "terraform-aws-shop@2.3.0:ecs.tf:12", note = "CPU, memory, env vars" },
  ]
}
```

- `kind`: `live` (the running resource: a read-only command or API call), `code`
  (application code), `deploy` (Helm, manifests, CI), `iac` (Terraform or other
  infrastructure code), `doc` (a document or URL);
- `ref`: where to look: a command, `repo[@version]:path[:line]` or a URL;
- `note` (optional): what exactly to check there.

`sources` goes into `spec.json`, so an agent can walk the whole diagram without parsing
`.tf` files. In the viewer, the sources of a block or group are at the bottom of its `i`
panel, and the "Slide sources" button under the level title opens the sources of the
slide and its arrows. URLs become links; anything else is shown as code.

## Design choices

- **Data sources, not resources.** The diagram creates nothing in the world, so it is
  a pure function. A change to the docs shows up in the plan as a change to the content
  of `local_file` / `aws_s3_object`.
- **The viewer is embedded in the binary (`go:embed`).** The viewer version is the
  provider version, and the output is reproducible.
- **The provider writes nothing itself.** It returns `files`, and you decide where to
  put them. For S3 it is the same `for_each` with `aws_s3_object` (plus a `content_type`
  by extension).
- **`meta` takes any attributes of real resources**
  (`aws_db_instance.x.engine_version`…), so the diagram does not go stale. Do not put
  secrets there, and do not publish the site openly.

## Viewer

No dependencies, plain `<script>` tags, so it works from `file://`. Features:
- CSS 3D: a top-down view by default; with `tilt > 0`, a tilted plane with mouse parallax;
- clicking a block with a `detail` flies the camera into the block and shows the next
  level; `Esc` or the breadcrumbs go back;
- expand in place: a block with a `detail` has a ⊞ button (or focus the block and press
  `E`) that draws a zone with its level right on the current slide, in place of the
  block. Neighbouring blocks move apart (the zone's row and column get wider), arrows
  that went into the block now go into the zone frame, and the block smoothly grows into
  the zone. Zones nest: a block inside a zone can be expanded too, so the whole tree can
  be opened on one slide and explored by zooming. The zone header has two buttons: ⤢
  opens the zone as a separate slide (the level lands exactly where the zone was, and
  `Esc` returns to the expanded view), ⊟ collapses the zone back into a block. Clicking
  the zone name opens a panel with its description. The "Expand all" button at the bottom
  right (or `E` with no block focused) expands or collapses everything. Expanded zones
  are stored in the address (`#/!orders-api,orders-api.order-service`), so links and
  reloads keep them;
- clicking a block without a `detail`, or its `i` button, opens a panel with the
  description, `meta` and `sources`;
- the "Slide sources" button under the level title (shown when the slide or its arrows
  have `sources`) opens a panel with the sources of the slide and its arrows;
- blocks with a `link` (see "Links between slides") have a tab naming the parent slide,
  an underlined title and a ↗ button. The jump flies through the common level (far jumps
  use a short fade), then the target block pulses, the rest of the slide dims for a
  moment, and keyboard focus moves to the block. `Enter` on a card also follows the link,
  and the `i` panel offers the same jumps as buttons;
- deep links: `index.html#/orders-api` (the browser's back button works too);
- the legend shows only the kinds on the current level; `L` hides or shows it;
- `T` switches all levels between flat and 3D;
- its own zoom and pan on top of the camera: the mouse wheel, scrolling or a touchpad
  pinch zoom around the cursor (50–600 %), and dragging moves the canvas (a click stays
  a click until the cursor moves a few pixels); two fingers on a touch screen work too.
  There are `− 100% +` buttons at the bottom right (clicking the percentage returns to
  100 %) and the `+` / `-` / `0` and arrow keys. It is a flat magnifier over the 3D scene,
  so tilt and perspective do not change. Every level opens at 100 %, and moving between
  levels smoothly brings the zoom back to 100 % together with the camera. The canvas
  cannot be dragged past the edge of the diagram, so it never gets lost outside the window;
- minimap: when a level is zoomed past 100 %, a small copy of the whole diagram with a
  frame for the visible area appears in the bottom right corner. The frame can be
  dragged, a click on the map moves the view there, and the wheel over the map zooms
  around the centre of the view;
- search: a box at the top centre (`/` or `Ctrl`/`⌘`+`K`). An empty query lists all
  blocks of the diagram, grouped by slide. Typed text is matched against the name, `id`,
  type, `meta`, slide name and description. Name matches come first, matches are
  highlighted, and a match in the description or `meta` shows a snippet. `↑`/`↓` select,
  `Enter` goes to the slide where the block stands and highlights it (like a `link`);
  `Shift+Enter` or ⤢ in the row opens the block's own slide if it has one. The mouse
  wheel over the list scrolls it instead of zooming the slide. `Esc` clears the box, and
  a second `Esc` closes the list. Stand-in blocks with a `link` are not listed; the block
  they point to is listed instead;
- presentation pointer: the button to the right of the zoom (or `P`) opens a menu with
  "Laser" (a red dot with a fast-fading trail), "Spotlight" (dims everything except a
  circle around the cursor), "Arrow" (a big yellow arrow), "Hand" (a pointing hand) and
  "Pointer stick" (a classroom pointer), plus a size slider from 0.5× to 3×. While a
  pointer is on, the system cursor is hidden, but clicks, drags and zoom work as usual.
  `P` turns the last chosen pointer on and off; the choice and the size are kept in the
  browser (`localStorage`);
- slide tree: the button left of the breadcrumbs (or the `S` key, which also closes it)
  opens a sidebar with all levels and their nesting (the current level and the path to
  it are highlighted, with the number of blocks next to each). A click goes to any level:
  a neighbouring step flies the camera, and a far jump uses a quick transition. Branches
  fold with the chevron left of the name, and the buttons in the panel header expand all
  branches or fold everything below the first level. Folded branches are remembered in
  the browser, and going to a slide inside a folded branch unfolds the path to it. `↑`/`↓`
  move through the visible slides, `→` unfolds a branch (or steps into it), `←` folds it
  (or goes up to the parent), Home/End go to the first/last slide, and `Esc` closes the tree;
- the cloud badge appears only where the cloud differs from the parent group's.

## Development and release

```
main.go, internal/provider/   the provider (terraform-plugin-framework, data sources only)
viewer/                       the viewer, embedded in the binary with go:embed
templates/, examples/         the docs index template and an example for every data source
docs/                         generated docs for the Terraform Registry (committed)
examples/shop/                the full demo (`make demo`)
examples/floodwatch/          a multi-cloud demo (`make demo EXAMPLE=floodwatch`)
examples/playcount/           a migration told with styles (`make demo EXAMPLE=playcount`)
tools/                        tfplugindocs and copywrite (a separate go.mod)
```

- `make generate` formats `examples/` and regenerates `docs/` from the provider schema,
  `templates/` and `examples/`. Run it after changing attribute descriptions or examples,
  and commit `docs/`: CI checks that it matches.
- `make examples` runs `terraform apply` on the docs examples, `examples/floodwatch` and
  `examples/playcount` with the local build; CI does the same for Terraform 1.13–1.15.
- `make demo-bundle` builds the demo bundle (see below) into `dist/demo/` with the local build.
- `make lint` = `golangci-lint run` (config in `.golangci.yml`).
- Every colour of the viewer is a CSS custom property of the `:root` block in
  `viewer/viewer.css`. The only other colours are the fixed ones of the presentation
  pointer's artwork (`--art-*`, one block in the same file). `go test ./viewer` fails on a
  colour literal anywhere else.

### Releases

Changes reach `main` only through PRs, and only as squash merges. A release is a
`vX.Y.Z` tag. Nobody tags by hand: the version comes from the titles of the PRs merged
since the last tag. Titles are written as [Conventional Commits](https://www.conventionalcommits.org):

| PR title | Release |
|---|---|
| `feat!: …`, `fix!: …` (any type with `!`), `BREAKING CHANGE: …` | major (minor while the version is 0.x) |
| `feat: …`, `feat(viewer): …` | minor |
| `fix: …`, `perf: …` | patch |
| `build`, `chore`, `ci`, `docs`, `refactor`, `revert`, `style`, `test` | no release |

The first release is `v0.1.0`. When several PRs are merged, the largest bump wins.
Release `1.0.0` is made by hand only (see below).

- **`PR title`** (`.github/workflows/pr-title.yml`) rejects a PR whose title is not a
  Conventional Commits title. It also rejects a PR that changes the provider binary
  (`main.go`, `go.mod`/`go.sum`, `internal/`, `viewer/`; `_test.go` files do not count)
  but has a type that releases nothing: otherwise the change would reach `main` without a tag.
- **`Release`** (`.github/workflows/release.yml`) runs on every push to `main`.
  It creates an annotated tag and writes release notes with the list of PRs into the tag
  message and the GitHub Release. GoReleaser builds and signs the release in the same job.
  There is no separate workflow for the tag: a tag pushed with `GITHUB_TOKEN` does not
  trigger other workflows. If there is nothing to release, the job ends without a tag.
- By hand: Actions → Release → Run workflow. An empty version repeats a normal run.
  A version `X.Y.Z` forces exactly that release (this is how `1.0.0` is made).
  The version of an existing tag publishes that tag again if its build failed.
- Dependabot titles its PRs `fix(deps): …` for the provider's Go modules (they ship in
  the binary, so they release a patch), `build(deps): …` for `tools/` and `ci(deps): …`
  for the actions (`.github/dependabot.yml`).
- The logic lives in `.github/scripts/release.sh`. The tests in `.github/scripts/release_test.sh`
  run on throwaway git repositories with a stub `gh`. They need no network and run in
  CI and locally: `bash .github/scripts/release_test.sh` (the bash 3.2 of macOS works too).
  To see what would happen without tagging: `GITHUB_REPOSITORY=Vydno/terraform-provider-slidive .github/scripts/release.sh tag --dry-run`
  (needs an authenticated `gh`).

### The demo bundle

Every release carries `slidive-demo_<version>.zip`, from which a website can serve the
live demo without running Terraform:

```
manifest.json            version, and for each example: id, title, description, entry
viewer/                  viewer.js, viewer.css
examples/<id>/source/    the Terraform source of the example
examples/<id>/site/      index.html, spec.js, spec.json
LICENSE
```

To serve an example, put the files of `viewer/` and of `examples/<id>/site/` into one
directory: that is the site Terraform built, byte for byte. `entry` is the id of the slide
that opens first; `title` and `description` are those of the diagram and its first slide.

The checksum is in `slidive-demo_<version>.zip.sha256`, in the format of `sha256sum`. It is
not in the signed `SHA256SUMS`, which the Terraform Registry reads as the list of provider
archives.

`make demo-bundle` builds it with `.github/scripts/demo-bundle.sh`. In a release it is
built in a job of its own, which can read the repository and nothing else: building it runs
Terraform and the downloaded `hashicorp/local`, so it is kept away from the signing key and
the token that publishes. The version and checksums of `hashicorp/local` are pinned in
`.github/scripts/demo-bundle.lock.hcl`. To add an example, add its directory to the list in
the script. The script fails if an example draws a block as `generic`, which the provider only
warns about.

### Protecting `main` and the tags

The rules live in `.github/rulesets/` and are applied through the API:

```bash
gh api -X POST repos/Vydno/terraform-provider-slidive/rulesets --input .github/rulesets/main.json
gh api -X POST repos/Vydno/terraform-provider-slidive/rulesets --input .github/rulesets/tags.json
```

To change a rule that already exists, call `gh api -X PUT …/rulesets/<id> --input …`
(`gh api repos/Vydno/terraform-provider-slidive/rulesets` shows the ids).

- `main.json`: `main` cannot be pushed to directly, force-pushed or deleted. Merges go
  only through PRs, only as squash merges, with linear history and all conversations
  resolved. Required checks: `Check PR title`, `Build`, `Docs up to date`,
  `Tests: Terraform 1.13.*`/`1.14.*`/`1.15.*`, `Release script`, `Workflows`.
  These are job names. If you rename a job or change the Terraform matrix, update the
  list in `main.json`.
- `tags.json`: a published `v*` tag cannot be deleted or moved, because the registry has
  already stored its checksums.

Rulesets on private repositories need a paid GitHub plan. This repository is public, so
they work on the organisation's free plan.

### Publishing to the Terraform Registry

GoReleaser builds the release (`.goreleaser.yml`): a zip for every platform,
`SHA256SUMS`, its GPG signature and `terraform-registry-manifest.json` (protocol 6.0).

Once:

1. The repository must be public and named `terraform-provider-slidive`, with the code in `main`.
2. Create a GPG key (RSA or DSA, not ECC): `gpg --full-generate-key`. Give it the
   organisation's identity, `Vydno <admin@vydno.app>`, rather than a personal one: the
   key signs every release of the namespace, and its user ID is public.
3. In Settings → Secrets and variables → Actions, add `GPG_PRIVATE_KEY`
   (`gpg --armor --export-secret-keys <ID>`) and `PASSPHRASE`.
4. Sign in to [registry.terraform.io](https://registry.terraform.io) with GitHub, add the
   public key (`gpg --armor --export <ID>`) for the `vydno` namespace in User Settings →
   Signing Keys, then choose Publish → Provider and pick the repository. The registry
   creates a webhook.

After that, every PR merged into `main` with `feat`/`fix`/`perf` releases itself (see
"Releases"), and the registry picks the release up through the webhook. A published
release cannot be changed: if something is wrong, release a new version. To check the
build without publishing, run `goreleaser release --snapshot --clean --skip=sign,publish`.

## Prototype limitations

- Layout is only the `x`/`y` grid (auto-grid only for levels without groups), and arrows are straight.
- Position is an attribute of a block, so a block reused on several levels stands in
  the same cell everywhere (the example does this with Orders DB and Event bus).
- Arrowheads take the line colour through SVG `context-stroke`
  (Chrome 124+, Firefox, Safari 17.2+).
- No links between different states or projects (an organisation-wide root "table of contents").
- Not optimised for mobile screens (it is aimed at presentations).
