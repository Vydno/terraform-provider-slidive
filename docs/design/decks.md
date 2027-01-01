# Decks: an ordered sequence of slides

Status: proposal for issue #13. Tickets built from it: #16, #19, #20, #21, #23.

Today a built site has one root slide and depth only. A deck adds order: several
top-level slides, paged through like an ordinary presentation, where each slide may be a
whole drill-down tree. The typical deck is a few lead-in slides, then the main
architecture slide.

References to the code are to `main` at `8c7a8fb`. "Tried" marks what a throwaway
prototype of the provider and the viewer showed; it was built on `89ee30c`, was not
repeated on later code, and none of it is in this repository.

Three words are used strictly:

- **slide**: one of the ordered top-level items of a deck. (The present README also calls
  every level a slide.)
- **level**: one layout inside a slide's tree.
- **root site**: a site built with `root`, as today.

## Owner choices

**All ten are open.** None has been taken by the owner yet, and #13 stays open until they
are. Each has a baseline that the rest of this document assumes so that it can be read as
one design; a different answer changes the sections that build on it.

| # | Question | Baseline | Alternative, and what it changes |
|---|---|---|---|
| 1 | What does "byte-identical" cover for a root site? | `spec.js`, `spec.json` and `index.html`. `viewer.js` and `viewer.css` get new code that a root site never runs. | All five files: ship today's viewer unchanged for root sites and a second one for decks. Every viewer fix is then made twice, or root sites stop getting them. |
| 2 | Where is a deck declared? | `slides` on `slidive_bundle`, exactly one of `slides` and `root`. | A `slidive_deck` data source passed to the bundle. One more data source to learn; worth it only if a deck gets many settings of its own or one deck goes into several bundles. |
| 3 | How is a text slide written? | A data source, `slidive_text`, whose `spec` goes into `slides`. | An object written inside `slides`. Shorter for one slide, but every item becomes an object with a "one of" rule, and diagram slides get wordier too. |
| 4 | What does "next" do deep inside a slide? | Goes to the next slide from any depth. | First climbs one level per press. Safer against a stray press, but leaving a slide three levels deep takes four presses. |
| 5 | How does a slide look when paged back to? | Top level, zones closed, always the same. | As it was left. Handy in a discussion, but the picture then depends on what was clicked before. |
| 6 | Which keys page? | `PageDown`/`PageUp` always; `→`/`←` too while the slide is not zoomed. Expanding one block usually zooms in, and then `→` pans instead of paging; see [Keys](#keys). | `PageDown`/`PageUp` only. No key with two meanings, but a presenter's first guess, `→`, does nothing. |
| 7 | What does `Esc` do on a slide's top level? | Nothing, as today. | Opens the slide tree as an overview. `Esc` then no longer only means "back" or "close". |
| 8 | How is a slide named in the address? | By id: `#/~platform/orders-api`. | By number: `#/~2/orders-api`. Shorter, but reordering the deck silently sends old links elsewhere. |
| 9 | A root site becomes a deck: what do its old links open? | The same place, in the first slide that has it. | The first slide of the deck. Saves about five lines in `resolve`, and breaks links already shared. |
| 10 | Scenes (#21)? | Defer. | Build after #19, about 450 lines. See [Scenes](#scenes). |

## Declaring a deck

```hcl
data "slidive_bundle" "deck" {
  title  = "Shop platform review"
  slides = [
    data.slidive_text.intro.spec,
    data.slidive_layout.platform.spec,
    data.slidive_text.next.spec,
  ]
}
```

**`slidive_bundle`**

| Attribute | Change |
|---|---|
| `slides` | New. Optional list of strings, in order. Each is the `spec` of a `slidive_layout` (diagram slide) or a `slidive_text` (text slide). |
| `root` | Was required, becomes optional. Exactly one of `root` and `slides` must be set. |
| `title` | Default for a deck: the first slide's title. |
| `tilt` | Unchanged; applies to diagram slides. |

Mixing two kinds of slide in one list is no problem for Terraform. Every `spec` is a
string holding a typed envelope (`encode`/`decode`, `model.go` 131-154), so `slides` is a
plain list of strings and the provider reads the kind from the envelope. Tried with
Terraform 1.15.8. `concat` and conditional lists work as they do for `components`.

**`slidive_text`** (new)

| Attribute | |
|---|---|
| `id` | Required, same pattern as other ids (`slugRe`, `model.go` 105). |
| `title` | Required, not blank. |
| `body` | Optional, the Markdown subset of the description panel. |
| `sources` | Optional, as elsewhere. |
| `spec` | Computed. |

A diagram slide needs no wrapper: its id and title are the layout's.

**Checks at plan time**

- Both or neither of `root` and `slides` set: an error naming the two.
- `slides = []`: an error. A deck of one slide is allowed.
- An item that is neither a layout nor a text: an error at that list index, naming what
  was passed.
- Two slides with the same id: an error with both positions.
- Every diagram slide passes the checks a root passes today (`walk`, `bundle.go` 69-84).
  `walk` starts at depth 0 for each slide, so the nesting limit of 32 (`maxDepth`,
  `bundle.go` 13) is per slide, not for the deck.
- Two different layouts with one id anywhere in the deck are an error; see [Ids](#ids).
- Links resolve; see [Links](#links).
- Decks only: two styles with the same `name` and different `css` are an error. The
  viewer makes one CSS class per name (`injectStyles`, `viewer.js` 147-162), so today the
  last one silently wins, and a deck joins layouts from separate modules. A root site
  keeps building as it does now. #33 is to settle the same clash for every site; if it is
  done first, its rule applies and this check is dropped.

Open question: a limit on the number of slides. None is proposed. Every slide's whole tree
is in `spec.js`, and the slide tree and the search index are built for all slides at
start-up, so the cost grows with the deck; it has not been measured.

## Ids

- **Slide ids** are unique in the deck.
- **Block and group ids** stay unique within one layout only. The address carries the
  slide and the path, so `web` on two slides is not a conflict.
- **Layout ids** name one layout in the whole deck. The same id on two slides, at any
  depth, must be the same layout.

The last rule is the one a site has today, run over more roots. `collectSlides`
(`bundle.go` 92-128) walks the whole site and refuses a second, different layout with an id
already used, whether or not a link names it. "The same" means equal content, nested
layouts included (`sameJSON`, `bundle.go` 173-177): one layout may be the detail of several
blocks, and two separately written layouts with equal content count as one
(`TestLayoutIDsUnique`, `bundle_test.go` 115-186). For a deck the check visits every slide
with one shared table of ids.

- The same layout can be a slide of its own and the `detail` of a block on another slide,
  without a second copy in HCL. The spec does hold it twice, as it already does for a
  layout used by two blocks.
- The error must name the slide. Today it says "the root layout" or "the detail of
  component … in layout …" (`bundle.go` 118, 124), which does not tell two slides apart.
- The cost: slides from separate modules that both call a layout `network` do not build
  together until one is renamed. The per-slide search index below could live with such a
  pair; a link from a third slide could not, because it names a layout by id alone.

## Spec

A root site keeps version 1 and today's shape, with no new key. A deck is version 2,
with `slides` in place of `root`:

```go
type siteDoc struct {
    Version   int      `json:"version"` // 1 with root, 2 with slides
    Title     string   `json:"title"`
    Generator string   `json:"generator"`
    Tilt      *float64 `json:"tilt,omitempty"`
    Root      *Layout  `json:"root,omitempty"`
    Slides    []Slide  `json:"slides,omitempty"`
}

type Slide struct {
    ID      string   `json:"id"`
    Type    string   `json:"type"`              // "diagram" | "text"
    Title   string   `json:"title,omitempty"`   // text
    Body    string   `json:"body,omitempty"`    // text
    Sources []Source `json:"sources,omitempty"` // text
    Layout  *Layout  `json:"layout,omitempty"`  // diagram
}
```

`id` is written for diagram slides too, equal to `layout.id`, so a reader of `spec.json`
finds every slide the same way.

| Viewer | Spec | Result |
|---|---|---|
| new | 1, or no version | Root site, as today. |
| new | 2 | Deck. |
| new | above 2, or an unknown slide type | A message that the spec needs a newer viewer. |
| today's | 2 | "spec.js is missing or empty", because it only looks for `root` (`viewer.js` 12-15). |

The viewer and the spec are built together, so a mismatch needs a partial upload or a
stale cache. Today's viewer never reads `version`: a spec marked 99 is drawn as usual.

## Compatibility of root sites

Whole-site byte identity cannot survive any change to the viewer: `BuildSite` copies
`viewer.js` and `viewer.css` from the binary into every site (`bundle.go` 58-64). What
the baseline of choice 1 promises instead:

| File | Same as the previous release? |
|---|---|
| `spec.js`, `spec.json` | Yes. |
| `index.html` | Yes, as far as decks are concerned: the viewer creates the deck controls itself, and only for a deck. |
| `viewer.js`, `viewer.css` | No, new code. |

Tried: with the provider changed as above and the viewer untouched, all five files of the
shop example equal `prebuilt-site/`.

Behaviour is kept by one rule: a root site has no slide marker anywhere. Its addresses,
folding memory, keys and page contents stay as they are, and the paging keys are not
registered.

## Address

| Site | Form |
|---|---|
| Root | `#/<block>/<block>!<zones>`, unchanged |
| Deck | `#/~<slide>/<block>/<block>!<zones>` |

`~` cannot start an id, so a slide is never mistaken for a block, and
`encodeURIComponent` leaves it as it is.

How a deck reads an address:

1. `~id` names a slide: open it, then follow the path as today. `resolve`
   (`viewer.js` 1437-1446) stops at the first unknown block and `canonical` (1450-1453)
   shortens the address.
2. No `~`, but a path or zones (a link from before the site was a deck): open the first
   diagram slide on which all of the path and all of the zones exist.
3. Anything else, including an empty address and an unknown `~id`: the first slide.

A root site given a deck address opens its root, because `~platform` is not a block.

Tried in headless Chrome, on the example below and on the shop example:

| Site | Opened | Became |
|---|---|---|
| Deck | (empty) | `#/~intro` |
| Deck | `#/~platform!orders-api` | the same, zone open |
| Deck | `#/orders-api` | `#/~platform/orders-api` |
| Deck | `#/~gone/orders-api` | `#/~intro` |
| Root | `#/orders-api`, `#/!orders-api` | the same |
| Root | `#/~platform/orders-api` | `#/` |

Rule 2 was tried for paths, not for an address with zones only.

### How it fits the viewer

The least invasive way found is to make `~id` the first element of the id path. `idsOf`
(1424) returns `['~platform', 'orders-api']` in a deck and `['orders-api']` in a root
site. Everything keyed by that path then separates slides by itself: `openMem`, `openFor`,
`markTree`, `goLink`, `spotNow`, the folding keys.

Four places need care:

- `sync` (1465) and `goTo` (948) compare `comp` to find the common level. The top frame's
  `comp` is `null` on every slide, so two slides look equal there. The slide must be
  compared first; if it differs, replace the picture (`jump`, 1155) instead of calling
  `zoomOut`.
- `SPEC.root` is read by `buildTree`, `TREE_KEY`, `SLIDES`, `INDEX`, `resolve`,
  `renderHud` and the start-up code. Each needs the list of slides.
- "Next" must count from the address, not from `stack`. While an animation runs, `sync`
  only notes that something is pending, so two quick presses counted from `stack` would
  move one slide.
- `goTo` (946-962) writes the address only after its fade, so a second press during the
  fade would still read the old one. Paging must set the address first and let the fade
  run as part of `sync`.

The prototype did this in about 40 changed lines, without the controls or styling.

## Paging

### Keys

What the keys do today:

| Where focus is | Taken |
|---|---|
| Anywhere, unless listed below | `/`, `Ctrl`/`⌘`+`K`, `T`, `L`, `S`, `P`, `E`, `Esc`, `Backspace` (page body only), `+` `=` `-` `_` `0` |
| Same, slide zoomed | the four arrows pan |
| A card | `Enter`, `Space`, `i`, `E` |
| A group label or zone title | `Enter`, `Space` |
| Slide tree | the four arrows, `Home`, `End`; not `E`, `P`, zoom or panning |
| Details panel | not `S`, `P`, `E`, zoom or panning; the browser scrolls it |
| Search box | everything; it stops the event |
| Pointer menu | the arrows and `Esc`; it stops everything else |

(`viewer.js` 462-467, 1035-1056, 1830-1845, 2027-2037, 2043-2094.)

So on an unzoomed slide `→` and `←` are free outside the tree, and `PageDown` and
`PageUp` are free everywhere. Tried: on an unzoomed slide none of them does anything today.

| Key | Deck action | Where |
|---|---|---|
| `PageDown` / `PageUp` | next / previous | everywhere except the search box and the pointer menu |
| `→` / `←` | next / previous | not zoomed, and focus outside the tree, the panel and inputs |

- `PageDown` and `PageUp` are what most presentation remotes send, so they must work
  whatever has focus, the tree and the panel included. Both can still be scrolled with
  the wheel, and the panel with `↑`/`↓`.
- When zoomed, the arrows keep panning. `0` returns to 100 %.
- Expanding one block in place usually leaves the slide zoomed: the camera frames the new
  zone (`morph`, 1346-1357). The review of #30 measured 254 % for `orders-api` on the shop
  example. From then on `→` pans and does not page until `0` is pressed or the block is
  closed again. "Expand all" over several blocks, and a page loaded with zones in its
  address, show the slide at 100 %, so there `→` still pages. Open question, part of
  choice 6: whether a presenter can live with that difference.
- With `Ctrl`, `⌘` or `Alt` held the keys are left to the browser (`Alt`+`←` is Back).
- `Space` stays out: on a focused card it opens the block, so it would sometimes page and
  sometimes drill. `Home` and `End` stay out too; the tree has them.
- The first and last slides stop; there is no wrap-around.

### On screen

A pill at the bottom centre: `‹  2 / 5  ›`.

- The arrows are buttons, disabled at the ends. Their tooltips name the slide they lead to.
- The counter is a button that opens the slide tree.
- Zoom sits bottom right and changes width when "Expand all" hides; the caption sits
  bottom left and may be 560 px wide. So the pill is centred, and in a deck the caption is
  limited to what is left of it.
- With the slide tree open, the drawing and the caption move right of it on windows wider
  than 900 px (`reserveTree`, 927-930; `viewer.css` 749-751), so the pill is centred on the
  drawing, not on the window. Open question for #16: at 900 px and below the tree lies over
  the drawing, and the pill must not end up under it.
- At 640 px and below the caption takes the whole bottom row and zoom moves to the top
  (`viewer.css` 655-661), so the pill cannot share that row. Where it goes is open, for
  #16; the README says the viewer is not optimised for mobile screens, so usable is enough.
- The hint line gains `PgDn next` in a deck.

### Depth, Back and Esc

- Paging opens a slide at its top level, at 100 %, with zones closed. It also forgets the
  zones remembered (`openMem`) for the slide being left, at all its levels.
- The browser's Back button is different on purpose. Every move is an entry in the
  history, so Back returns to the exact address, depth and zones included. Tried: page
  away from `#/~platform/orders-api`, press Back, and the same level opens.
- `Esc` keeps its order: close the pointer menu, the panel, the tree; then go up. On a
  slide's top level it does nothing. It never moves to another slide, also not after a
  link brought the reader there; Back does that.
- The change of slide is the short fade that far jumps use today (`goTo`, 952-960), after
  the address is set, and a plain cut under `prefers-reduced-motion`. No flight: the
  camera move means "deeper".

## The rest of the viewer

| Part | Today | In a deck |
|---|---|---|
| Slide tree | One tree from `SPEC.root` (`buildTree`, 834) | The slides in order, numbered, each with its tree. A text slide is a leaf without a block count. "Collapse all" leaves the list of slides. |
| Folding memory | `slidive.tree.folded:` + root title (824) | `slidive.deck.folded:` + deck title, so a deck and a root site with one title do not overwrite each other. Two decks with one title still would: #43 reports this for root sites, and the deck key follows whatever it decides. |
| Breadcrumbs | Root title, then block titles (`renderHud`, 1491) | The slide's number and title, then block titles. The first crumb goes to the slide's top level. |
| Page title | Level and site title | Slide or level title, then deck title. |
| Search | Each layout id once, from the root down (`INDEX`, 1689) | Each layout id once **per slide**. The place shown with a hit starts with the slide's number and title. Text slides are entries too, matched by title and body; a pick opens the slide. |
| Minimap | A copy of the current picture when zoomed (`ensureCopy`, 738) | No change. |
| Legend, `E`, `T`, `L`, `P` | Per level; `T` for all levels | No change on diagram slides. |

Indexing per slide matters: by layout id alone, a level used on two slides would be found
only on the first.

## Links

`link` keeps its form, `{ layout, component }`, and may point into any slide of the deck.
An id names one layout in the whole deck ([Ids](#ids)), so which layout is meant is never in
doubt. That layout may be drawn in several places, and the order below picks the one to
open. It is the same in the provider and in the viewer:

1. **The slide the block is on**, if the layout is there: the shallowest place, as in a
   root site today (`SLIDES`, 968-979).
2. **The other slides**, if it is not. A layout that is itself a slide comes first, then
   the shallowest place, then deck order.
3. **Nowhere**: an error listing the layouts of the deck, as `checkLinks` (`bundle.go`
   132-171) does for a site.

Own slide first means that adding a slide cannot redirect a link inside another one. (It
can still fail the plan, if it brings a different layout under an id already used.) The
cost: `linkOf` (984) must be told which slide the block is on. Its callers, `buildSlot`
(406) and `openPanel` (1590), already have the path.

- A tab to another slide shows that slide's number before the name: `2 · Orders API`.
- A text slide cannot be a target. `link.layout` names a layout, and a lead-in slide has
  no block to stand for. It can be added later without changing what exists.

## Text slides

A text slide is drawn as a flat sheet on the same plane as a diagram: 1120 px wide, at
least 630 px high, taller if the text needs it. Fitting, zoom, panning, the minimap and
the pointer then work without a second code path, and too much text visibly shrinks, as
on any slide.

- It needs its own small tree object (size, no blocks). `geom` (182) cannot take a layout
  without blocks.
- The sheet shows the title, the body and, if there are sources, the "Slide sources"
  button. The caption, the legend and "Expand all" are hidden. `T` does not tilt it.
- Colours come from the theme's tokens only.
- Open question for #20: the font sizes and the line length on the sheet. #20 asks for
  large type and a bounded line length, and a line across all 1120 px would be too long.
  Both are set in the sheet's own pixels and shrink with it: at a window 390 px wide the
  sheet is drawn at about a third of its size.
- The body goes through `md` (129-143): paragraphs, `- ` lists, `code`, bold. Input is
  escaped first, so anything else appears as typed. Two limits to state in the docs: a
  list needs a blank line before it, and links are not made clickable (use `sources`).
  #35 is to remove the first one; if it is done before #20, state only the second.

## Scenes

A scene is a slide that shows another slide's tree at a given place with given zones
open, so a deck can walk through one architecture step by step.

**Verdict: defer.**

For:

- The viewer is close to it. A place plus open zones is what an address already holds,
  and `sync` already flies between two such places within one tree.
- The spec would hold the tree once.

Against:

- The owner's case does not need it. Lead-in slides that end at the main diagram are
  covered by text and diagram slides, and the presenter opens the tree by clicking.
- Part of it comes free. A layout can be both a slide and a `detail`, so "the platform,
  then the Orders API" is `slides = [platform.spec, orders_api.spec]`. What is missing is
  the flight between them and preset zones.
- It blurs what a slide is. One place would have two addresses, and there is no obvious
  answer for the counter, the tree and the address once the presenter drills on from a
  scene.

Nothing here blocks it: a third slide type, `"scene"`, with `of`, `path` and `open`, would
fit the list, the spec and the address. Reopen it when somebody has presented a real deck
and missed it.

## Worked example

A lead-in, a diagram with one level below it, and a closing slide.

```hcl
data "slidive_text" "intro" {
  id    = "intro"
  title = "Why we split the shop"
  body  = <<-MD
    One deploy used to take down **everything**.

    - checkout and catalogue now ship separately
    - orders own their data
  MD
}

data "slidive_component" "handlers" {
  id    = "handlers"
  title = "HTTP handlers"
  kind  = "service"
}

data "slidive_layout" "orders" {
  id         = "orders"
  title      = "Orders API internals"
  components = [data.slidive_component.handlers.spec]
}

data "slidive_component" "web" {
  id    = "web"
  title = "Web shop"
  kind  = "service"
}

data "slidive_component" "orders_api" {
  id     = "orders-api"
  title  = "Orders API"
  kind   = "service"
  detail = data.slidive_layout.orders.spec # the next level, as today
}

data "slidive_relation" "web_orders" {
  from  = data.slidive_component.web.id
  to    = data.slidive_component.orders_api.id
  label = "REST"
}

data "slidive_layout" "platform" {
  id         = "platform"
  title      = "Shop platform"
  components = [data.slidive_component.web.spec, data.slidive_component.orders_api.spec]
  relations  = [data.slidive_relation.web_orders.spec]
}

data "slidive_text" "next" {
  id    = "next-steps"
  title = "Next steps"
  body  = "Move payments out of the monolith."
}

data "slidive_bundle" "deck" {
  title = "Shop platform review"
  slides = [
    data.slidive_text.intro.spec,
    data.slidive_layout.platform.spec,
    data.slidive_text.next.spec,
  ]
}
```

The `spec.json` below is the prototype provider's output for it, unedited:

```json
{
  "version": 2,
  "title": "Shop platform review",
  "generator": "terraform-provider-slidive",
  "slides": [
    {
      "id": "intro",
      "type": "text",
      "title": "Why we split the shop",
      "body": "One deploy used to take down **everything**.\n\n- checkout and catalogue now ship separately\n- orders own their data\n"
    },
    {
      "id": "platform",
      "type": "diagram",
      "layout": {
        "id": "platform",
        "title": "Shop platform",
        "components": [
          {
            "id": "web",
            "title": "Web shop",
            "kind": "service"
          },
          {
            "id": "orders-api",
            "title": "Orders API",
            "kind": "service",
            "detail": {
              "id": "orders",
              "title": "Orders API internals",
              "components": [
                {
                  "id": "handlers",
                  "title": "HTTP handlers",
                  "kind": "service"
                }
              ],
              "groups": [],
              "relations": []
            }
          }
        ],
        "groups": [],
        "relations": [
          {
            "from": "web",
            "to": "orders-api",
            "label": "REST",
            "kind": "sync"
          }
        ]
      }
    },
    {
      "id": "next-steps",
      "type": "text",
      "title": "Next steps",
      "body": "Move payments out of the monolith."
    }
  ]
}
```

Addresses: `#/~intro`, `#/~platform`, `#/~platform/orders-api`, `#/~platform!orders-api`
(the same level opened in place), `#/~next-steps`.

## Out for now

- **Speaker notes.** Everything in the spec ships with the site, so notes would be
  readable by anyone who can open it. They also need the presenter window to be of use.
- **Presenter window.** Two windows would have to stay in step, also from `file://`,
  where browsers restrict that. A separate piece of work.
- **PDF export.** It needs an answer to which depths and zones become pages, and a
  rendering path without the camera.
- **Also out:** automatic advance, slide transitions to choose from, swiping (one finger
  pans today), and links to text slides.

## Changes to the build tickets

### #16 ordered slides, next and previous

- **Byte identity.** "The shop example's built files are byte-identical" cannot be met by
  a PR that changes the viewer. Replace with: "`spec.js`, `spec.json` and `index.html` of
  the shop example are byte-identical to the previous release's; `viewer.js` and
  `viewer.css` differ." (Choice 1.)
- **Scope, provider.** Name it: `slides` on `slidive_bundle`, `root` optional, exactly one
  of them; spec version 2; the checks above, with the layout-id one over the whole deck and
  the style-name one unless #33 is done. Only layouts are accepted until #20.
- **Scope, viewer.** The slide tree, `SLIDES`, search and `injectStyles` are built from
  `SPEC.root` at start-up, so a deck does not start until they take a list. That minimum
  belongs here; #19 keeps numbering, per-slide search and links across slides.
- **Links.** Here a link must resolve within its own slide, so `checkLinks` runs per slide
  while the layout-id check runs over the deck. Links across slides are #19.
- **Depth.** Add: zones are closed as well, while the browser's Back restores depth and
  zones.
- **Acceptance.** Add: two quick presses of `PageDown` move two slides; `→` pans when
  zoomed; an address without `~` opens the matching slide.
- **Pager.** Add: its place at 640 px and below, and with the slide tree open, is decided
  here ([On screen](#on-screen)).
- **`make examples`** applies `examples/provider`, `examples/data-sources`,
  `examples/floodwatch` and `examples/playcount` (`Makefile` 36-46), not `examples/shop`. A
  small deck of this ticket's own goes into `examples/data-sources`, or into a directory
  that is added to that list. The shop's deck is #23.
- **Browser tests.** A headless harness exists: `tools/demo-recording` drives the built shop
  site with a pinned `playwright-core`, and the "Demo recording script" job runs it through
  `make recording-check` (`test.yml` 106-128). It plays one fixed storyboard with the clock
  stopped and has no test cases. Baseline: #16 reuses its pinned browser and its installation
  (`make recording-tools`) and adds the paging tests beside the storyboard, not inside it.

### #19 tree, search, minimap, links

- **Minimap.** Nothing to do; drop it from the title.
- **Search.** Say that it is indexed per slide and that text slides are entries.
- **Links.** Add the resolution order, own slide first, and that text slides are not
  targets. "The stand-in tab names that slide" becomes: the slide's number, then the name
  shown today. Check it with #29 (long names on the tab).
- **Folding.** Name the new key, `slidive.deck.folded:` + deck title, or what #43 puts in
  place of the title if it is done first.
- **Breadcrumbs.** "The slide's place in the deck" is its number and title in the first
  crumb.

### #20 text slides

- **Name it.** `slidive_text` with `id`, `title`, `body`, `sources`, `spec`.
- **Layout.** Replace "laid out for a projector" with the sheet above: 1120 px wide,
  fitted like a diagram, caption and legend hidden, never tilted. Keep "large type, bounded
  line length" as the requirement; the numbers are chosen and stated in that PR.
- **Markdown.** Add #35 as related: both use `md`, and it changes what the docs must say
  about lists.
- **Themes.** "Reads in all three themes" needs #14 and #17, which are not among its
  dependencies. Add them, or ask for the themes that exist when it is merged.
- **Search and the tree.** If #19 is merged first, #20 adds the search entry and the leaf
  in the tree; otherwise #19 does. Say which.

### #21 scenes

- Close it as deferred, with the reason in [Scenes](#scenes) and that section as the
  starting point for reopening. If the owner keeps scenes in, it must also depend on #19
  and first settle the open question on address, counter and tree.

### #23 example deck, guide, demo bundle

- **Where the example lives.** A deck that leads to the shop's tree should be a second
  `slidive_bundle` in `examples/shop/main.tf`, written to its own directory. A separate
  example would have to copy about 500 lines of HCL.
- **CI.** "`make examples` and CI apply the deck": CI does as soon as the deck is in
  `examples/shop/main.tf`. It applies that example through `make demo-bundle` (`test.yml`
  100, for each Terraform version) and `make recording-check` (`test.yml` 128). `make
  examples` does not (`Makefile` 36-46): add the shop to its list, or reduce the acceptance
  line to CI. All of them look only at `site/`, so a check of the deck's own output has to
  be added.
- **Demo bundle.** #15 is done, and `.github/scripts/demo-bundle.sh` cannot pack a deck.
  This ticket changes the script and the manifest:
  - It makes one entry per example directory and copies only that directory's `site/`
    (lines 76-100). The shop then has two built sites, so an entry must be per site.
    Unchanged, it would leave the deck out without a word.
  - It reads `.root.id` and `.root.description` from `spec.json` (lines 102-106). A deck has
    no `root`, so once the script is pointed at one the filter fails and no bundle is built.
    That would stop the release too: its "Publish" job needs the "Demo bundle" job
    (`release.yml` 118).
  - `entry` is the id of the slide that opens first (README, "The demo bundle"). For a deck
    that is the first slide's id, `.slides[0].id`, without `~`. An empty address opens it.
  - `description` must be one line of text, and a deck has none: `slidive_bundle` has no such
    attribute, and the body of a lead-in slide is Markdown of several lines. Baseline: the
    script holds one line for the deck, written next to its entry in the list of examples.
    Open question: whether `slidive_bundle` should get a `description` instead.
- **Touches.** Add `.github/scripts/demo-bundle.sh`, `README.md` (its section on the bundle)
  and, for the points above, `Makefile` and `.gitignore` (the second output directory).
  `.goreleaser.yml` needs no change: it attaches the archive by name (lines 65-66).
- **Guide.** Its list of controls should cover the arrows when zoomed, and Back compared
  with "previous".
- **Scenes** are not mentioned if #21 is closed.
