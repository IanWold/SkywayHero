// SkywayHero browser glue: toasts and the copy-link button. Everything else is htmx.
(function () {
  "use strict";

  function toast(message, kind) {
    var box = document.getElementById("toasts");
    if (!box || !message) return;
    var el = document.createElement("div");
    el.className = "toast " + (kind || "info");
    el.textContent = message;
    box.appendChild(el);
    setTimeout(function () { el.classList.add("out"); }, 3800);
    setTimeout(function () { el.remove(); }, 4300);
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
})();
