/*
 * ui-lint.js: checks a rendered page for the "default AI look" and for readability faults.
 * Injected by scripts/check-ui.sh. After load it writes one finding per line into <pre id="ui-lint-result">:
 *   <rule>\t<count>\t<example>
 * Rules re-expressed from oil-oil/oil-ui (MIT, (c) 2026 oil-oil): see NOTICE.md at the kit root.
 */
(function () {
  /** Parses "rgb(a)" into [r, g, b, a]; null when it is not a plain colour. */
  function rgba(value) {
    var m = /rgba?\(([^)]+)\)/.exec(value || "");
    if (!m) return null;
    var p = m[1].split(/[ ,\/]+/).filter(Boolean).map(parseFloat);
    return [p[0], p[1], p[2], p.length > 3 ? p[3] : 1];
  }

  /** WCAG relative luminance of an [r, g, b] colour. */
  function luminance(c) {
    var v = c.slice(0, 3).map(function (x) { x /= 255; return x <= 0.03928 ? x / 12.92 : Math.pow((x + 0.055) / 1.055, 2.4); });
    return 0.2126 * v[0] + 0.7152 * v[1] + 0.0722 * v[2];
  }

  /** The first opaque background behind an element, or null when an image or gradient is in the way. */
  function backgroundOf(el) {
    for (var e = el; e && e.nodeType === 1; e = e.parentElement) {
      var s = getComputedStyle(e);
      if (s.backgroundImage && s.backgroundImage !== "none") return null;
      var c = rgba(s.backgroundColor);
      if (c && c[3] > 0.9) return c;
    }
    return [255, 255, 255, 1];
  }

  /** True when the element is on screen and drawn. */
  function visible(el) {
    var r = el.getBoundingClientRect(), s = getComputedStyle(el);
    return r.width > 0 && r.height > 0 && s.visibility !== "hidden" && s.display !== "none";
  }

  /** The element's own text (its direct text nodes), trimmed. */
  function ownText(el) {
    var t = "";
    for (var n = el.firstChild; n; n = n.nextSibling) if (n.nodeType === 3) t += n.nodeValue;
    return t.replace(/\s+/g, " ").trim();
  }

  /** Saturation (0-1) of an [r, g, b] colour. */
  function saturation(c) {
    var mx = Math.max(c[0], c[1], c[2]) / 255, mn = Math.min(c[0], c[1], c[2]) / 255;
    return mx === 0 ? 0 : (mx - mn) / mx;
  }

  /** True when the element draws a box: a visible border on all sides, or a shadow. */
  function boxed(s) {
    var sides = ["Top", "Right", "Bottom", "Left"].every(function (k) {
      var c = rgba(s["border" + k + "Color"]);
      return parseFloat(s["border" + k + "Width"]) >= 1 && s["border" + k + "Style"] !== "none" && c && c[3] > 0.2;
    });
    return sides || (s.boxShadow && s.boxShadow !== "none");
  }

  /** True when an ancestor of the element also draws a box. */
  function insideBox(el) {
    for (var p = el.parentElement; p && p !== document.body; p = p.parentElement) if (boxed(getComputedStyle(p))) return true;
    return false;
  }

  /** Runs every rule and returns the findings as {rule, count, example}. */
  function lint() {
    var all = Array.prototype.slice.call(document.body.querySelectorAll("*")).filter(function (el) {
      return el.id !== "ui-lint-result" && visible(el);
    });
    var narrow = window.innerWidth <= 600, vh = window.innerHeight, found = {};
    function add(rule, example) {
      if (!found[rule]) found[rule] = { rule: rule, count: 0, example: String(example).slice(0, 60) };
      found[rule].count++;
    }
    var textEls = all.filter(function (el) { return ownText(el).length > 0; });
    var heavy = 0, medium = 0, total = 0;
    textEls.forEach(function (el) {
      var s = getComputedStyle(el), size = parseFloat(s.fontSize), weight = parseInt(s.fontWeight, 10) || 400, text = ownText(el);
      var fg = rgba(s.color), bg = backgroundOf(el);
      if (fg && bg) {
        var l1 = luminance(fg), l2 = luminance(bg), ratio = (Math.max(l1, l2) + 0.05) / (Math.min(l1, l2) + 0.05);
        var large = size >= 24 || (size >= 18.66 && weight >= 700);
        if (ratio < (large ? 3 : 4.5)) add("contrastLow", text + " (" + ratio.toFixed(2) + ":1)");
      }
      if (size < 11 && !/^(SUP|SUB)$/.test(el.tagName)) add("smallText", text + " (" + size + "px)");
      if (el.getBoundingClientRect().top < vh && parseFloat(s.opacity) === 0 && !el.closest("[aria-hidden=true]")) add("stuck", text);
      if (/^[\s$€£¥+\-−]*[\d.,]+\s*[%kKmMbB]?\s*$/.test(text) && size >= 24 && weight >= 600) add("heavyDisplayNum", text + " (" + size + "px/" + weight + ")");
      if (size <= 18 && el.tagName !== "BUTTON") {
        total += text.length;
        if (weight >= 600) heavy += text.length;
        if (weight >= 500) medium += text.length;
      }
    });
    if (total > 200 && (heavy / total > 0.35 || medium / total > 0.75)) {
      found.heavyWeightOveruse = { rule: "heavyWeightOveruse", count: 1, example: Math.round(100 * heavy / total) + "% of body text is 600+, " + Math.round(100 * medium / total) + "% is 500+" };
    }
    var pills = 0, firstPill = "";
    all.forEach(function (el) {
      var s = getComputedStyle(el), r = el.getBoundingClientRect(), bg = rgba(s.backgroundColor), text = (el.textContent || "").trim();
      if (r.height <= 28 && r.height >= 14 && parseFloat(s.borderTopLeftRadius) >= r.height / 2 - 1 && bg && bg[3] > 0.1 && saturation(bg) > 0.2 && text.length > 0 && text.length <= 16 && el.children.length <= 1) {
        pills++; firstPill = firstPill || text;
      }
      if (Math.abs(r.width - r.height) <= 2 && r.width >= 24 && r.width <= 64 && parseFloat(s.borderTopLeftRadius) >= r.width * 0.45 && bg && bg[3] > 0.1 && saturation(bg) > 0.15 && el.querySelector("svg, img, i")) add("decoIconCircles", el.className || el.tagName);
      if (r.width > 120 && r.height > 60 && boxed(s) && insideBox(el)) add("boxedGroups", "box inside a box: " + (el.className || el.tagName));
      if (el.matches("input[type=range], progress, [role=progressbar]") && r.height > 6) add("chunkySliders", el.tagName + " " + Math.round(r.height) + "px");
      if (narrow && el.matches("input, select, textarea") && parseFloat(s.fontSize) < 16) add("inputZoom", (el.name || el.type || el.tagName) + " " + s.fontSize);
      if (el.matches("[role=dialog], dialog[open]")) {
        el.querySelectorAll("button").forEach(function (b) {
          var br = b.getBoundingClientRect();
          if (br.bottom > vh || br.right > window.innerWidth) add("dialogActions", (b.textContent || "button").trim());
        });
      }
      if (narrow && (s.position === "fixed" || s.position === "sticky") && r.bottom >= vh - 2 && r.width >= window.innerWidth * 0.9) {
        var items = el.querySelectorAll("a, button").length;
        if (items > 5) add("mobileChromeBloat", items + " items in the bottom bar");
      }
    });
    if (pills >= 4) found.aiStatusSlop = { rule: "aiStatusSlop", count: pills, example: firstPill + " (coloured pills; use text + a small icon)" };
    var canvas = backgroundOf(document.body), cards = 0;
    all.forEach(function (el) {
      var s = getComputedStyle(el), r = el.getBoundingClientRect(), bg = rgba(s.backgroundColor);
      if (!bg || bg[3] < 0.9 || !el.parentElement || r.top > vh * 1.5) return;
      var parentBg = backgroundOf(el.parentElement);
      if (parentBg && luminance(bg) > luminance(parentBg) + 0.02 && r.width >= 120 && r.height >= 80 && parseFloat(s.borderTopLeftRadius) >= 4) cards++;
    });
    if (cards >= 4 && canvas && luminance(canvas) < 0.93) found.filledCardWall = { rule: "filledCardWall", count: cards, example: cards + " filled cards on a tinted canvas in the first screens" };
    if (found.boxedGroups && found.boxedGroups.count < 2) delete found.boxedGroups;
    return Object.keys(found).map(function (k) { return found[k]; });
  }

  /** Writes the findings into the page so a DOM dump can read them. */
  function report() {
    var out = document.createElement("pre");
    out.id = "ui-lint-result";
    try {
      out.textContent = lint().map(function (f) { return f.rule + "\t" + f.count + "\t" + f.example.replace(/[\t\n]/g, " "); }).join("\n") || "none";
    } catch (e) {
      out.textContent = "error\t1\t" + e.message;
    }
    document.body.appendChild(out);
  }

  if (document.readyState === "complete") setTimeout(report, 1200);
  else window.addEventListener("load", function () { setTimeout(report, 1200); });
})();
