#!/usr/bin/env bash
# check-fidelity.sh <mockup.html> <built.html | http(s)://url> [--width n] [--tolerance px] [--out file.png]
# Does the built screen match its approved mockup? Both mark their regions with data-ui="<name>" (the same names;
# design-inspiration -> MOCKUP_TEMPLATE.md). Renders both at the same size (default 1440 wide) and compares each region:
# there or missing, reading order, position and size (default tolerance 8 px), font, text and background colour
# (differences the eye can see), corner radius and inner gaps. Prints one line per difference:
#   DIFF <region> <what> <plain words, with the mockup's value and the built one>
# A region that only moved because something above or around it changed is listed once, after the cause.
# Writes a side-by-side picture (mockup left, built right, differences outlined): default .claude/delivery/fidelity/<mockup>.png
# Exit 0 = same · 1 = differences (fix each, or explain it in EVIDENCE) · 2 = usage error · 3 = no renderer.
# Two local files need Chrome or Node + playwright; a URL needs Node + playwright. Behind sign-in: UI_AUTH_STATE (check-ui.sh).
set -uo pipefail
usage() { echo "usage: check-fidelity.sh <mockup.html> <built.html | url> [--width n] [--tolerance px] [--out file.png]" >&2; exit 2; }
mock="" built="" width=1440 tol=8 out=""
while [ $# -gt 0 ]; do
  case "$1" in
    --width|--tolerance|--out) [ $# -ge 2 ] || usage; case "$1" in --width) width="$2" ;; --tolerance) tol="$2" ;; *) out="$2" ;; esac; shift 2 ;;
    -*) usage ;;
    *) if [ -z "$mock" ]; then mock="$1"; elif [ -z "$built" ]; then built="$1"; else usage; fi; shift ;;
  esac
done
[ -n "$built" ] || usage
case "$width" in ''|*[!0-9]*) usage ;; esac; case "$tol" in ''|*[!0-9]*) usage ;; esac
command -v jq >/dev/null 2>&1 || { echo "check-fidelity: jq is required" >&2; exit 2; }
PROBE="$(cd "$(dirname "$0")/../assets" && pwd -P)/ui-fidelity.js"
. "$(dirname "$0")/render-lib.sh"
[ -f "$(page_file "$mock")" ] || { echo "check-fidelity: missing $mock (the mockup is a local file)" >&2; exit 2; }
if is_url "$built"; then remote=1; else remote=0; [ -f "$(page_file "$built")" ] || { echo "check-fidelity: missing $built" >&2; exit 2; }; fi
engine=$(render_engine "$remote") || { echo "$engine"; exit 3; }
if [ "$engine" = chrome ] && [ "$width" -lt 500 ]; then
  echo "note: headless Chrome cannot go below 500 px; compared at 500 px instead of $width"; width=500
fi
if [ "$width" -le 600 ]; then height=844; else height=900; fi
work=$(mktemp -d "${TMPDIR:-/tmp}/fidelity.XXXXXX") || exit 2
trap 'rm -rf "$work"' EXIT

measure() { # measure <page> <name>: writes <name>.json and <name>.png into the work folder
  if [ "$engine" = playwright ]; then
    pw_run "$(page_url "$1")" "$width" "$height" "$PROBE" ui-fidelity-result "$work/$2.png" > "$work/$2.json" || { echo "check-fidelity: the page did not load ($1)" >&2; exit 2; }
  else
    chrome_run "$1" "$width" "$height" "$PROBE" ui-fidelity-result > "$work/$2.json"
    chrome_shot "$1" "$width" "$height" "$work/$2.png"
  fi
  jq -e '.regions' "$work/$2.json" >/dev/null 2>&1 || { echo "check-fidelity: could not measure $1: $(jq -r '.error // "no result"' "$work/$2.json" 2>/dev/null)" >&2; exit 2; }
}
measure "$mock" mock; measure "$built" built
[ "$(jq '.regions | length' "$work/mock.json")" -gt 0 ] || { echo "check-fidelity: $mock marks no regions; add data-ui=\"<name>\" to its main parts (MOCKUP_TEMPLATE.md)" >&2; exit 2; }
if [ "$(jq '.regions | length' "$work/built.json")" -eq 0 ]; then
  printf 'DIFF\tpage\tregions\tthe built screen marks no regions (opened: %s): add the mockup'"'"'s data-ui names, or sign in with UI_AUTH_STATE\n' "$(jq -r .path "$work/built.json")"
  exit 1
fi

