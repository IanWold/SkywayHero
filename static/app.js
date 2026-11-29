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
  // between pages: see "Where the map starts".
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
      minScale: 1, maxScale: 4, step: 0.5, cursor: "grab", touchAction: "none", pinchAndPan: true,
      setTransform: function (el, t) {
        var p = keep(t.scale, t.x, t.y);
        el.style.transform = "scale(" + t.scale + ") translate(" + p[0] + "px, " + p[1] + "px)";
        if (!pz || (p[0] === t.x && p[1] === t.y)) return;
        var now = pz.getPan();
        if (now.x === t.x && now.y === t.y && pz.getScale() === t.scale) pz.pan(p[0], p[1], { animate: false, silent: true, force: true });
      }
    });

    view.addEventListener("wheel", pz.zoomWithWheel, { passive: false });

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
      // A box round some markers: its middle, from the middle of the map, and its half-size,
      // at the whole-map size.
      function box(sel) {
        var els = svg.querySelectorAll(sel), l = Infinity, t = Infinity, r = -Infinity, b = -Infinity;
        if (!els.length) return null;
        els.forEach(function (el) {
          var q = el.getBoundingClientRect();
          l = Math.min(l, q.left); t = Math.min(t, q.top); r = Math.max(r, q.right); b = Math.max(b, q.bottom);
        });
        return { x: (l + r) / 2 - c.x, y: (t + b) / 2 - c.y, rx: (r - l) / 2, ry: (b - t) / 2 };
      }
      // A view is [zoom, pan x, pan y]. Is the box wholly in sight in it?
      function inSight(v, bx) {
        var x = c.x + v[0] * (bx.x + v[1]), y = c.y + v[0] * (bx.y + v[2]), rx = v[0] * bx.rx, ry = v[0] * bx.ry;
        return x - rx >= s.left && x + rx <= s.right && y - ry >= s.top && y + ry <= s.bottom;
      }
      // What the page picks out: its building (.focus), or a route's start (.focus) and stops (.on).
      var picked = box(".bldg:is(.focus, .on) :is(circle, polygon)"), last = lastView(), v = null;
      if (last) {
        var ls = Math.max(1, Math.min(4, last.scale));
        v = [ls].concat(keep(ls, last.x * k, last.y * k));
        if (picked && !inSight(v, picked)) v = null;
      }
      if (!v) {
        var w = s.right - s.left, z = w < 640 ? 2 : 1;
        var bx = picked || box(".bldg.home :is(circle, polygon)") || { x: 0, y: 0, rx: 0, ry: 0 };
        if (bx.rx) z = Math.max(1, Math.min(z, 0.8 * w / (2 * bx.rx), 0.8 * (s.bottom - s.top) / (2 * bx.ry)));  // a route fits
        v = [z, 0, 0];
        if (z > 1 || !inSight(v, bx)) v = [z].concat(keep(z, m.x / z - bx.x, m.y / z - bx.y));
      }
      pz.zoom(v[0], { animate: false });
      pz.pan(v[1], v[2], { animate: false });
    });
  }

  document.querySelectorAll(".map-full .mapwrap").forEach(setUpMap);
})();
