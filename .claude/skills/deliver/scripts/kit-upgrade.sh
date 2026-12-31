#!/usr/bin/env bash
# kit-upgrade.sh <project-dir> [--dry-run] [--no-tests] [--even-if-active "<reason>"] [--resolved <folder>]
# Brings a project's delivery kit up to the version committed in this kit repository, keeps the project's own edits,
# and ends in one local commit (never pushed). Run it from the kit repository, not from a project's copy of the kit.
#   Kit files     .claude/{agents,skills,hooks,rules}, .claude/settings.json and CLAUDE.md
#   Never touched .claude/project.json, .claude/PROJECT.md, .claude/settings.local.json, .claude/delivery/, .claude/worktrees/
#   From version  .claude/kit.json, or without it the commit in this repository closest to the project's committed kit
#   To version    the committed HEAD of this repository (uncommitted changes here are ignored)
# Per file: not edited in the project → the new version · new → added · dropped by the kit and not edited → removed ·
#   edited in the project → three-way merge (git merge-file). settings.json is merged as JSON: the kit's structure and
#   hooks win; the env values the project changed, its extra permissions, extra hooks and changed hook time limits stay.
#   An env value the project never changed is the old kit's default, so it moves to the new default.
# A run in progress comes along: each `### T-nnn · …` block of PLAN.md becomes a ticket file when it has none yet, and
#   the progress board is drawn. The approved PLAN.md text is not changed, and approved gates are verified afterwards.
# Everything is prepared and tested in a temporary folder first, so the project changes completely or not at all.
#   --dry-run         print the same report and change nothing
#   --no-tests        skip the kit's own test suite
#   --even-if-active  upgrade although a ticket changed in the last 60 minutes; the reason goes into the commit
#   --resolved <dir>  continue after a conflict: the folder this script printed, with the files in merged/ fixed
# Exit 0 = upgraded, already up to date, or dry run done · 1 = refused or failed, nothing changed ·
#   2 = usage error or a missing tool · 3 = conflicts, nothing changed (both versions are in the printed folder)
set -uo pipefail

usage() { sed -n '2,/^set /p' "$0" | sed -e '$d' -e 's/^# \{0,1\}//'; exit "${1:-2}"; }
die() { echo "kit-upgrade: $*" >&2; exit 1; }

DIR=""; DRY=0; TESTS=1; REASON=""; RESOLVED=""
while [ $# -gt 0 ]; do
  case "$1" in
    --dry-run) DRY=1; shift ;;
    --no-tests) TESTS=0; shift ;;
    --even-if-active) REASON="${2:-}"; [ -n "$REASON" ] || { echo 'kit-upgrade: --even-if-active needs a reason, for example "the agent is stuck"' >&2; exit 2; }; shift 2 ;;
    --resolved) RESOLVED="${2:-}"; [ -d "$RESOLVED/merged" ] || { echo "kit-upgrade: --resolved needs the folder printed after a conflict" >&2; exit 2; }
                RESOLVED=$(cd "$RESOLVED" && pwd -P); shift 2 ;;
    -h|--help) usage 0 ;;
    -*) echo "kit-upgrade: unknown option $1" >&2; usage >&2 ;;
    *) [ -z "$DIR" ] || usage >&2; DIR="$1"; shift ;;
  esac
done
[ -n "$DIR" ] || usage >&2
for tool in git jq tar; do command -v "$tool" >/dev/null 2>&1 || { echo "kit-upgrade: $tool is required" >&2; exit 2; }; done

KIT_PATHS=".claude/agents .claude/skills .claude/hooks .claude/rules .claude/settings.json CLAUDE.md"
SETTINGS=".claude/settings.json"; VERSION=".claude/kit.json"; PLAN="docs/delivery/PLAN.md"; TICKETS="docs/delivery/tickets"
STATE_SH=".claude/skills/deliver/scripts/delivery-state.sh"