# Every difference as {r, k, t}: region, kind, words. Moves and sizes that follow from another region's change become {r, follows}.
jq -n --slurpfile m "$work/mock.json" --slurpfile b "$work/built.json" --argjson tol "$tol" '
  def abs: if . < 0 then -. else . end;
  def near($a; $c): (($a - $c) | abs) <= $tol;
  def seen($a; $c): if $a == null or $c == null or $a == "image" or $c == "image" then $a != $c
    else ([range(3) as $i | ($a.lab[$i] - $c.lab[$i]) | . * .] | add | sqrt) > 0.02 or (($a.a - $c.a) | abs) > 0.1 end;
  def show: if . == null then "none" elif . == "image" then "a picture or gradient" elif .a < 1 then "\(.hex) at \(.a * 100 | round)%" else .hex end;
  def words($t; $a; $c): if $a == null and $c == null then empty
    elif $a == null then {k: "text", t: "shows text; the mockup has none here"}
    elif $c == null then {k: "text", t: "shows no text; the mockup does"}
    else (if ($a.family | ascii_downcase) != ($c.family | ascii_downcase) then {k: "font", t: "\($t) font is \($c.family), mockup \($a.family)"} else empty end),
         (if (($a.size - $c.size) | abs) >= 1 then {k: "font", t: "\($t) size is \($c.size) px, mockup \($a.size) px"} else empty end),
         (if (($a.weight - $c.weight) | abs) >= 100 then {k: "font", t: "\($t) weight is \($c.weight), mockup \($a.weight)"} else empty end),
         (if seen($a.color; $c.color) then {k: "colour", t: "\($t) colour is \($c.color | show), mockup \($a.color | show)"} else empty end) end;
  $m[0] as $M | $b[0] as $B
  | ($B.regions | INDEX(.name)) as $built
  | ($M.regions | INDEX(.name)) as $mocked
  | [$M.regions[] | $built[.name] as $c | . + {c: $c} + (if $c then {dx: ($c.x - .x), dy: ($c.y - .y), dw: ($c.w - .w), dh: ($c.h - .h)} else {} end)] as $all
  | ($all | INDEX(.name)) as $by
  | [$all[] | select(.c)] as $both
  | (if seen($M.page; $B.page) then {r: "page", k: "colour", t: "background is \($B.page | show), mockup \($M.page | show)"} else empty end),
    ([$both[].name] as $want | [$B.regions[] | .name | select($mocked[.])] as $got
      | first(range($want | length) | select($want[.] != $got[.])) as $i
      | {r: $got[$i], k: "order", t: "comes where the mockup has \($want[$i]) (built order: \($got | join(", ")))"}),
    ($all[] | . as $r | ($by[.parent // ""] // null) as $p
      | if .c == null then {r: .name, k: "missing", t: "is not on the built screen (the mockup has it at \(.x),\(.y), \(.w) x \(.h) px)"} else
        # what already explains a move: the parent, whatever sits above or to the left, a region missing there, or its own
        # new size when its other edge or its centre stayed put
        ( [$all[] | select(.name != $r.name and .name != $r.parent and .y + .h <= $r.y + 1 and .x < $r.x + $r.w and .x + .w > $r.x)] ) as $above
      | ( [$all[] | select(.name != $r.name and .name != $r.parent and .x + .w <= $r.x + 1 and .y < $r.y + $r.h and .y + .h > $r.y)] ) as $left
      | ( [$p | select(. and .c) | .dy] + [$above[] | select(.c) | .dy + .dh] | any(. as $s | ($s | abs) > 2 and near($r.dy; $s)) or
          any($above[]; .c == null and $r.dy <= -(.h - $tol) and $r.dy >= -(.h + 64)) or
          (($r.dh | abs) > $tol and (near($r.dy; -$r.dh) or near($r.dy; -$r.dh / 2))) ) as $yok
      | ( [$p | select(. and .c) | .dx] + [$left[] | select(.c) | .dx + .dw] | any(. as $s | ($s | abs) > 2 and near($r.dx; $s)) or
          any($left[]; .c == null and $r.dx <= -(.w - $tol) and $r.dx >= -(.w + 64)) ) as $xmoved
      | ( $xmoved or (($r.dw | abs) > $tol and (near($r.dx; -$r.dw) or near($r.dx; -$r.dw / 2))) ) as $xok
      | ( ($p and $p.c and near($r.dw; $p.dw) and ($p.dw | abs) > 2) or ($xmoved and near($r.dw; -$r.dx)) ) as $wok
      | ( [$both[] | select(.parent == $r.name) | (.dy + .dh - $r.dy)] | any(. as $s | ($s | abs) > 2 and near($r.dh; $s)) or
          any($all[]; .c == null and near(.y + .h; $r.y + $r.h) and $r.dh <= -(.h - $tol) and $r.dh >= -(.h + 64)) ) as $hok
      | [ (if (.dy | abs) > $tol then {ok: $yok, k: "position", t: "is \(.dy | abs) px \(if .dy > 0 then "lower" else "higher" end) (top at \(.c.y), mockup \(.y))"} else empty end),
          (if (.dx | abs) > $tol then {ok: $xok, k: "position", t: "is \(.dx | abs) px further \(if .dx > 0 then "right" else "left" end) (left edge at \(.c.x), mockup \(.x))"} else empty end),
          (if (.dw | abs) > $tol then {ok: $wok, k: "size", t: "is \(.dw | abs) px \(if .dw > 0 then "wider" else "narrower" end) (\(.c.w) px, mockup \(.w))"} else empty end),
          (if (.dh | abs) > $tol then {ok: $hok, k: "size", t: "is \(.dh | abs) px \(if .dh > 0 then "taller" else "shorter" end) (\(.c.h) px, mockup \(.h))"} else empty end) ] as $moves
      | ($moves[] | select(.ok | not) | {r: $r.name, k, t}),
        (if ($moves | length) > 0 and all($moves[]; .ok) then {r: .name, follows: true} else empty end),
        (if .title == .body then words("text"; .title; .c.title) else words("largest text"; .title; .c.title), words("main text"; .body; .c.body) end | {r: $r.name, k, t}),
        (if seen(.bg; .c.bg) and (($p and $p.c and (seen($p.bg; .bg) or seen($p.c.bg; .c.bg) | not)) or ($p == null and (seen($M.page; .bg) or seen($B.page; .c.bg) | not)) | not)
          then {r: .name, k: "colour", t: "background is \(.c.bg | show), mockup \(.bg | show)"} else empty end),
        (if ((.radius - .c.radius) | abs) > 2 and (.round and .c.round | not) then {r: .name, k: "radius", t: "corner radius is \(.c.radius) px, mockup \(.radius) px"} else empty end),
        # parts pushed to both ends of a row (more than 64 px apart in both) have no fixed gap to compare
        (if .gap and .c.gap and ([.gap.px, .c.gap.px] | min) <= 64 and .gap.n == .c.gap.n and .gap.dir == .c.gap.dir and ((.gap.px - .c.gap.px) | abs) > ([$tol, 3] | min)
          then {r: .name, k: "gap", t: "space between its parts is \(.c.gap.px) px, mockup \(.gap.px) px"} else empty end)
      end),
    ($B.regions[] | select($mocked[.name] | not) | {r: .name, k: "extra", t: "is on the built screen but not in the mockup"})
' | jq -s '.' > "$work/diff.json" || { echo "check-fidelity: the comparison failed" >&2; exit 2; }

jq -r '.[] | select(.k) | "DIFF\t\(.r)\t\(.k)\t\(.t)"' "$work/diff.json"
jq -r '[.[] | select(.follows) | .r] | if length > 0 then "note: moved or resized only because of the above: \(join(", "))" else empty end' "$work/diff.json"
n=$(jq '[.[] | select(.k)] | length' "$work/diff.json")

# Side by side: both pictures in one page, the regions with a difference outlined.
if [ -s "$work/mock.png" ] && [ -s "$work/built.png" ]; then
  [ -n "$out" ] || out="${CLAUDE_PROJECT_DIR:-$PWD}/.claude/delivery/fidelity/$(basename "${mock%.*}").png"
  mkdir -p "$(dirname "$out")" && out="$(cd "$(dirname "$out")" && pwd -P)/$(basename "$out")" && rm -f "$out"
  side() { # side <mock|built> <title>: one half of the picture
    printf '<figure><figcaption>%s</figcaption><div class="s"><img src="%s.png">' "$2" "$1"
    jq -r --slurpfile d "$work/diff.json" '[$d[0][] | select(.k) | .r] as $bad | .regions[] | select(.name as $x | $bad | index($x))
      | "<i style=\"left:\(.x)px;top:\(.y)px;width:\(.w)px;height:\(.h)px\"><b>\(.name | @html)</b></i>"' "$work/$1.json"
    printf '</div></figure>'
  }
  { printf '<!doctype html><meta charset="utf-8"><style>body{margin:0;display:flex;gap:16px;background:#444;font:20px sans-serif;color:#fff}figure{margin:0}figcaption{padding:8px}.s{position:relative;overflow:hidden;width:%spx;height:%spx}img{display:block}i{position:absolute;box-sizing:border-box;border:3px solid #e11d48}b{position:absolute;right:0;top:0;font:14px sans-serif;background:#e11d48;padding:1px 5px}</style>' "$width" "$height"
    side mock "Mockup"; side built "Built"; } > "$work/pair.html"
  if [ "$engine" = playwright ]; then pw_run "$(page_url "$work/pair.html")" $((width * 2 + 16)) $((height + 40)) "" "" "$out" >/dev/null 2>&1
  else chrome_shot "$work/pair.html" $((width * 2 + 16)) $((height + 40)) "$out"; fi
  [ -s "$out" ] && echo "side by side: $out"
fi
if [ "$n" -eq 0 ]; then echo "check-fidelity: matches the mockup ($engine, $width px, tolerance $tol px) $built"; exit 0; fi
echo "check-fidelity: $n difference(s) ($engine, $width px, tolerance $tol px) in $built: fix each, or explain it in EVIDENCE"
exit 1
