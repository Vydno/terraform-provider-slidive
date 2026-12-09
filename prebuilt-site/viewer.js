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
  var reduceMotion = window.matchMedia('(prefers-reduced-motion: reduce)').matches;
  var DUR = reduceMotion ? 1 : 950;
  document.documentElement.style.setProperty('--dur', DUR + 'ms');

  // Provider-neutral component kinds; the concrete service ("RDS", "Azure SQL") comes from the spec.
  var KIND_COLOR = {
    service: '#60a5fa', function: '#fb923c', database: '#34d399', cache: '#f87171', queue: '#fbbf24',
    storage: '#a78bfa', gateway: '#2dd4bf', loadbalancer: '#818cf8', cdn: '#22d3ee', dns: '#a3e635',
    security: '#f43f5e', user: '#f472b6', external: '#94a3b8', generic: '#38bdf8'
  };
  var CLOUD = { aws: 'AWS', azure: 'Azure', gcp: 'GCP', cloudflare: 'Cloudflare', k8s: 'K8s' };
  var ICON = {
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
  };
  // Predefined connection types (kind of slidive_relation), in legend order.
  var REL = [
    ['sync', 'request / response'], ['async', 'event / message'], ['data', 'data read / write'],
    ['stream', 'stream / replication'], ['network', 'network path'], ['dependency', 'depends on'],
    ['control', 'deploy / control']
  ];
  // Predefined group looks (kind of slidive_group).
  var GROUP = {
    account: 'account', region: 'region', zone: 'availability zone', network: 'network', subnet: 'subnet',
    resource_group: 'resource group', cluster: 'cluster', boundary: 'trust boundary', external: 'external', generic: 'group'
  };

  var viewport = document.getElementById('viewport');
  var crumbs = document.getElementById('crumbs');
  var caption = document.getElementById('caption');
  var legend = document.getElementById('legend');
  var panel = document.getElementById('panel');

  var stack = [];      // frames: {layout, comp}; stack[0].comp === null (root)
  var view = null;     // rendered current level: {scene, rig, plane, geom, layout}
  var busy = false, pending = false, uid = 0;

  // -------------------------------------------------------------- helpers
  function arr(x) { return x || []; }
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
      return '<p>' + inline(lines.join('<br>')) + '</p>';
    }).join('');
  }

  // Collect slidive_style blocks into one stylesheet. CSS comes from the
  // diagram author's own Terraform code; it is inserted as text, not HTML.
  function injectStyles(root) {
    var rules = {};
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
  // through their centre (they sit "on" the border).
  function geom(layout) {
    var comps = flatComps(layout), groups = flatGroups(layout);
    var cols = Math.max(1, Math.ceil(Math.sqrt(comps.length)));
    var cell = {};
    comps.forEach(function (c, i) {
      cell[c.id] = { x: c.x != null ? c.x : i % cols, y: c.y != null ? c.y : Math.floor(i / cols) };
    });

    var foot = {};  // group id -> {interior, full} in grid units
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

    var lp = {}, rp = {}, tp = {}, bp = {};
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
    var colX = {}, rowY = {}, acc = 0, c;
    for (c = minX; c <= maxX; c++) {
      colX[c] = acc;
      acc += CARD_W + Math.max(GAP_X, (rp[c] || 0) + (lp[c + 1] || 0) + SEP);
    }
    acc = 0;
    for (c = minY; c <= maxY; c++) {
      rowY[c] = acc;
      acc += CARD_H + Math.max(GAP_Y, (bp[c] || 0) + (tp[c + 1] || 0) + SEP);
    }

    var rects = {}, frames = [];
    comps.forEach(function (c) {
      rects[c.id] = { x: colX[cell[c.id].x], y: rowY[cell[c.id].y], w: CARD_W, h: CARD_H };
    });
    var owner = {};  // component id -> owning group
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

    // shift everything so the drawing starts at PAD
    var all = null;
    Object.keys(rects).forEach(function (k) { all = unionRect(all, rects[k]); });
    Object.keys(rects).forEach(function (k) { rects[k].x += PAD - all.x; rects[k].y += PAD - all.y; });
    var maxDepth = frames.reduce(function (m, f) { return Math.max(m, f.depth + 1); }, 0);
    return { W: all.w + 2 * PAD, H: all.h + 2 * PAD, rects: rects, frames: frames, maxDepth: maxDepth, owner: owner };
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
    var defs = svgEl('defs', {});
    defs.appendChild(marker);
    svg.appendChild(defs);
    return 'url(#' + id + ')';
  }

  function buildLinks(layout, g) {
    var svg = svgEl('svg', { 'class': 'links', width: g.W, height: g.H, viewBox: '0 0 ' + g.W + ' ' + g.H });
    svg.style.transform = 'translateZ(' + (groupZ(g.maxDepth) + 2) + 'px)';
    var arrow = arrowMarker(svg);
    arr(layout.relations).forEach(function (rel) {
      var a = g.rects[rel.from], b = g.rects[rel.to];
      if (!a || !b) return;
      var acx = a.x + a.w / 2, acy = a.y + a.h / 2, bcx = b.x + b.w / 2, bcy = b.y + b.h / 2;
      if (contains(a, bcx, bcy) || contains(b, acx, acy)) return;  // e.g. group -> its own member
      var p1 = exitPoint(a, bcx, bcy, 8), p2 = exitPoint(b, acx, acy, 12);
      var kind = 'k-' + safe(rel.kind || 'sync');
      var path = svgEl('path', {
        d: 'M' + p1.x + ' ' + p1.y + 'L' + p2.x + ' ' + p2.y,
        'class': 'rel ' + kind + styleClass(rel.style),
        'marker-end': arrow
      });
      if (rel.bidirectional) path.setAttribute('marker-start', arrow);
      svg.appendChild(path);
      if (rel.label) {
        var t = svgEl('text', { x: (p1.x + p2.x) / 2, y: (p1.y + p2.y) / 2 - 7, 'text-anchor': 'middle', 'class': 'rl ' + kind });
        t.textContent = rel.label;
        svg.appendChild(t);
      }
    });
    return svg;
  }

  function buildGroup(f, ids) {
    var g = f.g, r = f.rect;
    var box = el('div', 'group ' + groupClass(g) + styleClass(g.style));
    box.style.cssText = 'left:' + r.x + 'px;top:' + r.y + 'px;width:' + r.w + 'px;height:' + r.h + 'px;' +
      'transform:translateZ(' + groupZ(f.depth) + 'px)';
    var label = el('div', 'glabel');
    label.tabIndex = 0;
    label.setAttribute('role', 'button');
    label.setAttribute('aria-label', g.title + ' — details');
    var badge = cloudBadge(g, groupLabel(g), f.parent && f.parent.cloud);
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
      kind.style.setProperty('--accent', KIND_COLOR[c.kind] || KIND_COLOR.generic);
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
    var slot = el('div', 'slot' + (c.detail ? ' has-detail' : ''));
    slot.dataset.id = c.id;
    slot.style.cssText = 'left:' + r.x + 'px;top:' + r.y + 'px;width:' + r.w + 'px;height:' + r.h + 'px;' +
      '--accent:' + (KIND_COLOR[c.kind] || KIND_COLOR.generic);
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
    card.setAttribute('aria-label', c.title + (c.detail ? ' — zoom in' : ' — details'));
    card.appendChild(cardHead(c, false, parentCloud));
    card.appendChild(el('div', 'title', c.title));
    if (c.description) card.appendChild(el('div', 'desc', firstPara(c.description)));

    var foot = el('div', 'foot');
    foot.appendChild(c.detail ? el('span', 'inside', '⤢ ' + flatComps(c.detail).length + ' inside') : el('span'));
    var info = el('button', 'info', 'i');
    info.type = 'button';
    info.title = 'Details';
    info.setAttribute('aria-label', 'Details of ' + c.title);
    info.addEventListener('click', function (e) { e.stopPropagation(); openPanel(c, ids); });
    foot.appendChild(info);
    card.appendChild(foot);

    var activate = function () {
      if (c.detail) navigate(ids.concat(c.id));
      else openPanel(c, ids);
    };
    slot.addEventListener('click', activate);
    card.addEventListener('keydown', function (e) {
      if (e.target !== card) return;
      if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); activate(); }
      if (e.key === 'i') { e.preventDefault(); openPanel(c, ids); }
    });
    slot.appendChild(card);
    return slot;
  }

  function buildView(layout, ids) {
    var g = geom(layout);
    var scene = el('div', 'scene'), rig = el('div', 'rig'), plane = el('div', 'plane' + styleClass(layout.style));
    plane.style.width = g.W + 'px';
    plane.style.height = g.H + 'px';
    plane.style.marginLeft = -g.W / 2 + 'px';
    plane.style.marginTop = -g.H / 2 + 'px';
    plane.appendChild(el('div', 'floor'));
    g.frames.slice().sort(function (a, b) { return a.depth - b.depth; })
      .forEach(function (f) { plane.appendChild(buildGroup(f, ids)); });
    plane.appendChild(buildLinks(layout, g));
    flatComps(layout).forEach(function (c) {
      var own = g.owner[c.id];
      plane.appendChild(buildSlot(c, g.rects[c.id], ids, own && own.cloud));
    });
    rig.appendChild(plane);
    scene.appendChild(rig);
    return { scene: scene, rig: rig, plane: plane, geom: g, layout: layout };
  }

  function tiltOf(v) {
    var t = v.layout.tilt != null ? v.layout.tilt : DEFAULT_TILT;
    return flipTilt ? (t === 0 ? PREVIEW_TILT : 0) : t;
  }

  function slotOf(v, id) { return v.plane.querySelector('.slot[data-id="' + CSS.escape(id) + '"]'); }

  // ------------------------------------------------------------- camera
  // Every transform uses the same function list so CSS can interpolate it.
  function setT(v, rx, s, tx, ty, animate) {
    v.plane.classList.toggle('no-anim', !animate);
    v.plane.style.transform = 'rotateX(' + rx + 'deg) scale(' + s + ') translate(' + tx + 'px,' + ty + 'px)';
  }
  function fit(v) {
    var g = v.geom, tilt = Math.cos(tiltOf(v) * Math.PI / 180);
    return Math.min(viewport.clientWidth * 0.92 / g.W, (innerHeight - 170) / (g.H * tilt), 1.35);
  }
  // The legend sits top-right; keep the drawing out from under it.
  var legendOn = true;
  function reserveLegend() {
    var show = legendOn && legend.childNodes.length > 0;
    legend.classList.toggle('off', !show);
    var w = show && innerWidth > 640 ? legend.offsetWidth + 30 : 0;
    viewport.style.right = w + 'px';
  }
  function rest(v, animate) {
    v.scene.classList.toggle('flat', tiltOf(v) === 0);
    if (tiltOf(v) === 0) v.rig.style.transform = '';
    setT(v, tiltOf(v), fit(v), 0, 0, animate);
  }
  function focus(v, id, animate) {
    var g = v.geom, r = g.rects[id];
    var s = Math.max(innerWidth / r.w, innerHeight / r.h) * 1.04;  // cover the whole screen (legend hidden meanwhile)
    setT(v, 0, s, -(r.x + r.w / 2 - g.W / 2), -(r.y + r.h / 2 - g.H / 2), animate);
  }
  function shrunk(v, animate) { setT(v, 0, fit(v) * 0.28, 0, 0, animate); }
  function hideHud() { caption.classList.add('hidden'); legend.classList.add('hidden'); }

  // ---------------------------------------------------------- transitions
  async function zoomIn(frame) {
    var from = view, comp = frame.comp, slot = slotOf(from, comp.id);
    var ids = idsOf(stack).concat(comp.id);
    from.rig.style.transform = '';
    hideHud();
    from.plane.classList.add('zooming');
    slot.classList.add('target');
    focus(from, comp.id, true);
    await wait(DUR * 0.5);
    slot.classList.add('portal');
    await wait(DUR * 0.4);

    var to = buildView(frame.layout, ids);
    to.scene.style.opacity = '0';
    shrunk(to, false);
    viewport.appendChild(to.scene);
    reflow(to.plane);
    to.scene.style.opacity = '1';
    rest(to, true);
    from.scene.style.opacity = '0';
    stack.push(frame);
    view = to;
    renderHud();
    await wait(DUR);
    from.scene.remove();
  }

  async function zoomOut() {
    var from = view, leaving = stack.pop();
    var to = buildView(stack[stack.length - 1].layout, idsOf(stack));
    var slot = slotOf(to, leaving.comp.id);
    from.rig.style.transform = '';
    hideHud();
    to.plane.classList.add('zooming');
    slot.classList.add('target', 'portal');
    focus(to, leaving.comp.id, false);
    viewport.insertBefore(to.scene, from.scene);
    reflow(to.plane);

    shrunk(from, true);
    from.scene.style.opacity = '0';
    await wait(DUR * 0.45);
    slot.classList.remove('portal');
    to.plane.classList.remove('zooming');
    rest(to, true);
    view = to;
    renderHud();
    await wait(DUR);
    slot.classList.remove('target');
    from.scene.remove();
  }

  function jump(frames) {
    if (view) view.scene.remove();
    stack = frames;
    var top = frames[frames.length - 1];
    view = buildView(top.layout, idsOf(frames));
    rest(view, false);
    viewport.appendChild(view.scene);
    renderHud();
  }

  // ------------------------------------------------------- navigation (hash)
  function idsOf(frames) { return frames.slice(1).map(function (f) { return f.comp.id; }); }
  function hashIds() {
    return location.hash.replace(/^#\/?/, '').split('/').filter(Boolean).map(decodeURIComponent);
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
  function navigate(ids) { location.hash = '#/' + ids.map(encodeURIComponent).join('/'); }
  function replaceHash(ids) { history.replaceState(null, '', '#/' + ids.map(encodeURIComponent).join('/')); }

  // Walk from the current level to the hash target one animated step at a time.
  async function sync() {
    if (busy) { pending = true; return; }
    busy = true;
    try {
      for (;;) {
        pending = false;
        var want = resolve(hashIds()), k = 0;
        while (k < want.length && k < stack.length && want[k].comp === stack[k].comp) k++;
        if (stack.length > k) { closePanel(); await zoomOut(); }
        else if (want.length > k) { closePanel(); await zoomIn(want[k]); }
        else {
          if (want.length - 1 !== hashIds().length) replaceHash(idsOf(want));  // drop invalid hash parts
          break;
        }
      }
    } finally {
      busy = false;
      renderHud();
      if (pending) sync();
    }
  }

  // ------------------------------------------------------------------ HUD
  function renderHud() {
    crumbs.textContent = '';
    stack.forEach(function (f, i) {
      if (i) crumbs.appendChild(el('span', 'sep', '›'));
      var b = el('button', null, i ? f.comp.title : f.layout.title);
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
    caption.classList.remove('hidden');
    renderLegend(top);
    document.title = (stack.length > 1 ? top.title + ' · ' : '') + (SPEC.title || SPEC.root.title);
  }

  // Legend: only the connection and group types used on the current level.
  function renderLegend(layout) {
    legend.textContent = '';
    var used = {};
    arr(layout.relations).forEach(function (r) { used[r.kind || 'sync'] = true; });
    var rels = REL.filter(function (k) { return used[k[0]]; });
    var gkinds = [], seen = {};
    flatGroups(layout).forEach(function (n) {
      var key = n.g.kind + '|' + (n.g.exposure || '');
      if (!seen[key]) { seen[key] = true; gkinds.push({ kind: n.g.kind, exposure: n.g.exposure }); }
    });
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
    var keys = Object.keys(c.meta || {}).sort();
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
    if (c.detail) {
      var go = el('button', 'go', 'Zoom in ⤢');
      go.type = 'button';
      go.addEventListener('click', function () { closePanel(); navigate(ids.concat(c.id)); });
      panel.appendChild(go);
    }
    panel.classList.add('open');
    close.focus({ preventScroll: true });
  }
  function closePanel() { panel.classList.remove('open'); }

  // -------------------------------------------------------------- events
  window.addEventListener('hashchange', sync);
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
      if (panel.classList.contains('open')) closePanel();
      else if (stack.length > 1) navigate(idsOf(stack.slice(0, -1)));
    }
  });
  viewport.addEventListener('click', function (e) {
    if (!e.target.closest('.card, .glabel')) closePanel();
  });
  window.addEventListener('resize', function () { if (!busy && view) rest(view, false); });
  // subtle parallax for depth
  window.addEventListener('mousemove', function (e) {
    if (busy || reduceMotion || !view || tiltOf(view) === 0) return;  // no parallax in top-down view
    var nx = e.clientX / innerWidth - 0.5, ny = e.clientY / innerHeight - 0.5;
    view.rig.style.transform = 'rotateY(' + (nx * 5).toFixed(2) + 'deg) rotateX(' + (-ny * 3).toFixed(2) + 'deg)';
  });

  // ---------------------------------------------------------------- start
  injectStyles(SPEC.root);
  var initial = resolve(hashIds());
  jump(initial);
  if (initial.length - 1 !== hashIds().length) replaceHash(idsOf(initial));
})();
