#!/usr/bin/env bash
# render-lib.sh: sourced by check-ui.sh and check-fidelity.sh. One place for finding a renderer and running a script
# from assets/ inside a rendered page. The script writes its result into <pre id="..."> and the functions print it.
# UI_AUTH_STATE=<playwright storageState.json> opens a URL as a signed-in user (Playwright only).

chrome_bin() { # prints the installed Chrome/Chromium; 1 = none
  local b
  for b in "${CHROME_PATH:-}" "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" "/Applications/Chromium.app/Contents/MacOS/Chromium" \
           "$(command -v google-chrome 2>/dev/null)" "$(command -v chromium 2>/dev/null)" "$(command -v chromium-browser 2>/dev/null)"; do
    [ -n "$b" ] && [ -x "$b" ] && { printf '%s' "$b"; return 0; }
  done
  return 1
}

is_url() { case "$1" in http://*|https://*) return 0 ;; *) return 1 ;; esac; }

page_url() { # page_url <file | url>
  if is_url "$1"; then printf '%s' "$1"; else printf 'file://%s/%s' "$(cd "$(dirname "$1")" && pwd -P)" "$(basename "$1")"; fi
}

render_engine() { # render_engine <has a url: 0|1>: playwright, else chrome (local files only); prints the reason and returns 3 when neither
  if command -v node >/dev/null 2>&1 && node -e 'require("playwright")' >/dev/null 2>&1; then echo playwright
  elif [ "$1" -eq 0 ] && chrome_bin >/dev/null; then echo chrome
  else echo "NOT CHECKED: no renderer (a local file needs Chrome/Chromium or Node + playwright; a URL needs Node + playwright)."; return 3
  fi
}

# Playwright through Node: works for URLs and files, with the real phone width. An empty script only takes the picture.
pw_run() { # pw_run <url> <width> <height> <script> <result id> [out.png]
  node -e '
    const { chromium } = require("playwright");
    const fs = require("fs");
    (async () => {
      const [url, w, h, script, id, png] = process.argv.slice(1);
      const b = await chromium.launch();
      const p = await b.newPage({ viewport: { width: +w, height: +h }, bypassCSP: true, storageState: process.env.UI_AUTH_STATE || undefined });
      await p.goto(url, { waitUntil: "load" });
      if (script) {
        await p.addScriptTag({ content: fs.readFileSync(script, "utf8") });
        await p.waitForSelector("#" + id, { state: "attached", timeout: 15000 });
        console.log(await p.$eval("#" + id, (e) => { const t = e.textContent; e.remove(); return t; }));
      }
      if (png) await p.screenshot({ path: png });
      await b.close();
    })().catch((e) => { console.error(e.message); process.exit(1); });' "$1" "$2" "$3" "$4" "$5" "${6:-}"
}

# Headless Chrome: a temporary copy of the page (next to it, so relative assets resolve) with the script appended;
# the DOM dump then carries the result.
chrome_run() { # chrome_run <file> <width> <height> <script> <result id>
  local dir tmp bin dump
  bin=$(chrome_bin) || return 3
  dir=$(cd "$(dirname "$1")" && pwd -P); tmp="$dir/.check-ui-$$.html"
  { cat "$1"; printf '\n<script>\n'; cat "$4"; printf '\n</script>\n'; } > "$tmp"
  dump=$("$bin" --headless=new --disable-gpu --hide-scrollbars --no-first-run --no-default-browser-check \
         --window-size="$2,$3" --virtual-time-budget=4000 --dump-dom "file://$tmp" 2>/dev/null)
  rm -f "$tmp"
  printf '%s' "$dump" | tr '\n' '\036' | sed -n 's/.*<pre id="'"$5"'">\([^<]*\)<\/pre>.*/\1/p' | tr '\036' '\n' \
    | sed -e 's/&lt;/</g' -e 's/&gt;/>/g' -e 's/&quot;/"/g' -e 's/&nbsp;/ /g' -e 's/&amp;/\&/g'
}

chrome_shot() { # chrome_shot <file> <width> <height> <out.png>
  local bin; bin=$(chrome_bin) || return 3
  "$bin" --headless=new --disable-gpu --hide-scrollbars --no-first-run --no-default-browser-check --allow-file-access-from-files \
    --window-size="$2,$3" --virtual-time-budget=4000 --screenshot="$4" "$(page_url "$1")" >/dev/null 2>&1
  [ -s "$4" ]
}
