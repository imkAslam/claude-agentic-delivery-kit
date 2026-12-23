#!/usr/bin/env bash
# check-ui.sh <page.html | http(s)://url> [--narrow-only]
# Renders a mockup or a built screen and lints what is actually drawn (assets/ui-lint.js): low contrast, tiny text,
# content stuck invisible, dialogs whose buttons are off-screen, box-in-box, walls of filled cards, coloured status
# pills, heavy display numbers, too much bold, decorative icon circles, chunky sliders, and on a narrow screen
# inputs that make iOS zoom and a bloated bottom bar. Rules re-expressed from oil-oil/oil-ui (MIT; NOTICE.md).
# Runs twice: desktop 1440x900, then narrow (500x900 with headless Chrome, whose minimum width is 500; 390x844
# with Playwright). Prints one line per finding: WARN <width> <rule> <count> <example>.
# Exit 0 = clean · 1 = findings (fix each, or explain it in EVIDENCE) · 2 = usage error · 3 = no renderer.
# A URL needs Node with the playwright package installed (the product's E2E setup); a local file needs Chrome or that.
set -uo pipefail
[ $# -ge 1 ] || { echo "usage: check-ui.sh <page.html | url>" >&2; exit 2; }
src="$1"
LINT="$(cd "$(dirname "$0")/../assets" && pwd -P)/ui-lint.js"
[ -f "$LINT" ] || { echo "check-ui: missing $LINT" >&2; exit 2; }
case "$src" in http://*|https://*) remote=1 ;; *) remote=0; [ -f "$src" ] || { echo "check-ui: missing $src" >&2; exit 2; } ;; esac

# Playwright through Node: works for URLs and files, with the real phone width.
pw_run() { # pw_run <url> <width> <height>
  node -e '
    const { chromium } = require("playwright");
    const fs = require("fs");
    (async () => {
      const [url, w, h, lint] = process.argv.slice(1);
      const b = await chromium.launch();
      const p = await b.newPage({ viewport: { width: +w, height: +h } });
      await p.goto(url, { waitUntil: "load" });
      await p.addScriptTag({ content: fs.readFileSync(lint, "utf8") });
      await p.waitForSelector("#ui-lint-result", { state: "attached", timeout: 10000 });
      console.log(await p.$eval("#ui-lint-result", (e) => e.textContent));
      await b.close();
    })().catch((e) => { console.error(e.message); process.exit(1); });' "$1" "$2" "$3" "$LINT"
}

chrome_bin() {
  local b
  for b in "${CHROME_PATH:-}" "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" "/Applications/Chromium.app/Contents/MacOS/Chromium" \
           "$(command -v google-chrome 2>/dev/null)" "$(command -v chromium 2>/dev/null)" "$(command -v chromium-browser 2>/dev/null)"; do
    [ -n "$b" ] && [ -x "$b" ] && { printf '%s' "$b"; return 0; }
  done
  return 1
}

# Headless Chrome: a temporary copy of the page (next to it, so relative assets resolve) with the lint script
# appended; the DOM dump then carries the result.
chrome_run() { # chrome_run <file> <width> <height>
  local dir tmp bin dump
  bin=$(chrome_bin) || return 3
  dir=$(cd "$(dirname "$1")" && pwd -P); tmp="$dir/.check-ui-$$.html"
  { cat "$1"; printf '\n<script>\n'; cat "$LINT"; printf '\n</script>\n'; } > "$tmp"
  dump=$("$bin" --headless=new --disable-gpu --hide-scrollbars --no-first-run --no-default-browser-check \
         --window-size="$2,$3" --virtual-time-budget=4000 --dump-dom "file://$tmp" 2>/dev/null)
  rm -f "$tmp"
  printf '%s' "$dump" | tr '\n' '\036' | sed -n 's/.*<pre id="ui-lint-result">\([^<]*\)<\/pre>.*/\1/p' | tr '\036' '\n' \
    | sed -e 's/&lt;/</g' -e 's/&gt;/>/g' -e 's/&quot;/"/g' -e 's/&amp;/\&/g'
}

engine=""
if command -v node >/dev/null 2>&1 && node -e 'require("playwright")' >/dev/null 2>&1; then engine=playwright
elif [ "$remote" -eq 0 ] && chrome_bin >/dev/null; then engine=chrome
fi
if [ -z "$engine" ]; then
  echo "NOT CHECKED: no renderer (a local file needs Chrome/Chromium or Node + playwright; a URL needs Node + playwright)."
  exit 3
fi

findings=0
for size in desktop narrow; do
  if [ "$engine" = playwright ]; then
    if [ "$size" = desktop ]; then w=1440 h=900; else w=390 h=844; fi
    if [ "$remote" -eq 1 ]; then url="$src"; else url="file://$(cd "$(dirname "$src")" && pwd -P)/$(basename "$src")"; fi
    res=$(pw_run "$url" "$w" "$h") || { echo "check-ui: the page did not load ($url)" >&2; exit 2; }
  else
    if [ "$size" = desktop ]; then w=1440 h=900; else w=500 h=900; fi
    res=$(chrome_run "$src" "$w" "$h")
    [ -n "$res" ] || { echo "check-ui: no result from headless Chrome (the page may have failed to load)" >&2; exit 2; }
  fi
  while IFS="	" read -r rule count example; do
    [ -z "$rule" ] || [ "$rule" = none ] && continue
    [ "$rule" = error ] && { echo "check-ui: the lint script failed: $example" >&2; exit 2; }
    printf 'WARN\t%s\t%s\t%s\t%s\n' "${w}px" "$rule" "$count" "$example"; findings=$((findings + 1))
  done <<EOF
$res
EOF
done
if [ "$findings" -eq 0 ]; then echo "check-ui: clean ($engine; desktop and narrow) $src"; exit 0; fi
echo "check-ui: $findings finding(s) ($engine) in $src: fix each, or explain it in EVIDENCE"
exit 1
