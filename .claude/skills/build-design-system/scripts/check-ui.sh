#!/usr/bin/env bash
# check-ui.sh <page.html[?options] | http(s)://url>
# Renders a mockup or a built screen and lints what is actually drawn (assets/ui-lint.js): text on top of other text,
# text squeezed into a sliver of a column, a page that scrolls sideways, low contrast, tiny text,
# content stuck invisible, dialogs whose buttons are off-screen, box-in-box, walls of filled cards, coloured status
# pills, heavy display numbers, too much bold, decorative icon circles, chunky sliders, and on a narrow screen
# inputs that make iOS zoom and a bloated bottom bar; also names that look like test data. The overlap, squeeze,
# scroll and test-data rules are our own; the others are re-expressed from oil-oil/oil-ui (MIT; NOTICE.md).
# Runs at five widths: desktop 1440, laptop 1280, small laptop 1024, tablet 768 and phone 390. The widths in between
# list only what desktop does not already show. Prints one line per finding: WARN <width> <rule> <count> <example>.
# Exit 0 = clean · 1 = findings (fix each, or explain it in EVIDENCE) · 2 = usage error · 3 = no renderer.
# A URL needs Node with the playwright package installed (the product's E2E setup); a local file needs Chrome or that.
# A local mockup may carry options: check-ui.sh "today.html?theme=dark".
# A screen behind sign-in: UI_AUTH_STATE=<the E2E setup's storageState.json, kept out of git> check-ui.sh <url>
set -uo pipefail
[ $# -ge 1 ] || { echo "usage: check-ui.sh <page.html | url>" >&2; exit 2; }
src="$1"
LINT="$(cd "$(dirname "$0")/../assets" && pwd -P)/ui-lint.js"
[ -f "$LINT" ] || { echo "check-ui: missing $LINT" >&2; exit 2; }
. "$(dirname "$0")/render-lib.sh"
if is_url "$src"; then remote=1; else remote=0; [ -f "$(page_file "$src")" ] || { echo "check-ui: missing $src" >&2; exit 2; }; fi
engine=$(render_engine "$remote") || { echo "$engine"; exit 3; }

findings=0 on_desktop=" " sizes="1440x900 1280x800 1024x768 768x1024 390x844"
for size in $sizes; do
  w=${size%x*} h=${size#*x}
  if [ "$engine" = playwright ]; then
    res=$(pw_run "$(page_url "$src")" "$w" "$h" "$LINT" ui-lint-result) || { echo "check-ui: the page did not load ($src)" >&2; exit 2; }
  else
    res=$(chrome_run "$src" "$w" "$h" "$LINT" ui-lint-result)
  fi
  [ -n "$res" ] || { echo "check-ui: no result at ${w}px (the page may have failed to load)" >&2; exit 2; }
  while IFS="	" read -r rule count example; do
    [ -z "$rule" ] || [ "$rule" = none ] && continue
    [ "$rule" = error ] && { echo "check-ui: the lint script failed: $example" >&2; exit 2; }
    case "$w" in
      1440) on_desktop="$on_desktop$rule " ;;
      390) ;;
      *) case "$on_desktop" in *" $rule "*) continue ;; esac ;;
    esac
    printf 'WARN\t%s\t%s\t%s\t%s\n' "${w}px" "$rule" "$count" "$example"; findings=$((findings + 1))
  done <<EOT
$res
EOT
done
if [ "$findings" -eq 0 ]; then echo "check-ui: clean ($engine; 1440, 1280, 1024, 768, 390) $src"; exit 0; fi
echo "check-ui: $findings finding(s) ($engine) in $src: fix each, or explain it in EVIDENCE"
exit 1