# ---- where from, where to ------------------------------------------------------------------------------------------
KIT=$(cd "$(dirname "$0")" && git rev-parse --show-toplevel 2>/dev/null) || die "run this from a clone of the delivery kit repository"
{ [ ! -e "$KIT/.claude/project.json" ] && [ ! -e "$KIT/$VERSION" ]; } || die "this is a project's copy of the kit; run the script from the kit repository itself"
PROJ=$(cd "$DIR" 2>/dev/null && pwd -P) || die "no such folder: $DIR"
[ "$(git -C "$PROJ" rev-parse --show-toplevel 2>/dev/null)" = "$PROJ" ] || die "$PROJ is not the top folder of a git repository"
[ "$PROJ" != "$KIT" ] || die "the project and the kit are the same folder"
[ -d "$PROJ/.git" ] || die "$PROJ is a worktree; give the project's main folder"
git -C "$PROJ" cat-file -e "HEAD:$STATE_SH" 2>/dev/null || die "$PROJ is not a kit project: no committed delivery kit found (.claude/)"
for x in MERGE_HEAD CHERRY_PICK_HEAD REVERT_HEAD rebase-merge rebase-apply; do
  [ ! -e "$PROJ/.git/$x" ] || die "a merge, rebase or revert is in progress in $PROJ; finish it first"
done
BRANCH=$(git -C "$PROJ" symbolic-ref -q --short HEAD) || die "no branch is checked out in $PROJ"

TMPD="${TMPDIR:-/tmp}"; TMPD="${TMPD%/}"
WORK=$(mktemp -d "$TMPD/kit-upgrade.XXXXXX") || exit 2
trap 'rm -rf "$WORK"' EXIT
kit_tree() { git -C "$1" -c core.quotePath=false ls-tree -r "$2" -- $KIT_PATHS | awk -F'\t' '{split($1, a, " "); print $2 "\t" a[3]}' | LC_ALL=C sort; }

TO=$(git -C "$KIT" rev-parse HEAD); kit_tree "$KIT" "$TO" > "$WORK/new.list"; kit_tree "$PROJ" HEAD > "$WORK/ours.list"
FROM=""; how="recorded in $VERSION"
if [ -f "$PROJ/$VERSION" ]; then
  FROM=$(jq -r '.commit // empty' "$PROJ/$VERSION" 2>/dev/null)
  git -C "$KIT" cat-file -e "$FROM^{commit}" 2>/dev/null || FROM=""
