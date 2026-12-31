/*
 * ui-fidelity.js: measures the regions of a rendered page that carry data-ui="<name>".
 * Injected by scripts/check-fidelity.sh into the mockup and the built screen, which then compares the two results.
 * Writes JSON into <pre id="ui-fidelity-result">: { path, height, regions: [{ name, parent, x, y, w, h, font, body, bg, radius, gap }] }.
 */
(function () {
  var RESULT = "ui-fidelity-result", pen = document.createElement("canvas").getContext("2d", { willReadFrequently: true });

  /** Any CSS colour (rgb, oklch, color-mix…) as { hex, a, lab: OKLab }; null when fully transparent. */
  function colour(css) {
    pen.clearRect(0, 0, 1, 1); pen.fillStyle = "#000"; pen.fillStyle = css; pen.fillRect(0, 0, 1, 1);
    var d = pen.getImageData(0, 0, 1, 1).data;
    if (d[3] < 3) return null;
    var v = [d[0], d[1], d[2]].map(function (c) { c /= 255; return c <= 0.04045 ? c / 12.92 : Math.pow((c + 0.055) / 1.055, 2.4); });
    var l = Math.cbrt(0.4122214708 * v[0] + 0.5363325363 * v[1] + 0.0514459929 * v[2]);
    var m = Math.cbrt(0.2119034982 * v[0] + 0.6806995451 * v[1] + 0.1073969566 * v[2]);
    var s = Math.cbrt(0.0883024619 * v[0] + 0.2817188376 * v[1] + 0.6299787005 * v[2]);
    return {
      hex: "#" + [d[0], d[1], d[2]].map(function (c) { return (c < 16 ? "0" : "") + c.toString(16); }).join(""),
      a: Math.round(d[3] / 2.55) / 100,
      lab: [0.2104542553 * l + 0.793617785 * m - 0.0040720468 * s, 1.9779984951 * l - 2.428592205 * m + 0.4505937099 * s, 0.0259040371 * l + 0.7827717662 * m - 0.808675766 * s]
    };
  }

  /** True when the element takes up space and is drawn. */
  function visible(el) {
    var r = el.getBoundingClientRect(), s = getComputedStyle(el);
    return r.width > 0 && r.height > 0 && s.visibility !== "hidden" && s.display !== "none";
  }

  /** The element's visible children that take part in the layout. */
  function flow(el) {
    return Array.prototype.filter.call(el.children, function (c) { return visible(c) && !/^(absolute|fixed)$/.test(getComputedStyle(c).position); });
  }

  /** True when the element itself draws a background or a border. */
  function paints(el) {
    var s = getComputedStyle(el);
    return !!colour(s.backgroundColor) || s.backgroundImage !== "none" || parseFloat(s.borderTopWidth) > 0 || (s.boxShadow && s.boxShadow !== "none");
  }

  /** The element that draws the region: a marked wrapper hands over to the one child that fills it. */
  function painted(el) {
    for (var e = el; !paints(e);) {
      var kids = flow(e), r = e.getBoundingClientRect(), k = kids.length === 1 && kids[0].getBoundingClientRect();
      if (!k || k.width * k.height < 0.95 * r.width * r.height) return el;
      e = kids[0];
    }
    return e;
  }

  /** The first colour behind the element, or "image" when a picture or gradient comes first. */
  function background(el) {
    for (var e = el; e && e.nodeType === 1; e = e.parentElement) {
      var s = getComputedStyle(e), c = colour(s.backgroundColor);
      if (s.backgroundImage !== "none") return "image";
      if (c) return c;
    }
    return colour("#fff");
  }

  /** The font name without the quotes, hashes and suffixes a build tool adds ("__Figtree_a1b2c3" is Figtree). */
  function family(value) {
    return value.split(",")[0].replace(/["']/g, "").trim().replace(/^__/, "").replace(/_(Fallback_)?[0-9a-f]{6}$/, "").replace(/_/g, " ").replace(/ variable$/i, "");
  }

  /** The region's text styles, not counting regions inside it: the biggest one and the one most characters use. */
  function text(region) {
    var walker = document.createTreeWalker(region, NodeFilter.SHOW_TEXT), seen = {}, list = [], n;
    while ((n = walker.nextNode())) {
      var t = n.nodeValue.replace(/\s+/g, " ").trim(), el = n.parentElement;
      if (!t || el.closest("[data-ui]") !== region || /^(SCRIPT|STYLE|OPTION)$/.test(el.tagName) || !visible(el)) continue;
      var r = el.getBoundingClientRect();
      if (r.width <= 1 || r.height <= 1) continue;
      var s = getComputedStyle(el), style = { family: family(s.fontFamily), size: Math.round(parseFloat(s.fontSize) * 10) / 10, weight: +s.fontWeight || 400, color: colour(s.color) };
      var key = [style.family, style.size, style.weight, s.color].join("|");
      if (!seen[key]) { seen[key] = { style: style, chars: 0 }; list.push(seen[key]); }
      seen[key].chars += t.length;
    }
    if (!list.length) return { title: null, body: null };
    return {
      title: list.reduce(function (a, b) { return b.style.size > a.style.size ? b : a; }).style,
      body: list.reduce(function (a, b) { return b.chars > a.chars ? b : a; }).style
    };
  }

  /** The usual space between the things inside the region: { n children, dir, px }, or null with fewer than two. */
  function gap(el) {
    var kids = flow(el);
    while (kids.length === 1) kids = flow(kids[0]);
    if (kids.length < 2) return null;
    var rects = kids.map(function (k) { return k.getBoundingClientRect(); }), down = [], across = [];
    for (var i = 1; i < rects.length; i++) {
      if (rects[i].top >= rects[i - 1].bottom - 1) down.push(rects[i].top - rects[i - 1].bottom);
      else if (rects[i].left >= rects[i - 1].right - 1) across.push(rects[i].left - rects[i - 1].right);
    }
    var list = (down.length >= across.length ? down : across).sort(function (a, b) { return a - b; });
    return list.length ? { n: kids.length, dir: down.length >= across.length ? "down" : "across", px: Math.round(list[Math.floor(list.length / 2)]) } : null;
  }

  /** Measures every visible region once (a repeated name counts its first appearance). */
  function measure() {
    var names = {}, regions = [];
    document.querySelectorAll("[data-ui]").forEach(function (el) {
      var name = el.getAttribute("data-ui").trim();
      if (!name || names[name] || !visible(el)) return;
      names[name] = 1;
      var box = painted(el), r = el.getBoundingClientRect(), up = el.parentElement && el.parentElement.closest("[data-ui]"), t = text(el), s = getComputedStyle(box);
      regions.push({
        name: name, parent: up ? up.getAttribute("data-ui").trim() : null,
        x: Math.round(r.left + scrollX), y: Math.round(r.top + scrollY), w: Math.round(r.width), h: Math.round(r.height),
        title: t.title, body: t.body, bg: background(box), gap: gap(el),
        round: parseFloat(s.borderTopLeftRadius) >= (/%/.test(s.borderTopLeftRadius) ? 50 : Math.min(r.width, r.height) / 2 - 1),
        radius: Math.round(Math.min(parseFloat(s.borderTopLeftRadius) * (/%/.test(s.borderTopLeftRadius) ? r.width / 100 : 1), r.width / 2, r.height / 2))
      });
    });
    return { path: location.pathname, height: document.documentElement.scrollHeight, page: background(document.body), regions: regions };
  }

  /** Waits for the first region (an app draws late), lets entrances settle, then writes the result. */
  function report() {
    var out = document.createElement("pre"), left = location.protocol === "file:" ? 4 : 40;
    out.id = RESULT;
    (function wait() {
      if (!document.querySelector("[data-ui]") && left-- > 0) return setTimeout(wait, 200);
      setTimeout(function () {
        try { out.textContent = JSON.stringify(measure()); } catch (e) { out.textContent = JSON.stringify({ error: e.message }); }
        document.body.appendChild(out);
      }, 1200);
    })();
  }

  if (document.readyState === "complete") report();
  else window.addEventListener("load", report);
})();
