#!/usr/bin/env bash
# check-logo.sh <mark.svg>...
# Craft checks for a logo or mark, on top of check-assets.sh (which covers the viewBox, scripts, rasters and size).
#   FAIL  live <text> (convert to paths) · an embedded raster · a filter (blur, drop shadow) · more than 3 colours
#   WARN  a viewBox that is not square (marks and app icons are square) · more than one stroke width ·
#         a mask or clipPath left in (flatten it for the final file) · and, when python3 is installed:
#         near-miss angles (a straight edge 0.3–3° off a 15° step reads as a mistake) and details smaller than
#         1/48 of the mark (they close up at 16 px)
# Ideas from kaankiziltug/logo-design-skill (MIT; NOTICE.md), rewritten for this kit. Never changes a file.
# Exit 0 = no FAIL (warnings allowed; explain each) · 1 = at least one FAIL · 2 = usage error.
set -uo pipefail
[ $# -ge 1 ] || { echo "usage: check-logo.sh <mark.svg>..." >&2; exit 2; }
fails=0
for f in "$@"; do
  [ -f "$f" ] || { echo "check-logo: missing $f" >&2; exit 2; }
  svg=$(tr '\n' ' ' < "$f")
  fail() { echo "FAIL	$f	$1"; fails=$((fails + 1)); }
  warn() { echo "WARN	$f	$1"; }
  printf '%s' "$svg" | grep -qiE '<text[ >]' && fail "live <text>: convert the letters to paths"
  printf '%s' "$svg" | grep -qiE '<image[ >]|data:image' && fail "embedded raster: a mark is vector only"
  printf '%s' "$svg" | grep -qiE '<filter[ >]|filter="|filter:' && fail "a filter (blur or shadow): it vanishes at small sizes and in one colour"
  colours=$(printf '%s' "$svg" | grep -oiE '(fill|stroke|stop-color)[=:] *"?#[0-9a-f]{3,8}|(fill|stroke|stop-color)[=:] *"?rgba?\([^)]*\)' \
    | sed -E 's/^[a-z-]+[=:] *"?//' | tr 'A-F' 'a-f' | sort -u)
  n=$(printf '%s' "$colours" | grep -c . || true)
  [ "${n:-0}" -le 3 ] || fail "$n colours ($(printf '%s' "$colours" | tr '\n' ' ')): a mark uses at most 3, and must also work in one"
  vb=$(printf '%s' "$svg" | sed -nE 's/.*viewBox="([^"]*)".*/\1/p')
  if [ -n "$vb" ]; then
    read -r _ _ vbw vbh <<EOF
$(printf '%s' "$vb" | tr ',' ' ')
EOF
    [ "${vbw:-0}" = "${vbh:-1}" ] || warn "viewBox ${vbw:-?}x${vbh:-?} is not square: marks and app icons are square"
  fi
  sw=$(printf '%s' "$svg" | grep -oE 'stroke-width[=:] *"?[0-9.]+' | grep -oE '[0-9.]+$' | sort -u | grep -c . || true)
  [ "${sw:-0}" -le 1 ] || warn "$sw different stroke widths: keep one weight"
  printf '%s' "$svg" | grep -qiE '<mask[ >]|<clipPath[ >]' && warn "a mask or clipPath: fine while drawing, flatten it into plain paths for the final file"
  if command -v python3 >/dev/null 2>&1; then
    python3 -I - "$f" <<'PY'
import math, re, sys
path = sys.argv[1]
src = open(path, encoding="utf-8").read()
vb = re.search(r'viewBox="([^"]+)"', src)
size = max(float(x) for x in vb.group(1).replace(",", " ").split()[2:4]) if vb else 64.0
near, tiny = [], 0
for d in re.findall(r'\bd="([^"]+)"', src):
    toks = re.findall(r"[MmLlHhVvCcSsQqTtAaZz]|-?\d*\.?\d+(?:e-?\d+)?", d)
    x = y = sx = sy = 0.0
    cmd, i, pts = None, 0, []
    def seg(x0, y0, x1, y1):
        length = math.hypot(x1 - x0, y1 - y0)
        if length < size * 0.04:
            return
        a = math.degrees(math.atan2(y1 - y0, x1 - x0)) % 180
        off = abs(a - 15 * round(a / 15))
        if 0.3 <= off <= 3:
            near.append(round(a, 1))
    def close_sub():
        global tiny
        if len(pts) > 2:
            xs, ys = [p[0] for p in pts], [p[1] for p in pts]
            if max(max(xs) - min(xs), max(ys) - min(ys)) < size / 48:
                tiny += 1
    n = {"M": 2, "L": 2, "H": 1, "V": 1, "C": 6, "S": 4, "Q": 4, "T": 2, "A": 7, "Z": 0}
    while i < len(toks):
        t = toks[i]
        if re.match(r"[A-Za-z]", t):
            cmd = t; i += 1
            if cmd in "Zz":
                seg(x, y, sx, sy); x, y = sx, sy
                continue
        k = n[cmd.upper()]
        vals = [float(v) for v in toks[i:i + k]]
        if len(vals) < k:
            break
        i += k
        rel = cmd.islower()
        c = cmd.upper()
        if c == "M":
            close_sub(); pts = []
            x, y = (x + vals[0], y + vals[1]) if rel else (vals[0], vals[1]); sx, sy = x, y
            cmd = "l" if rel else "L"
        elif c == "L":
            nx, ny = (x + vals[0], y + vals[1]) if rel else (vals[0], vals[1])
            seg(x, y, nx, ny); x, y = nx, ny
        elif c == "H":
            x = x + vals[0] if rel else vals[0]
        elif c == "V":
            y = y + vals[0] if rel else vals[0]
        else:
            ex, ey = vals[-2], vals[-1]
            x, y = (x + ex, y + ey) if rel else (ex, ey)
        pts.append((x, y))
    close_sub()
if near:
    print("WARN\t%s\tnear-miss angles %s: snap straight edges to 15-degree steps (0, 15, 30, 45 ...)" % (path, sorted(set(near))[:5]))
if tiny:
    print("WARN\t%s\t%d detail(s) smaller than 1/48 of the mark: they close up at 16 px" % (path, tiny))
PY
  fi
done
[ "$fails" -eq 0 ] && { echo "check-logo: no failures"; exit 0; }
echo "check-logo: $fails failure(s)"
exit 1
