---
page_title: "The viewer"
subcategory: ""
description: |-
  Moving through the generated diagram: keys, zoom, expanding blocks in place, search, the presentation pointer, deep links and tilt.
---

# The viewer

The site that [`slidive_bundle`](../data-sources/bundle.md) builds is a viewer plus your
diagram. It has no dependencies and works both from a web server and from a file on disk.

## Keys

| Key | What it does |
|---|---|
| `Enter` on a block | the same as a click |
| `i` on a block | open its details |
| `E` | expand or collapse everything; on a block with a `detail`, expand that block |
| `Esc` | close the open menu or panel, else go one level up |
| `S` | open or close the slide tree |
| `/` or `Ctrl`/`⌘`+`K` | search |
| `+`, `-`, `0` | zoom in, zoom out, back to 100 % |
| arrow keys | move the canvas when it is zoomed |
| `L` | hide or show the legend |
| `T` | switch between flat and 3D |
| `P` | turn the presentation pointer on or off |

## Moving between levels

Clicking a block that has a `detail` flies the camera into it and shows the next level.
`Esc` or the breadcrumbs go up again. Clicking a block without a `detail`, or the `i` button
of any block, opens a panel with its description, `meta` and [sources](sources.md).

A block with a `link` has an underlined title and a ↗ button. A click, or `Enter`, follows
the link: the camera flies to a neighbouring level, and a far jump uses a short fade. The
details panel offers the same jumps as buttons. See
[Links between slides](links-between-slides.md).

A cloud badge appears only where the cloud differs from that of the surrounding group.

## Expanding a block in place

Instead of leaving the slide, you can open a block where it stands: with its ⊞ button, or
with `E` when the block has the focus. The block grows into a zone that contains its level.
Neighbouring blocks move apart, and arrows that went to the block now go to the frame of
the zone.

- Zones nest, so the whole tree can be opened on one slide and explored by zooming.
- In the header of a zone, ⤢ opens it as a separate slide (`Esc` returns to the expanded
  view) and ⊟ collapses it. Clicking the name opens a panel with the description.
- "Expand all" at the bottom right, or `E` with no block focused, expands or collapses
  everything.

## Slide tree

The button left of the breadcrumbs, or `S`, opens a sidebar with all levels, their nesting
and the number of blocks on each. The current level and the path to it are highlighted, and
a click goes to any level.

Branches fold with the chevron left of the name; the buttons in the header unfold all of
them or fold everything below the first level. The browser remembers what is folded. Going
to a slide inside a folded branch unfolds the path to it.

With the focus in the tree, `↑` and `↓` move through the visible slides, `→` unfolds a
branch or steps into it, `←` folds it or goes up to the parent, `Home` and `End` go to the
first and last slide, and `Esc` closes the tree.

## Search

The box at the top centre lists all blocks of the diagram, grouped by slide. Typed text is
matched against the title, `id`, service, kind, cloud, `meta`, slide name and description.
Matches in the title come first; a match in `meta` or the description shows a snippet.

- `↑` and `↓` select, `Enter` goes to the slide where the block stands and highlights it.
- `Shift`+`Enter`, or ⤢ in the row, opens the block's own slide if it has one.
- `Esc` clears the box, and a second `Esc` closes the list.

Blocks with a `link` are not listed, because they only stand for something else.

## Zoom, pan and minimap

- The mouse wheel, scrolling or a pinch zooms around the cursor, from 50 % to 600 % (more
  on a slide with many expanded blocks). Dragging moves the canvas. Two fingers work on a
  touch screen.
- The `−`, `100%` and `+` buttons are at the bottom right; clicking the percentage returns
  to 100 %.
- Every level opens at 100 %. The canvas cannot be dragged out of the window.
- Past 100 %, a minimap appears in the bottom right corner. Drag its frame, click to move
  the view, or use the wheel over it to zoom around the centre of the view.

## Presentation pointer

The button to the right of the zoom opens a menu with five pointers: Laser (a red dot with
a fading trail), Spotlight (dims everything except a circle around the cursor), Arrow, Hand
and Pointer stick, plus a size from 0.5× to 3×. While a pointer is on, the system cursor is
hidden, but clicks, drags and zoom work as usual. `P` turns the last chosen pointer on and
off, and the browser remembers the choice and the size.

## Legend

The legend in the top right corner shows only the [relation kinds](relation-kinds.md) and
the [group kinds](groups.md) present on the current level.

## Deep links

The address holds the current slide and the blocks expanded on it, so it can be shared,
reloaded and used with the browser's back button. Zoom, tilt and an open panel are not part
of it:

- `index.html#/orders-api` is the slide behind the block `orders-api`. Deeper levels add
  more ids: `#/orders-api/order-service`. These are the ids of the **blocks** you go
  through, not of the layouts.
- `index.html#/!orders-api,orders-api.order-service` is the top slide with two zones
  expanded, one inside the other.

## Tilt

By default every level is seen from straight above, and cards sit exactly in their grid
cells. `tilt` turns a level into an inclined plane that sways slightly with the mouse. It is
an angle in degrees, from `0` (flat) to `75`:

```terraform
data "slidive_layout" "platform" {
  id         = "platform"
  title      = "Shop platform"
  components = [data.slidive_component.orders_api.spec]
  tilt       = 32 # this level only
}
```

```terraform
data "slidive_bundle" "site" {
  root = data.slidive_layout.platform.spec
  tilt = 20 # every level without its own tilt
}
```

The level's own `tilt` wins, then the bundle's, then `0`. A value outside the range is an
error:

```text
tilt 80 must be between 0 (top-down) and 75 degrees
```

While presenting, `T` switches all levels at once: flat levels get a tilt of 32 degrees, and
tilted ones become flat.

## Limitations

The viewer is made for presentations on a computer screen and is not optimised for phones.
