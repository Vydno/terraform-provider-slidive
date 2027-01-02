# Slidive

Terraform provider [`vydno/slidive`](https://registry.terraform.io/providers/Vydno/slidive/latest/docs)
(`terraform-provider-slidive`).

Multi-level, zoomable infrastructure diagrams from Terraform code. Describe blocks, groups
and arrows next to the resources they stand for, and get a static site: click a block, and
the camera flies into it and shows the next level of detail.

<!-- Recorded from examples/shop by `make recording` (first time: `make recording-tools`; needs Node.js and ffmpeg). -->
<a href="docs/assets/demo.mp4">
  <picture>
    <source media="(prefers-reduced-motion: reduce)" srcset="docs/assets/demo-poster.png">
    <img src="docs/assets/demo.webp" width="960" alt="The viewer: a click on a block opens the level inside it, the same block expands in place, a search jumps to a block, and the breadcrumb leads back">
  </picture>
</a>

```
examples/shop/*.tf ──terraform──▶ provider (data sources) ──▶ files map ──local_file──▶ examples/shop/site/
                                                                  (or aws_s3_object)
```

- **The diagram stays close to the code.** A block can take its type, title, region and
  account from the ARN or id of a real resource, on AWS, Azure and GCP.
- **It creates nothing.** The provider has only data sources; a change to the diagram is a
  change to the content of a few files in the plan.
- **The result is plain HTML, CSS and JavaScript** without dependencies. It also opens from disk.

## Quick start

With Terraform ≥ 1.5, from the Terraform Registry:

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

The [quick start guide](docs/guides/quick-start.md) goes from here to a two-level diagram in
the browser.

To see a bigger example, build it from this repository (requires Go ≥ 1.25, Terraform ≥ 1.5
and make):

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

## Documentation

The Terraform Registry shows these pages as they were at each release, so it can be behind `main`.

| Guide | What is in it |
|---|---|
| [Quick start](docs/guides/quick-start.md) | the first diagram, the data sources at a glance, rules for ids |
| [Cloud-neutral types and the catalog](docs/guides/types-and-catalog.md) | `kind`, `service`, `cloud`; deriving them from `ref` and `type`; your own types |
| [Relation kinds](docs/guides/relation-kinds.md) | the seven kinds of arrows and their styles |
| [Groups](docs/guides/groups.md) | nested frames, blocks on the edge, the grid and its checks |
| [Links between slides](docs/guides/links-between-slides.md) | blocks that jump to another slide |
| [Sources](docs/guides/sources.md) | where the facts on the diagram can be checked |
| [The viewer](docs/guides/viewer.md) | navigation, expanding in place, search, zoom, pointer, deep links, tilt |
| [Publishing the site](docs/guides/publishing.md) | the files, S3, what to check before sharing |

Reference: [provider](docs/index.md),
[`slidive_component`](docs/data-sources/component.md),
[`slidive_group`](docs/data-sources/group.md),
[`slidive_relation`](docs/data-sources/relation.md),
[`slidive_layout`](docs/data-sources/layout.md),
[`slidive_style`](docs/data-sources/style.md),
[`slidive_bundle`](docs/data-sources/bundle.md).

## Development and release

```
main.go, internal/provider/   the provider (terraform-plugin-framework, data sources only)
viewer/                       the viewer, embedded in the binary with go:embed
templates/, examples/         the docs index and guide templates; an example for every data source and guide
docs/                         generated docs for the Terraform Registry (committed)
examples/shop/                an online shop on AWS, four levels deep (`make demo`)
examples/floodwatch/          a multi-cloud demo (`make demo EXAMPLE=floodwatch`)
examples/playcount/           a migration told with styles (`make demo EXAMPLE=playcount`)
tools/                        tfplugindocs and copywrite (a separate go.mod)
```

- `make generate` formats `examples/` and regenerates `docs/` from the provider schema,
  `templates/` and `examples/`. Run it after changing attribute descriptions or examples,
  and commit `docs/`: CI checks that it matches.
- `make examples` runs `terraform apply` on the docs examples, `examples/shop`,
  `examples/floodwatch` and `examples/playcount` with the local build; CI does the same for
  Terraform 1.13–1.15. In the last three, every slide, block and zone needs a description and
  every arrow a label: `.github/scripts/check-example.sh` counts them and fails on a gap.
- `make demo-bundle` builds the demo bundle (see below) into `dist/demo/` with the local build.
- `make lint` = `golangci-lint run` (config in `.golangci.yml`).
- Every colour of the viewer is a CSS custom property of the `:root` block in
  `viewer/viewer.css`. The only other colours are the fixed ones of the presentation
  pointer's artwork (`--art-*`, one block in the same file). `go test ./viewer` fails on a
  colour literal anywhere else.
- The guides are written in `templates/guides/`. Their HCL lives in `examples/guides/<guide>/`
  and is included with `tffile`, so `make examples` applies it.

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
