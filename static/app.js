// SkywayHero browser glue: toasts, the copy-link button and panning and zooming the map.
// Everything else is htmx. Toasts are Oat's (oat.min.js) and the map uses Panzoom
// (panzoom.min.js); both load before this file.
(function () {
  "use strict";

  // internal.flash() kinds are info, warn and error; Oat's variants are info, warning and danger.
  var VARIANTS = { warn: "warning", error: "danger" };

  function toast(message, kind) {
    if (!message || !window.ot) return;
    ot.toast(message, "", { variant: VARIANTS[kind] || "info", placement: "bottom-center" });
  }

  // internal.flash() in SQL sends HX-Trigger: {"flash": {"message": "...", "kind": "..."}}
  document.body.addEventListener("flash", function (e) {
    toast(e.detail && e.detail.message, e.detail && e.detail.kind);
  });

  // PostgREST errors come back as JSON, and htmx doesn't swap 4xx/5xx responses.
  document.body.addEventListener("htmx:responseError", function (e) {
    var xhr = e.detail.xhr;
    var msg = "Something went wrong (" + xhr.status + ").";
    try {
      var body = JSON.parse(xhr.responseText);
      if (body && body.message) msg = body.message;
    } catch (_) { /* not JSON */ }
    toast(msg, "error");
  });

  document.body.addEventListener("htmx:sendError", function () {
    toast("Network error. Check your connection and try again.", "error");
  });

  document.addEventListener("click", function (e) {
    var btn = e.target.closest("[data-copy-path]");
    if (!btn) return;
    var url = location.origin + btn.getAttribute("data-copy-path");
    navigator.clipboard.writeText(url).then(
      function () { toast("Link copied: " + url); },
      function () { toast(url); });
  });

  // The skyway map fills the window and moves like a street map: drag it (one finger on a
  // touch screen) to move it, and scroll (or pinch) to zoom; the buttons zoom too. The top bar
  // and a panel down the left side cover part of the map, so the map keeps to what they leave
  // in sight: you can move it until the edge of the drawing reaches the middle of that, and a
  // building the page is about starts in sight. The map stays where you left it as you move
  // between pages: see "Where the map starts". Zooming keeps the markers and names the same
  // size on screen and shows the names that fit: see mapNames.
  var VIEW = "map-view";  // sessionStorage: the last map view in this tab

  function lastView() {
    try {
      var v = JSON.parse(sessionStorage.getItem(VIEW));
      if (v && isFinite(v.scale) && isFinite(v.x) && isFinite(v.y)) return v;
    } catch (_) { /* no storage, or not ours */ }
    return null;
  }

  function setUpMap(wrap) {
    var view = wrap.querySelector(".map-view");
    var svg = view && view.querySelector("svg.map");
    if (!svg || !window.Panzoom || !view.clientWidth) return;  // no map, or hidden behind a panel on a phone
    var vb = svg.viewBox.baseVal;

    // The part of the map in sight (in window coordinates): below the top bar, and right of a
    // panel down the left side.
    function sight() {
      var r = view.getBoundingClientRect(), s = { left: r.left, top: r.top, right: r.right, bottom: r.bottom };
      var bar = document.querySelector("[data-topnav]"), panel = document.querySelector("main.panel");
      if (bar) s.top = Math.max(s.top, bar.getBoundingClientRect().bottom);
      if (panel) {
        var p = panel.getBoundingClientRect();
        if (p.width && p.right < r.right && p.left < r.left + r.width / 2 && p.top < s.bottom && p.bottom > s.top) s.left = Math.max(s.left, p.right);
      }
      return s;
    }
    // Where the middle of what's in sight is, from the middle of the map, and the size of a
    // map unit at the whole-map size (the SVG fits the drawing in).
    function middle() {
      var r = view.getBoundingClientRect(), s = sight();
      return { x: (s.left + s.right - r.left - r.right) / 2, y: (s.top + s.bottom - r.top - r.bottom) / 2, sight: s, box: r };
    }
    function unit() { return Math.min(view.clientWidth / vb.width, view.clientHeight / vb.height); }
    // The most the map zooms in: until a map unit takes 7px on screen. That's four times the
    // whole-map size on a wide screen, and more on a phone, so a phone can get as close.
    function maxScale() { return Math.max(4, 7 / unit()); }

    // The markers and names keep their size: site.css divides it by --z, the pixels a map unit
    // takes on screen, and shrinks the markers by --dot when zoomed far out. Which names fit
    // depends on it too, so they're placed again once the zoom stops changing (or at once, as
    // the map starts).
    var placeNames = mapNames(svg), shown = 0, timer = 0;
    function zoomTo(scale, now) {
      var z = unit() * scale;
      if (z === shown && !now) return;
      shown = z;
      svg.style.setProperty("--z", z);
      svg.style.setProperty("--dot", dotScale(z));
      clearTimeout(timer);
      if (now) placeNames(z);
      else timer = setTimeout(function () { placeNames(z); }, 100);
    }
    zoomTo(1, true);

    // Panzoom draws the map at scale(s) translate(x, y) from its middle, so a point d from the
    // middle is drawn at s * (d + x). This keeps the point in the middle of what's in sight on
    // the drawing, and tells Panzoom where the map ended up, unless a newer move is already on
    // its way (Panzoom draws each move on the next frame).
    var pz;
    function keep(s, x, y) {
      var m = middle(), k = unit(), hw = vb.width * k / 2, hh = vb.height * k / 2;
      return [Math.max(m.x / s - hw, Math.min(m.x / s + hw, x)), Math.max(m.y / s - hh, Math.min(m.y / s + hh, y))];
    }
    pz = Panzoom(svg, {
      minScale: 1, maxScale: maxScale(), step: 0.5, cursor: "grab", touchAction: "none", pinchAndPan: true,
      setTransform: function (el, t) {
        var p = keep(t.scale, t.x, t.y);
        el.style.transform = "scale(" + t.scale + ") translate(" + p[0] + "px, " + p[1] + "px)";
        zoomTo(t.scale);
        if (!pz || (p[0] === t.x && p[1] === t.y)) return;
        var now = pz.getPan();
        if (now.x === t.x && now.y === t.y && pz.getScale() === t.scale) pz.pan(p[0], p[1], { animate: false, silent: true, force: true });
      }
    });

    view.addEventListener("wheel", pz.zoomWithWheel, { passive: false });
    addEventListener("resize", function () {
      if (!view.clientWidth) return;
      pz.setOptions({ maxScale: maxScale() });
      zoomTo(pz.getScale());
    });

    // A drag that ends on a building isn't a click on it. Panzoom stops a press on the map
    // from taking the focus, so this takes it away from the search box (closing Discover).
    var down = null, dragged = false;
    view.addEventListener("pointerdown", function (e) {
      var a = document.activeElement;
      if (a && a !== document.body && !view.contains(a)) a.blur();
      down = [e.clientX, e.clientY]; dragged = false;
    }, true);
    view.addEventListener("pointermove", function (e) {
      if (down && Math.abs(e.clientX - down[0]) + Math.abs(e.clientY - down[1]) > 6) dragged = true;
    }, true);
    view.addEventListener("pointerup", function () { down = null; }, true);
    view.addEventListener("click", function (e) {
      if (dragged) { e.preventDefault(); e.stopPropagation(); }
    }, true);

    // The zoom buttons are in the page's footer.
    document.querySelectorAll("[data-map-zoom]").forEach(function (b) {
      b.addEventListener("click", function () {
        if (b.getAttribute("data-map-zoom") === "in") pz.zoomIn();
        else pz.zoomOut();
      });
    });
    var buttons = document.querySelector(".map-zoom");
    if (buttons) buttons.hidden = false;

    // Where the map starts. Leaving a page remembers its view for this tab, and the next
    // map starts there, so a building you open from the map stays where it was. A page that
    // picks out a building (.focus: a building or a place's page) or a route (.focus at the
    // start, .on along it) only does that if all of it is in sight in that view. Otherwise a
    // narrow map starts at twice the size (less, if that's what it takes to fit a route in),
    // and a wide one at the whole-map size, with what the page picks out, else your building
    // (.home), else the middle of the drawing, in the middle of what's in sight (a wide map
    // only moves if it would be out of sight). The pan is kept in map units, so it survives a
    // change of window size.
    addEventListener("pagehide", function () {
      if (!view.clientWidth) return;
      var p = pz.getPan(), k = unit();
      try {
        sessionStorage.setItem(VIEW, JSON.stringify({ scale: pz.getScale(), x: p.x / k, y: p.y / k }));
      } catch (_) { /* no storage: every page starts fresh */ }
    });

    // This waits a turn because Panzoom, when it starts, moves the map back to its start
    // position on a timer.
    setTimeout(function () {
      var m = middle(), k = unit(), s = m.sight, c = { x: m.box.left + m.box.width / 2, y: m.box.top + m.box.height / 2 };
      // Some markers: the middle of them, from the middle of the map, and how far their middles
      // spread either side of it, at the whole-map size.
      function box(sel) {
        var els = svg.querySelectorAll(sel), l = Infinity, t = Infinity, r = -Infinity, b = -Infinity;
        if (!els.length) return null;
        els.forEach(function (el) {
          var q = el.getBoundingClientRect(), x = (q.left + q.right) / 2, y = (q.top + q.bottom) / 2;
          l = Math.min(l, x); t = Math.min(t, y); r = Math.max(r, x); b = Math.max(b, y);
        });
        return { x: (l + r) / 2 - c.x, y: (t + b) / 2 - c.y, rx: (r - l) / 2, ry: (b - t) / 2 };
      }
      // A view is [zoom, pan x, pan y]. Are the markers wholly in sight in it? A marker is the
      // same size at any zoom, so 16px round each middle is enough.
      function inSight(v, bx) {
        var x = c.x + v[0] * (bx.x + v[1]), y = c.y + v[0] * (bx.y + v[2]), rx = v[0] * bx.rx + 16, ry = v[0] * bx.ry + 16;
        return x - rx >= s.left && x + rx <= s.right && y - ry >= s.top && y + ry <= s.bottom;
      }
      // What the page picks out: its building (.focus), or a route's start (.focus) and stops (.on).
      var picked = box(".bldg:is(.focus, .on) :is(circle, polygon)"), last = lastView(), v = null;
      if (last) {
        var ls = Math.max(1, Math.min(maxScale(), last.scale));
        v = [ls].concat(keep(ls, last.x * k, last.y * k));
        if (picked && !inSight(v, picked)) v = null;
      }
      if (!v) {
        var w = s.right - s.left, z = w < 640 ? 2 : 1;
        var bx = picked || box(".bldg.home :is(circle, polygon)") || { x: 0, y: 0, rx: 0, ry: 0 };
        if (bx.rx || bx.ry) z = Math.max(1, Math.min(z, 0.8 * w / (2 * bx.rx), 0.8 * (s.bottom - s.top) / (2 * bx.ry)));  // a route fits
        v = [z, 0, 0];
        if (z > 1 || !inSight(v, bx)) v = [z].concat(keep(z, m.x / z - bx.x, m.y / z - bx.y));
      }
      pz.zoom(v[0], { animate: false });
      pz.pan(v[1], v[2], { animate: false });
      zoomTo(v[0], true);
    });
  }

  // Which names the map shows at a zoom (z: the pixels a map unit takes on screen). A
  // building's name goes under its marker, and the most important buildings come first (the
  // SQL draws them last): a name is shown if it's inside the drawing and clear of the other
  // markers and the names already shown. Then the streets, longest first, get names along
  // them: one in each 300px stretch of a street, as near the stretch's middle as fits, and
  // 200px or more from its other names. A street name must lie along its street, inside the
  // drawing, and clear of the markers, the names, the skyways and the other streets.
  // Everything is measured in pixels at that zoom across the whole drawing, so panning
  // changes nothing.
  function mapNames(svg) {
    var NS = "http://www.w3.org/2000/svg", vb = svg.viewBox.baseVal;
    var CELL = 64, STEP = 6, STRETCH = 300, APART = 200, HALF = 4.5;  // HALF: half a street name's height
    function line(l) { return [l.x1.baseVal.value, l.y1.baseVal.value, l.x2.baseVal.value, l.y2.baseVal.value]; }

    // Each building: its spot (in map units), its marker's radius and its name's box, which
    // are in pixels, measured once. The most important first.
    var bldgs = [].map.call(svg.querySelectorAll(".bldg"), function (g) {
      var at = g.transform.baseVal.consolidate().matrix, mk = g.querySelector(".mk > :first-child"), t = g.querySelector(".mk > text");
      var m = mk.getBBox(), b = t.getBBox(), sw = parseFloat(getComputedStyle(mk).strokeWidth) || 0;
      return { x: at.e, y: at.f, r: Math.max(m.width, m.height) / 2 + sw / 2, text: t,
               nx: b.x + b.width / 2, ny: b.y + b.height / 2, hw: b.width / 2, hh: b.height / 2 };
    }).reverse();
    var skyways = [].map.call(svg.querySelectorAll("line.sky"), line);
    // Each street: its name, how long its name is (half, in pixels), and its rows. The names
    // shown go in a group of their own after the streets, so they're drawn over them.
    var layer = svg.querySelector(".streets"), names = layer && layer.appendChild(document.createElementNS(NS, "g"));
    var streets = [].map.call(svg.querySelectorAll(".streets > [data-name]"), function (g) {
      var t = names.appendChild(document.createElementNS(NS, "text")), rows = [].map.call(g.querySelectorAll("line"), line);
      t.textContent = g.getAttribute("data-name");
      return { name: t.textContent, text: t, rows: rows,
               len: rows.reduce(function (n, w) { return n + Math.hypot(w[2] - w[0], w[3] - w[1]); }, 0) };
    });
    streets.forEach(function (st) { st.hl = st.text.getComputedTextLength() / 2; });
    if (names) names.textContent = "";
    streets.sort(function (a, b) { return b.len - a.len; });

    return function (z) {
      var W = vb.width * z, H = vb.height * z, grid = new Map(), most = 0, stamp = 0;
      // Everything is a line with a width either side of it (r): a marker is a line of no
      // length, and a name the line through its middle. They go in a grid of 64px cells, a
      // long one in short pieces so each piece covers few cells.
      function cells(x0, y0, x1, y1, f) {
        for (var i = Math.floor(x0 / CELL); i <= Math.floor(x1 / CELL); i++)
          for (var j = Math.floor(y0 / CELL); j <= Math.floor(y1 / CELL); j++) f(i * 65536 + j);
      }
      function add(o) {
        most = Math.max(most, o.r);
        var n = Math.ceil(Math.hypot(o.bx - o.ax, o.by - o.ay) / CELL) || 1;
        for (var p = 0; p < n; p++) {
          var x0 = o.ax + (o.bx - o.ax) * p / n, y0 = o.ay + (o.by - o.ay) * p / n;
          var x1 = o.ax + (o.bx - o.ax) * (p + 1) / n, y1 = o.ay + (o.by - o.ay) * (p + 1) / n;
          cells(Math.min(x0, x1) - o.r, Math.min(y0, y1) - o.r, Math.max(x0, x1) + o.r, Math.max(y0, y1) + o.r, function (k) {
            var c = grid.get(k);
            if (c) c.push(o); else grid.set(k, [o]);
          });
        }
        return o;
      }
      // Does o touch anything already there that it must keep clear of (avoid(that) is true)?
      function blocked(o, avoid) {
        var hit = false, r = o.r + most;
        stamp++;
        cells(Math.min(o.ax, o.bx) - r, Math.min(o.ay, o.by) - r, Math.max(o.ax, o.bx) + r, Math.max(o.ay, o.by) + r, function (k) {
          var c = grid.get(k);
          for (var i = 0; !hit && c && i < c.length; i++) {
            var q = c[i];
            if (q.seen === stamp) continue;
            q.seen = stamp;
            hit = avoid(q) && segDist(o.ax, o.ay, o.bx, o.by, q.ax, q.ay, q.bx, q.by) < o.r + q.r;
          }
        });
        return hit;
      }

      var dot = dotScale(z);
      bldgs.forEach(function (b) { add({ ax: b.x * z, ay: b.y * z, bx: b.x * z, by: b.y * z, r: b.r * dot, b: b }); });
      bldgs.forEach(function (b) {
        var x = b.x * z + b.nx, y = b.y * z + b.ny, w = Math.max(0, b.hw - b.hh);
        var o = { ax: x - w, ay: y, bx: x + w, by: y, r: b.hh, name: true };
        var show = o.ax - o.r >= 0 && o.bx + o.r <= W && !blocked(o, function (q) { return q.b ? q.b !== b : q.name; });
        if (show) add(o);
        b.text.classList.toggle("off", !show);
      });
      if (!names) return;

      skyways.forEach(function (s) { add({ ax: s[0] * z, ay: s[1] * z, bx: s[2] * z, by: s[3] * z, r: 1 }); });
      streets.forEach(function (st) {
        st.px = st.rows.map(function (w) { return [w[0] * z, w[1] * z, w[2] * z, w[3] * z]; });
        st.px.forEach(function (w) {
          if (Math.max(w[0], w[2]) < -CELL || Math.min(w[0], w[2]) > W + CELL || Math.max(w[1], w[3]) < -CELL || Math.min(w[1], w[3]) > H + CELL) return;
          add({ ax: w[0], ay: w[1], bx: w[2], by: w[3], r: 2.5, row: st });
        });
      });
      // Does a name lie along its street? Its ends and the points a quarter of the way along
      // must each be on one of the street's rows, so it can run on from one row to the next.
      function along(o, st) {
        for (var f = 0; f <= 4; f++) {
          var x = o.ax + (o.bx - o.ax) * f / 4, y = o.ay + (o.by - o.ay) * f / 4;
          if (!st.px.some(function (w) { return ptSeg(x, y, w[0], w[1], w[2], w[3]) < 1.5; })) return false;
        }
        return true;
      }
      var shown = document.createDocumentFragment();
      streets.forEach(function (st) {
        var hl = st.hl, done = [];
        st.px.forEach(function (w) {
          var len = Math.hypot(w[2] - w[0], w[3] - w[1]);
          if (!len) return;
          var ux = (w[2] - w[0]) / len, uy = (w[3] - w[1]) / len, n = Math.max(1, Math.round(len / STRETCH)), sl = len / n;
          for (var i = 0; i < n; i++) {
            // the stretch's middle, then 6px either side, 12px, and so on to a quarter of the stretch
            for (var j = 0; j <= 2 * Math.floor(sl / 4 / STEP); j++) {
              var d = (i + 0.5) * sl + (j % 2 ? 1 : -1) * Math.ceil(j / 2) * STEP, x = w[0] + ux * d, y = w[1] + uy * d;
              var o = { ax: x - ux * hl, ay: y - uy * hl, bx: x + ux * hl, by: y + uy * hl, r: HALF, name: true };
              if (Math.min(o.ax, o.bx) < 0 || Math.max(o.ax, o.bx) > W || Math.min(o.ay, o.by) < 0 || Math.max(o.ay, o.by) > H) continue;
              if (done.some(function (p) { return Math.hypot(p[0] - x, p[1] - y) < APART; })) continue;
              if ((d < hl || d > len - hl) && !along(o, st)) continue;
              if (blocked(o, function (q) { return q.row !== st; })) continue;
              add(o);
              done.push([x, y]);
              shown.appendChild(streetName(st.name, x / z, y / z, ux, uy));
              break;
            }
          }
        });
      });
      names.replaceChildren(shown);
    };

    // A street name at (x, y) in map units, along the direction (ux, uy), turned so it reads
    // left to right. Its text is drawn in pixels (site.css scales it).
    function streetName(name, x, y, ux, uy) {
      var a = Math.atan2(uy, ux) * 180 / Math.PI;
      if (a > 90) a -= 180; else if (a <= -90) a += 180;
      var g = document.createElementNS(NS, "g"), t = g.appendChild(document.createElementNS(NS, "text"));
      g.setAttribute("transform", "translate(" + x.toFixed(1) + " " + y.toFixed(1) + ") rotate(" + a.toFixed(1) + ")");
      t.setAttribute("dy", ".35em");
      t.textContent = name;
      return g;
    }
  }

  // Zoomed far out (a map unit under 1.4px on screen, as on a phone showing the whole map),
  // the markers shrink with the map, so they don't all run together.
  function dotScale(z) { return Math.min(1, z / 1.4); }

  // Distances: from a point to the segment ab, and between the segments ab and cd (0 if
  // they cross).
  function ptSeg(px, py, ax, ay, bx, by) {
    var vx = bx - ax, vy = by - ay, l = vx * vx + vy * vy;
    var t = l ? Math.max(0, Math.min(1, ((px - ax) * vx + (py - ay) * vy) / l)) : 0;
    return Math.hypot(px - ax - t * vx, py - ay - t * vy);
  }
  function segDist(ax, ay, bx, by, cx, cy, dx, dy) {
    function side(px, py, qx, qy, rx, ry) { return (qx - px) * (ry - py) - (qy - py) * (rx - px); }
    if (side(cx, cy, dx, dy, ax, ay) * side(cx, cy, dx, dy, bx, by) < 0 &&
        side(ax, ay, bx, by, cx, cy) * side(ax, ay, bx, by, dx, dy) < 0) return 0;
    return Math.min(ptSeg(ax, ay, cx, cy, dx, dy), ptSeg(bx, by, cx, cy, dx, dy),
                    ptSeg(cx, cy, ax, ay, bx, by), ptSeg(dx, dy, ax, ay, bx, by));
  }

  document.querySelectorAll(".map-full .mapwrap").forEach(setUpMap);
})();