fi
if [ -z "$FROM" ]; then
  how="found by comparing files"   # the commit with the fewest differing files; the newest one on a tie
  FROM=$(for c in $(git -C "$KIT" rev-list HEAD); do echo "commit $c"; git -C "$KIT" -c core.quotePath=false ls-tree -r "$c" -- $KIT_PATHS; done \
    | awk -v ours="$WORK/ours.list" '
      function done_with() {if (c != "" && (best == "" || total - 2 * same + n < best)) {best = total - 2 * same + n; from = c}}
      BEGIN {while ((getline l < ours) > 0) {total++; o[l] = 1}}
      /^commit / {done_with(); c = $2; n = 0; same = 0; next}
      {split($0, a, "\t"); n++; if ((a[2] "\t" $3) in o) same++}
      END {done_with(); print from}')
fi
FROM=$(git -C "$KIT" rev-parse "$FROM"); kit_tree "$KIT" "$FROM" > "$WORK/base.list"
short() { git -C "$KIT" rev-parse --short "$1"; }
day() { git -C "$KIT" show -s --format=%cd --date=short "$1"; }
if [ -f "$PROJ/$VERSION" ] && [ "$how" != "found by comparing files" ] && cmp -s "$WORK/base.list" "$WORK/new.list"; then
  echo "already up to date: $(basename "$PROJ") runs kit $(short "$FROM") of $(day "$FROM")"; exit 0
fi
[ "$FROM" = "$TO" ] || ! git -C "$KIT" merge-base --is-ancestor "$TO" "$FROM" || die "the project's kit ($(short "$FROM")) is newer than this copy ($(short "$TO")); update the kit repository first"

# ---- refuse while it isn't safe ------------------------------------------------------------------------------------
dirty=$(git -C "$PROJ" -c core.quotePath=false status --porcelain -uno -- $KIT_PATHS "$VERSION" | cut -c4-)
while IFS= read -r f; do # an untracked file where the new kit brings one
  cut -f1 "$WORK/new.list" | grep -qxF -- "$f" && dirty="$dirty
$f"
done < <(git -C "$PROJ" -c core.quotePath=false ls-files --others -- $KIT_PATHS)
dirty=$(printf '%s\n' "$dirty" | grep -v '^$')
[ -z "$dirty" ] || die "these kit files have uncommitted changes in the project; commit or undo them first:
$(printf '%s\n' "$dirty" | sed 's/^/  /')"

STATE="$PROJ/.claude/delivery/state.json"; have_state=0
if [ -f "$STATE" ]; then
  have_state=1
  active=$(jq -r '.updated_at as $u | (.tickets // {}) | to_entries[] | select(.value.status | IN("in_progress", "in_review"))
    | ((.value.history // [])[-1].ts // $u // empty) as $t | ((now - ($t | fromdateiso8601)) / 60 | floor) as $m | select($m < 60)
    | "  \(.key) (\(.value.title)): \(.value.status | gsub("_"; " ")), changed \($m) minute(s) ago"' "$STATE" 2>/dev/null) || die "cannot read the run state (.claude/delivery/state.json), so I can't tell whether a run is active"
  if [ -n "$active" ] && [ -z "$REASON" ]; then
    die "a run looks active in the project; upgrade between two sittings, or add --even-if-active \"<reason>\":
$active"
  fi
fi

# fingerprint: what this run reads from the project; compared again just before writing, because the tests take minutes
fingerprint() {
  git -C "$PROJ" rev-parse HEAD; git -C "$PROJ" status --porcelain -- $KIT_PATHS "$VERSION" "$PLAN" "$TICKETS"
  for f in "$PROJ/$PLAN" "$STATE"; do [ ! -f "$f" ] || cksum < "$f"; done
}
fingerprint > "$WORK/fingerprint"

# ---- prepare the new kit in $WORK/stage ----------------------------------------------------------------------------
STAGE="$WORK/stage"; mkdir -p "$WORK/base" "$WORK/new" "$WORK/ours" "$STAGE"
only_existing() { local p; for p in $KIT_PATHS; do git -C "$KIT" cat-file -e "$1:$p" 2>/dev/null && printf '%s\n' "$p"; done; }
git -C "$KIT" archive "$FROM" -- $(only_existing "$FROM") | tar -xf - -C "$WORK/base" || die "could not read kit version $(short "$FROM")"
git -C "$KIT" archive "$TO" -- $(only_existing "$TO") | tar -xf - -C "$WORK/new" || die "could not read kit version $(short "$TO")"
cut -f1 "$WORK/ours.list" > "$WORK/ours.files"
tar -C "$PROJ" -cf - -T "$WORK/ours.files" | tar -xf - -C "$WORK/ours" || die "could not read the project's kit files"

put() { mkdir -p "$(dirname "$2")" && cp -p "$1" "$2.kit-upgrade" && mv -f "$2.kit-upgrade" "$2"; } # never rewrites a running script in place
: > "$WORK/actions"; : > "$WORK/conflicts"
act() { printf '%s\t%s\n' "$1" "$2" >> "$WORK/actions"; } # updated | added | removed | merged | kept
conflict() { printf '%s\t%s\n' "$1" "$2" >> "$WORK/conflicts"; }

# merge_settings <base> <ours> <new>: prints the merged JSON
merge_settings() {
  jq -n --slurpfile b "$1" --slurpfile o "$2" --slurpfile n "$3" '
    def cmds: [(.hooks // {}) | to_entries[] | .key as $e | .value[]? | .matcher as $m | .hooks[]? | {e: $e, m: $m, h: .}];
    def id: "\(.e)|\(.h.command // (.h | tojson))";
    ($b[0] // {}) as $b | $o[0] as $o | $n[0] as $n
    | ($b | cmds) as $bh | ($o | cmds) as $oh | ($n | cmds) as $nh
    | ($bh | map({(id): .h.timeout}) | add // {}) as $bt
    | ($oh | map(select((id) as $i | ($bt | has($i)) and .h.timeout != null and .h.timeout != $bt[$i]) | {(id): .h.timeout}) | add // {}) as $timeouts
    | [$oh[] | select((id) as $i | ([$bh[], $nh[] | id] | index($i)) == null)] as $own
    | $n + ($o | with_entries(select(.key as $k | ($b | has($k) | not) and ($n | has($k) | not))))
    | .env = (($n.env // {}) + (($o.env // {}) | with_entries(select(.key as $k | $b.env[$k] != .value))))
    | .permissions = ((($o.permissions // {}) | with_entries(select(.key as $k | (($n.permissions // {}) | has($k) | not) and $b.permissions[$k] != .value))) + ($n.permissions // {}))
    | reduce ("allow", "ask", "deny") as $k (.; ((($o.permissions[$k] // []) - ($b.permissions[$k] // [])) - (.permissions[$k] // [])) as $extra
        | if ($extra | length) > 0 then .permissions[$k] = ((.permissions[$k] // []) + $extra) else . end)
    | .hooks = ((.hooks // {}) | with_entries(.key as $e | .value |= map(.hooks |= map(({e: $e, h: .} | id) as $i | if $timeouts[$i] then .timeout = $timeouts[$i] else . end))))
    | reduce $own[] as $x (.; .hooks[$x.e] = ((.hooks[$x.e] // []) + [(if $x.m then {matcher: $x.m} else {} end) + {hooks: [$x.h]}]))
    | if .permissions == {} then del(.permissions) else . end | if .env == {} then del(.env) else . end'
}
same_json() { [ "$(jq -S . "$1")" = "$(jq -S . "$2")" ]; }

# path, base, ours, new (blob hashes; "-" when the file doesn't exist there), for every file that isn't at the new version yet
awk -F'\t' -v b="$WORK/base.list" -v o="$WORK/ours.list" '
  {k = FILENAME == b ? 1 : FILENAME == o ? 2 : 3; s[k, $1] = $2; p[$1] = 1}
  END {for (x in p) if (s[2, x] != s[3, x]) print x "\t" (s[1, x] ? s[1, x] : "-") "\t" (s[2, x] ? s[2, x] : "-") "\t" (s[3, x] ? s[3, x] : "-")}' \
  "$WORK/base.list" "$WORK/ours.list" "$WORK/new.list" | LC_ALL=C sort > "$WORK/todo"

# the stage starts as the project's kit without the files the new kit dropped
awk -F'\t' '$2 != "-" && $4 == "-" {print $1}' "$WORK/todo" > "$WORK/dropped"
grep -vxF -f "$WORK/dropped" "$WORK/ours.files" > "$WORK/stage.files"
tar -C "$WORK/ours" -cf - -T "$WORK/stage.files" | tar -xf - -C "$STAGE" || die "could not prepare the new kit"

while IFS="	" read -r f b o n; do
  if [ "$o" = "$b" ]; then                       # not edited in the project
    if [ "$n" = "-" ]; then act removed "$f"
    else put "$WORK/new/$f" "$STAGE/$f"; if [ "$o" = "-" ]; then act added "$f"; else act updated "$f"; fi; fi
    continue
  fi
  if [ "$n" = "$b" ]; then [ "$n" = "-" ] || act kept "$f"; continue; fi   # only the project changed it
  if [ "$n" = "-" ]; then conflict "$f" "edited in the project, removed from the kit"; continue; fi
  if [ "$o" = "-" ]; then conflict "$f" "removed from the project, changed in the kit"; continue; fi
  if [ "$f" = "$SETTINGS" ]; then
    jq -e 'type == "object"' "$WORK/ours/$f" >/dev/null 2>&1 || die "the project's $SETTINGS is not valid JSON; fix and commit it first"
    [ -f "$WORK/base/$f" ] || echo '{}' > "$WORK/base/$f"
    merge_settings "$WORK/base/$f" "$WORK/ours/$f" "$WORK/new/$f" > "$WORK/merged.out" || die "could not merge $SETTINGS"
    if same_json "$WORK/merged.out" "$WORK/new/$f"; then put "$WORK/new/$f" "$STAGE/$f"; act updated "$f"
    elif same_json "$WORK/merged.out" "$WORK/ours/$f"; then act kept "$f"
    else cat "$WORK/merged.out" > "$STAGE/$f"; act merged "$f"; fi
    continue
  fi
  [ -f "$WORK/base/$f" ] || { mkdir -p "$(dirname "$WORK/base/$f")"; : > "$WORK/base/$f"; }
  git merge-file -p -L "this project" -L "kit $(short "$FROM")" -L "kit $(short "$TO")" "$WORK/ours/$f" "$WORK/base/$f" "$WORK/new/$f" > "$WORK/merged.out" 2>/dev/null; rc=$?
  put "$WORK/new/$f" "$STAGE/$f"; cat "$WORK/merged.out" > "$STAGE/$f"   # the kit's file mode, the merged content
  if [ "$rc" -eq 0 ]; then act merged "$f"; else conflict "$f" "the project and the kit changed the same lines"; fi
done < "$WORK/todo"

# ---- conflicts: use the resolved folder, or stop with both versions side by side -----------------------------------
if [ -s "$WORK/conflicts" ]; then
  if [ -n "$RESOLVED" ]; then
    same() { if [ -f "$1" ]; then cmp -s "$1" "$2"; else [ ! -e "$2" ]; fi; }
    while IFS="	" read -r f why; do
      m="$RESOLVED/merged/$f"
      { same "$WORK/ours/$f" "$RESOLVED/project/$f" && same "$WORK/new/$f" "$RESOLVED/kit/$f"; } \
        || die "$f changed in the project or the kit since $RESOLVED was written; run without --resolved to get a new folder"
      if [ -f "$m" ]; then
        ! grep -qE '^(<<<<<<<|>>>>>>>) ' "$m" || die "$m still has conflict markers (<<<<<<<); keep the right lines and remove the markers"
        [ -f "$STAGE/$f" ] || put "$m" "$STAGE/$f"
        cat "$m" > "$STAGE/$f"
        if [ -f "$WORK/ours/$f" ] && cmp -s "$STAGE/$f" "$WORK/ours/$f"; then act kept "$f"; else act merged "$f"; fi
      else
        case "$why" in *removed*) [ ! -f "$WORK/ours/$f" ] || act removed "$f" ;; *) die "$m is missing; put the finished file there" ;; esac
      fi
    done < "$WORK/conflicts"
  else
    OUT=$(mktemp -d "$TMPD/kit-upgrade-conflicts.XXXXXX") || exit 2
    mkdir -p "$OUT/project" "$OUT/kit" "$OUT/merged"
    echo "kit-upgrade: stopped, nothing was changed. The project and the new kit disagree about $(grep -c . "$WORK/conflicts") file(s):"
    while IFS="	" read -r f why; do
      echo "  $f: $why"
      for x in "$WORK/ours/$f" "$WORK/new/$f" "$STAGE/$f"; do [ ! -f "$x" ] || put "$x" "$OUT/merged/$f"; done   # the last one that exists wins
      [ ! -f "$WORK/ours/$f" ] || put "$WORK/ours/$f" "$OUT/project/$f"
      [ ! -f "$WORK/new/$f" ] || put "$WORK/new/$f" "$OUT/kit/$f"
    done < "$WORK/conflicts"
    cat <<TXT

Both versions of each file are in: $OUT
  project/  the project's version
  kit/      the new kit's version
  merged/   the merge so far; the places to decide are between <<<<<<< and >>>>>>>
To continue: edit the files in merged/ (delete a file there to drop it, only where the list says "removed"), then run
the same command again with: --resolved "$OUT"
TXT
    exit 3
  fi
fi

# ---- the run in progress: ticket files and the progress board, prepared in the stage -------------------------------
notes="$WORK/notes"; : > "$notes"; : > "$WORK/docs"      # docs: the project files (outside the kit) this upgrade writes
made=0
if [ -f "$PROJ/$PLAN" ]; then
  mkdir -p "$STAGE/$TICKETS" "$WORK/blocks"; cp -p "$PROJ/$PLAN" "$STAGE/$PLAN"
  [ ! -d "$PROJ/$TICKETS" ] || cp -Rp "$PROJ/$TICKETS/." "$STAGE/$TICKETS/"
  # one file per `### T-nnn · …` block: the title line, then the block's own text up to the next heading of level 1-3
  awk -v out="$WORK/blocks" '
    index($0, "<!-- progress:begin -->") == 1 {gen = 1}
    gen {if (index($0, "<!-- progress:end -->") == 1) gen = 0; next}
    /^[ \t]*(```|~~~)/ {fence = !fence}
    !fence && /^### T-[0-9]+ · / {
      if (f) close(f)
      id = $2; f = out "/" id; sub(/^### /, "")
      if (id in seen) print "\n## " $0 "\n" >> f; else print "# " $0 "\n" >> f
      seen[id] = 1; next
    }
    !fence && /^(#|##|###) / {if (f) close(f); f = ""}
    f {print >> f}' "$PROJ/$PLAN"
  slug() { tr '[:upper:]' '[:lower:]' | sed -E 's/[^a-z0-9]+/-/g; s/^-+//' | cut -c1-40 | sed -E 's/-+$//'; } # as delivery-state.sh does
  ids=$({ ls "$WORK/blocks"; [ "$have_state" -eq 0 ] || jq -r '.tickets // {} | keys[]' "$STATE"; } | LC_ALL=C sort -u)
  for id in $ids; do
    found=0; for x in "$STAGE/$TICKETS/$id-"*.md "$STAGE/$TICKETS/$id.md"; do [ ! -f "$x" ] || found=1; done
    [ "$found" -eq 0 ] || continue
    title=""; role=""
    if [ "$have_state" -eq 1 ]; then title=$(jq -r --arg i "$id" '.tickets[$i].title // empty' "$STATE"); role=$(jq -r --arg i "$id" '.tickets[$i].role // empty' "$STATE"); fi
    [ -n "$title" ] || title=$(sed -n '1s/^# T-[0-9]* · //p' "$WORK/blocks/$id" | sed -E -e 's/^[a-z-]+ · //' -e 's/ *\([^()]*\) *$//')
    s=$(printf '%s\n' "$title" | slug); t="$STAGE/$TICKETS/$id${s:+-$s}.md"
    if [ -f "$WORK/blocks/$id" ]; then # its links were relative to docs/delivery/; the ticket file is one folder deeper
      awk 'NF {for (; e > 0; e--) print ""; print; next} {e++}' "$WORK/blocks/$id" \
        | sed -E -e 's@\]\(([A-Za-z0-9_.][^):]*)\)@](../\1)@g' -e 's@\]\((#[^)]*)\)@](../PLAN.md\1)@g' > "$t"
    else
      printf '# %s · %s · %s\n\n## Scope\nSee this ticket in [PLAN.md](../PLAN.md): it had no block of its own there.\n' "$id" "$role" "$title" > "$t"
    fi
    made=$((made + 1))
  done
  if [ "$have_state" -eq 1 ]; then
    mkdir -p "$STAGE/.claude/delivery"; cp "$STATE" "$STAGE/.claude/delivery/state.json"
    [ ! -f "$PROJ/.claude/delivery/usage.json" ] || cp "$PROJ/.claude/delivery/usage.json" "$STAGE/.claude/delivery/usage.json"
    out=$(cd "$STAGE" && CLAUDE_PROJECT_DIR="$STAGE" bash "$STAGE/$STATE_SH" progress 2>&1) || die "the ticket files could not be written, nothing was changed: $out"
    # approvals must survive: every approved gate that matched before still matches
    for g in $(jq -r '.gates // {} | to_entries[] | select(.value.status == "approved") | .key' "$STATE"); do
      if ! CLAUDE_PROJECT_DIR="$PROJ" bash "$PROJ/$STATE_SH" verify "$g" >/dev/null 2>&1; then
        echo "Gate $g already did not match its approved files before this upgrade; the upgrade doesn't change that." >> "$notes"; continue
      fi
      while IFS= read -r p; do
        [ -e "$STAGE/$p" ] || [ ! -f "$PROJ/$p" ] || { mkdir -p "$(dirname "$STAGE/$p")"; cp -p "$PROJ/$p" "$STAGE/$p"; }
      done < <(jq -r --arg g "$g" '.gates[$g].package // {} | keys[]' "$STATE")
      out=$(CLAUDE_PROJECT_DIR="$STAGE" bash "$STAGE/$STATE_SH" verify "$g" 2>&1) || die "the upgrade would invalidate the approved gate $g, so nothing was changed:
$out"
      echo "Gate $g: still approved, its files are unchanged." >> "$notes"
    done
  elif [ "$made" -gt 0 ]; then
    echo "The ticket files have no status block: this copy of the project has no run state (.claude/delivery/state.json)." >> "$notes"
  fi
  # what to copy back: the new or redrawn ticket files and PLAN.md, unless they hold someone's uncommitted work
  { (cd "$STAGE/$TICKETS" && find . -type f -name '*.md') | sed "s|^\./|$TICKETS/|" | LC_ALL=C sort; echo "$PLAN"; } > "$WORK/docs.all"
  while IFS= read -r x; do
    cmp -s "$STAGE/$x" "$PROJ/$x" && continue
    if [ -e "$PROJ/$x" ] && [ -n "$(git -C "$PROJ" status --porcelain -- "$x")" ]; then
      echo "$x has uncommitted changes, so it was left alone; its generated status block appears at the next status change." >> "$notes"
    else printf '%s\n' "$x" >> "$WORK/docs"; fi
  done < "$WORK/docs.all"
fi

# ---- the kit's own tests, on the prepared copy ---------------------------------------------------------------------
tested="skipped (--no-tests)"
if [ "$TESTS" -eq 1 ]; then
  out=$(unset CLAUDE_PROJECT_DIR $(compgen -v DELIVERY_); cd "$STAGE" && bash "$STAGE/.claude/hooks/test/run.sh" 2>&1); rc=$?
  if [ "$rc" -ne 0 ]; then
    printf '%s\n' "$out" | grep -A6 'FAIL' | head -n 40 >&2
    die "the kit's own tests fail on the upgraded copy ($(printf '%s\n' "$out" | tail -n 1)); nothing was changed"
  fi
  tested=$(printf '%s\n' "$out" | tail -n 1)
fi

# ---- copy in one go, then one commit -------------------------------------------------------------------------------
url=$(git -C "$KIT" config --get remote.origin.url 2>/dev/null | sed -E 's#//[^/@]*@#//#'); case "$url" in ''|/*|.*|file:*) url="local copy" ;; esac
jq -n --arg c "$TO" --arg d "$(day "$TO")" --arg s "$url" '{commit: $c, date: $d, source: $s}' > "$STAGE/$VERSION"
count() { grep -c "^$1	" "$WORK/actions" || true; }
{ grep -E '^(updated|added|merged)	' "$WORK/actions" | cut -f2; echo "$VERSION"; cat "$WORK/docs"; } | LC_ALL=C sort -u > "$WORK/write"
grep '^removed	' "$WORK/actions" | cut -f2 > "$WORK/removed"
SHA=""
if [ "$DRY" -eq 0 ]; then
  write=(); while IFS= read -r f; do write+=("$f"); done < "$WORK/write"
  removed=(); while IFS= read -r f; do removed+=("$f"); done < "$WORK/removed"
  pgit() { git -C "$PROJ" --literal-pathspecs "$@"; }
  pgit check-ignore --no-index -- "${write[@]}" > "$WORK/ignored" 2>/dev/null
  paths=(); fresh=()   # paths: what is committed (a file the project ignores is written, not committed) · fresh: files that are new
  for f in "${write[@]}"; do
    if [ -f "$PROJ/$f" ]; then mkdir -p "$(dirname "$WORK/undo/$f")"; cp -p "$PROJ/$f" "$WORK/undo/$f"; else fresh+=("$f"); fi
    if ! grep -qxF -- "$f" "$WORK/ignored" || pgit ls-files --error-unmatch -- "$f" >/dev/null 2>&1; then paths+=("$f"); fi
  done
  [ "${#removed[@]}" -eq 0 ] || paths+=("${removed[@]}")
  rollback() { # git rm takes only the files this run created; everything else is put back from the copies or from HEAD
    local f
    for f in ${fresh[@]+"${fresh[@]}"}; do [ ! -f "$PROJ/$f" ] || { pgit add -f -- "$f" && pgit rm -qf -- "$f"; } >/dev/null 2>&1; done
    for f in "${write[@]}"; do [ ! -f "$WORK/undo/$f" ] || put "$WORK/undo/$f" "$PROJ/$f"; done
    pgit reset -q HEAD -- "${paths[@]}" >/dev/null 2>&1
    [ "${#removed[@]}" -eq 0 ] || pgit checkout -q HEAD -- "${removed[@]}"
  }
  fingerprint | cmp -s - "$WORK/fingerprint" || die "the project changed while the upgrade was being prepared and tested; nothing was changed. Run it again when no agent is working"
  trap 'rollback; echo "kit-upgrade: interrupted; the project was put back as it was" >&2; exit 1' INT TERM HUP
  ok=1; out="could not write the files"
  for f in "${write[@]}"; do put "$STAGE/$f" "$PROJ/$f" || { ok=0; break; }; done
  if [ "$ok" -eq 1 ] && [ "${#removed[@]}" -gt 0 ]; then out=$(pgit rm -q -- "${removed[@]}" 2>&1) || ok=0; fi
  if [ "$ok" -eq 1 ]; then
    { echo "chore(kit): upgrade the delivery kit to $(short "$TO")"; echo
      echo "- from kit $(short "$FROM") to $(short "$TO") of $(day "$TO")"
      echo "- $(count updated) updated, $(count added) added, $(count removed) removed, $(count merged) merged"
      echo "- the project's own kit edits and settings values are kept"
      [ "$made" -eq 0 ] || echo "- $made ticket file(s) created from PLAN.md"
      [ -z "$REASON" ] || echo "- done while a run was active: $REASON"
    } > "$WORK/message"
    out=$(for f in "${write[@]}"; do grep -qxF -- "$f" "$WORK/ignored" || printf '%s\0' "$f"; done | xargs -0 git -C "$PROJ" --literal-pathspecs add -- 2>&1 \
      && pgit commit -q --only -F "$WORK/message" -- "${paths[@]}" 2>&1) || ok=0
  fi
  if [ "$ok" -eq 0 ]; then rollback; die "the commit failed; the project was put back as it was:
$out"; fi
  trap - INT TERM HUP
  SHA=$(git -C "$PROJ" rev-parse --short HEAD)
fi

# ---- report --------------------------------------------------------------------------------------------------------
list() { echo "  $2: $(count "$1")"; [ "${3:-}" != names ] || grep "^$1	" "$WORK/actions" | cut -f2 | sed 's/^/    /'; }
if [ "$DRY" -eq 1 ]; then echo "Dry run for $(basename "$PROJ"): nothing was changed."
else echo "Upgraded $(basename "$PROJ") on branch $BRANCH, in one local commit: $SHA (not pushed)."; fi
echo "Kit version: $(short "$FROM") of $(day "$FROM") ($how) → $(short "$TO") of $(day "$TO")"
echo "Kit files:"
list updated "updated"; list added "added"; list removed "removed" names
list merged "merged (your edits and the kit's changes together)" names; list kept "your own version kept" names
[ ! -f "$PROJ/$PLAN" ] || echo "Tickets: $made ticket file(s) $([ "$DRY" -eq 1 ] && echo "would be created" || echo "created") in $TICKETS/; the text of PLAN.md stays as it was."
echo "Kit tests: $tested"
sed 's/^/Note: /' "$notes"
diffs=$(jq -r --slurpfile n "$WORK/new/$SETTINGS" '($n[0].env // {}) as $n | .env // {} | to_entries[] | .key as $k | select(($n | has($k)) and .value != $n[$k]) | "  \($k) = \(.value) (the new kit ships \($n[$k]))"' "$STAGE/$SETTINGS" 2>/dev/null)
[ -z "$diffs" ] || printf 'Settings values kept as the project has them:\n%s\n' "$diffs"
echo "What is new:"
git -C "$KIT" log --no-merges --format=%s "$FROM..$TO" -- $KIT_PATHS > "$WORK/subjects"
for t in feat:New perf:Faster fix:Fixed; do sed -nE "s/^${t%%:*}(\([^)]*\))?!?: (.*)\$/  ${t#*:}: \2/p" "$WORK/subjects"; done > "$WORK/news"
if [ -s "$WORK/news" ]; then head -n 25 "$WORK/news"; n=$(grep -c . "$WORK/news"); [ "$n" -le 25 ] || echo "  … and $((n - 25)) more"; else echo "  small internal changes only"; fi
[ "$DRY" -eq 1 ] || echo "Undo: git -C \"$PROJ\" revert $SHA"
echo "Next steps:"
if [ "$DRY" -eq 1 ]; then echo "  - Run the same command without --dry-run."
else echo "  - Start a new Claude Code session in the project (hooks and settings load at the start), then /deliver resume."; fi
MAN="$PROJ/.claude/project.json"
if [ -f "$MAN" ] && jq -e 'has("architecture") | not' "$MAN" >/dev/null 2>&1; then
  files=$(git -C "$PROJ" ls-files | grep -Ev '^(\.claude|docs)/')
  contracts=$(. "$STAGE/.claude/hooks/lib.sh" >/dev/null 2>&1; jq -r '.contracts.paths[]?' "$MAN" | while IFS= read -r g; do printf '^%s$\n' "$(dl_glob_re "$g")"; done)
  [ -z "$contracts" ] || files=$(printf '%s\n' "$files" | grep -vE "$contracts")   # contracts are written before any product code
  strict=true; ! printf '%s\n' "$files" | grep -E '\.(ts|tsx|js|jsx|mjs|vue|svelte|py|go|rs|rb|php|java|kt|swift|dart|cs|ex|exs)$' >/dev/null || strict=false
  repo=single-app; [ "$(printf '%s\n' "$files" | grep -oE '^apps/[^/]+/' | sort -u | wc -l)" -lt 2 ] || repo=monorepo
  on() { jq -e --arg r "$1" '.roles[$r] != null and .roles[$r].enabled != false' "$MAN" >/dev/null 2>&1; }
  web=none; ! on frontend || web=feature-folders; mobile=none; ! on mobile || mobile=feature-folders
  backend=none; ! on backend || backend=three-tier; ! printf '%s\n' "$files" | grep '/modules/' >/dev/null || backend=modular-monolith
  echo "  - project.json has no architecture block. For the solution-architect: check this first guess (made from folder and"
  echo "    role names) against recommend-architecture.sh, then add it to project.json."
  [ "$strict" = true ] || echo "    strict is false because product code exists: a different layout warns, it doesn't fail."
  jq -n --arg r "$repo" --arg b "$backend" --arg w "$web" --arg m "$mobile" --argjson s "$strict" \
    '{architecture: {repo: $r, backend: $b, web: $w, mobile: $m, addons: [], strict: $s, deviation_adr: null}}' | sed 's/^/    /'
fi
exit 0
