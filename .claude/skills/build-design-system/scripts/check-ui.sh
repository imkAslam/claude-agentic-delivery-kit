#!/usr/bin/env bash
# check-ui.sh <page.html | http(s)://url> [--narrow-only]
# Renders a mockup or a built screen and lints what is actually drawn (assets/ui-lint.js): low contrast, tiny text,
# content stuck invisible, dialogs whose buttons are off-screen, box-in-box, walls of filled cards, coloured status
# pills, heavy display numbers, too much bold, decorative icon circles, chunky sliders, and on a narrow screen
# inputs that make iOS zoom and a bloated bottom bar; also names that look like test data (our own rule). The other
# rules are re-expressed from oil-oil/oil-ui (MIT; NOTICE.md).
# Runs twice: desktop 1440x900, then narrow (500x900 with headless Chrome, whose minimum width is 500; 390x844
# with Playwright). Prints one line per finding: WARN <width> <rule> <count> <example>.
# Exit 0 = clean · 1 = findings (fix each, or explain it in EVIDENCE) · 2 = usage error · 3 = no renderer.
# A URL needs Node with the playwright package installed (the product's E2E setup); a local file needs Chrome or that.
# A screen behind sign-in: UI_AUTH_STATE=<the E2E setup's storageState.json, kept out of git> check-ui.sh <url>
set -uo pipefail
[ $# -ge 1 ] || { echo "usage: check-ui.sh <page.html | url>" >&2; exit 2; }
src="$1"
LINT="$(cd "$(dirname "$0")/../assets" && pwd -P)/ui-lint.js"
[ -f "$LINT" ] || { echo "check-ui: missing $LINT" >&2; exit 2; }
. "$(dirname "$0")/render-lib.sh"
if is_url "$src"; then remote=1; else remote=0; [ -f "$src" ] || { echo "check-ui: missing $src" >&2; exit 2; }; fi
engine=$(render_engine "$remote") || { echo "$engine"; exit 3; }

findings=0
for size in desktop narrow; do
  if [ "$engine" = playwright ]; then
    if [ "$size" = desktop ]; then w=1440 h=900; else w=390 h=844; fi
    url=$(page_url "$src")
    res=$(pw_run "$url" "$w" "$h" "$LINT" ui-lint-result) || { echo "check-ui: the page did not load ($url)" >&2; exit 2; }
  else
    if [ "$size" = desktop ]; then w=1440 h=900; else w=500 h=900; fi
    res=$(chrome_run "$src" "$w" "$h" "$LINT" ui-lint-result)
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
