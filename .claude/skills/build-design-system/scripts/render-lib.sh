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

# A local page may carry options behind its name (mockup.html?theme=dark), like a URL does.
page_file() { printf '%s' "${1%%[?#]*}"; }
page_options() { local f; f=$(page_file "$1"); printf '%s' "${1#"$f"}"; }

page_url() { # page_url <file[?options] | url>
  local f; is_url "$1" && { printf '%s' "$1"; return; }
  f=$(page_file "$1"); printf 'file://%s/%s%s' "$(cd "$(dirname "$f")" && pwd -P)" "$(basename "$f")" "$(page_options "$1")"
}

render_engine() { # render_engine <has a url: 0|1>: playwright, else chrome (local files only); prints the reason and returns 3 when neither
  if command -v node >/dev/null 2>&1 && node -e 'require("playwright")' >/dev/null 2>&1; then echo playwright
  elif [ "$1" -eq 0 ] && chrome_bin >/dev/null; then echo chrome
  else echo "NOT CHECKED: no renderer (a local file needs Chrome/Chromium or Node + playwright; a URL needs Node + playwright)."; return 3
  fi
}

# Playwright through Node: works for URLs and files, with the real phone width. An empty script only takes the picture.
# When its own browser was never downloaded, it drives the installed Chrome.
pw_run() { # pw_run <url> <width> <height> <script> <result id> [out.png]
  INSTALLED_CHROME=$(chrome_bin) node -e '
    const { chromium } = require("playwright");
    const fs = require("fs");
    (async () => {
      const [url, w, h, script, id, png] = process.argv.slice(1);
      const b = await chromium.launch().catch((e) => {
        if (!process.env.INSTALLED_CHROME) throw e;
        return chromium.launch({ executablePath: process.env.INSTALLED_CHROME });
      });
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
# the DOM dump then carries the result. Its window cannot be narrower than 500 px, so a phone width is rendered in a
# frame of that width (media queries follow the frame), which hands its result to the page around it.
chrome_run() { # chrome_run <file[?options]> <width> <height> <script> <result id>
  local file dir tmp frame="" open w="$2" bin dump
  bin=$(chrome_bin) || return 3
  file=$(page_file "$1"); dir=$(cd "$(dirname "$file")" && pwd -P); tmp="$dir/.check-ui-$$.html"
  { cat "$file"; printf '\n<script>\n'; cat "$4"; printf '\n</script>\n'; } > "$tmp"
  open="file://$tmp$(page_options "$1")"
  if [ "$w" -lt 500 ]; then
    printf '<script>(function send() { var e = document.getElementById("%s"); if (e) parent.postMessage(e.textContent, "*"); else setTimeout(send, 100); })()</script>\n' "$5" >> "$tmp"
    frame="$dir/.check-ui-$$-frame.html"; w=500
    printf '<!doctype html><body><iframe width="%s" height="%s" style="border:0" src="%s"></iframe><script>addEventListener("message", function (m) { var e = document.createElement("pre"); e.id = "%s"; e.textContent = m.data; document.body.appendChild(e); })</script></body>\n' \
      "$2" "$3" ".check-ui-$$.html$(page_options "$1" | sed 's/&/\&amp;/g; s/"/\&quot;/g')" "$5" > "$frame"
    open="file://$frame"
  fi
  dump=$("$bin" --headless=new --disable-gpu --hide-scrollbars --no-first-run --no-default-browser-check \
         --window-size="$w,$3" --virtual-time-budget=4000 --dump-dom "$open" 2>/dev/null)
  rm -f "$tmp" ${frame:+"$frame"}
  printf '%s' "$dump" | tr '\n' '\036' | sed -n 's/.*<pre id="'"$5"'">\([^<]*\)<\/pre>.*/\1/p' | tr '\036' '\n' \
    | sed -e 's/&lt;/</g' -e 's/&gt;/>/g' -e 's/&quot;/"/g' -e 's/&nbsp;/ /g' -e 's/&amp;/\&/g'
}

chrome_shot() { # chrome_shot <file> <width> <height> <out.png>
  local bin; bin=$(chrome_bin) || return 3
  "$bin" --headless=new --disable-gpu --hide-scrollbars --no-first-run --no-default-browser-check --allow-file-access-from-files \
    --window-size="$2,$3" --virtual-time-budget=4000 --screenshot="$4" "$(page_url "$1")" >/dev/null 2>&1
  [ -s "$4" ]
}
