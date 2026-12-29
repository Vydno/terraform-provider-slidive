/* Slidive viewer: zoomable multi-level diagrams.
 * Reads window.SLIDIVE_SPEC (spec.js, produced by the Terraform provider) and
 * renders each layout as a tilted 3D plane of cards, group frames and arrows.
 * Clicking a card that has a `detail` layout flies the camera into it and
 * reveals the next level. Navigation state lives in the URL hash:
 * #/<component-id>/<component-id>/...
 * No dependencies; classic script so it works from file://. */
(function () {
  'use strict';

  var SPEC = window.SLIDIVE_SPEC;
  if (!SPEC || !SPEC.root) {
    document.body.textContent = 'spec.js is missing or empty — run terraform apply first.';
    return;
  }

  // ------------------------------------------------------------ constants
  var CARD_W = 224, CARD_H = 140, GAP_X = 116, GAP_Y = 104, PAD = 84;
  // Canvas tilt in degrees: layout.tilt, else slidive_bundle.tilt, else 0 (straight top-down).
  var DEFAULT_TILT = SPEC.tilt != null ? SPEC.tilt : 0;
  var PREVIEW_TILT = 32;   // what T shows for levels that are flat
  var flipTilt = false;    // viewer toggle (T): flat <-> tilted for every level
  var GP = 26;   // group frame padding (sides, bottom)
  var GT = 48;   // group frame padding on top (room for the label)
  var SEP = 40;  // minimum space between frames of neighbouring cells
  var ZPAD = 28;  // a block expanded in place: inner padding around its level
  var ZHEAD = 50; // ... and the header strip above it
  var reduceMotion = window.matchMedia('(prefers-reduced-motion: reduce)').matches;
  var DUR = reduceMotion ? 1 : 950;
  document.documentElement.style.setProperty('--dur', DUR + 'ms');

  // Provider-neutral component kinds; the concrete service ("RDS", "Azure SQL") comes from the spec.
  // Its colour is the theme token --kind-<kind> in viewer.css.
  function kindColor(kind) { return 'var(--kind-' + safe(kind) + ', var(--kind-generic))'; }
  var CLOUD = dict({ aws: 'AWS', azure: 'Azure', gcp: 'GCP', cloudflare: 'Cloudflare', k8s: 'K8s' });
  var ICON = dict({
    service: '<rect x="3" y="4" width="18" height="16" rx="3"/><path d="M7 9h10M7 13h6"/>',
    database: '<ellipse cx="12" cy="6" rx="7" ry="3"/><path d="M5 6v12c0 1.7 3.1 3 7 3s7-1.3 7-3V6M5 12c0 1.7 3.1 3 7 3s7-1.3 7-3"/>',
    queue: '<rect x="2.5" y="8" width="5" height="8" rx="1"/><rect x="9.5" y="8" width="5" height="8" rx="1"/><rect x="16.5" y="8" width="5" height="8" rx="1"/>',
    storage: '<path d="M4 7l8-4 8 4-8 4-8-4zM4 12l8 4 8-4M4 17l8 4 8-4"/>',
    user: '<circle cx="12" cy="8" r="4"/><path d="M4 21c1.5-4 4.5-6 8-6s6.5 2 8 6"/>',
    external: '<circle cx="12" cy="12" r="9"/><path d="M3 12h18M12 3c2.6 3 2.6 15 0 18M12 3c-2.6 3-2.6 15 0 18"/>',
    gateway: '<path d="M3 21V10l9-6 9 6v11"/><path d="M8 21v-7h8v7M12 14v7"/>',
    function: '<path d="M6 4h3l9 16M12.5 11L6 20"/>',
    cache: '<path d="M13 2L4 14h7l-1 8 9-12h-7z"/>',
    cdn: '<circle cx="12" cy="12" r="3"/><circle cx="4" cy="5" r="2"/><circle cx="20" cy="5" r="2"/><circle cx="4" cy="19" r="2"/><circle cx="20" cy="19" r="2"/><path d="M5.6 6.4l4.2 3.6M18.4 6.4l-4.2 3.6M5.6 17.6l4.2-3.6M18.4 17.6l-4.2-3.6"/>',
    dns: '<rect x="3" y="4" width="18" height="6" rx="1.5"/><rect x="3" y="14" width="18" height="6" rx="1.5"/><path d="M7 7h.01M7 17h.01M12 10v4"/>',
    security: '<path d="M12 3l8 3v6c0 4.5-3.4 8.3-8 9-4.6-.7-8-4.5-8-9V6z"/><path d="M9 12l2 2 4-4"/>',
    loadbalancer: '<circle cx="12" cy="5" r="2.5"/><circle cx="5" cy="19" r="2.5"/><circle cx="12" cy="19" r="2.5"/><circle cx="19" cy="19" r="2.5"/><path d="M12 7.5v9M11 9l-5 7.5M13 9l5 7.5"/>',
    generic: '<rect x="4" y="4" width="16" height="16" rx="4"/>'
  });
  // Predefined connection types (kind of slidive_relation), in legend order.
  var REL = [
    ['sync', 'request / response'], ['async', 'event / message'], ['data', 'data read / write'],
    ['stream', 'stream / replication'], ['network', 'network path'], ['dependency', 'depends on'],
    ['control', 'deploy / control']
  ];
  // Predefined group looks (kind of slidive_group).
  var GROUP = dict({
    account: 'account', region: 'region', zone: 'availability zone', network: 'network', subnet: 'subnet',
    resource_group: 'resource group', cluster: 'cluster', boundary: 'trust boundary', external: 'external', generic: 'group'
  });

  var viewport = document.getElementById('viewport');
  var crumbs = document.getElementById('crumbs');
  var caption = document.getElementById('caption');
  var legend = document.getElementById('legend');
  var panel = document.getElementById('panel');
  var zoomUi = document.getElementById('zoom');

  var stack = [];      // frames: {layout, comp}; stack[0].comp === null (root)
  var view = null;     // rendered current level: {lens, scene, rig, plane, geom, layout, zoom}
  var busy = false, pending = false, uid = 0;

  // -------------------------------------------------------------- helpers
  function arr(x) { return x || []; }
  // A lookup table, optionally filled from a literal. It has no prototype: a
  // plain {} already "has" constructor, toString, ... and would answer for a
  // block or slide with such an id. Tables looked up by anything from the spec,
  // the address or the browser's storage are made with it.
  function dict(entries) { return Object.assign(Object.create(null), entries); }
  function el(tag, cls, text) {
    var e = document.createElement(tag);
    if (cls) e.className = cls;
    if (text != null) e.textContent = text;
    return e;
  }
  function svgEl(tag, attrs) {
    var e = document.createElementNS('http://www.w3.org/2000/svg', tag);
    for (var k in attrs) e.setAttribute(k, attrs[k]);
    return e;
  }
  function wait(ms) { return new Promise(function (r) { setTimeout(r, ms); }); }
  function reflow(e) { void e.getBoundingClientRect(); }
  function safe(name) { return String(name).replace(/[^a-z0-9_-]/gi, ''); }
  function styleClass(style) { return style ? ' st-' + safe(style.name) : ''; }
  function cloudName(c) { return CLOUD[c] || c; }
  // "public Subnet", "VNet", "private subnet" ...
  function groupLabel(g) { return (g.exposure ? g.exposure + ' ' : '') + (g.service || GROUP[g.kind] || g.kind); }
  // Cloud badge text, or '' when it would repeat what the context already says
  // (same cloud as the enclosing group, or the label already names the cloud).
  function cloudBadge(item, label, parentCloud) {
    if (!item.cloud || item.cloud === parentCloud) return '';
    var name = cloudName(item.cloud);
    return label.toLowerCase().indexOf(name.toLowerCase()) >= 0 ? '' : name;
  }
  function groupClass(g) { return 'g-' + safe(g.kind) + (g.exposure ? ' x-' + safe(g.exposure) : ''); }
  function firstPara(md) { return (md || '').split(/\n\s*\n/)[0].replace(/[`*]/g, '').replace(/^- /gm, '').trim(); }

  // Every group of a layout, depth-first: [{g, depth, parent}]
  function flatGroups(layout) {
    var out = [];
    (function walk(gs, depth, parent) {
      arr(gs).forEach(function (g) {
        out.push({ g: g, depth: depth, parent: parent });
        walk(g.groups, depth + 1, g);
      });
    })(layout.groups, 0, null);
    return out;
  }
  // Every component of a layout: top level + group members + boundary components.
  function flatComps(layout) {
    var out = arr(layout.components).slice();
    flatGroups(layout).forEach(function (n) { out = out.concat(arr(n.g.components), arr(n.g.boundary)); });
    return out;
  }

  // Tiny, safe markdown: paragraphs, "- " lists, `code`, **bold**. Text is escaped first.
  function md(text) {
    var esc = String(text || '').replace(/[&<>"']/g, function (c) {
      return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c];
    });
    var inline = function (s) {
      return s.replace(/`([^`]+)`/g, '<code>$1</code>').replace(/\*\*([^*]+)\*\*/g, '<strong>$1</strong>');
    };
    return esc.split(/\n\s*\n/).map(function (block) {
      var lines = block.trim().split('\n');
      if (lines.every(function (l) { return /^\s*- /.test(l); })) {
        return '<ul>' + lines.map(function (l) { return '<li>' + inline(l.replace(/^\s*- /, '')) + '</li>'; }).join('') + '</ul>';
      }
      return '<p>' + inline(lines.map(function (l) { return l.trim(); }).join(' ')) + '</p>';   // soft wraps are spaces, as in Markdown
    }).join('');
  }

  // Collect slidive_style blocks into one stylesheet. CSS comes from the
  // diagram author's own Terraform code; it is inserted as text, not HTML.
  function injectStyles(root) {
    var rules = dict();
    function take(s) { if (s) rules[safe(s.name)] = s.css; }
    (function walk(l) {
      take(l.style);
      arr(l.relations).forEach(function (r) { take(r.style); });
      flatGroups(l).forEach(function (n) { take(n.g.style); });
      flatComps(l).forEach(function (c) { take(c.style); if (c.detail) walk(c.detail); });
    })(root);
    var css = Object.keys(rules).map(function (n) {
      return '.st-' + n + ', svg .rel.st-' + n + ' {' + rules[n] + '}';
    }).join('\n');
    var tag = el('style');
    tag.textContent = css;
    document.head.appendChild(tag);
  }

  // ------------------------------------------------------------- geometry
  function addCell(b, p) {
    if (!b) return { x0: p.x, y0: p.y, x1: p.x, y1: p.y };
    return { x0: Math.min(b.x0, p.x), y0: Math.min(b.y0, p.y), x1: Math.max(b.x1, p.x), y1: Math.max(b.y1, p.y) };
  }
  function unionBox(b, o) { return o ? addCell(addCell(b, { x: o.x0, y: o.y0 }), { x: o.x1, y: o.y1 }) : b; }
  function unionRect(a, b) {
    if (!a) return { x: b.x, y: b.y, w: b.w, h: b.h };
    var x = Math.min(a.x, b.x), y = Math.min(a.y, b.y);
    return { x: x, y: y, w: Math.max(a.x + a.w, b.x + b.w) - x, h: Math.max(a.y + a.h, b.y + b.h) - y };
  }

  // Grid cells -> pixels. Gaps between columns/rows grow with the number of
  // group frames that end/start there, so nested frames never collide.
  // Group frames wrap their members; boundary components pull the frame edge
  // through their centre (they sit "on" the border). A block expanded in
  // place is bigger than a card (`sizes`): its column and row widen to fit
  // it, and the cards sharing them stay centred in the wider track.
  function geom(layout, sizes, pad) {
    var comps = flatComps(layout), groups = flatGroups(layout);
    sizes = sizes || dict();
    if (pad == null) pad = PAD;
    function size(id) { return sizes[id] || { w: CARD_W, h: CARD_H }; }
    var cols = Math.max(1, Math.ceil(Math.sqrt(comps.length)));
    var cell = dict();
    comps.forEach(function (c, i) {
      cell[c.id] = { x: c.x != null ? c.x : i % cols, y: c.y != null ? c.y : Math.floor(i / cols) };
    });

    var foot = dict();  // group id -> {interior, full} in grid units
    (function walk(gs) {
      arr(gs).forEach(function (g) {
        walk(g.groups);
        var interior = null;
        arr(g.components).forEach(function (c) { interior = addCell(interior, cell[c.id]); });
        arr(g.groups).forEach(function (k) { interior = unionBox(interior, foot[k.id].full); });
        var full = interior;
        arr(g.boundary).forEach(function (b) { full = addCell(full, cell[b.id]); });
        foot[g.id] = { interior: interior, full: full };
      });
    })(layout.groups);

    var lp = dict(), rp = dict(), tp = dict(), bp = dict();
    function bump(m, k, v) { m[k] = (m[k] || 0) + v; }
    groups.forEach(function (n) {
      var i = foot[n.g.id].interior;
      if (!i) return;
      bump(lp, i.x0, GP); bump(rp, i.x1, GP); bump(tp, i.y0, GT); bump(bp, i.y1, GP);
    });
    var xs = Object.keys(cell).map(function (k) { return cell[k].x; });
    var ys = Object.keys(cell).map(function (k) { return cell[k].y; });
    var minX = Math.min.apply(null, xs), maxX = Math.max.apply(null, xs);
    var minY = Math.min.apply(null, ys), maxY = Math.max.apply(null, ys);
    var colW = dict(), rowH = dict();
    comps.forEach(function (c) {
      var s = size(c.id), p = cell[c.id];
      colW[p.x] = Math.max(colW[p.x] || CARD_W, s.w);
      rowH[p.y] = Math.max(rowH[p.y] || CARD_H, s.h);
    });
    var colX = dict(), rowY = dict(), acc = 0, c;
    for (c = minX; c <= maxX; c++) {
      colX[c] = acc;
      acc += (colW[c] || CARD_W) + Math.max(GAP_X, (rp[c] || 0) + (lp[c + 1] || 0) + SEP);
    }
    acc = 0;
    for (c = minY; c <= maxY; c++) {
      rowY[c] = acc;
      acc += (rowH[c] || CARD_H) + Math.max(GAP_Y, (bp[c] || 0) + (tp[c + 1] || 0) + SEP);
    }

    var rects = dict(), frames = [];
    comps.forEach(function (c) {
      var s = size(c.id), p = cell[c.id];
      rects[c.id] = { x: colX[p.x] + ((colW[p.x] || CARD_W) - s.w) / 2,
        y: rowY[p.y] + ((rowH[p.y] || CARD_H) - s.h) / 2, w: s.w, h: s.h };
    });
    var owner = dict();  // component id -> owning group
    (function walk(gs, depth, parent) {
      var outers = [];
      arr(gs).forEach(function (g) {
        var r = null;
        arr(g.components).concat(arr(g.boundary)).forEach(function (c) { owner[c.id] = g; });
        arr(g.components).forEach(function (c) { r = unionRect(r, rects[c.id]); });
        walk(g.groups, depth + 1, g).forEach(function (o) { r = unionRect(r, o); });
        r = { x: r.x - GP, y: r.y - GT, w: r.w + 2 * GP, h: r.h + GT + GP };
        arr(g.boundary).forEach(function (b) {
          var br = rects[b.id], cx = br.x + br.w / 2, cy = br.y + br.h / 2;
          if (cx < r.x) { r.w += r.x - cx; r.x = cx; }
          if (cx > r.x + r.w) r.w = cx - r.x;
          if (cy < r.y) { r.h += r.y - cy; r.y = cy; }
          if (cy > r.y + r.h) r.h = cy - r.y;
        });
        var outer = r;
        arr(g.boundary).forEach(function (b) { outer = unionRect(outer, rects[b.id]); });
        rects[g.id] = r;
        frames.push({ g: g, depth: depth, rect: r, parent: parent });
        outers.push(outer);
      });
      return outers;
    })(layout.groups, 0, null);

    // shift everything so the drawing starts at the padding
    var all = null;
    Object.keys(rects).forEach(function (k) { all = unionRect(all, rects[k]); });
    Object.keys(rects).forEach(function (k) { rects[k].x += pad - all.x; rects[k].y += pad - all.y; });
    var maxDepth = frames.reduce(function (m, f) { return Math.max(m, f.depth + 1); }, 0);
    return { W: all.w + 2 * pad, H: all.h + 2 * pad, rects: rects, frames: frames, maxDepth: maxDepth, owner: owner };
  }

  // A level with some of its blocks expanded in place, each one a zone that
  // holds the level it opens, laid out the same way (recursively). Paths in
  // `open` run from the slide: 'orders-api', 'orders-api.order-service'.
  function layoutTree(layout, open, path) {
    var sizes = dict(), kids = dict();
    flatComps(layout).forEach(function (c) {
      var p = path.concat(c.id);
      if (!c.detail || !open[p.join('.')]) return;
      var k = layoutTree(c.detail, open, p);
      kids[c.id] = k;
      sizes[c.id] = { w: k.W, h: k.H + ZHEAD };
    });
    var g = geom(layout, sizes, path.length ? ZPAD : PAD);
    return { layout: layout, path: path, geom: g, kids: kids, W: g.W, H: g.H };
  }
  // Where a block or zone of the slide sits on the plane, nested ones included.
  function rectOf(t, path) {
    var ox = 0, oy = 0;
    for (var i = 0; ; i++) {
      var r = t.geom.rects[path[i]];
      if (i === path.length - 1) return { x: ox + r.x, y: oy + r.y, w: r.w, h: r.h };
      ox += r.x;
      oy += r.y + ZHEAD;
      t = t.kids[path[i]];
    }
  }

  // Point where the segment from rect r's centre towards (tx,ty) leaves r (+margin).
  function exitPoint(r, tx, ty, margin) {
    var cx = r.x + r.w / 2, cy = r.y + r.h / 2, dx = tx - cx, dy = ty - cy;
    var t = Math.min((r.w / 2 + margin) / (Math.abs(dx) || 1e-9), (r.h / 2 + margin) / (Math.abs(dy) || 1e-9));
    return { x: cx + dx * t, y: cy + dy * t };
  }
  function contains(r, x, y) { return x > r.x && x < r.x + r.w && y > r.y && y < r.y + r.h; }

  // ------------------------------------------------------------ rendering
  function groupZ(depth) { return 2 + Math.min(depth, 5) * 2; }

  function arrowMarker(svg) {
    var id = 'arrow' + (++uid);
    var marker = svgEl('marker', { id: id, viewBox: '0 0 10 10', refX: 9, refY: 5, markerWidth: 8, markerHeight: 8, orient: 'auto-start-reverse' });
    marker.appendChild(svgEl('path', { d: 'M0 0L10 5L0 10z', fill: 'context-stroke' }));  // arrow takes the line colour
    var defs = svgEl('defs');
    defs.appendChild(marker);
    svg.appendChild(defs);
    return 'url(#' + id + ')';
  }

  // Arrows of one level. update() redraws them for other block rectangles,
  // which is how they follow the blocks while those open or close in place.
  function buildLinks(layout, g) {
    var svg = svgEl('svg', { 'class': 'links' });
    svg.style.transform = 'translateZ(' + (groupZ(g.maxDepth) + 2) + 'px)';
    var arrow = arrowMarker(svg);
    var items = arr(layout.relations).map(function (rel) {
      var kind = 'k-' + safe(rel.kind || 'sync');
      var path = svgEl('path', { 'class': 'rel ' + kind + styleClass(rel.style), 'marker-end': arrow });
      if (rel.bidirectional) path.setAttribute('marker-start', arrow);
      svg.appendChild(path);
      var text = null;
      if (rel.label) {
        text = svgEl('text', { 'text-anchor': 'middle', 'class': 'rl ' + kind });
        text.textContent = rel.label;
        svg.appendChild(text);
      }
      return { rel: rel, path: path, text: text };
    });
    function update(rectOfId, W, H) {
      svg.setAttribute('width', W);
      svg.setAttribute('height', H);
      svg.setAttribute('viewBox', '0 0 ' + W + ' ' + H);
      items.forEach(function (it) {
        var a = rectOfId(it.rel.from), b = rectOfId(it.rel.to), show = !!(a && b), p1, p2;
        if (show) {
          var acx = a.x + a.w / 2, acy = a.y + a.h / 2, bcx = b.x + b.w / 2, bcy = b.y + b.h / 2;
          show = !contains(a, bcx, bcy) && !contains(b, acx, acy);  // e.g. group -> its own member
          p1 = exitPoint(a, bcx, bcy, 8);
          p2 = exitPoint(b, acx, acy, 12);
        }
        it.path.style.display = show ? '' : 'none';
        if (it.text) it.text.style.display = show ? '' : 'none';
        if (!show) return;
        it.path.setAttribute('d', 'M' + p1.x.toFixed(1) + ' ' + p1.y.toFixed(1) + 'L' + p2.x.toFixed(1) + ' ' + p2.y.toFixed(1));
        if (it.text) {
          it.text.setAttribute('x', ((p1.x + p2.x) / 2).toFixed(1));
          it.text.setAttribute('y', ((p1.y + p2.y) / 2 - 7).toFixed(1));
        }
      });
    }
    update(function (id) { return g.rects[id]; }, g.W, g.H);
    return { svg: svg, update: update };
  }

  function buildGroup(f, ids, levelCloud) {
    var g = f.g, r = f.rect;
    var box = el('div', 'group ' + groupClass(g) + styleClass(g.style));
    box.style.cssText = 'left:' + r.x + 'px;top:' + r.y + 'px;width:' + r.w + 'px;height:' + r.h + 'px;' +
      'transform:translateZ(' + groupZ(f.depth) + 'px)';
    var label = el('div', 'glabel');
    label.tabIndex = 0;
    label.setAttribute('role', 'button');
    label.setAttribute('aria-label', g.title + ' — details');
    var badge = cloudBadge(g, groupLabel(g), f.parent ? f.parent.cloud : levelCloud);
    label.appendChild(el('span', 'gkind', (badge ? badge + ' · ' : '') + groupLabel(g)));
    label.appendChild(el('span', 'gtitle', g.title));
    var open = function (e) { e.stopPropagation(); openPanel(g, ids, true); };
    label.addEventListener('click', open);
    label.addEventListener('keydown', function (e) { if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); open(e); } });
    box.appendChild(label);
    return box;
  }

  // Icon/colour follow the neutral kind; the text shows the concrete service
  // when known ("RDS"), plus a small cloud badge.
  function cardHead(c, isGroup, parentCloud) {
    var kind = el('div', 'kind');
    if (isGroup) {
      groupClass(c).split(' ').forEach(function (k) { kind.classList.add(k); });
      kind.appendChild(el('span', 'gdot'));
      kind.appendChild(el('span', 'klabel', groupLabel(c)));
    } else {
      kind.style.setProperty('--accent', kindColor(c.kind));
      kind.innerHTML = '<svg viewBox="0 0 24 24" aria-hidden="true">' + (ICON[c.kind] || ICON.generic) + '</svg>';
      var label = el('span', 'klabel', c.service || c.kind);
      if (c.service) label.title = c.kind;
      kind.appendChild(label);
    }
    var badge = cloudBadge(c, isGroup ? groupLabel(c) : (c.service || c.kind), parentCloud);
    if (badge) kind.appendChild(el('span', 'cloud', badge));
    return kind;
  }

  function buildSlot(c, r, ids, parentCloud) {
    var link = linkOf(c);
    var slot = el('div', 'slot' + (c.detail ? ' has-detail' : '') + (link ? ' linked' : ''));
    slot.dataset.id = c.id;
    slot.style.cssText = 'left:' + r.x + 'px;top:' + r.y + 'px;width:' + r.w + 'px;height:' + r.h + 'px;' +
      '--accent:' + kindColor(c.kind);
    // .hit stays flat on the floor: hover/click keep working while the card lifts
    slot.appendChild(el('div', 'hit'));
    slot.appendChild(el('div', 'shadow'));
    if (c.detail) {
      slot.appendChild(el('div', 'sheet s2'));
      slot.appendChild(el('div', 'sheet s1'));
    }

    var card = el('div', 'card' + styleClass(c.style));
    card.tabIndex = 0;
    card.setAttribute('role', 'button');
    card.setAttribute('aria-label', c.title + (c.detail ? ' — zoom in' : link ? ' — ' + link.go.text : ' — details'));
    // A block linked to one on another slide wears that slide's name as a tab
    // on its top edge; the tab opens the slide with the block picked out.
    if (link && link.tab) {
      var tab = el('button', 'via');
      tab.type = 'button';
      tab.title = 'Show on the ' + link.tab.label + ' slide';
      tab.setAttribute('aria-label', 'Show ' + c.title + ' on the ' + link.tab.label + ' slide');
      tab.innerHTML = '<svg viewBox="0 0 16 16" aria-hidden="true">' + TOOL.up + '</svg>';
      tab.appendChild(el('span', 'vlabel', link.tab.label));
      tab.addEventListener('click', function (e) { e.stopPropagation(); goLink(link.tab.ids, link.tab.spot); });
      card.appendChild(tab);
    }
    card.appendChild(cardHead(c, false, parentCloud));
    card.appendChild(el('div', 'title', c.title));
    if (c.description) card.appendChild(el('div', 'desc', firstPara(c.description)));

    var foot = el('div', 'foot');
    foot.appendChild(c.detail ? el('span', 'inside', '⤢ ' + flatComps(c.detail).length + ' inside')
      : link ? el('span', 'inside', link.go.spot ? '↗ show on slide' : '↗ open slide') : el('span'));
    var tools = el('span', 'tools');
    var expand = function () { setOpen(relKey(ids.concat(c.id)), true); };
    if (c.detail) tools.appendChild(toolButton('expand', 'Expand ' + c.title + ' here', 'Expand here (E)', expand));
    var follow = link && function () { goLink(link.go.ids, link.go.spot); };
    if (link) tools.appendChild(toolButton('go', link.go.text, link.go.text + ' (Enter)', follow));
    var info = el('button', 'info', 'i');
    info.type = 'button';
    info.title = 'Details';
    info.setAttribute('aria-label', 'Details of ' + c.title);
    info.addEventListener('click', function (e) { e.stopPropagation(); openPanel(c, ids); });
    tools.appendChild(info);
    foot.appendChild(tools);
    card.appendChild(foot);

    var activate = function () {
      if (c.detail) navigate(ids.concat(c.id));
      else if (follow) follow();
      else openPanel(c, ids);
    };
    slot.addEventListener('click', activate);
    card.addEventListener('keydown', function (e) {
      if (e.target !== card) return;
      if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); activate(); }
      if (e.key === 'i') { e.preventDefault(); openPanel(c, ids); }
      if ((e.key === 'e' || e.key === 'E') && c.detail) { e.preventDefault(); e.stopPropagation(); if (!busy) expand(); }
    });
    slot.appendChild(card);
    return slot;
  }

  var TOOL = {
    expand: '<rect x="2.5" y="2.5" width="11" height="11" rx="2.5"/><path d="M8 5.5v5M5.5 8h5"/>',
    collapse: '<rect x="2.5" y="2.5" width="11" height="11" rx="2.5"/><path d="M5.5 8h5"/>',
    slide: '<path d="M9.5 2.5h4v4M13.5 2.5 9 7M6.5 13.5h-4v-4M2.5 13.5 7 9"/>',
    up: '<path d="M6 3.5 2.5 7 6 10.5"/><path d="M2.5 7h7a4 4 0 0 1 4 4v1.5"/>',
    go: '<path d="M7 3.5H4A1.5 1.5 0 0 0 2.5 5v7A1.5 1.5 0 0 0 4 13.5h7a1.5 1.5 0 0 0 1.5-1.5V9"/><path d="M9.5 2.5h4v4M13.5 2.5 8 8"/>'
  };
  function toolButton(icon, label, title, act) {
    var b = el('button', 'tool');
    b.type = 'button';
    b.title = title;
    b.setAttribute('aria-label', label);
    b.innerHTML = '<svg viewBox="0 0 16 16" aria-hidden="true">' + TOOL[icon] + '</svg>';
    b.addEventListener('click', function (e) { e.stopPropagation(); if (!busy) act(); });
    return b;
  }

  // A block expanded in place: a frame with the block's header and, below it,
  // the level it opens, drawn at full size.
  function buildZone(c, r, t, ids, cloud, lift, want, out) {
    var key = t.path.join('.'), here = ids.concat(t.path.slice(0, -1));
    var zone = el('div', 'zone');
    zone.dataset.id = c.id;
    zone.dataset.key = key;
    zone.style.cssText = 'left:' + r.x + 'px;top:' + r.y + 'px;width:' + r.w + 'px;height:' + r.h + 'px;' +
      'transform:translateZ(' + lift + 'px);--accent:' + kindColor(c.kind);
    var frame = el('div', 'zframe' + styleClass(c.style));
    zone.appendChild(frame);
    var head = el('div', 'zhead');
    head.appendChild(cardHead(c, false, cloud));
    var title = el('div', 'ztitle', c.title);
    title.tabIndex = 0;
    title.setAttribute('role', 'button');
    title.setAttribute('aria-label', c.title + ' — details');
    var details = function (e) { e.stopPropagation(); openPanel(c, here); };
    title.addEventListener('click', details);
    title.addEventListener('keydown', function (e) {
      if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); details(e); }
    });
    head.appendChild(title);
    var tools = el('div', 'ztools');
    tools.appendChild(toolButton('slide', 'Open ' + c.title + ' as a slide', 'Open as a slide', function () { navigate(ids.concat(t.path)); }));
    tools.appendChild(toolButton('collapse', 'Collapse ' + c.title, 'Collapse', function () { setOpen(key, false); }));
    head.appendChild(tools);
    zone.appendChild(head);
    var body = el('div', 'zbody');
    body.style.width = t.W + 'px';
    body.style.height = t.H + 'px';
    zone.appendChild(body);
    var level = renderLevel(body, t, ids, c.cloud || cloud, want, out);
    return { el: zone, frame: frame, head: head, body: body, level: level };
  }

  function plain(key, c, t) { return t.kids[c.id] ? { zone: true } : { card: true }; }

  // Draw one level into `box` (the plane, or the body of a zone) and return
  // what it drew, which the expand/collapse animation then moves. `want`
  // says whether a block shows as a card, a zone or, while it opens or
  // closes, both.
  function renderLevel(box, t, ids, cloud, want, out) {
    var g = t.geom, here = ids.concat(t.path);
    var L = { path: t.path, t: t, groups: dict(), cards: dict(), zones: dict(), links: null };
    out.push(L);
    g.frames.slice().sort(function (a, b) { return a.depth - b.depth; }).forEach(function (f) {
      var e = buildGroup(f, here, cloud);
      e.dataset.key = t.path.concat(f.g.id).join('.');
      L.groups[f.g.id] = e;
      box.appendChild(e);
    });
    L.links = buildLinks(t.layout, g);
    box.appendChild(L.links.svg);
    var lift = groupZ(g.maxDepth) + 4;  // zones float over this level's frames and arrows, under its cards
    flatComps(t.layout).forEach(function (c) {
      var own = g.owner[c.id], cl = own ? own.cloud : cloud, key = t.path.concat(c.id).join('.');
      var w = want(key, c, t);
      if (w.zone) {
        L.zones[c.id] = buildZone(c, g.rects[c.id], t.kids[c.id], ids, cl, lift, want, out);
        box.appendChild(L.zones[c.id].el);
      }
      if (w.card) {
        var slot = buildSlot(c, g.rects[c.id], here, cl);
        slot.dataset.key = key;
        L.cards[c.id] = slot;
        box.appendChild(slot);
      }
    });
    return L;
  }

  function sizePlane(plane, W, H) {
    plane.style.width = W + 'px';
    plane.style.height = H + 'px';
    plane.style.marginLeft = -W / 2 + 'px';
    plane.style.marginTop = -H / 2 + 'px';
  }

  function buildView(layout, ids, open) {
    open = open || [];
    var t = layoutTree(layout, toSet(open), []);
    var scene = el('div', 'scene'), rig = el('div', 'rig'), plane = el('div', 'plane' + styleClass(layout.style));
    sizePlane(plane, t.W, t.H);
    plane.appendChild(el('div', 'floor'));
    renderLevel(plane, t, ids, undefined, plain, []);
    rig.appendChild(plane);
    scene.appendChild(rig);
    // The lens holds the reader's own zoom and pan. It wraps the scene, so it
    // magnifies the rendered picture without changing the perspective.
    var lens = el('div', 'lens');
    lens.appendChild(scene);
    return { lens: lens, scene: scene, rig: rig, plane: plane, tree: t, geom: t.geom, layout: layout, ids: ids,
      open: open.slice(), zoom: { z: 1, x: 0, y: 0 }, rev: 0 };
  }

  function tiltOf(v) {
    var t = v.layout.tilt != null ? v.layout.tilt : DEFAULT_TILT;
    return flipTilt ? (t === 0 ? PREVIEW_TILT : 0) : t;
  }

  // What shows slide path `rel` on view v: its card or zone, or the card of
  // the closest enclosing block when that one is not expanded.
  function shownEl(v, rel) {
    var found = null;
    for (var i = 1; i <= rel.length; i++) {
      var e = v.plane.querySelector(':is(.slot, .zone)[data-key="' + CSS.escape(rel.slice(0, i).join('.')) + '"]');
      if (!e) break;
      found = { el: e, path: rel.slice(0, i), zone: e.classList.contains('zone') };
      if (!found.zone) break;
    }
    return found;
  }
  // The screen rectangle a level grows from or shrinks into, and the scale
  // that lines it up: a card's face, or the body of a zone, which already
  // shows that very level at full size.
  function portal(v, src) {
    var body = src.zone && src.el.querySelector('.zbody');
    var box = unlens(v, (body || src.el.querySelector('.card')).getBoundingClientRect());
    return { box: box, scale: body ? box.width / body.offsetWidth : 0 };
  }

  // ------------------------------------------------------------- camera
  // Every transform uses the same function list so CSS can interpolate it.
  // The translate comes first and is in screen pixels. Interpolated next to
  // the scale, it moves a zoom target along a straight line to the centre;
  // with the translate inside the scale the target first swings out towards
  // the edge of the screen and only comes back at the very end.
  function setT(v, rx, s, tx, ty, animate) {
    v.plane.classList.toggle('no-anim', !animate);
    v.plane.style.transform = 'translate(' + tx + 'px,' + ty + 'px) rotateX(' + rx + 'deg) scale(' + s + ')';
  }
  // Width taken by the legend on the right. The viewport animates to it, so
  // sizes are worked out from this target instead of the viewport's current width.
  var reserved = 0, reservedLeft = 0;
  function fit(v) { return fitWH(v, v.geom.W, v.geom.H); }
  function fitWH(v, W, H) {
    var tilt = Math.cos(tiltOf(v) * Math.PI / 180);
    return Math.min((innerWidth - reserved - reservedLeft) * 0.92 / W, (innerHeight - 170) / (H * tilt), 1.35);
  }
  // The legend sits top-right; keep the drawing out from under it.
  var legendOn = true;
  function reserveLegend() {
    var show = legendOn && legend.childNodes.length > 0;
    legend.classList.toggle('off', !show);
    reserved = show && innerWidth > 640 ? legend.offsetWidth + 30 : 0;
    viewport.style.right = reserved + 'px';
  }
  function rest(v, animate) {
    v.scene.classList.toggle('flat', tiltOf(v) === 0);
    if (tiltOf(v) === 0) v.rig.style.transform = '';
    setT(v, tiltOf(v), fit(v), 0, 0, animate);
    if (v === view) scheduleMinimap();
  }
  // Close-up on one card: flat, centred, and big enough to cover the window.
  // The drawing is centred in the viewport, which stops short of the legend on
  // the right (and of the slide tree on the left), so the card needs the
  // difference in extra width to reach the farther edge.
  function focus(v, path, animate) {
    var g = v.geom, r = rectOf(v.tree, path);
    var s = Math.max((innerWidth + Math.abs(reserved - reservedLeft)) / r.w, innerHeight / r.h) * 1.04;
    setT(v, 0, s, -s * (r.x + r.w / 2 - g.W / 2), -s * (r.y + r.h / 2 - g.H / 2), animate);
  }
  // A whole level drawn flat inside a screen rectangle: the card it opens
  // from, or at `scale` over the zone that already shows it.
  function inside(v, box, animate, scale) {
    var g = v.geom, c = viewport.getBoundingClientRect();
    var s = scale || Math.min(box.width / g.W, box.height / g.H) * 0.9;
    setT(v, 0, s, box.left + box.width / 2 - (c.left + c.width / 2),
      box.top + box.height / 2 - (c.top + c.height / 2), animate);
  }

  // --------------------------------------------------------------- lens
  // Free zoom and pan on top of the camera: translate(x, y) scale(z) on the
  // lens, origin at the viewport's top-left. z = 1 is the camera's fitted
  // size. Every level opens at z = 1, and drilling in or out first eases the
  // lens back to 1 together with the camera move.
  var ZMIN = 0.5, ZMAX = 6, ZSTEP = 1.25;
  function setLens(v, z, x, y, how) {
    var w = viewport.clientWidth, h = viewport.clientHeight;
    z = clampZ(z, v);
    if (Math.abs(z - 1) < 0.01) z = 1;
    // keep the middle of the window over the drawing, so it cannot get lost
    var b = v === view && z !== 1 ? levelBox(v) : { x: 0, y: 0, w: w, h: h };
    x = Math.min(w / 2 - z * b.x, Math.max(w / 2 - z * (b.x + b.w), x));
    y = Math.min(h / 2 - z * b.y, Math.max(h / 2 - z * (b.y + b.h), y));
    if (z === 1 && Math.abs(x) < 0.5 && Math.abs(y) < 0.5) x = y = 0;
    v.lens.classList.toggle('anim', how === 'anim' && !reduceMotion);
    v.lens.classList.toggle('fly', how === 'fly' && !reduceMotion);
    v.lens.style.transform = z === 1 && !x && !y ? '' :
      'translate(' + x.toFixed(1) + 'px,' + y.toFixed(1) + 'px) scale(' + z.toFixed(4) + ')';
    v.zoom = { z: z, x: x, y: y };
    if (z !== 1) v.rig.style.transform = '';  // the parallax sway would be magnified too
    if (v === view) renderZoom();
  }
  // A slide with many blocks expanded fits the window small, so the limit
  // grows until a block can be shown at twice its own size.
  function zmaxFor(f) { return Math.max(ZMAX, 2 / f); }
  function clampZ(z, v) { return Math.min(zmaxFor(fit(v)), Math.max(ZMIN, z)); }
  function zoomed(v) { return v.zoom.z !== 1 || v.zoom.x !== 0 || v.zoom.y !== 0; }
  // Scale by `factor` and move so the content under viewport point (px, py)
  // ends up under (qx, qy): the same point for zooming, moved for panning.
  function lensMove(factor, px, py, qx, qy, how) {
    if (!view || busy) return;
    var o = view.zoom, k = clampZ(o.z * factor, view) / o.z;
    setLens(view, o.z * k, qx - k * (px - o.x), qy - k * (py - o.y), how);
  }
  function zoomBy(factor) {
    var w = viewport.clientWidth / 2, h = viewport.clientHeight / 2;
    lensMove(factor, w, h, w, h, 'anim');
  }
  function panBy(dx, dy, how) { lensMove(1, 0, 0, dx, dy, how); }
  function resetLens(v, how) { if (zoomed(v)) setLens(v, 1, 0, 0, how); }
  // A drill starts with the new level under the same lens as the old one and
  // then eases both lenses back to 1 together. The two levels stay one
  // picture, so the card and the level inside it still move as one.
  function shareLens(from, to) { resetLens(from, 'fly'); resetLens(to, 'fly'); }
  // A screen rectangle with the lens taken off: where it is in the level's
  // own (fitted) picture.
  function unlens(v, r) {
    var o = v.zoom, c = viewport.getBoundingClientRect();
    return { left: c.left + (r.left - c.left - o.x) / o.z, top: c.top + (r.top - c.top - o.y) / o.z,
      width: r.width / o.z, height: r.height / o.z };
  }
  function renderZoom() {
    var z = view ? view.zoom.z : 1;
    document.body.classList.toggle('magnified', z > 1);  // the drawing now runs under the HUD
    zoomUi.querySelector('[data-zoom="fit"]').textContent = Math.round(z * 100) + '%';
    zoomUi.querySelector('[data-zoom="out"]').disabled = z <= ZMIN;
    zoomUi.querySelector('[data-zoom="in"]').disabled = !view || z >= zmaxFor(fit(view)) - 1e-6;
    updateMinimap();
  }

  // ------------------------------------------------------------ minimap
  // While magnified: a small copy of the level as it looks at 100%, with a
  // frame over the part the window shows. Drag the frame to move around, or
  // press anywhere else on the map to glide there (and keep dragging).
  var minimap = document.getElementById('minimap');
  var mmWorld = minimap.querySelector('.mm-world'), mmView = minimap.querySelector('.mm-view');
  var mm = { view: null, key: '', box: null, k: 1, queued: false, drag: null };
  function scheduleMinimap() {
    if (mm.queued) return;
    mm.queued = true;
    requestAnimationFrame(function () { mm.queued = false; updateMinimap(); });
  }
  // The copy takes the camera's target from the inline style, so it is right
  // even while the real camera is still moving there. Its floor, measured at
  // full size, is where the drawing sits at 100%: the map is cropped to it
  // and the lens keeps the middle of the window inside it.
  function ensureCopy(v) {
    var W = viewport.clientWidth, H = viewport.clientHeight;
    var key = [W, H, v.plane.style.transform, v.scene.className, v.rev].join('|');
    if (mm.view === v && mm.key === key) return;
    var copy = v.scene.cloneNode(true);
    copy.style.opacity = '';
    copy.style.transition = '';
    copy.querySelector('.rig').style.transform = '';
    copy.querySelectorAll('[id]').forEach(function (n) { n.removeAttribute('id'); });  // arrows still resolve to the real markers
    mmWorld.replaceChildren(copy);
    mmWorld.style.width = W + 'px';
    mmWorld.style.height = H + 'px';
    var was = mmWorld.style.transform;
    mmWorld.style.transform = 'none';
    var wr = mmWorld.getBoundingClientRect(), fr = (copy.querySelector('.floor') || copy.querySelector('.plane')).getBoundingClientRect();
    mmWorld.style.transform = was;
    var pad = 0.04 * Math.max(fr.width, fr.height);
    mm.box = { x: fr.left - wr.left - pad, y: fr.top - wr.top - pad, w: fr.width + 2 * pad, h: fr.height + 2 * pad };
    mm.view = v;
    mm.key = key;
  }
  function levelBox(v) { ensureCopy(v); return mm.box; }
  function updateMinimap() {
    var was = minimap.classList.contains('on'), on = !!view && view.zoom.z > 1;
    minimap.classList.toggle('on', on);
    if (!on) return;
    ensureCopy(view);
    var b = mm.box, o = view.zoom, W = viewport.clientWidth, H = viewport.clientHeight;
    var k = Math.min(Math.min(220, innerWidth * 0.4) / b.w, Math.min(200, innerHeight * 0.3) / b.h);
    mm.k = k;
    mmWorld.style.transform = 'translate(' + (-b.x * k).toFixed(1) + 'px,' + (-b.y * k).toFixed(1) + 'px) scale(' + k.toFixed(5) + ')';
    minimap.style.width = Math.round(b.w * k) + 'px';
    minimap.style.height = Math.round(b.h * k) + 'px';
    // the frame glides with the lens, except when the map has only just appeared
    minimap.classList.toggle('anim', was && view.lens.classList.contains('anim'));
    mmView.style.width = (W / o.z * k).toFixed(1) + 'px';
    mmView.style.height = (H / o.z * k).toFixed(1) + 'px';
    mmView.style.transform = 'translate(' + ((-o.x / o.z - b.x) * k).toFixed(1) + 'px,' + ((-o.y / o.z - b.y) * k).toFixed(1) + 'px)';
  }
  // Put level point (x, y), in 100% coordinates, in the middle of the window.
  function centreOn(x, y, how) {
    var z = view.zoom.z;
    setLens(view, z, viewport.clientWidth / 2 - x * z, viewport.clientHeight / 2 - y * z, how);
  }
  function mapPoint(e) {
    var r = minimap.getBoundingClientRect();
    return { x: (e.clientX - r.left) / mm.k + mm.box.x, y: (e.clientY - r.top) / mm.k + mm.box.y };
  }
  minimap.addEventListener('pointerdown', function (e) {
    if (busy || !view || view.zoom.z <= 1 || (e.pointerType === 'mouse' && e.button !== 0)) return;
    e.preventDefault();
    var o = view.zoom, p = mapPoint(e), onFrame = e.target === mmView;
    var cx = (viewport.clientWidth / 2 - o.x) / o.z, cy = (viewport.clientHeight / 2 - o.y) / o.z;
    mm.drag = { id: e.pointerId, x0: e.clientX, y0: e.clientY, moved: onFrame,
      dx: onFrame ? cx - p.x : 0, dy: onFrame ? cy - p.y : 0 };
    if (!onFrame) centreOn(p.x, p.y, 'anim');
    try { minimap.setPointerCapture(e.pointerId); } catch (err) { /* pointer already gone */ }
    minimap.classList.add('dragging');
  });
  minimap.addEventListener('pointermove', function (e) {
    var d = mm.drag;
    if (!d || d.id !== e.pointerId || busy || !view) return;
    // after a jump, wait for a real drag so a slightly shaky click keeps its glide
    if (!d.moved && Math.hypot(e.clientX - d.x0, e.clientY - d.y0) < 4) return;
    d.moved = true;
    var p = mapPoint(e);
    centreOn(p.x + d.dx, p.y + d.dy);
  });
  function dropMinimap(e) {
    if (!mm.drag || mm.drag.id !== e.pointerId) return;
    mm.drag = null;
    minimap.classList.remove('dragging');
  }
  minimap.addEventListener('pointerup', dropMinimap);
  minimap.addEventListener('pointercancel', dropMinimap);
  // the viewport eases its edges when the legend or the slide tree toggles
  viewport.addEventListener('transitionend', function (e) { if (e.target === viewport) scheduleMinimap(); });

  // ---------------------------------------------------------- slide tree
  // A sidebar with every level of the diagram as a tree, so any slide is one
  // click away whatever its depth. It keeps the drawing out from under it
  // the same way the legend does on the right.
  var tree = document.getElementById('tree'), treeToggle = document.getElementById('tree-toggle');
  var treeOn = false, treeItems = [], treeMarked = null;
  // Branches can be folded. Which ones are folded is kept in the browser per
  // diagram, keyed by the path of slide ids (the root is '').
  var TREE_KEY = 'slidive.tree.folded:' + SPEC.root.title, folded = dict();
  try { (JSON.parse(localStorage.getItem(TREE_KEY) || '[]') || []).forEach(function (k) { folded[k] = true; }); }
  catch (err) { /* file:// without storage */ }
  function saveFolded() {
    try { localStorage.setItem(TREE_KEY, JSON.stringify(Object.keys(folded))); } catch (err) { /* ignore */ }
  }
  var FOLD_ICONS = {
    open: '<svg viewBox="0 0 16 16" width="14" height="14" aria-hidden="true"><path d="M4 3.5l4 4 4-4M4 8.5l4 4 4-4" fill="none" stroke="currentColor" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"/></svg>',
    fold: '<svg viewBox="0 0 16 16" width="14" height="14" aria-hidden="true"><path d="M4 7.5l4-4 4 4M4 12.5l4-4 4 4" fill="none" stroke="currentColor" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"/></svg>'
  };
  function buildTree() {
    var head = el('div', 'tree-head');
    head.appendChild(el('h2', null, 'Slides'));
    [['open', 'Expand all branches'], ['fold', 'Collapse all branches']].forEach(function (a) {
      var b = el('button', 'fold-all');
      b.type = 'button';
      b.innerHTML = FOLD_ICONS[a[0]];
      b.setAttribute('aria-label', a[1]);
      b.title = a[1];
      b.addEventListener('click', function () { foldAll(a[0] === 'fold'); });
      head.appendChild(b);
    });
    var close = el('button', 'close', '×');
    close.type = 'button';
    close.setAttribute('aria-label', 'Close the slide tree');
    close.addEventListener('click', function () { showTree(false); treeToggle.focus(); });
    head.appendChild(close);
    tree.appendChild(head);
    var list = el('ul', 'tree-list');
    list.appendChild(treeNode(SPEC.root.title, null, SPEC.root, []));
    tree.appendChild(list);
  }
  function treeNode(title, comp, layout, ids) {
    var li = el('li'), row = el('div', 'row'), b = el('button', 'node'), n = flatComps(layout).length;
    b.type = 'button';
    b.title = title + ' · ' + n + ' block' + (n === 1 ? '' : 's');
    var dot = el('span', 'dot');
    if (comp) dot.style.setProperty('--accent', kindColor(comp.kind));
    b.appendChild(dot);
    b.appendChild(el('span', 'name', title));
    b.appendChild(el('span', 'count', String(n)));
    b.addEventListener('click', function () { goTo(ids); });
    var kids = flatComps(layout).filter(function (c) { return c.detail; });
    var item = { ids: ids, key: ids.join('/'), title: title, button: b, li: li, twisty: null };
    // the chevron folds the branch; leaves get an empty one so the names line up
    var tw = el(kids.length ? 'button' : 'span', 'twisty');
    if (kids.length) {
      tw.type = 'button';
      tw.tabIndex = -1;  // reached with ← and → from the slide's own button
      tw.innerHTML = '<svg viewBox="0 0 12 12" width="12" height="12" aria-hidden="true"><path d="M4.5 2.5L8 6l-3.5 3.5" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round"/></svg>';
      tw.addEventListener('click', function () { setFold(item, !li.classList.contains('folded')); });
      item.twisty = tw;
    }
    row.appendChild(tw);
    row.appendChild(b);
    li.appendChild(row);
    treeItems.push(item);
    if (kids.length) {
      var ul = el('ul');
      ul.setAttribute('role', 'group');
      kids.forEach(function (c) { ul.appendChild(treeNode(c.title, c, c.detail, ids.concat(c.id))); });
      li.appendChild(ul);
      setFold(item, !!folded[item.key], true);
    }
    return li;
  }
  function setFold(item, on, quiet) {
    if (!item.twisty) return;
    item.li.classList.toggle('folded', on);
    item.twisty.setAttribute('aria-expanded', String(!on));
    item.twisty.setAttribute('aria-label', (on ? 'Expand ' : 'Collapse ') + item.title);
    item.twisty.title = on ? 'Expand' : 'Collapse';
    if (on) folded[item.key] = true;
    else delete folded[item.key];
    // focus must not stay on a slide that is now hidden
    if (on && item.li.querySelector(':scope > ul').contains(document.activeElement)) item.button.focus();
    if (!quiet) saveFolded();
  }
  // Collapse all keeps the top level open, so its slides stay one click away.
  function foldAll(on) {
    treeItems.forEach(function (t) { setFold(t, on && t.ids.length > 0, true); });
    saveFolded();
  }
  function visibleNodes() {
    return Array.from(tree.querySelectorAll('.node')).filter(function (n) { return n.getClientRects().length > 0; });
  }
  function sameIds(a, b) {
    return a.length === b.length && a.every(function (x, i) { return x === b[i]; });
  }
  // the current slide, and the slides above it on the way down from the top
  function markTree() {
    var cur = idsOf(stack), moved = treeMarked !== cur.join('/');
    treeMarked = cur.join('/');
    treeItems.forEach(function (t) {
      // a new slide opens every folded branch above it, so it can be seen in the tree
      if (moved && t.ids.length < cur.length && sameIds(t.ids, cur.slice(0, t.ids.length)) &&
          t.li.classList.contains('folded')) setFold(t, false);
      var here = sameIds(t.ids, cur);
      if (here) t.button.setAttribute('aria-current', 'page');
      else t.button.removeAttribute('aria-current');
      t.button.classList.toggle('on-path', !here && t.ids.length < cur.length && sameIds(t.ids, cur.slice(0, t.ids.length)));
    });
  }
  function reserveTree() {
    reservedLeft = treeOn && innerWidth > 900 ? tree.offsetWidth + 40 : 0;
    viewport.style.left = reservedLeft + 'px';
  }
  function showTree(on) {
    treeOn = on;
    document.body.classList.toggle('tree-open', on);
    tree.inert = !on;
    treeToggle.setAttribute('aria-expanded', String(on));
    reserveTree();
    if (view && !busy) { rest(view, true); setLens(view, view.zoom.z, view.zoom.x, view.zoom.y); }
    var cur = on && tree.querySelector('[aria-current]');
    if (cur) { cur.focus({ preventScroll: true }); cur.scrollIntoView({ block: 'nearest' }); }
    // closing from inside the tree: focus would be lost in the now inert sidebar
    if (!on && tree.contains(document.activeElement)) treeToggle.focus({ preventScroll: true });
  }
  // One level up or down flies like a click on a card or a crumb. Further
  // jumps cut straight across with a short fade instead of flying through
  // every level in between.
  async function goTo(ids) {
    var want = resolve(ids), k = 0;
    while (k < want.length && k < stack.length && want[k].comp === stack[k].comp) k++;
    var steps = (stack.length - k) + (want.length - k);
    if (!steps) return;
    if (steps === 1 || busy || !view) { navigate(idsOf(want)); return; }
    busy = true;
    closePanel();
    try {
      if (!reduceMotion) { fade(view.scene, 0, 0, 160); await wait(170); }
      jump(want, sanitize(want[want.length - 1].layout, openFor(idsOf(want))));
      if (!reduceMotion) { fade(view.scene, 0, 0, 0); reflow(view.scene); fade(view.scene, 1, 0, 220); }
    } finally {
      busy = false;
    }
    navigate(idsOf(want));  // the walk in sync() finds itself already there
  }

  // ---------------------------------------------------------------- links
  // Every slide by layout id, with the path of block ids that opens it and a
  // short name: the title of that block. A layout drawn in more than one
  // place opens from the shallowest one.
  var SLIDES = (function () {
    var out = dict(), queue = [{ layout: SPEC.root, ids: [], label: SPEC.root.title }];
    while (queue.length) {
      var q = queue.shift();
      if (out[q.layout.id]) continue;
      out[q.layout.id] = q;
      flatComps(q.layout).forEach(function (c) {
        if (c.detail) queue.push({ layout: c.detail, ids: q.ids.concat(c.id), label: c.title });
      });
    }
    return out;
  })();
  // A linked block stands for something drawn elsewhere. `go` is where a
  // click takes the reader: the target's own slide when it has one, else the
  // slide it is on with the block picked out. `tab` is the slide it is on
  // (only for links to a block). Unknown targets leave a plain block.
  function linkOf(c) {
    var s = c.link && SLIDES[c.link.layout];
    if (!s) return null;
    if (!c.link.component) return { tab: null, go: { ids: s.ids, spot: null, text: 'Open the ' + s.label + ' slide' } };
    var t = flatComps(s.layout).find(function (x) { return x.id === c.link.component; });
    if (!t) return null;
    var tab = { ids: s.ids, spot: t.id, label: s.label };
    return { tab: tab, go: t.detail ? { ids: s.ids.concat(t.id), spot: null, text: 'Open the ' + t.title + ' slide' }
      : { ids: s.ids, spot: t.id, text: 'Show on the ' + s.label + ' slide' } };
  }
  // Go to a slide; with `spot`, pick out that block once the camera is there.
  var spotWanted = null, spotTimer = 0;
  function goLink(ids, spot) {
    if (!view) return;
    closePanel();
    spotWanted = spot ? { key: ids.join('/'), id: spot } : null;
    if (!busy && sameIds(idsOf(stack), ids)) { spotNow(); return; }
    goTo(ids);
  }
  // Called when sync() settles. The block gets a pulse and keyboard focus,
  // the rest of the slide dims for a moment, and a magnified view pans to it.
  function spotNow() {
    var s = spotWanted;
    spotWanted = null;
    if (!s || !view || s.key !== idsOf(stack).join('/')) return;
    var slot = Array.from(view.plane.querySelectorAll('.slot[data-id="' + CSS.escape(s.id) + '"]'))
      .find(function (x) { return !x.closest('.zone'); });
    // a block expanded in place on this slide is a zone, not a card
    if (!slot) slot = view.plane.querySelector('.zone[data-key="' + CSS.escape(s.id) + '"]');
    if (!slot) return;
    var card = slot.querySelector('.card, .ztitle'), plane = view.plane;
    if (zoomed(view)) {
      var r = card.getBoundingClientRect(), v = viewport.getBoundingClientRect();
      panBy(v.left + v.width / 2 - (r.left + r.width / 2), v.top + v.height / 2 - (r.top + r.height / 2), 'anim');
    }
    card.focus({ preventScroll: true });
    plane.querySelectorAll('.spot').forEach(function (x) { x.classList.remove('spot'); });
    reflow(slot);
    slot.classList.add('spot');
    plane.classList.add('spotting');
    clearTimeout(spotTimer);
    spotTimer = setTimeout(function () {
      slot.classList.remove('spot');
      plane.classList.remove('spotting');
    }, reduceMotion ? 1200 : 2200);
  }

  treeToggle.addEventListener('click', function () { showTree(!treeOn); });
  // Up and down move between the slides that are shown. Right opens a folded
  // branch, then steps into it; left folds an open one, then steps up to the
  // parent. Home and End go to the first and the last slide.
  tree.addEventListener('keydown', function (e) {
    var all = visibleNodes(), i = all.indexOf(document.activeElement);
    if (i < 0) return;
    var item = treeItems.filter(function (t) { return t.button === all[i]; })[0];
    var open = item.twisty && !item.li.classList.contains('folded'), next = null;
    if (e.key === 'ArrowDown') next = all[Math.min(all.length - 1, i + 1)];
    else if (e.key === 'ArrowUp') next = all[Math.max(0, i - 1)];
    else if (e.key === 'Home') next = all[0];
    else if (e.key === 'End') next = all[all.length - 1];
    else if (e.key === 'ArrowRight' && item.twisty) {
      if (open) next = item.li.querySelector(':scope > ul .node');  // not the li's own button
      else { setFold(item, false); next = all[i]; }
    } else if (e.key === 'ArrowLeft') {
      if (open) { setFold(item, true); next = all[i]; }
      else {
        var up = item.li.parentElement.closest('li');
        next = up && up.querySelector('.node');
      }
    } else return;
    e.preventDefault();
    if (next) next.focus();
  });

  function fade(e, opacity, delay, ms) {
    e.style.transition = 'opacity ' + Math.round(ms) + 'ms ease ' + Math.round(delay) + 'ms';
    e.style.opacity = String(opacity);
  }
  // Hide the HUD and build the next level's legend straight away: its width
  // decides where that level is centred. The old legend goes at once so its
  // contents never change while it is still visible; the caption fades out
  // and gets its new text in renderHud() once it is gone.
  function swapHud(t) {
    caption.classList.add('hidden');
    legend.style.transition = 'none';
    legend.classList.add('hidden');
    reflow(legend);
    legend.style.transition = '';
    renderLegend(t);
    legend.classList.add('hidden');
  }

  // ---------------------------------------------------------- transitions
  // Drilling down is one continuous move, not two cut together. The camera
  // flies into the card while the level inside it grows out of the card's
  // rectangle into place. Both start from that rectangle and travel together,
  // so the card seems to open up instead of jumping to a new picture.
  // `frames` can be more than one level when the card sits inside expanded
  // blocks: the camera flies straight into it. A slide already drawn in a
  // zone is not cross-faded (both pictures would move along slightly
  // different paths and show double): the new level replaces the zone's
  // contents in the first frame, exactly over them, and flies on from there.
  async function zoomIn(frames, open) {
    var from = view, rel = frames.map(function (f) { return f.comp.id; });
    var src = shownEl(from, rel), lens = from.zoom, p = portal(from, src);
    var back = idsOf(stack);
    stack = stack.concat(frames);
    var to = buildView(frames[frames.length - 1].layout, idsOf(stack), open);
    to.back = back;  // Esc returns to where the reader came from
    view = to;
    swapHud(to.tree);

    from.rig.style.transform = '';
    from.plane.classList.add('zooming');
    src.el.classList.add('target', 'portal');
    focus(from, src.path, true);
    fade(from.scene, 0, DUR * 0.3, DUR * 0.5);

    if (!src.zone) to.scene.style.opacity = '0';
    inside(to, p.box, false, p.scale);
    setLens(to, lens.z, lens.x, lens.y);  // starts under the same lens, see shareLens
    viewport.appendChild(to.lens);
    reflow(to.plane);
    rest(to, true);
    shareLens(from, to);
    if (!src.zone) fade(to.scene, 1, 0, DUR * 0.45);

    await wait(DUR * 0.6);
    renderHud();
    await wait(DUR * 0.4);
    from.lens.remove();
  }

  // The same move backwards: the level shrinks into its card (or its zone)
  // while the camera pulls back from there to the whole parent level.
  async function zoomOut(n, open) {
    var from = view, lens = from.zoom, rel = stack.slice(stack.length - n).map(function (f) { return f.comp.id; });
    stack = stack.slice(0, stack.length - n);
    var layout = stack[stack.length - 1].layout;
    var to = buildView(layout, idsOf(stack), open);
    var src = shownEl(to, rel);
    view = to;
    swapHud(to.tree);

    to.plane.classList.add('zooming');
    src.el.classList.add('target', 'portal');
    viewport.insertBefore(to.lens, from.lens);
    rest(to, false);
    var p = portal(to, src);  // where it will sit once the camera is back
    focus(to, src.path, false);
    setLens(to, lens.z, lens.x, lens.y);
    reflow(to.plane);

    from.rig.style.transform = '';
    shareLens(from, to);
    inside(from, p.box, true, p.scale);
    if (!src.zone) fade(from.scene, 0, DUR * 0.2, DUR * 0.35);
    rest(to, true);

    // the card's own text comes back only once the level has mostly faded;
    // a zone gets its contents back when the level lands on them
    await wait(DUR * 0.45);
    if (!src.zone) src.el.classList.remove('portal');
    to.plane.classList.remove('zooming');
    await wait(DUR * 0.15);
    renderHud();
    await wait(DUR * 0.4);
    src.el.classList.remove('target', 'portal');
    from.lens.remove();
  }

  function jump(frames, open) {
    if (view) view.lens.remove();
    stack = frames;
    var top = frames[frames.length - 1];
    view = buildView(top.layout, idsOf(frames), open);
    openMem[idsOf(frames).join('/')] = view.open.slice();
    renderHud();  // first: the legend's width decides the fit
    rest(view, false);
    viewport.appendChild(view.lens);
  }

  // ----------------------------------------------------- expand in place
  // view.open lists the blocks drawn expanded on the current slide, as paths
  // from it: 'orders-api', 'orders-api.order-service'. A nested block shows only
  // while every block around it is open too.
  var openMem = dict();  // slide (ids joined by '/') -> what the reader left open there
  function toSet(list) { var set = dict(); list.forEach(function (p) { set[p] = true; }); return set; }
  function levelIn(set, path) {
    for (var i = 1; i <= path.length; i++) if (!set[path.slice(0, i).join('.')]) return false;
    return true;
  }
  function nodeAt(t, path) {
    for (var i = 0; i < path.length && t; i++) t = t.kids[path[i]];
    return t || null;
  }
  function detailAt(layout, path) {
    for (var i = 0; i < path.length && layout; i++) {
      var c = flatComps(layout).find(function (x) { return x.id === path[i] && x.detail; });
      layout = c ? c.detail : null;
    }
    return layout;
  }
  // only paths that exist and sit inside open blocks, sorted
  function sanitize(layout, list) {
    var set = toSet(list);
    return Object.keys(set).filter(function (p) {
      var path = p.split('.');
      return !!detailAt(layout, path) && levelIn(set, path.slice(0, -1));
    }).sort();
  }
  function allPaths(layout, path) {
    var out = [];
    flatComps(layout).forEach(function (c) {
      if (!c.detail) return;
      var p = path.concat(c.id);
      out.push(p.join('.'));
      out = out.concat(allPaths(c.detail, p));
    });
    return out.sort();
  }
  function relKey(ids) { return ids.slice(idsOf(stack).length).join('.'); }
  function setOpen(key, on) {
    if (!view || busy) return;
    var open = view.open.filter(function (p) { return p !== key && p.indexOf(key + '.') !== 0; });
    if (on) open.push(key);
    navigate(idsOf(stack), open.sort());
  }
  function toggleAll() {
    if (!view || busy) return;
    var all = allPaths(view.layout, []);
    if (all.length) navigate(idsOf(stack), view.open.length >= all.length ? [] : all);
  }
  // What to show open on slide `ids`: what the reader left there, kept in
  // step with the slide on screen when one of the two is drawn inside the
  // other, so going up or down between them shows the same picture.
  function openFor(ids) {
    var cur = view ? idsOf(stack) : [], mine = (openMem[ids.join('/')] || []).slice();
    if (!view) return mine;
    if (sameIds(ids, cur)) return view.open.slice();
    var n = Math.min(ids.length, cur.length);
    if (!sameIds(ids.slice(0, n), cur.slice(0, n))) return mine;
    if (ids.length > cur.length) {
      var down = ids.slice(cur.length).join('.');
      if (view.open.indexOf(down) < 0) return mine;
      return view.open.filter(function (p) { return p.indexOf(down + '.') === 0; })
        .map(function (p) { return p.slice(down.length + 1); });
    }
    var up = cur.slice(ids.length).join('.');
    if (mine.indexOf(up) < 0) return mine;
    return mine.filter(function (p) { return p.indexOf(up + '.') !== 0; })
      .concat(view.open.map(function (p) { return up + '.' + p; })).sort();
  }
  var unfold = zoomUi.querySelector('[data-zoom="all"]');
  function renderUnfold() {
    var all = view ? allPaths(view.layout, []) : [], full = all.length > 0 && view.open.length >= all.length;
    unfold.hidden = !all.length;
    unfold.textContent = full ? 'Collapse all' : 'Expand all';
    unfold.title = (full ? 'Collapse every block' : 'Expand every block in place') + ' (E)';
  }

  function lerp(a, b, u) { return a + (b - a) * u; }
  function lerpRect(a, b, u) { return { x: lerp(a.x, b.x, u), y: lerp(a.y, b.y, u), w: lerp(a.w, b.w, u), h: lerp(a.h, b.h, u) }; }
  function clamp01(x) { return Math.max(0, Math.min(1, x)); }
  function ease(t) { return t < 0.5 ? 4 * t * t * t : 1 - Math.pow(-2 * t + 2, 3) / 2; }
  function place(e, r) {
    e.style.left = r.x + 'px';
    e.style.top = r.y + 'px';
    e.style.width = r.w + 'px';
    e.style.height = r.h + 'px';
  }
  function setOpacity(e, o) { e.style.opacity = o > 0.999 ? '' : o.toFixed(3); }

  // Opening or closing blocks in place. Both pictures are laid out first and
  // the plane is redrawn with everything either of them has. Every frame then
  // puts each card, zone and group frame between its old and new rectangle
  // and redraws the arrows, so nothing jumps. An opening block grows from its
  // card into a zone while the level inside scales up with it; closing plays
  // the same backwards. The camera keeps the block in sight: opening frames
  // the new zone, closing frames the zone around it (or the whole slide).
  async function morph(open) {
    var v = view, oldSet = toSet(v.open), newSet = toSet(open), both = toSet(v.open.concat(open));
    var oldT = v.tree, newT = layoutTree(v.layout, newSet, []);
    var changed = v.open.filter(function (p) { return !newSet[p]; })
      .concat(open.filter(function (p) { return !oldSet[p]; }));
    // one block opening or closing, together with what sits inside it?
    var root = changed.reduce(function (a, p) { return !a || p.length < a.length ? p : a; }, null);
    var single = !!root && changed.every(function (p) {
      return (p === root || p.indexOf(root + '.') === 0) && !newSet[p] === !newSet[root];
    });
    var opening = single && !!newSet[root], apath = single ? root.split('.') : null;

    var levels = [], byPath = dict();
    v.plane.replaceChildren(v.plane.querySelector('.floor'));
    renderLevel(v.plane, layoutTree(v.layout, both, []), v.ids, undefined, function (key, c, t) {
      return { zone: !!t.kids[c.id],
        card: (levelIn(oldSet, t.path) && !oldSet[key]) || (levelIn(newSet, t.path) && !newSet[key]) };
    }, levels);
    levels.forEach(function (L) {
      L.old = levelIn(oldSet, L.path) ? nodeAt(oldT, L.path) : null;
      L.neu = levelIn(newSet, L.path) ? nodeAt(newT, L.path) : null;
      byPath[L.path.join('.')] = L;
    });

    function sizeOf(L, u) {
      var a = L.old, b = L.neu;
      return a && b ? { W: lerp(a.W, b.W, u), H: lerp(a.H, b.H, u) } : { W: (a || b).W, H: (a || b).H };
    }
    function rectIn(L, id, u) {
      var a = L.old && L.old.geom.rects[id], b = L.neu && L.neu.geom.rects[id];
      return a && b ? lerpRect(a, b, u) : (a || b);
    }
    function openness(L, id, u) {
      var key = L.path.concat(id).join('.');
      var a = L.old ? (oldSet[key] ? 1 : 0) : null, b = L.neu ? (newSet[key] ? 1 : 0) : null;
      return a === null ? b : b === null ? a : lerp(a, b, u);
    }
    function draw(u) {
      var top = sizeOf(levels[0], u);
      sizePlane(v.plane, top.W, top.H);
      levels.forEach(function (L) {
        var sz = sizeOf(L, u), at = function (id) { return rectIn(L, id, u); };
        Object.keys(L.groups).forEach(function (id) { place(L.groups[id], at(id)); });
        L.links.update(at, sz.W, sz.H);
        Object.keys(L.zones).forEach(function (id) {
          var z = L.zones[id], r = at(id), a = openness(L, id, u), k = sizeOf(z.level, u);
          var s = Math.max(0.01, Math.min(1, r.w / k.W, (r.h - ZHEAD) / k.H));
          place(z.el, r);
          z.body.style.width = k.W + 'px';
          z.body.style.height = k.H + 'px';
          z.body.style.left = (r.w - k.W * s) / 2 + 'px';
          z.body.style.top = ZHEAD + (r.h - ZHEAD - k.H * s) / 2 + 'px';
          z.body.style.transform = s < 0.999 ? 'scale(' + s.toFixed(4) + ')' : '';
          setOpacity(z.frame, clamp01(a / 0.2));
          setOpacity(z.head, clamp01((a - 0.55) / 0.45));
          setOpacity(z.body, clamp01((a - 0.25) / 0.55));
        });
        Object.keys(L.cards).forEach(function (id) {
          var c = L.cards[id], r = at(id);
          if (L.zones[id]) {  // the card stays card-sized in the middle of the growing zone, and fades
            r = { x: r.x + (r.w - CARD_W) / 2, y: r.y + (r.h - CARD_H) / 2, w: CARD_W, h: CARD_H };
            setOpacity(c, 1 - clamp01(openness(L, id, u) / 0.4));
          }
          place(c, r);
        });
      });
    }

    // Camera, worked out flat (tilt only shortens the height): the effective
    // scale eases from the old to the new one, and the block being opened or
    // closed moves in a straight line on screen to where it ends up.
    var vw = viewport.clientWidth, vh = viewport.clientHeight, cos = Math.cos(tiltOf(v) * Math.PI / 180);
    function onScreen(f, W, H, pt) { return { x: vw / 2 + f * (pt.x - W / 2), y: vh / 2 + f * cos * (pt.y - H / 2) }; }
    function anchor(u) {
      if (!apath) { var sz = sizeOf(levels[0], u); return { x: sz.W / 2, y: sz.H / 2 }; }
      var ox = 0, oy = 0, r;
      for (var i = 0; i < apath.length; i++) {
        r = rectIn(byPath[apath.slice(0, i).join('.')], apath[i], u);
        if (i < apath.length - 1) { ox += r.x; oy += r.y + ZHEAD; }
      }
      return { x: ox + r.x + r.w / 2, y: oy + r.y + r.h / 2 };
    }
    var o = v.zoom, f0 = fitWH(v, oldT.W, oldT.H), f1 = fitWH(v, newT.W, newT.H), S0 = f0 * o.z;
    var z1 = 1, x1 = 0, y1 = 0, frameOn = single ? (opening ? apath : apath.slice(0, -1)) : [];
    if (frameOn.length) {
      var R = rectOf(newT, frameOn);
      var S = Math.min(vw * 0.92 / R.w, vh * 0.86 / (R.h * cos), Math.max(1.35, S0));
      z1 = Math.min(zmaxFor(f1), Math.max(1, S / f1));
      if (z1 > 1) {
        var c = onScreen(f1, newT.W, newT.H, { x: R.x + R.w / 2, y: R.y + R.h / 2 });
        x1 = vw / 2 - z1 * c.x;
        y1 = vh / 2 - z1 * c.y;
      }
    }
    var q0 = onScreen(f0, oldT.W, oldT.H, anchor(0)), q1 = onScreen(f1, newT.W, newT.H, anchor(1));
    var P0 = { x: o.z * q0.x + o.x, y: o.z * q0.y + o.y }, P1 = { x: z1 * q1.x + x1, y: z1 * q1.y + y1 }, S1 = f1 * z1;
    function camera(u) {
      var sz = sizeOf(levels[0], u), f = fitWH(v, sz.W, sz.H), z = S0 * Math.pow(S1 / S0, u) / f;
      var q = onScreen(f, sz.W, sz.H, anchor(u));
      var x = lerp(P0.x, P1.x, u) - z * q.x, y = lerp(P0.y, P1.y, u) - z * q.y;
      setT(v, tiltOf(v), f, 0, 0, false);
      v.lens.classList.remove('anim', 'fly');
      v.lens.style.transform = 'translate(' + x.toFixed(1) + 'px,' + y.toFixed(1) + 'px) scale(' + z.toFixed(4) + ')';
      v.zoom = { z: z, x: x, y: y };
    }

    v.plane.classList.add('morphing');
    v.rig.style.transform = '';
    draw(0);
    camera(0);
    if (!reduceMotion) {
      var T = Math.round(DUR * 0.8), t0 = performance.now();
      await new Promise(function (done) {
        requestAnimationFrame(function step(now) {
          var t = clamp01((now - t0) / T), u = ease(t);
          draw(u);
          camera(u);
          if (t < 1) requestAnimationFrame(step); else done();
        });
      });
    }
    draw(1);

    // keep what the new picture has, drop the rest
    levels.forEach(function (L) {
      if (!L.neu) return;  // inside a zone that closed: goes with it
      Object.keys(L.zones).forEach(function (id) {
        var z = L.zones[id];
        if (!newSet[L.path.concat(id).join('.')]) { z.el.remove(); return; }
        [z.frame, z.head, z.body].forEach(function (e) { e.style.opacity = ''; });
        z.body.style.transform = z.body.style.left = z.body.style.top = '';
      });
      Object.keys(L.cards).forEach(function (id) {
        if (newSet[L.path.concat(id).join('.')]) L.cards[id].remove();
        else L.cards[id].style.opacity = '';
      });
    });
    v.plane.classList.remove('morphing');
    v.tree = newT;
    v.geom = newT.geom;
    v.open = open.slice();
    v.rev++;
    renderLegend(newT);
    rest(v, true);
    setLens(v, z1, x1, y1, 'anim');
    renderUnfold();
    // a keyboard reader keeps their place: on the new zone, or back on the card
    if (lastKey && single && (!document.activeElement || document.activeElement === document.body)) {
      var e = v.plane.querySelector(':is(.slot, .zone)[data-key="' + CSS.escape(root) + '"]');
      var target = e && e.querySelector(opening ? '.ztitle' : '.card');
      if (target) target.focus({ preventScroll: true });
    }
  }
  var lastKey = false;
  window.addEventListener('keydown', function () { lastKey = true; }, true);
  window.addEventListener('pointerdown', function () { lastKey = false; }, true);

  // ------------------------------------------------------- navigation (hash)
  // '#/orders-api/order-service' is a slide; a '!' after it lists the blocks
  // expanded in place on that slide: '#/!orders-api,orders-api.order-service'.
  function idsOf(frames) { return frames.slice(1).map(function (f) { return f.comp.id; }); }
  function parseHash() {
    var h = location.hash.replace(/^#\/?/, ''), i = h.indexOf('!'), open = null;
    if (i >= 0) {
      open = h.slice(i + 1).split(',').filter(Boolean).map(decodeURIComponent);
      h = h.slice(0, i);
    }
    return { ids: h.split('/').filter(Boolean).map(decodeURIComponent), open: open };
  }
  function hashOf(ids, open) {
    return '#/' + ids.map(encodeURIComponent).join('/') +
      (open && open.length ? '!' + open.map(encodeURIComponent).join(',') : '');
  }
  function resolve(ids) {
    var frames = [{ layout: SPEC.root, comp: null }];
    for (var i = 0; i < ids.length; i++) {
      var layout = frames[frames.length - 1].layout;
      var c = flatComps(layout).find(function (x) { return x.id === ids[i] && x.detail; });
      if (!c) break;
      frames.push({ layout: c.detail, comp: c });
    }
    return frames;
  }
  // Without `open`, the slide shows what the reader left open there.
  function navigate(ids, open) { location.hash = hashOf(ids, open || openFor(ids)); }
  // drop invalid parts of the hash
  function canonical() {
    var h = hashOf(idsOf(stack), view.open);
    if (location.hash !== h && !(h === '#/' && !location.hash)) history.replaceState(null, '', h);
  }

  // Walk from the current picture to the hash target: up to the common
  // level, down from there, then open or close blocks in place.
  async function sync() {
    if (busy) { pending = true; return; }
    busy = true;
    try {
      for (;;) {
        pending = false;
        var h = parseHash(), want = resolve(h.ids), k = 0;
        var open = sanitize(want[want.length - 1].layout, h.open || []);
        while (k < want.length && k < stack.length && want[k].comp === stack[k].comp) k++;
        if (stack.length > k) {
          closePanel();
          await zoomOut(stack.length - k, k === want.length ? open
            : sanitize(want[k - 1].layout, openFor(idsOf(want.slice(0, k)))));
        } else if (want.length > k) {
          closePanel();
          await zoomIn(want.slice(k), open);
        } else if (!sameIds(open, view.open)) {
          closePanel();
          await morph(open);
        } else {
          canonical();
          break;
        }
        openMem[idsOf(stack).join('/')] = view.open.slice();
      }
    } finally {
      busy = false;
      renderHud();
      if (pending) sync();
      else spotNow();
    }
  }

  // ------------------------------------------------------------------ HUD
  function renderHud() {
    crumbs.textContent = '';
    stack.forEach(function (f, i) {
      if (i) crumbs.appendChild(el('span', 'sep', '›'));
      var b = el('button', null, i ? f.comp.title : f.layout.title);
      b.title = b.textContent;  // full name when the crumb is cut short
      b.type = 'button';
      if (i === stack.length - 1) b.setAttribute('aria-current', 'page');
      else b.addEventListener('click', function () { navigate(idsOf(stack.slice(0, i + 1))); });
      crumbs.appendChild(b);
    });
    var top = stack[stack.length - 1].layout;
    caption.textContent = '';
    caption.appendChild(el('div', 'lvl', 'Level ' + stack.length));
    caption.appendChild(el('h1', null, top.title));
    if (top.description) caption.appendChild(el('p', null, firstPara(top.description)));
    if (hasSources(top)) {
      var src = el('button', 'src', 'Slide sources');
      src.type = 'button';
      src.title = 'Where the facts on this slide can be checked';
      src.addEventListener('click', function () { openSlidePanel(top); });
      caption.appendChild(src);
    }
    caption.classList.remove('hidden');
    renderLegend(view.tree);
    renderZoom();
    renderUnfold();
    markTree();
    document.title = (stack.length > 1 ? top.title + ' · ' : '') + (SPEC.title || SPEC.root.title);
  }

  // Legend: only the connection and group types drawn on the current slide,
  // blocks expanded in place included.
  function treeLayouts(t) {
    var out = [t.layout];
    Object.keys(t.kids).forEach(function (k) { out = out.concat(treeLayouts(t.kids[k])); });
    return out;
  }
  function renderLegend(t) {
    legend.textContent = '';
    var used = dict(), gkinds = [], seen = dict();
    treeLayouts(t).forEach(function (layout) {
      arr(layout.relations).forEach(function (r) { used[r.kind || 'sync'] = true; });
      flatGroups(layout).forEach(function (n) {
        var key = n.g.kind + '|' + (n.g.exposure || '');
        if (!seen[key]) { seen[key] = true; gkinds.push({ kind: n.g.kind, exposure: n.g.exposure }); }
      });
    });
    var rels = REL.filter(function (k) { return used[k[0]]; });
    if (rels.length) legend.appendChild(el('div', 'hd', 'Connections'));
    rels.forEach(function (k) {
      var row = el('div', 'row');
      var s = svgEl('svg', { viewBox: '0 0 40 10', width: 40, height: 10 });
      s.appendChild(svgEl('path', { d: 'M1 5L39 5', 'class': 'rel k-' + k[0] }));
      row.appendChild(s);
      row.appendChild(el('span', null, k[1]));
      legend.appendChild(row);
    });
    if (gkinds.length) legend.appendChild(el('div', 'hd', 'Areas'));
    gkinds.forEach(function (k) {
      var row = el('div', 'row');
      row.appendChild(el('span', 'sw ' + groupClass(k)));
      row.appendChild(el('span', null, (k.exposure ? k.exposure + ' ' : '') + (GROUP[k.kind] || k.kind)));
      legend.appendChild(row);
    });
    legend.classList.toggle('hidden', !legend.childNodes.length);
    reserveLegend();
  }

  function openPanel(c, ids, isGroup) {
    panel.textContent = '';
    var close = el('button', 'close', '×');
    close.type = 'button';
    close.setAttribute('aria-label', 'Close');
    close.addEventListener('click', closePanel);
    panel.appendChild(close);
    panel.appendChild(cardHead(c, isGroup));
    panel.appendChild(el('h2', null, c.title));
    if (c.description) {
      var body = el('div', 'md');
      body.innerHTML = md(c.description);   // md() escapes all input first
      panel.appendChild(body);
    }
    var keys = Object.keys(c.meta || dict()).sort();
    if (keys.length) {
      var dl = el('dl');
      keys.forEach(function (k) { dl.appendChild(el('dt', null, k)); dl.appendChild(el('dd', null, c.meta[k])); });
      panel.appendChild(dl);
    }
    if (isGroup) {
      var members = [];
      arr(c.groups).forEach(function (g) { members.push(g.title + ' (' + groupLabel(g) + ')'); });
      arr(c.components).forEach(function (m) { members.push(m.title); });
      arr(c.boundary).forEach(function (m) { members.push(m.title + ' (on the edge)'); });
      panel.appendChild(el('div', 'hd', 'Contains'));
      var ul = el('ul', 'members');
      members.forEach(function (m) { ul.appendChild(el('li', null, m)); });
      panel.appendChild(ul);
    }
    var link = !isGroup && linkOf(c);
    if (link) {
      var links = el('div', 'acts');
      var follow = el('button', 'go', link.go.text + ' ↗');
      follow.type = 'button';
      follow.addEventListener('click', function () { goLink(link.go.ids, link.go.spot); });
      links.appendChild(follow);
      // the tab's target, when it is not where the main button already goes
      if (link.tab && !link.go.spot) {
        var show = el('button', 'go alt', 'Show on ' + link.tab.label);
        show.type = 'button';
        show.addEventListener('click', function () { goLink(link.tab.ids, link.tab.spot); });
        links.appendChild(show);
      }
      panel.appendChild(links);
    }
    if (c.detail) {
      var acts = el('div', 'acts'), key = relKey(ids.concat(c.id)), on = view.open.indexOf(key) >= 0;
      var go = el('button', 'go', 'Open as a slide ⤢');
      go.type = 'button';
      go.addEventListener('click', function () { closePanel(); navigate(ids.concat(c.id)); });
      acts.appendChild(go);
      var here = el('button', 'go alt', on ? 'Collapse' : 'Expand here');
      here.type = 'button';
      here.addEventListener('click', function () { closePanel(); setOpen(key, !on); });
      acts.appendChild(here);
      panel.appendChild(acts);
    }
    if (arr(c.sources).length) panel.appendChild(sourceList(c.sources));
    panel.classList.add('open');
    close.focus({ preventScroll: true });
  }
  function closePanel() { panel.classList.remove('open'); }

  // ------------------------------------------------------------- sources
  // Where the facts shown for an element can be checked (sources in the
  // spec): for whoever updates the diagram, a person or an agent.
  function hasSources(layout) {
    return arr(layout.sources).length > 0 || arr(layout.relations).some(function (r) { return arr(r.sources).length; });
  }
  function sourceList(list, title) {
    var box = el('section', 'sources');
    box.appendChild(el('div', 'hd', title || 'Sources'));
    var ol = el('ol');
    arr(list).forEach(function (s) {
      var li = el('li', 'k-' + safe(s.kind));
      li.appendChild(el('span', 'skind', s.kind));
      var ref;
      if (/^https?:\/\//.test(s.ref)) {
        ref = el('a', 'sref', s.ref);
        ref.href = s.ref;
        ref.target = '_blank';
        ref.rel = 'noopener noreferrer';
      } else ref = el('code', 'sref', s.ref);
      li.appendChild(ref);
      if (s.note) li.appendChild(el('div', 'snote', s.note));
      ol.appendChild(li);
    });
    box.appendChild(ol);
    return box;
  }
  // The current slide's own sources, then those of its arrows.
  function openSlidePanel(layout) {
    panel.textContent = '';
    var close = el('button', 'close', '×');
    close.type = 'button';
    close.setAttribute('aria-label', 'Close');
    close.addEventListener('click', closePanel);
    panel.appendChild(close);
    panel.appendChild(el('div', 'kind', 'Slide · level ' + stack.length));
    panel.appendChild(el('h2', null, layout.title));
    if (layout.description) {
      var body = el('div', 'md');
      body.innerHTML = md(layout.description);   // md() escapes all input first
      panel.appendChild(body);
    }
    if (arr(layout.sources).length) panel.appendChild(sourceList(layout.sources, 'Slide sources'));
    var names = dict();
    flatComps(layout).forEach(function (c) { names[c.id] = c.title; });
    flatGroups(layout).forEach(function (n) { names[n.g.id] = n.g.title; });
    var rels = arr(layout.relations).filter(function (r) { return arr(r.sources).length; });
    if (rels.length) {
      panel.appendChild(el('div', 'hd', 'Connections'));
      rels.forEach(function (r) {
        var t = (names[r.from] || r.from) + ' → ' + (names[r.to] || r.to) + (r.label ? ' · ' + r.label : '');
        panel.appendChild(sourceList(r.sources, t)).classList.add('rel');
      });
    }
    panel.classList.add('open');
    close.focus({ preventScroll: true });
  }

  // --------------------------------------------------------------- search
  // A box at the top centre. It lists every block of the diagram (empty
  // query: all of them, slide by slide), filters as you type, and a pick
  // flies to the block's slide and picks the block out. Stand-ins (blocks
  // with a link) are left out: the block they stand for is in the list.
  var searchBox = document.getElementById('search'), q = document.getElementById('q');
  var results = document.getElementById('search-results');
  var INDEX = (function () {
    var out = [], done = dict();
    (function walk(layout) {
      var slide = SLIDES[layout.id];
      if (done[layout.id] || !slide) return;
      done[layout.id] = true;
      var where = slide.ids.length ? resolve(slide.ids).slice(1).map(function (f) { return f.comp.title; }).join(' › ')
        : SPEC.root.title;
      flatComps(layout).forEach(function (c) {
        if (c.link) return;
        var meta = Object.keys(c.meta || dict()).map(function (k) { return k + ': ' + c.meta[k]; }).join(' · ');
        out.push({ c: c, slide: slide, where: where, order: out.length,
          f: { title: c.title, id: c.id, label: [c.service, c.kind, c.cloud].filter(Boolean).join(' '),
            meta: meta, where: where, desc: (c.description || '').replace(/[`*]/g, '').replace(/\s+/g, ' ').trim() } });
      });
      flatComps(layout).forEach(function (c) { if (c.detail) walk(c.detail); });
    })(SPEC.root);
    return out;
  })();
  // weight of a token found in each field; a title match counts most
  var FIELD = [['id', 50], ['label', 40], ['meta', 30], ['where', 20], ['desc', 10]];
  function score(e, tokens) {
    var total = 0, snippetIn = null;
    for (var i = 0; i < tokens.length; i++) {
      var t = tokens[i], title = e.f.title.toLowerCase(), at = title.indexOf(t), best = 0, field = null;
      if (at === 0) best = 100;
      else if (at > 0) best = /[\s\-_.·(/]/.test(title.charAt(at - 1)) ? 80 : 60;
      for (var j = 0; j < FIELD.length && best < FIELD[j][1]; j++) {
        if (e.f[FIELD[j][0]].toLowerCase().indexOf(t) >= 0) { best = FIELD[j][1]; field = FIELD[j][0]; }
      }
      if (!best) return null;
      if (field === 'meta' || field === 'desc') snippetIn = snippetIn || field;
      total += best;
    }
    return { score: total, snippet: snippetIn };
  }
  // text with every token occurrence wrapped in <mark>, built as DOM (no HTML)
  function marked(text, tokens) {
    var span = el('span'), low = text.toLowerCase(), cuts = [];
    tokens.forEach(function (t) {
      for (var at = low.indexOf(t); t && at >= 0; at = low.indexOf(t, at + t.length)) cuts.push([at, at + t.length]);
    });
    cuts.sort(function (a, b) { return a[0] - b[0]; });
    var pos = 0;
    cuts.forEach(function (c) {
      if (c[1] <= pos) return;
      var from = Math.max(c[0], pos);
      if (from > pos) span.appendChild(document.createTextNode(text.slice(pos, from)));
      span.appendChild(el('mark', null, text.slice(from, c[1])));
      pos = c[1];
    });
    if (pos < text.length) span.appendChild(document.createTextNode(text.slice(pos)));
    return span;
  }
  function snippet(text, tokens) {
    var low = text.toLowerCase(), at = -1;
    tokens.some(function (t) { at = low.indexOf(t); return at >= 0; });
    var from = Math.max(0, at - 30), to = Math.min(text.length, from + 90);
    return (from ? '…' : '') + text.slice(from, to) + (to < text.length ? '…' : '');
  }
  var shown = [], active = -1;
  function renderSearch() {
    var query = q.value.trim().toLowerCase(), tokens = query.split(/\s+/).filter(Boolean);
    results.textContent = '';
    shown = [];
    if (tokens.length) {
      INDEX.forEach(function (e) {
        var s = score(e, tokens);
        if (s) shown.push({ e: e, score: s.score, snippet: s.snippet });
      });
      shown.sort(function (a, b) { return b.score - a.score || a.e.order - b.e.order; });
      results.appendChild(el('li', 'sr-head', shown.length ? shown.length + (shown.length === 1 ? ' block' : ' blocks')
        : 'No blocks match')).setAttribute('role', 'presentation');
    } else {
      shown = INDEX.map(function (e) { return { e: e }; });
    }
    var lastWhere = null;
    shown.forEach(function (r, i) {
      var e = r.e, c = e.c;
      if (!tokens.length && e.where !== lastWhere) {
        lastWhere = e.where;
        results.appendChild(el('li', 'sr-head', e.where)).setAttribute('role', 'presentation');
      }
      var li = el('li', 'sr-opt');
      li.id = 'sr-' + i;
      li.setAttribute('role', 'option');
      li.style.setProperty('--accent', kindColor(c.kind));
      li.appendChild(el('span', 'dot'));
      var text = el('span', 'sr-text');
      text.appendChild(marked(c.title, tokens)).className = 'sr-title';
      text.appendChild(el('span', 'sr-kind', c.service || c.kind));
      if (r.snippet) text.appendChild(marked(snippet(e.f[r.snippet], tokens), tokens)).className = 'sr-snip';
      li.appendChild(text);
      if (tokens.length) li.appendChild(el('span', 'sr-where', e.where));
      if (c.detail) {
        var drill = el('button', 'sr-open', '⤢');
        drill.type = 'button';
        drill.tabIndex = -1;
        drill.title = 'Open its slide (Shift+Enter)';
        drill.setAttribute('aria-label', 'Open the ' + c.title + ' slide');
        drill.addEventListener('mousedown', function (ev) { ev.preventDefault(); });
        drill.addEventListener('click', function (ev) { ev.stopPropagation(); choose(i, true); });
        li.appendChild(drill);
      }
      li.addEventListener('mousedown', function (ev) { ev.preventDefault(); });  // keep focus in the box
      li.addEventListener('click', function () { choose(i, false); });
      li.addEventListener('mousemove', function () { if (active !== i) setActive(i, false); });
      results.appendChild(li);
    });
    setActive(shown.length ? 0 : -1, true);
  }
  function setActive(i, scroll) {
    var old = active >= 0 && document.getElementById('sr-' + active);
    if (old) old.setAttribute('aria-selected', 'false');
    active = i;
    var cur = i >= 0 && document.getElementById('sr-' + i);
    if (cur) {
      cur.setAttribute('aria-selected', 'true');
      q.setAttribute('aria-activedescendant', cur.id);
      if (scroll) cur.scrollIntoView({ block: 'nearest' });
    } else q.removeAttribute('aria-activedescendant');
  }
  function openSearch(on) {
    searchBox.classList.toggle('open', on);
    q.setAttribute('aria-expanded', String(on));
    if (on) renderSearch();
  }
  // a pick goes to the slide the block is on and picks it out; `drill`
  // opens the block's own slide instead
  function choose(i, drill) {
    var r = shown[i];
    if (!r) return;
    var e = r.e;
    openSearch(false);
    q.blur();
    if (drill && e.c.detail) goLink(e.slide.ids.concat(e.c.id), null);
    else goLink(e.slide.ids, e.c.id);
  }
  q.addEventListener('focus', function () { openSearch(true); q.select(); });
  q.addEventListener('input', function () { openSearch(true); });
  q.addEventListener('blur', function () { openSearch(false); });
  q.addEventListener('keydown', function (e) {
    e.stopPropagation();  // typing is not a shortcut
    var n = shown.length;
    if (e.key === 'ArrowDown' || e.key === 'ArrowUp') {
      e.preventDefault();
      if (!searchBox.classList.contains('open')) { openSearch(true); return; }
      if (n) setActive((active + (e.key === 'ArrowDown' ? 1 : n - 1)) % n, true);
    } else if (e.key === 'Enter') {
      e.preventDefault();
      choose(active, e.shiftKey);
    } else if (e.key === 'Escape') {
      e.preventDefault();
      if (q.value) { q.value = ''; renderSearch(); }
      else q.blur();
    }
  });

  // -------------------------------------------------------------- pointer
  // A presentation pointer that stands out on the dark slides: a laser dot
  // with a fading trail, a spotlight that dims everything but a circle, a big
  // arrow, a pointing hand or a teacher's pointer stick. It is drawn over the
  // page and follows the mouse; the system cursor is hidden while it is on.
  // `hot` is the tip as a fraction of the drawing; `size` its width at 1x.
  // Its colours are the --art-* properties in viewer.css.
  var POINTERS = dict({
    none: { name: 'Default' },
    laser: { name: 'Laser', size: 18, ratio: 1, hot: [0.5, 0.5] },
    spotlight: { name: 'Spotlight', size: 26, ratio: 1, hot: [0.5, 0.5], radius: 150 },
    arrow: { name: 'Arrow', size: 42, ratio: 32 / 24, hot: [2 / 24, 2 / 32],
      svg: '<svg viewBox="0 0 24 32"><path d="M2 2v24l6.5-6 4 9.5 4-1.7-3.9-9.2H21z" style="fill:var(--art-arrow);stroke:var(--art-ink)"' +
        ' stroke-width="1.6" stroke-linejoin="round"/></svg>' },
    hand: { name: 'Hand', size: 50, ratio: 36 / 32, hot: [13.5 / 32, 1.2 / 36],
      svg: (function () {
        var shapes = '<rect x="11" y="1" width="5" height="19" rx="2.5"/>' +
          '<rect x="15.4" y="10" width="4.6" height="11" rx="2.3"/><rect x="19.5" y="11.2" width="4.6" height="10" rx="2.3"/>' +
          '<rect x="23.6" y="12.8" width="4.4" height="9" rx="2.2"/><rect x="11" y="15" width="17" height="14" rx="5"/>' +
          '<rect x="5" y="15.5" width="6.5" height="12" rx="3" transform="rotate(-32 8 24)"/>';
        return '<svg viewBox="0 0 32 36"><g style="fill:var(--art-ink);stroke:var(--art-ink)" stroke-width="2.6" stroke-linejoin="round">' + shapes +
          '<rect x="12.5" y="27" width="14" height="8" rx="1.8"/></g><g style="fill:var(--art-hand)">' + shapes + '</g>' +
          '<rect x="12.5" y="27.5" width="14" height="7" rx="1.5" style="fill:var(--art-hand-cuff)"/>' +
          '<path d="M15.5 13v6M19.6 14.2v5.6M23.7 15.8v4.6" style="stroke:var(--art-ink)" stroke-width="1.1" stroke-linecap="round"/></svg>';
      })() },
    stick: { name: 'Pointer stick', size: 230, ratio: 1, hot: [5 / 200, 5 / 200],
      svg: '<svg viewBox="0 0 200 200"><defs><linearGradient id="ptr-wood" x1="0" y1="1" x2="1" y2="0">' +
        '<stop offset="0" style="stop-color:var(--art-stick-dark)"/><stop offset=".45" style="stop-color:var(--art-stick-light)"/><stop offset="1" style="stop-color:var(--art-stick-end)"/>' +
        '</linearGradient></defs>' +
        '<path d="M6.2 3.8L196.2 187.8 187.8 196.2 3.8 6.2z" fill="url(#ptr-wood)" style="stroke:var(--art-ink)" stroke-width="1.4" stroke-linejoin="round"/>' +
        '<path d="M6.2 3.8L22 18.4 18.4 22 3.8 6.2z" style="fill:var(--art-stick-tip);stroke:var(--art-ink)" stroke-width="1.4" stroke-linejoin="round"/>' +
        '<path d="M156 151.4L164.6 159.4 159.4 164.6 151.4 156z" style="fill:var(--art-ink)" opacity=".55"/></svg>' }
  });
  var pointerEl = document.getElementById('pointer'), spotEl = document.getElementById('spotlight');
  var trailEl = document.getElementById('trail'), trailCtx = trailEl.getContext('2d');
  var pointerMenu = document.getElementById('pointer-menu'), pointerToggle = document.getElementById('pointer-toggle');
  var ptr = { style: 'none', last: 'laser', scale: 1, x: -999, y: -999, queued: false, trail: [], trailing: false };
  try {
    var saved = JSON.parse(localStorage.getItem('slidive.pointer') || 'null');
    if (saved && POINTERS[saved.style]) ptr.style = saved.style;
    if (saved && POINTERS[saved.last] && saved.last !== 'none') ptr.last = saved.last;
    if (saved && saved.scale >= 0.5 && saved.scale <= 3) ptr.scale = saved.scale;
  } catch (err) { /* file:// without storage */ }
  function savePointer() {
    try { localStorage.setItem('slidive.pointer', JSON.stringify({ style: ptr.style, last: ptr.last, scale: ptr.scale })); }
    catch (err) { /* ignore */ }
  }
  function setPointer(style, scale) {
    if (scale != null) ptr.scale = Math.min(3, Math.max(0.5, scale));
    ptr.style = POINTERS[style] ? style : 'none';
    if (ptr.style !== 'none') ptr.last = ptr.style;
    var st = POINTERS[ptr.style], w = (st.size || 0) * ptr.scale;
    document.documentElement.classList.toggle('pointer-on', ptr.style !== 'none');
    pointerEl.className = ptr.style === 'none' ? '' : 'p-' + ptr.style;
    pointerEl.innerHTML = st.svg || '';
    pointerEl.style.width = w + 'px';
    pointerEl.style.height = w * (st.ratio || 1) + 'px';
    spotEl.classList.toggle('on', ptr.style === 'spotlight');
    spotEl.style.setProperty('--r', (st.radius || 0) * ptr.scale + 'px');
    pointerToggle.classList.toggle('on', ptr.style !== 'none');
    ptr.trail = [];
    savePointer();
    renderPointerMenu();
    drawPointer();
  }
  function drawPointer() {
    ptr.queued = false;
    var st = POINTERS[ptr.style];
    if (ptr.style === 'none') return;
    var w = st.size * ptr.scale, h = w * st.ratio;
    pointerEl.style.transform = 'translate(' + (ptr.x - st.hot[0] * w).toFixed(1) + 'px,' + (ptr.y - st.hot[1] * h).toFixed(1) + 'px)';
    if (ptr.style === 'spotlight') {
      spotEl.style.setProperty('--mx', ptr.x + 'px');
      spotEl.style.setProperty('--my', ptr.y + 'px');
    }
  }
  // the laser leaves a short trail that fades within a quarter of a second
  var TRAIL_MS = 240;
  function sizeTrail() {
    var k = window.devicePixelRatio || 1;
    trailEl.width = innerWidth * k;
    trailEl.height = innerHeight * k;
    trailCtx.setTransform(k, 0, 0, k, 0, 0);
  }
  function drawTrail(now) {
    trailCtx.clearRect(0, 0, innerWidth, innerHeight);
    ptr.trail = ptr.trail.filter(function (p) { return now - p.t < TRAIL_MS; });
    var dot = POINTERS.laser.size * ptr.scale;
    trailCtx.lineCap = 'round';
    var rgb = getComputedStyle(trailEl).getPropertyValue('--art-laser-trail');
    for (var i = 1; i < ptr.trail.length; i++) {
      var a = ptr.trail[i - 1], b = ptr.trail[i], life = 1 - (now - b.t) / TRAIL_MS;
      trailCtx.strokeStyle = 'rgba(' + rgb + ', ' + (0.55 * life).toFixed(3) + ')';
      trailCtx.lineWidth = Math.max(1, dot * 0.55 * life);
      trailCtx.beginPath();
      trailCtx.moveTo(a.x, a.y);
      trailCtx.lineTo(b.x, b.y);
      trailCtx.stroke();
    }
    if (ptr.trail.length > 1) requestAnimationFrame(drawTrail);
    else { ptr.trailing = false; trailCtx.clearRect(0, 0, innerWidth, innerHeight); }
  }
  window.addEventListener('pointermove', function (e) {
    if (e.pointerType === 'touch') return;
    ptr.x = e.clientX;
    ptr.y = e.clientY;
    document.documentElement.classList.remove('pointer-away');
    if (ptr.style === 'laser' && !reduceMotion) {
      ptr.trail.push({ x: ptr.x, y: ptr.y, t: performance.now() });
      if (!ptr.trailing) { ptr.trailing = true; requestAnimationFrame(drawTrail); }
    }
    if (!ptr.queued) { ptr.queued = true; requestAnimationFrame(drawPointer); }
  }, true);
  // hide it while the mouse is outside the window
  document.addEventListener('mouseout', function (e) {
    if (!e.relatedTarget) document.documentElement.classList.add('pointer-away');
  });
  window.addEventListener('resize', sizeTrail);
  sizeTrail();

  function renderPointerMenu() {
    pointerMenu.textContent = '';
    pointerMenu.appendChild(el('div', 'pm-head', 'Pointer'));
    var grid = el('div', 'pm-grid');
    grid.setAttribute('role', 'radiogroup');
    grid.setAttribute('aria-label', 'Pointer style');
    Object.keys(POINTERS).forEach(function (k) {
      var b = el('button', 'pm-opt');
      b.type = 'button';
      b.dataset.style = k;
      b.setAttribute('role', 'radio');
      b.setAttribute('aria-checked', String(ptr.style === k));
      b.tabIndex = ptr.style === k ? 0 : -1;
      var pv = el('span', 'pm-preview pv-' + k);
      if (POINTERS[k].svg) pv.innerHTML = POINTERS[k].svg;
      b.appendChild(pv);
      b.appendChild(el('span', 'pm-name', POINTERS[k].name));
      b.addEventListener('click', function () { setPointer(k); b = pointerMenu.querySelector('[data-style="' + k + '"]'); if (b) b.focus(); });
      grid.appendChild(b);
    });
    pointerMenu.appendChild(grid);
    var row = el('label', 'pm-size');
    row.appendChild(el('span', null, 'Size'));
    var range = el('input');
    range.type = 'range';
    range.min = '0.5';
    range.max = '3';
    range.step = '0.1';
    range.value = String(ptr.scale);
    range.disabled = ptr.style === 'none';
    var out = el('span', 'pm-val', ptr.scale.toFixed(1) + '×');
    range.addEventListener('input', function () {
      ptr.scale = parseFloat(range.value);
      out.textContent = ptr.scale.toFixed(1) + '×';
      var st = POINTERS[ptr.style], w = (st.size || 0) * ptr.scale;
      pointerEl.style.width = w + 'px';
      pointerEl.style.height = w * (st.ratio || 1) + 'px';
      spotEl.style.setProperty('--r', (st.radius || 0) * ptr.scale + 'px');
      savePointer();
      drawPointer();
    });
    row.appendChild(range);
    row.appendChild(out);
    pointerMenu.appendChild(row);
    pointerMenu.appendChild(el('div', 'pm-foot', 'P turns it on and off · Esc closes'));
  }
  function openPointerMenu(on) {
    pointerMenu.hidden = !on;
    pointerToggle.setAttribute('aria-expanded', String(on));
    if (on) {
      renderPointerMenu();
      var cur = pointerMenu.querySelector('[aria-checked="true"]');
      if (cur) cur.focus({ preventScroll: true });
    }
  }
  pointerToggle.addEventListener('click', function (e) { e.stopPropagation(); openPointerMenu(pointerMenu.hidden); });
  document.addEventListener('pointerdown', function (e) {
    if (!pointerMenu.hidden && !e.target.closest('#pointer-menu, #pointer-toggle')) openPointerMenu(false);
  }, true);
  // arrows move between the styles, as in any radio group
  pointerMenu.addEventListener('keydown', function (e) {
    var keys = { ArrowRight: 1, ArrowDown: 1, ArrowLeft: -1, ArrowUp: -1 };
    if (e.key === 'Escape') { e.preventDefault(); e.stopPropagation(); openPointerMenu(false); pointerToggle.focus(); return; }
    if (!(e.key in keys) || !e.target.closest('.pm-opt')) { e.stopPropagation(); return; }
    e.preventDefault();
    e.stopPropagation();
    var names = Object.keys(POINTERS), i = names.indexOf(e.target.dataset.style);
    setPointer(names[(i + keys[e.key] + names.length) % names.length]);
    var next = pointerMenu.querySelector('[aria-checked="true"]');
    if (next) next.focus();
  });
  setPointer(ptr.style);

  // -------------------------------------------------------------- events
  window.addEventListener('hashchange', sync);
  // `/` or Ctrl/Cmd+K: search
  window.addEventListener('keydown', function (e) {
    var typing = e.target.closest && e.target.closest('input, textarea');
    if (((e.key === 'k' || e.key === 'K') && (e.ctrlKey || e.metaKey)) || (e.key === '/' && !typing)) {
      e.preventDefault();
      e.stopImmediatePropagation();
      q.focus();
    }
  });
  window.addEventListener('keydown', function (e) {
    if ((e.key === 't' || e.key === 'T') && !busy && view) {
      flipTilt = !flipTilt;
      rest(view, true);
      return;
    }
    if ((e.key === 'l' || e.key === 'L') && !busy && !e.target.closest('input, textarea')) {
      legendOn = !legendOn;
      reserveLegend();
      if (view) rest(view, true);
      return;
    }
    if (e.key === 'Escape' || (e.key === 'Backspace' && e.target === document.body)) {
      if (!pointerMenu.hidden) openPointerMenu(false);
      else if (panel.classList.contains('open')) closePanel();
      else if (treeOn && tree.contains(document.activeElement)) { showTree(false); treeToggle.focus(); }
      else if (stack.length > 1 && view) navigate(view.back || idsOf(stack.slice(0, -1)));
      return;
    }
    // S: the slide tree; works from inside the tree too, so the same key closes it
    if ((e.key === 's' || e.key === 'S') && !e.ctrlKey && !e.metaKey && !e.altKey &&
        !e.target.closest('#panel, #pointer-menu, input, textarea')) {
      e.preventDefault();
      showTree(!treeOn);
      return;
    }
    if ((e.key === 'p' || e.key === 'P') && !e.ctrlKey && !e.metaKey && !e.altKey &&
        !e.target.closest('#panel, #tree, input, textarea')) {
      setPointer(ptr.style === 'none' ? ptr.last : 'none');
      return;
    }
    if ((e.key === 'e' || e.key === 'E') && !e.ctrlKey && !e.metaKey && !e.altKey &&
        !e.target.closest('#panel, #tree, input, textarea')) {
      toggleAll();
      return;
    }
    // zoom keys; Ctrl/Cmd +/- stay with the browser's own page zoom
    if (e.ctrlKey || e.metaKey || e.altKey || e.target.closest('#panel, #tree, input, textarea')) return;
    var PAN = { ArrowLeft: [1, 0], ArrowRight: [-1, 0], ArrowUp: [0, 1], ArrowDown: [0, -1] }[e.key];
    if (e.key === '+' || e.key === '=') zoomBy(ZSTEP);
    else if (e.key === '-' || e.key === '_') zoomBy(1 / ZSTEP);
    else if (e.key === '0') { if (!busy && view) resetLens(view, 'anim'); }
    else if (PAN && view && zoomed(view)) { e.preventDefault(); panBy(PAN[0] * 120, PAN[1] * 120, 'anim'); }
  });
  viewport.addEventListener('click', function (e) {
    if (!e.target.closest('.card, .glabel, .zhead')) closePanel();
  });
  window.addEventListener('resize', function () {
    reserveTree();
    if (!busy && view) { rest(view, false); setLens(view, view.zoom.z, view.zoom.x, view.zoom.y); }
  });

  // Wheel and trackpad pinch zoom around the pointer (pinch arrives as a
  // wheel event with ctrlKey). Same rates as d3-zoom.
  window.addEventListener('wheel', function (e) {
    var own = e.target.closest('#panel, #tree, #search-results, #pointer-menu');
    if (own && !e.ctrlKey) return;  // let the panel, the tree and the search list scroll
    e.preventDefault();             // and no page zoom on pinch
    if (busy || !view || own) return;
    var d = -e.deltaY * (e.deltaMode === 1 ? 0.05 : e.deltaMode ? 1 : 0.002) * (e.ctrlKey ? 10 : 1);
    var r = viewport.getBoundingClientRect(), x = e.clientX - r.left, y = e.clientY - r.top;
    if (e.target.closest('#minimap')) { x = r.width / 2; y = r.height / 2; }  // around the window's middle
    lensMove(Math.pow(2, d), x, y, x, y);
  }, { passive: false });

  // Drag to pan (mouse, pen or one finger), two fingers to pinch. A press
  // turns into a drag only after a few pixels, so plain clicks still open
  // blocks; the click that ends a drag is swallowed.
  var points = new Map(), dragging = false, swallowClick = false;
  viewport.addEventListener('pointerdown', function (e) {
    if (busy || !view || (e.pointerType === 'mouse' && e.button !== 0)) return;
    if (!points.size) { dragging = false; swallowClick = false; }
    points.set(e.pointerId, { x: e.clientX, y: e.clientY, x0: e.clientX, y0: e.clientY });
  });
  window.addEventListener('pointermove', function (e) {
    var p = points.get(e.pointerId);
    if (!p) return;
    if (busy) { endGesture(); return; }
    if (!dragging) {
      if (points.size < 2 && Math.hypot(e.clientX - p.x0, e.clientY - p.y0) < 5) return;
      dragging = true;
      viewport.classList.add('panning');
      view.rig.style.transform = '';
      var sel = window.getSelection && window.getSelection();
      if (sel) sel.removeAllRanges();
    }
    try { viewport.setPointerCapture(e.pointerId); } catch (err) { /* pointer already gone */ }
    var before = spread();
    p.x = e.clientX; p.y = e.clientY;
    var after = spread(), r = viewport.getBoundingClientRect();
    lensMove(before.d && after.d ? after.d / before.d : 1,
      before.x - r.left, before.y - r.top, after.x - r.left, after.y - r.top);
  });
  // centre of the active pointers and, for two, the distance between them
  function spread() {
    var ps = Array.from(points.values()).slice(0, 2), x = 0, y = 0;
    ps.forEach(function (p) { x += p.x / ps.length; y += p.y / ps.length; });
    return { x: x, y: y, d: ps.length === 2 ? Math.hypot(ps[0].x - ps[1].x, ps[0].y - ps[1].y) : 0 };
  }
  function endGesture() {
    points.clear();
    if (dragging) swallowClick = true;
    dragging = false;
    viewport.classList.remove('panning');
  }
  function liftPointer(e) {
    if (!points.delete(e.pointerId) || points.size) return;
    if (dragging) { swallowClick = true; setTimeout(function () { swallowClick = false; }, 0); }
    dragging = false;
    viewport.classList.remove('panning');
  }
  window.addEventListener('pointerup', liftPointer);
  window.addEventListener('pointercancel', liftPointer);
  window.addEventListener('click', function (e) {
    if (!swallowClick || !viewport.contains(e.target)) return;
    swallowClick = false;
    e.stopPropagation();
    e.preventDefault();
  }, true);

  zoomUi.addEventListener('click', function (e) {
    var b = e.target.closest('button');
    if (!b || b.id === 'pointer-toggle' || busy || !view) return;
    if (b.dataset.zoom === 'all') toggleAll();
    else if (b.dataset.zoom === 'in') zoomBy(ZSTEP);
    else if (b.dataset.zoom === 'out') zoomBy(1 / ZSTEP);
    else resetLens(view, 'anim');
  });

  // subtle parallax for depth
  window.addEventListener('mousemove', function (e) {
    if (busy || reduceMotion || !view || tiltOf(view) === 0) return;  // no parallax in top-down view
    if (dragging || view.zoom.z !== 1) return;                        // nor when magnified
    var nx = e.clientX / innerWidth - 0.5, ny = e.clientY / innerHeight - 0.5;
    // a slight sway (about ±1°), just enough to read as depth
    view.rig.style.transform = 'rotateY(' + (nx * 2).toFixed(2) + 'deg) rotateX(' + (-ny * 1.2).toFixed(2) + 'deg)';
  });

  // ---------------------------------------------------------------- start
  injectStyles(SPEC.root);
  buildTree();
  var start = parseHash(), initial = resolve(start.ids);
  jump(initial, sanitize(initial[initial.length - 1].layout, start.open || []));
  canonical();
})();
