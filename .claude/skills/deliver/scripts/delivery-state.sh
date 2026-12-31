#!/usr/bin/env bash
# delivery-state.sh: the only supported way to change the delivery run state (.claude/delivery/state.json).
# Used by the deliver, gate-review and delivery-status skills and by the hooks. Requires jq. Compatible with bash 3.2+.
set -euo pipefail

command -v jq >/dev/null 2>&1 || { echo "delivery-state: jq is required (install jq)" >&2; exit 2; }

resolve_root() {
  if [ -n "${CLAUDE_PROJECT_DIR:-}" ] && [ -d "${CLAUDE_PROJECT_DIR}" ]; then (cd "$CLAUDE_PROJECT_DIR" && pwd -P); return; fi
  local common; common=$(git rev-parse --git-common-dir 2>/dev/null || true)
  if [ -n "$common" ]; then (cd "$common/.." && pwd -P); return; fi
  (cd "$(dirname "$0")/../../../.." && pwd -P)
}

ROOT=$(resolve_root)
cd "$ROOT"
STATE=".claude/delivery/state.json"
EXAMPLE=".claude/skills/deliver/references/state.example.json"
LOG="docs/delivery/GATE-LOG.md"
PLAN="docs/delivery/PLAN.md"
PROGRESS_BEGIN="<!-- progress:begin -->"
PROGRESS_END="<!-- progress:end -->"
TICKETS="docs/delivery/tickets"
TSTAT_BEGIN="<!-- ticket-status:begin -->"
TSTAT_END="<!-- ticket-status:end -->"
REPORT_BEGIN="<!-- project-report:begin -->"   # docs/delivery/REPORT.md, written by delivery-report.sh
REPORT_END="<!-- project-report:end -->"
MAX="${DELIVERY_MAX_ROUNDS:-2}"            # review rounds per loop
ATTEMPTS="${DELIVERY_MAX_ATTEMPTS:-3}"     # engineer attempts per ticket
LANES="adopt understand plan build verify release done"
TICKET_STATUSES="backlog ready in_progress in_review changes_requested approved done verified reopened blocked cancelled"
TICKET_TYPES="feature chore spike bug"
SEVERITIES="P1 P2 P3"
# allowed_next <status>: the statuses a ticket may move to (tracker skill -> "Status lifecycle")
allowed_next() {
  case "$1" in
    backlog) echo "ready cancelled" ;;
    ready) echo "in_progress backlog blocked cancelled" ;;
    in_progress) echo "in_review ready blocked" ;;
    in_review) echo "approved changes_requested blocked" ;;
    changes_requested) echo "in_progress blocked" ;;
    approved) echo "done reopened changes_requested blocked" ;;
    done) echo "verified reopened" ;;
    verified) echo "reopened" ;;
    reopened) echo "ready in_progress blocked cancelled" ;;
    blocked) echo "ready in_progress backlog cancelled" ;;
    cancelled) echo "backlog" ;;
    *) echo "" ;;
  esac
}

now() { date -u +%Y-%m-%dT%H:%M:%SZ; }
die() { echo "delivery-state: $*" >&2; exit 1; }
need_state() { [ -f "$STATE" ] || die "no run state; run: delivery-state.sh init"; }
in_list() { local x="$1"; shift; for i in $*; do [ "$i" = "$x" ] && return 0; done; return 1; }

sha_stdin() { if command -v sha256sum >/dev/null 2>&1; then sha256sum | awk '{print $1}'; else shasum -a 256 | awk '{print $1}'; fi; }
# file_sha <file>: the sha256 a gate approval records. The generated blocks (the PLAN.md progress board and the
# status block of each ticket file, the whole of REPORT.md) are left out, so redrawing them never invalidates a gate.
file_sha() {
  if grep -qF -e "$PROGRESS_BEGIN" -e "$TSTAT_BEGIN" -e "$REPORT_BEGIN" "$1" 2>/dev/null; then
    awk -v b="$PROGRESS_BEGIN" -v e="$PROGRESS_END" -v tb="$TSTAT_BEGIN" -v te="$TSTAT_END" -v rb="$REPORT_BEGIN" -v re="$REPORT_END" \
      'index($0, b) == 1 || index($0, tb) == 1 || index($0, rb) == 1 {skip = 1} !skip {print} index($0, e) == 1 || index($0, te) == 1 || index($0, re) == 1 {skip = 0}' "$1" | sha_stdin
  else
    sha_stdin < "$1"
  fi
}

rel() { local p="$1"; p="${p#"$ROOT"/}"; p="${p#./}"; printf '%s' "${p%/}"; }

# upd <jq-filter> [jq options...]: atomically apply a filter to the state
upd() {
  local filter="$1"; shift
  local tmp; tmp=$(mktemp "${STATE}.XXXXXX")
  if jq "$@" --arg now "$(now)" "${filter} | .updated_at = \$now" "$STATE" > "$tmp"; then mv "$tmp" "$STATE"; else rm -f "$tmp"; die "state update failed"; fi
}

# hash_paths <path>...: prints a JSON object {relpath: sha256} for files, expanding directories
hash_paths() {
  local p f lines=""
  for p in "$@"; do
    p=$(rel "$p")
    if [ -d "$p" ]; then
      while IFS= read -r f; do lines="${lines}${f}	$(file_sha "$f")
"; done < <(find "$p" -type f ! -name '.DS_Store' | sort)
    elif [ -f "$p" ]; then
      lines="${lines}${p}	$(file_sha "$p")
"
    else
      die "package path not found: $p"
    fi
  done
  printf '%s' "$lines" | jq -Rn '[inputs | select(length > 0) | split("\t") | {(.[0]): .[1]}] | add // {}'
}

# ---- Progress board: the generated block at the top of docs/delivery/PLAN.md ---------------------------------------
# One writer (this script), regenerated from the state after every change, so the plan never drifts from the run.
# Step order mirrors references/workflow.md. Each step: [id, plain label, gate key (gates only)].
PROGRESS_LANES='{
  "understand": {"name": "Understand and agree", "steps": [["intake", "Read the client evidence"], ["intake-gate", "Intake gate", "intake"], ["research", "Research comparable products"], ["ba", "Business analysis"], ["discovery", "PRD, architecture and visual directions"], ["g1", "G1: PRD, architecture, tech stack and visual direction", "g1"]]},
  "plan": {"name": "Plan and design", "steps": [["boundaries", "Roles, folders and commands"], ["design-fork", "Data model, API, screens, test cases and operations"], ["design-join", "Align the designs"], ["prd-sync", "Bring the PRD diagrams up to date"], ["planning", "Milestones and tickets"], ["docs-plan", "Feature list and database document"], ["g2", "G2: approval to start coding", "g2"]]},
  "build": {"name": "Build and review", "steps": [["foundation", "Foundation tickets"], ["dispatch", "Start every ready ticket"], ["build-fork", "Build and review the tickets"], ["integrate", "Merge and test the milestone"], ["mbr", "Milestone review", "mbr"]]},
  "verify": {"name": "Verify and accept", "steps": [["release-branch", "Freeze the release candidate"], ["verify-fork", "Tests, performance and security checks"], ["evidence-policy", "Check the evidence is complete"], ["acceptance", "Client acceptance", "acceptance"]]},
  "release": {"name": "Release and operate", "steps": [["release-prep", "Prepare the release"], ["g3", "G3: approve the release", "g3"], ["deploy", "Deploy through CI"], ["smoke", "Check production works"], ["handoff", "Hand over to operations"], ["ops_ack", "Operations confirm receipt", "ops_ack"]]},
  "adopt": {"name": "Adopt the existing code", "steps": [["detect", "Detect the repository"], ["map", "Map the architecture as built"], ["as-built-fork", "Document the system as built"], ["baseline-checks", "Run the baseline checks"], ["as-built-docs", "Write the living documents"], ["as-built-review", "Review the documents"], ["baseline", "Baseline approval", "baseline"]]}
}'

# progress_render: prints the whole block, markers included
progress_render() {
  jq -r --argjson L "$PROGRESS_LANES" --slurpfile U <(usage_json) --argjson F "$(ticket_files_json)" --arg b "$PROGRESS_BEGIN" --arg e "$PROGRESS_END" '
    def words: {in_progress: "in progress", in_review: "in review", changes_requested: "changes requested", blocked: "BLOCKED"}[.] // .;
    def num: (ltrimstr("T-") | ltrimstr("ms-") | tonumber? // 0);
    def day: if . then .[0:10] else "" end;
    def gate($k; $g): ($g[$k].status // "pending") as $s
      | if $s == "approved" then "approved \($g[$k].ts | day)" elif $s == "invalidated" then "needs approval again (change request open)"
        elif $s == "rejected" then "on hold (\($g[$k].decision // "rejected"))" else "waiting" end;
    def human: if . >= 1000000 then "\((. / 100000 | floor) / 10)M" elif . >= 1000 then "\((. / 100 | floor) / 10)k" else tostring end;
    . as $s | ($s.mode // "new") as $mode | $s.gates as $g | ($s.tickets // {}) as $t | ($s.agents // {}) as $ag
    | (if $mode == "adopt" then ["adopt", "build", "verify", "release"] else ["understand", "plan", "build", "verify", "release"] end) as $order
    # an adopt run does its increment discovery and planning inside the build lane of this board
    | (if $mode == "adopt" and ($s.lane | IN("understand", "plan")) then "build" else $s.lane end) as $lane
    | (if $lane == "done" then ($order | length) else ($order | index($lane) // 0) end) as $li
    | ([$t | to_entries[] | .value.milestone] + [$s.milestone] | map(select(. != null)) | unique | sort_by(num)) as $mss
    | ($L[$lane].steps // [] | map(.[0]) | index($s.step)) as $si
    | ([$t[] | select(.status | IN("in_progress", "in_review", "changes_requested", "reopened"))] | length) as $active
    | ([($s.messages // [])[] | select(.status == "open" and .blocking)] | length) as $blocking
    | ($s.waiting // []) as $w
    | def stepline($st; $state; $gk):
        (if ($st | length) > 2 then "⏸ " else "" end) as $pause
        | (if ($st | length) > 2 then (gate($gk; $g)) as $gs | ($gs | startswith("approved")) as $ok
             | "- [\(if $ok then "x" else " " end)] \(if $state == "now" and ($ok | not) then "▶ " else "" end)\($pause)\($st[1]) — \($gs)"
           else "- [\(if $state == "done" then "x" else " " end)] \(if $state == "now" then "▶ " else "" end)\($st[1])" end);
      def tid($k): if $F[$k] then "[\($k)](tickets/\($F[$k]))" else $k end;
      def tline($k; $v; $ind):
        ($v.status | IN("done", "verified", "cancelled")) as $closed
        | ($v.checklist // []) as $c
        | "\($ind)- [\(if $closed then "x" else " " end)] "
          + (if $v.status == "cancelled" then "~~\(tid($k)) · \($v.title)~~ — cancelled"
             else "\(tid($k)) · \(if ($v.type // "") == "bug" then "bug \($v.severity // "") · " else "" end)\($v.role) · \($v.title) — **\($v.status | words)**"
               + (if ($c | length) > 0 then " · checklist \([$c[] | select(.done)] | length)/\($c | length)" else "" end)
               + (if ($v.attempts // 0) > 1 then " · attempt \($v.attempts)" else "" end)
               + (if $closed or ($v.status | IN("ready", "backlog")) then ""
                  else (($ag["ticket:" + $k] // "") as $a | if $a != "" then " · agent \($a[0:8])" else "" end)
                       + " · since \(($v.history // [])[-1].ts // "" | .[0:16] | sub("T"; " "))" end) end);
    $b,
    "## Progress",
    "",
    "_Generated from the run state by `delivery-state.sh progress` after every change. Do not edit this block by hand._",
    "",
    (if $lane == "done" then "**Done:** the run is complete and handed over."
     else "**Now:** \($L[$lane].name // $lane) › \((($L[$lane].steps // [])[$si // -1] // [null, $s.step])[1])"
       + (if $lane == "build" and $s.milestone then " (\($s.milestone))" else "" end) end),
    "**Waiting on:** " + (if $lane == "done" then "nothing"
      elif (($L[$lane].steps // [])[$si // -1] // []) | length > 2 then "your decision at the gate"
      elif ($w | length) > 0 then "your answer: \($w[0].question)" + (if ($w[0].options | length) > 0 then " (\($w[0].options | join(" / ")))" else "" end)
        + (if ($w | length) > 1 then " and \(($w | length) - 1) more" else "" end)
      elif $blocking > 0 then "\($blocking) blocking question\(if $blocking > 1 then "s" else "" end) between agents"
      elif $active > 0 then "\($active) ticket\(if $active > 1 then "s" else "" end) being built or reviewed"
      else "the orchestrator" end),
    "",
    "### Run",
    ( range(0; $order | length) as $i | $order[$i] as $ln | $L[$ln] as $lane_def
      | (if $i < $li then "done" elif $i == $li then "now" else "todo" end) as $ls
      | "- [\(if $ls == "done" then "x" else " " end)] **\($lane_def.name)**\(if $ls == "now" then " ◀ current" else "" end)",
        ( if $ln == "build" then
            ( $mss[] as $m | ("mbr:" + $m) as $gk
              | ([$t[] | select(.milestone == $m and .status != "cancelled")]) as $mt
              | ([$mt[] | select(.status | IN("done", "verified"))] | length) as $md
              | (($g[$gk].status // "") == "approved") as $ok
              | "  - [\(if $ok then "x" else " " end)] \(if $ls == "now" and $s.milestone == $m and ($ok | not) then "▶ " else "" end)\($m) — \($md)/\($mt | length) tickets done · ⏸ review \(gate($gk; $g))",
                ( if $ls == "now" and $s.milestone == $m then
                    ($lane_def.steps | map(.[0]) | index($s.step)) as $mi
                    | range(0; $lane_def.steps | length) as $j | $lane_def.steps[$j] as $st
                    | "    " + stepline($st; (if $mi == null then "todo" elif $j < $mi then "done" elif $j == $mi then "now" else "todo" end);
                                        (if ($st | length) > 2 then $gk else "" end))
                  else empty end) ),
            ( if $ls == "now" and ($s.step | IN("dispatch", "build-fork", "integrate", "mbr", "foundation") | not) then "  - [ ] ▶ \($s.step)" else empty end ),
            ( if ($mss | length) == 0 then "  - [ ] milestones are planned in Plan and design" else empty end )
          else
            ( ($lane_def.steps | map(.[0]) | index($s.step)) as $ci
              | ( range(0; $lane_def.steps | length) as $j | $lane_def.steps[$j] as $st
                  | "  " + stepline($st; (if $ls == "done" then "done" elif $ls == "todo" then "todo" elif $ci == null then "todo"
                                          elif $j < $ci then "done" elif $j == $ci then "now" else "todo" end); ($st[2] // "")) ),
                ( if $ls == "now" and $ci == null then "  - [ ] ▶ \($s.step)" else empty end ) )
          end ) ),
    "",
    "### Tickets",
    ( if ($t | length) == 0 then "No tickets yet: they are written at the planning step."
      else
        ([$t[] | select(.status != "cancelled")] | length) as $n
        | ([$t[] | select(.status | IN("done", "verified"))] | length) as $done
        | ([$t[] | select((.type // "") == "bug" and ((.status | IN("done", "verified", "cancelled")) | not))]) as $ob
        | "\($done) of \($n) done · "
          + ([$t | to_entries | group_by(.value.status)[] | select(.[0].value.status | IN("done", "verified", "cancelled") | not) | "\(.[0].value.status | words) \(length)"] | join(" · "))
          + (if ($ob | length) > 0 then " · open bugs \($ob | length)" else "" end)
          + (if $blocking > 0 then " · blocking questions \($blocking)" else "" end)
      end ),
    ( $mss[] as $m
      | [$t | to_entries[] | select(.value.milestone == $m)] as $mt
      | select(($mt | length) > 0)
      | "",
        "#### \($m) — \([$mt[] | select(.value.status | IN("done", "verified"))] | length)/\([$mt[] | select(.value.status != "cancelled")] | length) done",
        ( $mt | sort_by(.key | num)[] | select((.value.bug_of // null) == null or ($t[.value.bug_of] // null) == null) as $x
          | tline($x.key; $x.value; ""),
            ( ($x.value.bugs // [])[] as $bk | select($t[$bk]) | tline($bk; $t[$bk]; "  ") ) ) ),
    (([$U[0].entries[]? | .input + .cache_write + .cache_read + .output] | add // 0) as $tok
      | if $tok > 0 then "", "_Tokens used so far: \($tok | human) (reported by the provider)._" else empty end),
    $e' "$STATE"
}

# progress_write [--check]: replaces the block in PLAN.md (creating the file or the block if needed).
# --check exits 1 when the file does not hold what the state renders. Writing never fails the caller.
progress_write() {
  local mode="${1:-}" block tmp lock=".claude/delivery/progress.lock" n=0
  block=$(progress_render) || return 1
  if [ "$mode" = "--check" ]; then
    [ -f "$PLAN" ] || { echo "progress: $PLAN does not exist"; return 1; }
    local have; have=$(awk -v b="$PROGRESS_BEGIN" -v e="$PROGRESS_END" 'index($0, b) == 1 {on = 1} on {print} index($0, e) == 1 {on = 0}' "$PLAN")
    if [ "$have" = "$block" ]; then echo "progress: up to date"; return 0; fi
    echo "progress: out of date (run: delivery-state.sh progress)"; return 1
  fi
  while ! mkdir "$lock" 2>/dev/null; do n=$((n + 1)); [ "$n" -lt 30 ] || return 0; sleep 0.1; done
  mkdir -p "$(dirname "$PLAN")"
  tmp=$(mktemp "${PLAN}.XXXXXX")
  if [ -f "$PLAN" ] && grep -qF "$PROGRESS_BEGIN" "$PLAN"; then
    BLOCK="$block" awk -v b="$PROGRESS_BEGIN" -v e="$PROGRESS_END" \
      'index($0, b) == 1 {skip = 1; print ENVIRON["BLOCK"]} !skip {print} index($0, e) == 1 {skip = 0}' "$PLAN" > "$tmp"
  elif [ -f "$PLAN" ]; then
    { printf '%s\n' "$block"; cat "$PLAN"; } > "$tmp"   # no blank line: it would count as a change of an approved PLAN.md
  else
    printf '%s\n' "$block" > "$tmp"
  fi
  mv "$tmp" "$PLAN"
  rmdir "$lock" 2>/dev/null || true
}

# ---- Ticket files: docs/delivery/tickets/<ID>-<slug>.md, one per ticket ------------------------------------------
# The planner (or triage, for a bug) writes the content; this script keeps a generated status block under the title.

# ticket_files_json: {"T-012": "T-012-auth-api.md", …} for the files that exist
ticket_files_json() {
  ls "$TICKETS" 2>/dev/null | grep -E '^[A-Za-z]+-[0-9]+(-.*)?\.md$' \
    | jq -R 'capture("^(?<id>[A-Za-z]+-[0-9]+)") as $m | {($m.id): .}' | jq -s 'add // {}'
}
# ticket_file <id>: the path of the ticket's file, or nothing
ticket_file() {
  local x
  for x in "$TICKETS/$1-"*.md "$TICKETS/$1.md"; do [ -f "$x" ] && { printf '%s' "$x"; return 0; }; done
  return 0
}
ticket_slug() {
  jq -r --arg i "$1" '.tickets[$i].title // ""' "$STATE" | tr '[:upper:]' '[:lower:]' | sed -E 's/[^a-z0-9]+/-/g; s/^-+//' | cut -c1-40 | sed -E 's/-+$//'
}
# ticket_render <id>: the status block, markers included
ticket_render() {
  jq -r --arg i "$1" --argjson F "$(ticket_files_json)" --arg b "$TSTAT_BEGIN" --arg e "$TSTAT_END" '
    def words: {in_progress: "in progress", in_review: "in review", changes_requested: "changes requested", blocked: "BLOCKED"}[.] // .;
    def link($k): if $F[$k] then "[\($k)](\($F[$k]))" else $k end;
    .tickets[$i] as $t | ((.agents // {})["ticket:" + $i] // "") as $ag | ($t.checklist // []) as $c
    | $b,
      "**Status:** \($t.status | words) · **Milestone:** \($t.milestone) · **Role:** \($t.role) · **Type:** \($t.type // "feature")"
        + (if $t.size then " · **Size:** \($t.size)" else "" end) + (if $t.severity then " · **Severity:** \($t.severity)" else "" end),
      "**Checklist:** " + (if ($c | length) > 0 then "\([$c[] | select(.done)] | length)/\($c | length)" else "—" end)
        + " · **Attempts:** \($t.attempts // 0)" + (if $t.branch then " · **Branch:** `\($t.branch)`" else "" end)
        + (if $ag != "" then " · **Agent:** \($ag[0:8])" else "" end),
      "**Depends on:** " + ((($t.depends_on // []) | map(link(.)) | join(", ")) as $d | if $d == "" then "—" else $d end)
        + (if $t.bug_of then " · **Bug of:** \(link($t.bug_of))" else "" end)
        + (if (($t.bugs // []) | length) > 0 then " · **Bugs:** " + ($t.bugs | map(link(.)) | join(", ")) else "" end),
      (if ($c | length) > 0 then "", ($c[] | "- [\(if .done then "x" else " " end)] \(.item)") else empty end),
      "",
      "<details><summary>Status history (\(($t.history // []) | length) changes)</summary>",
      "",
      "| When (UTC) | Change | Note |",
      "|---|---|---|",
      (($t.history // [])[] | "| \(.ts[0:16] | sub("T"; " ")) | \(.from // "new") → \(.to) | \(((.note // "") + (if .forced then " (forced: \(.forced))" else "" end)) | gsub("[|\n]"; " ")) |"),
      "",
      "</details>",
      "",
      "_Generated by delivery-state.sh after every change. Edit the rest of this file, never this block._",
      $e' "$STATE"
}
# ticket_write <id> [--check]: creates the file when it is missing (title + a scope placeholder), then writes or
# replaces the status block under the title. --check returns 1 when the file is missing or its block is stale.
ticket_write() {
  local id="$1" mode="${2:-}" f block tmp slug title
  [ "$(jq -r --arg i "$id" 'if .tickets[$i] then "y" else "" end' "$STATE")" = "y" ] || return 0
  f=$(ticket_file "$id")
  if [ "$mode" = "--check" ]; then
    [ -n "$f" ] || { echo "tickets: $id has no file in $TICKETS"; return 1; }
    [ "$(awk -v b="$TSTAT_BEGIN" -v e="$TSTAT_END" 'index($0, b) == 1 {on = 1} on {print} index($0, e) == 1 {on = 0}' "$f")" = "$(ticket_render "$id")" ] && return 0
    echo "tickets: $f is out of date"; return 1
  fi
  if [ -z "$f" ]; then
    mkdir -p "$TICKETS"; slug=$(ticket_slug "$id"); f="$TICKETS/$id${slug:+-$slug}.md"
    title=$(jq -r --arg i "$id" '.tickets[$i] | "\(.role) · \(.title)"' "$STATE")
    printf '# %s · %s\n\n## Scope\n(to be written by the planner, or by triage for a bug: plan-delivery → TICKET_TEMPLATE.md)\n' "$id" "$title" > "$f"
  fi
  block=$(ticket_render "$id") || return 1
  tmp=$(mktemp "${f}.XXXXXX")
  if grep -qF "$TSTAT_BEGIN" "$f"; then
    BLOCK="$block" awk -v b="$TSTAT_BEGIN" -v e="$TSTAT_END" \
      'index($0, b) == 1 {skip = 1; print ENVIRON["BLOCK"]} !skip {print} index($0, e) == 1 {skip = 0}' "$f" > "$tmp"
  elif grep -q '^# ' "$f"; then
    BLOCK="$block" awk '{print} !done && /^# / {print ENVIRON["BLOCK"]; done = 1}' "$f" > "$tmp"
  else
    { printf '%s\n' "$block"; cat "$f"; } > "$tmp"
  fi
  mv "$tmp" "$f"
}

# progress_auto [<ticket-id>]: after a state change, keep the board and the changed ticket's file current
# (and the file of the ticket a bug belongs to). Off with DELIVERY_PROGRESS=off.
progress_auto() {
  [ "${DELIVERY_PROGRESS:-on}" != "off" ] || return 0
  [ -f "$STATE" ] || return 0
  if [ -n "${1:-}" ]; then
    ticket_write "$1" >/dev/null 2>&1 || true
    local of; of=$(jq -r --arg i "$1" '.tickets[$i].bug_of // empty' "$STATE" 2>/dev/null)
    [ -z "$of" ] || ticket_write "$of" >/dev/null 2>&1 || true
  fi
  progress_write >/dev/null 2>&1 || true
}

# ---- Usage ledger: .claude/delivery/usage.json -------------------------------------------------------------------
# Provider-reported token usage, read from Claude Code's transcripts (every assistant line carries the API's `usage`),
# for the main session (the orchestrator) and every subagent. Written only by `usage sync` (the record-usage.sh hook)
# under a lock, apart from state.json, so hooks finishing at the same time never clobber the run state.
USAGE=".claude/delivery/usage.json"
U_ZERO='{"sources": {}, "entries": [], "budget": null}'
SINCE=""
usage_json() { if [ -f "$USAGE" ]; then cat "$USAGE"; else printf '%s' "$U_ZERO"; fi; }
usage_lock() {
  local n=0
  mkdir -p "$(dirname "$USAGE")"
  while ! mkdir "$USAGE.lock" 2>/dev/null; do
    n=$((n + 1))
    if [ -n "$(find "$USAGE.lock" -maxdepth 0 -mmin +1 2>/dev/null)" ]; then rm -rf "$USAGE.lock"; continue; fi   # stale
    [ "$n" -lt 150 ] || die "the usage ledger is locked ($USAGE.lock)"
    sleep 0.1
  done
  trap 'rm -rf "$USAGE.lock"' EXIT
}
usage_unlock() { rm -rf "$USAGE.lock"; trap - EXIT; }
# usage_file_totals <transcript>: {models: {model: {input, cache_write, cache_read, output, calls}}, last_context,
# peak_context} since $SINCE. One API response is written as several lines with the same message id and the same
# usage: count it once. A call's context is what the model read for it (input + cache writes + cache reads);
# last_context is what the agent carries into its next call, the number that decides continue-or-fresh (cost.md §3).
usage_file_totals() {
  jq -nR --arg since "$SINCE" '
    [inputs | (fromjson? // empty)
      | select(.type == "assistant" and (.message.usage | type) == "object" and (.message.model // "") != "<synthetic>")
      | select($since == "" or ((.timestamp // "")[0:19]) >= ($since[0:19]))
      | {id: (.message.id // .requestId // .uuid), m: (.message.model // "unknown"), u: .message.usage}]
    | (map(.u | (.input_tokens // 0) + (.cache_creation_input_tokens // 0) + (.cache_read_input_tokens // 0))) as $ctx
    | {last_context: ($ctx[-1] // 0), peak_context: ($ctx | max // 0),
       models: (unique_by(.id) | group_by(.m)
         | map({key: .[0].m, value: {input: (map(.u.input_tokens // 0) | add), cache_write: (map(.u.cache_creation_input_tokens // 0) | add),
                cache_read: (map(.u.cache_read_input_tokens // 0) | add), output: (map(.u.output_tokens // 0) | add), calls: length}})
         | from_entries)}' "$1"
}
# usage_sync_one <transcript> <key> <agent> <session|subagent>: add what this transcript used since its last sync,
# attributed to the current lane/step. Idempotent: an unchanged file is skipped, a grown one adds only the difference.
# The run time and the ticket of the run (delivery-report.sh) are stored with it; `--all` also fills them in for a
# transcript that was recorded before they existed, without touching its tokens.
usage_sync_one() {
  local f="$1" key="$2" agent="$3" kind="$4" size old totals times step tmp
  size=$(wc -c < "$f" | tr -d ' ')
  old=$(jq -r --arg k "$key" '.sources[$k] | "\(.size // -1) \(if . and has("active_seconds") then "timed" else "" end)"' "$USAGE")
  case "$old" in
    "$size timed") return 0 ;;
    "$size ") [ "${all:-0}" -eq 1 ] || return 0
      times=$(run_times "$f" "$kind" "$agent") && usage_put_times "$key" "$times"; return 0 ;;
  esac
  totals=$(usage_file_totals "$f") || return 0
  times=$(run_times "$f" "$kind" "$agent") || times='{}'
  step=$(jq -r '(.lane // "") + "/" + (.step // "")' "$STATE")
  tmp=$(mktemp "${USAGE}.XXXXXX")
  if jq --arg k "$key" --arg a "$agent" --arg kind "$kind" --arg step "$step" --arg f "$f" --argjson size "$size" \
       --argjson t "$totals" --argjson times "$times" --arg now "$(now)" '
    def d(a; b): if a > b then a - b else 0 end;
    (.sources[$k].models // {}) as $old
    | [ $t.models | to_entries[] | .key as $m | .value as $n | ($old[$m] // {}) as $o
        | {model: $m, input: d($n.input; $o.input // 0), cache_write: d($n.cache_write; $o.cache_write // 0),
           cache_read: d($n.cache_read; $o.cache_read // 0), output: d($n.output; $o.output // 0), calls: d($n.calls; $o.calls // 0)}
        | select(.input + .cache_write + .cache_read + .output > 0) ] as $new
    | reduce $new[] as $e (.;
        (first(range(.entries | length) as $i
          | select(.entries[$i].source == $k and .entries[$i].model == $e.model and .entries[$i].step == $step) | $i) // null) as $i
        | if $i == null then .entries += [$e + {source: $k, agent: $a, kind: $kind, step: $step, first: $now, last: $now}]
          else .entries[$i] |= (.input += $e.input | .cache_write += $e.cache_write | .cache_read += $e.cache_read
                                | .output += $e.output | .calls += $e.calls | .last = $now) end)
    | .sources[$k] = {agent: $a, kind: $kind, file: $f, size: $size, models: $t.models,
                      last_context: $t.last_context, peak_context: $t.peak_context, updated: $now} + $times' "$USAGE" > "$tmp"
  then mv "$tmp" "$USAGE"; else rm -f "$tmp"; fi
}
usage_budget() { # the human-approved budget in the ledger, else DELIVERY_TOKEN_BUDGET; 0 = none
  local b; b=$(usage_json | jq -r '.budget.tokens // empty')
  [ -n "$b" ] || b="${DELIVERY_TOKEN_BUDGET:-0}"
  case "$b" in ''|*[!0-9]*) b=0 ;; esac
  printf '%s' "$b"
}
usage_total() { usage_json | jq '[(.entries // [])[] | .input + .cache_write + .cache_read + .output] | add // 0'; }
usage_status() { # prints the total; BUDGET_WARNING at 80%; BUDGET_REACHED and return 4 at 100%
  local total budget; total=$(usage_total); budget=$(usage_budget)
  if [ "$budget" -gt 0 ]; then echo "total tokens: ${total} / budget ${budget}"; else echo "total tokens: ${total}"; fi
  [ "$budget" -gt 0 ] || return 0
  if [ "$total" -ge "$budget" ]; then echo "BUDGET_REACHED: ${total} of ${budget} tokens used. Ask the human before starting or continuing any agent (decision-policy: major decisions)"; return 4; fi
  if [ "$total" -ge $(( budget * 8 / 10 )) ]; then echo "BUDGET_WARNING: $(( total * 100 / budget ))% of the token budget used"; fi
  return 0
}

# The project report (`report`), the run times and the ticket of each agent run live in their own file.
. "$(dirname "${BASH_SOURCE[0]}")/delivery-report.sh"

log_gate() {
  mkdir -p "$(dirname "$LOG")"
  [ -f "$LOG" ] || printf '# Gate log\n\n| When (UTC) | Gate | Status | Decision | Approver | Notes |\n|---|---|---|---|---|---|\n' > "$LOG"
  printf '| %s | %s | %s | %s | %s | %s |\n' "$(now)" "$1" "$2" "$3" "$4" "$(printf '%s' "$5" | tr '\n|' '  ')" >> "$LOG"
}

usage() {
  cat <<'EOF'
delivery-state.sh <command> [args]
  init [--mode adopt]                          create .claude/delivery/state.json (no-op if present);
                                               --mode adopt starts an adopt run for an existing codebase (lane adopt)
  summary                                      print lane, step, gates, tickets, CRs, failures
  set-step <lane> <step>                       lanes: adopt understand plan build verify release done
  milestone <ms-n>                             set the current milestone
  validated                                    record that every project.json command ran green
  round <loop-id> | round-reset <loop-id>      review-round counter (exit 3 + CAP_REACHED at the cap)
  note "<text>"                                record a note (e.g. a skipped step and why)
  wait "<question>" [--options "a|b"]          record a question only the human can answer (used instead of asking in autopilot);
                                               shown in summary, on the progress board and at session start
  wait list | wait clear [<n>]                 the open questions, numbered; clear one (or all) once the human has answered
  needs-human                                  what stops the run until the human acts, as one line:
                                               gate|question|stuck<TAB><text>, "done", or "none" (read by factory.sh)
  approve <gate> <decision> "<approver>" "<notes>" <path>...   human approval tied to file hashes
  approve-baseline "<approver>" "<notes>" <path>...   adopt runs only: one human approval of the as-built package;
                                               records baseline, g1 and g2 together and tags the commit delivery-baseline
  reject  <gate> <decision> "<approver>" "<notes>"             human rejection / revise decision
  verify  <gate>                               exit 0 only if approved and every package hash matches
  release "<name>" "<artifact>" "<environment>" record the release identity (required before approving g3)
  cr-open <gate> "<reason>" --approved-by "<human>" <path>...
                                               open a change request (invalidates the gate); prints the id.
                                               Needs the human's explicit yes first (a major decision)
  cr-close <CR-id>
  ticket add <id> <role> <milestone> "<title>" [dep1,dep2] [--type feature|chore|spike|bug] [--size S|M|L] [--paths <glob,glob>]
             [--status ready|backlog] [--of <original-id>|none] [--severity P1|P2|P3] [--found-in "<where>"]
             [--checklist "<item>|<item>|..."]
                                               a bug needs --of and --severity; it is linked both ways
  ticket status <id> <status> [--note "<text>"] [--force "<reason>"]
                                               validated transition, recorded in the ticket's history
                                               statuses: backlog ready in_progress in_review changes_requested
                                               approved done verified reopened blocked cancelled
  ticket show <id>                             fields, links (bug of / bugs) and the status history
  ticket polish <role> <ms-n> "<finding>"      add a P3 finding to the role's one polish ticket of that milestone (created when
                                               missing, as a backlog chore; set it to ready once the features are done)
  ticket attempt <id>                          increment attempts (exit 3 + CAP_REACHED at the cap)
  ticket set <id> <branch|tracker_ref|title|size|checklist|paths|depends_on> <value>
                                               checklist: "<item>|<item>" replaces the items (unchanged items keep their tick)
  ticket tick <id> <n>[,<n>...] [--undo]       tick checklist items (from the engineer's CHECKLIST line); shows n/total
  progress [--check|--print]                   rewrite the progress board at the top of docs/delivery/PLAN.md and the status
                                               block of every ticket file in docs/delivery/tickets/ (created when missing);
                                               done automatically after every change (DELIVERY_PROGRESS=off turns that off);
                                               --check exits 1 when the board or a ticket file is out of date; --print shows the board
  report [--html [file]|--json|--md [file]]    the whole project: what is finished, where the time went, agents, tokens, quality, what
                                               is left and what waits for you. No option: the short summary on screen; --html writes
                                               .claude/delivery/report.html (one file, opens offline); --md rewrites
                                               docs/delivery/REPORT.md (also done at every gate and milestone)
  branch milestone <ms-n>                      create develop from the default branch if missing; refuse while the previous
                                               milestone is not merged into develop; create ms-<n>/integration from develop
  branch ticket <id> [--base <branch>]         name, create and record the ticket branch: feature|chore|spike|bugfix/<id>-<slug>
                                               (hotfix/ when the base is the default branch); base defaults to ms-<n>/integration
                                               (a bug found in verify or release: --base release/<version>)
  branch release <vX.Y.Z>                      cut release/<vX.Y.Z> from develop once every milestone is merged into it
  branch cleanup <ms-n>                        after the milestone is merged into develop: remove its clean ticket worktrees and branches
  branch handover <id>                         before a fresh agent takes over a ticket: free its branch from the previous agent's
                                               clean worktree (refuses when that worktree has uncommitted work)
  ready <ms-n>                                list ready tickets whose dependencies are done (or verified)
  plan-check <ms-n>                            are the milestone's tickets independent? fails when a feature ticket depends on
                                               another feature ticket in the same milestone, or when two tickets that can run
                                               together touch the same files (ticket add --paths); prints how many can start together
  board                                        who is working on what right now (ticket, role, status, attempts, agent)
  stats [ms-n]                                 rework and cost per role: attempts, returns from review, reopened, bugs, tokens
  bugs [open|all] [ms-n]                       list bug tickets with severity, status and the original ticket
  fail <ticket> <role> <attempts> <report-path>
  msg add <from> <to> <question|request|handoff|finding|info|decision-needed> "<re>" "<body>" [blocking]
  msg answer <M-id> <from> "<body>" | msg close <M-id> | msg open [to]
  agent set <key> <agent-id> | agent get <key>    remember subagent ids so they can be continued (SendMessage)
  usage sync [--agent-type t] [transcript...]  record provider-reported usage from Claude Code transcripts (the record-usage.sh
                                               hook calls it; with no file or --all [--since ISO]: every session of this project,
                                               also filling in run times that were not recorded yet);
                                               exit 4 + BUDGET_REACHED when the budget is hit
  usage check                                  the total against the budget (exit 4 + BUDGET_REACHED at 100%)
  usage context <agent-id|key>                 the agent's current context: continue it, or start fresh above DELIVERY_FRESH_CONTEXT
  usage budget <tokens> --approved-by "<human>"   set the budget the human approved (overrides DELIVERY_TOKEN_BUDGET)
  usage summary                                input, cache writes, cache reads, output; by model, agent and lane
EOF
}

MSG_LOG="docs/delivery/MESSAGES.md"
MSG_TYPES="question request handoff finding info decision-needed"
log_msg() { # messages live in the run state; the file is only kept up for older runs that already have it
  [ -f "$MSG_LOG" ] || return 0
  printf '| %s | %s | %s | %s | %s | %s | %s |\n' "$(now)" "$1" "$2" "$3" "$4" "$5" "$(printf '%s' "$6" | tr '\n|' '  ')" >> "$MSG_LOG"
}

cmd="${1:-help}"; A1="${2:-}"; A2="${3:-}"; shift || true
# Autopilot (factory.sh sets DELIVERY_AUTOPILOT=1): nobody is at the keyboard, so nothing that records a human's
# decision may run. The runner stops at the gate or question and the human decides in a normal session.
if [ "${DELIVERY_AUTOPILOT:-0}" = "1" ]; then
  case "$cmd:$A1" in
    approve:*|approve-baseline:*|reject:*|cr-open:*|usage:budget|wait:clear)
      die "refused: '$cmd' records a human decision, and the autopilot is running with nobody at the keyboard. Record what you need with: delivery-state.sh wait \"<question>\" --options \"<a>|<b>\", then go on with work that doesn't depend on it or end the turn" ;;
  esac
fi
case "$cmd" in
  init)
    mode="new"
    if [ "${1:-}" = "--mode" ]; then mode="${2:-}"; in_list "$mode" new adopt || die "unknown mode: ${mode} (new | adopt)"; fi
    mkdir -p "$(dirname "$STATE")"
    if [ ! -f "$STATE" ]; then
      [ -f "$EXAMPLE" ] || die "missing $EXAMPLE"
      cp "$EXAMPLE" "$STATE"; upd '.started_at = $now'
      if [ "$mode" = "adopt" ]; then
        upd '.mode = "adopt" | .lane = "adopt" | .step = "detect" | .gates.baseline = {status: "pending", decision: null, approver: null, ts: null, notes: null, package: {}}'
      fi
      echo "created $STATE (${mode} run)"
    else
      cur=$(jq -r '.mode // "new"' "$STATE")
      [ "$mode" = "new" ] || [ "$cur" = "$mode" ] || die "a ${cur} run already exists here; an adopt run can only start in a repository without a delivery run"
      echo "state exists: $STATE"
    fi
    if [ -d .git ] || git rev-parse --git-dir >/dev/null 2>&1; then
      grep -qxF '.claude/delivery/' .gitignore 2>/dev/null || printf '\n# delivery run state (local cursor; audit trail is docs/delivery/GATE-LOG.md)\n.claude/delivery/\n' >> .gitignore
    fi
    ;;
  summary)
    need_state
    jq -r --arg max "$MAX" --slurpfile U <(usage_json) '
      (if (.mode // "new") == "adopt" then "Mode: adopt (existing codebase)   Baseline: " + (if .baseline then "\(.baseline.tag) @ \(.baseline.commit[0:7])" else "not approved yet" end) else empty end),
      "Lane: \(.lane)   Step: \(.step)   Milestone: \(.milestone // "-")",
      ((.waiting // []) | to_entries[] | "Waiting for you (\(.key + 1)): \(.value.question)" + (if (.value.options | length) > 0 then " [\(.value.options | join(" | "))]" else "" end)),
      "Gates: " + ([.gates | to_entries[] | "\(.key)=\(.value.status)" + (if .value.decision then "(\(.value.decision))" else "" end)] | join("  ")),
      "Tickets: " + (if (.tickets | length) == 0 then "none" else ([.tickets | to_entries | group_by(.value.status)[] | "\(.[0].value.status)=\(length)"] | join("  ")) end),
      (([.tickets[] | select((.type // "") == "bug" and ((.status | IN("done", "verified", "cancelled")) | not))]) as $b | if ($b | length) > 0 then "Open bugs: \($b | length) (" + ([$b | group_by(.severity)[] | "\(.[0].severity)=\(length)"] | join(" ")) + ")" else empty end),
      (([.tickets | to_entries[] | select(.value.status | IN("in_progress", "in_review", "changes_requested", "reopened", "blocked")) | "\(.key)[\(.value.role)]:\(.value.status)"]) as $a | if ($a | length) > 0 then "Active/blocked: " + ($a | join(", ")) else empty end),
      (([.change_requests[] | select(.status == "open") | "\(.id)(\(.gate))"]) as $c | if ($c | length) > 0 then "Open CRs: " + ($c | join(", ")) else empty end),
      (if (.failures | length) > 0 then "Last failure: \(.failures[-1].ticket) [\(.failures[-1].role)] -> \(.failures[-1].report)" else empty end),
      (([(.messages // [])[] | select(.status == "open")]) as $m | if ($m | length) > 0 then "Open messages: \([$m[] | select(.blocking)] | length) blocking, \([$m[] | select(.blocking | not)] | length) other" else empty end),
      (if (.rounds | length) > 0 then "Rounds: " + ([.rounds | to_entries[] | "\(.key)=\(.value)/\($max)"] | join("  ")) else empty end),
      (if ((.notes // []) | length) > 0 then "Last note: \(.notes[-1].text)" else empty end),
      (($U[0].entries // []) as $e | if ($e | length) > 0 then "Usage: \([$e[] | .input + .cache_write + .cache_read + .output] | add) tokens, provider-reported (\([$U[0].sources[]? | select(.kind == "session")] | length) main sessions, \([$U[0].sources[]? | select(.kind == "subagent")] | length) agent runs)" else empty end),
      "Validated: \(.validated_at // "no")   Updated: \(.updated_at // "-")"' "$STATE"
    usage_status | grep '^BUDGET_' || true
    ;;
  set-step)
    need_state; [ $# -eq 2 ] || die "usage: set-step <lane> <step>"
    in_list "$1" $LANES || die "unknown lane: $1"
    # moving on closes the open non-blocking info messages: they were read in the step they belonged to
    closed=$(jq '[(.messages // [])[] | select(.status == "open" and (.blocking | not) and .type == "info")] | length' "$STATE")
    upd '.lane = $l | .step = $s
         | .messages = ((.messages // []) | map(if .status == "open" and (.blocking | not) and .type == "info" then .status = "closed" else . end))' \
      --arg l "$1" --arg s "$2"
    [ "$closed" -eq 0 ] || echo "closed $closed non-blocking info message(s) from the previous step"
    ;;
  milestone)
    need_state; [ $# -eq 1 ] || die "usage: milestone <ms-n>"
    upd '.milestone = $m' --arg m "$1"
    ;;
  validated)
    need_state; upd '.validated_at = $now'
    ;;
  round)
    need_state; [ $# -eq 1 ] || die "usage: round <loop-id>"
    upd '.rounds[$k] = ((.rounds[$k] // 0) + 1)' --arg k "$1"
    n=$(jq -r --arg k "$1" '.rounds[$k]' "$STATE"); echo "$n"
    if [ "$n" -ge "$MAX" ]; then progress_auto; echo "CAP_REACHED"; exit 3; fi
    ;;
  round-reset)
    need_state; upd 'del(.rounds[$k])' --arg k "$1"
    ;;
  note)
    need_state; upd '.notes += [{ts: $now, text: $t}]' --arg t "${1:-}"
    ;;
  wait)
    need_state
    case "${1:-}" in
      "") die "usage: wait \"<question>\" [--options \"a|b\"] | wait list | wait clear [<n>]" ;;
      list) jq -r '(.waiting // []) | to_entries[] | "\(.key + 1)\t\(.value.question)\t\(.value.options | join(" | "))"' "$STATE" ;;
      clear)
        case "${2:-}" in
          "") upd '.waiting = []' ;;
          *[!0-9]*|0) die "usage: wait clear [<n>] (the number from: wait list)" ;;
          *) [ "$2" -le "$(jq '(.waiting // []) | length' "$STATE")" ] || die "no waiting question number $2"
             upd 'del(.waiting[$n | tonumber - 1])' --arg n "$2" ;;
        esac ;;
      *)
        q="$1"; shift; opts=""
        while [ $# -gt 0 ]; do
          case "$1" in --options) [ $# -ge 2 ] || die "--options needs a value"; opts="$2"; shift 2 ;; *) die "unknown option: $1" ;; esac
        done
        # the same question twice is one question
        upd 'if any((.waiting // [])[]; .question == $q) then . else
               .waiting = ((.waiting // []) + [{question: $q, ts: $now,
                 options: ($o | split("|") | map(gsub("^ +| +$"; "")) | map(select(length > 0)))}]) end' --arg q "$q" --arg o "$opts"
        echo "recorded: the human sees this question at the next stop" ;;
    esac
    ;;
  needs-human)
    # One line for factory.sh: does anything in the state stop the run until a human acts?
    need_state
    jq -r --argjson L "$PROGRESS_LANES" --argjson cap "$ATTEMPTS" '
      . as $s | (.tickets // {}) as $t
      | ([($L[$s.lane].steps // [])[] | select(.[0] == $s.step and length > 2)][0]) as $gate
      | (if $gate then (if $gate[2] == "mbr" then "mbr:\($s.milestone)" else $gate[2] end) else null end) as $key
      | ([(.waiting // [])[].question] + [(.messages // [])[] | select(.status == "open" and .blocking and .to == "human") | .body]) as $q
      | def capped: (.status | IN("changes_requested", "reopened")) and ((.attempts // 0) >= $cap);
        [$t | to_entries[] | select($s.lane != "build" or .value.milestone == $s.milestone)] as $mine
      | [$mine[] | select(.value | .status == "blocked" or capped)] as $stuck
      | [$mine[] | select(.value | (capped | not) and ((.status | IN("in_progress", "in_review", "approved", "changes_requested", "reopened"))
          or (.status == "ready" and all((.depends_on // [])[]; ($t[.].status // "") | IN("done", "verified")))))] as $moving
      | if $s.lane == "done" then "done"
        elif $key and ($s.gates[$key].status // "pending") != "approved" then "gate\t\($key)"
        elif ($q | length) > 0 then "question\t\($q[0] | gsub("[\t\n]"; " "))"
        elif ($s.lane | IN("build", "verify", "release")) and ($stuck | length) > 0 and ($moving | length) == 0
          then "stuck\t" + ([$stuck[] | "\(.key) (\(.value.title))"] | join(", "))
        else "none" end' "$STATE"
    ;;
  approve)
    need_state; [ $# -ge 5 ] || die "usage: approve <gate> <decision> <approver> <notes> <path>..."
    gate="$1" decision="$2" approver="$3" notes="$4"; shift 4
    [ -n "$approver" ] || die "approver is required"
    if [ "$gate" = "g3" ]; then
      [ "$(jq -r '.release.name // empty' "$STATE")" != "" ] || die "record the release first: delivery-state.sh release <name> <artifact> <environment>"
    fi
    pkg=$(hash_paths "$@")
    upd '.gates[$g] = {status: "approved", decision: $d, approver: $a, ts: $now, notes: $n, package: $pkg}' \
      --arg g "$gate" --arg d "$decision" --arg a "$approver" --arg n "$notes" --argjson pkg "$pkg"
    log_gate "$gate" approved "$decision" "$approver" "$notes"
    echo "approved $gate ($(printf '%s' "$pkg" | jq 'length') files hashed)"
    ;;
  approve-baseline)
    need_state; [ $# -ge 3 ] || die "usage: approve-baseline <approver> <notes> <path>..."
    [ "$(jq -r '.mode // "new"' "$STATE")" = "adopt" ] || die "approve-baseline is only for adopt runs (delivery-state.sh init --mode adopt)"
    [ "$(jq -r '.gates.baseline.status // "pending"' "$STATE")" != "approved" ] || die "the baseline is already approved; later changes go through change requests (cr-open)"
    approver="$1" notes="$2"; shift 2
    [ -n "$approver" ] || die "approver is required"
    [ -f .claude/project.json ] || die "the baseline is incomplete: missing .claude/project.json (role boundaries and commands)"
    for p in "$@"; do [ -e "$p" ] || die "not found: $p"; done
    pkg=$(hash_paths "$@")
    for req in docs/delivery/PRD.md docs/delivery/ARCHITECTURE.md docs/delivery/BASELINE.md; do
      printf '%s' "$pkg" | jq -e --arg p "$req" 'has($p)' >/dev/null || die "the baseline package must include $req"
    done
    commit=""
    if git rev-parse --git-dir >/dev/null 2>&1; then
      dirty=$(git status --porcelain -- "$@" 2>/dev/null)
      [ -z "$dirty" ] || die "commit the baseline package before approving it (uncommitted: $(printf '%s' "$dirty" | head -3 | tr '\n' ' '))"
      commit=$(git rev-parse HEAD 2>/dev/null) || die "the repository has no commit yet"
      if git rev-parse -q --verify refs/tags/delivery-baseline >/dev/null 2>&1; then
        [ "$(git rev-parse 'delivery-baseline^{commit}')" = "$commit" ] || die "the tag delivery-baseline already exists on another commit; remove it only if the human asked to redo the baseline"
      else
        git tag delivery-baseline || die "could not create the tag delivery-baseline"
      fi
    fi
    upd '(.gates.baseline, .gates.g1, .gates.g2) = {status: "approved", decision: "baseline", approver: $a, ts: $now, notes: $n, package: $pkg}
         | .gates.intake = {status: "approved", decision: "baseline", approver: $a, ts: $now, notes: "replaced by the adopt baseline", package: {}}
         | .baseline = {tag: "delivery-baseline", commit: $c, ts: $now}
         | .lane = "build" | .step = "increment-wait"' \
      --arg a "$approver" --arg n "$notes" --arg c "$commit" --argjson pkg "$pkg"
    for g in baseline g1 g2; do log_gate "$g" approved baseline "$approver" "$notes"; done
    echo "approved the baseline ($(printf '%s' "$pkg" | jq 'length') files hashed); g1 and g2 recorded; tag delivery-baseline @ $(printf '%s' "$commit" | cut -c1-7); coding is unlocked"
    ;;
  reject)
    need_state; [ $# -ge 3 ] || die "usage: reject <gate> <decision> <approver> [notes]"
    upd '.gates[$g] = {status: "rejected", decision: $d, approver: $a, ts: $now, notes: $n, package: {}}' \
      --arg g "$1" --arg d "$2" --arg a "$3" --arg n "${4:-}"
    log_gate "$1" rejected "$2" "$3" "${4:-}"
    echo "rejected $1 ($2)"
    ;;
  verify)
    need_state; [ $# -eq 1 ] || die "usage: verify <gate>"
    status=$(jq -r --arg g "$1" '.gates[$g].status // "pending"' "$STATE")
    if [ "$status" != "approved" ]; then echo "gate $1 is $status"; exit 1; fi
    bad=0
    while IFS="	" read -r path expected; do
      [ -z "$path" ] && continue
      if [ ! -f "$path" ]; then echo "missing: $path"; bad=1
      elif [ "$(file_sha "$path")" != "$expected" ]; then echo "changed: $path"; bad=1; fi
    done < <(jq -r --arg g "$1" '.gates[$g].package | to_entries[] | "\(.key)\t\(.value)"' "$STATE")
    if [ $bad -ne 0 ]; then echo "gate $1 approval no longer matches its package"; exit 1; fi
    echo "gate $1 OK"
    ;;
  release)
    need_state; [ $# -eq 3 ] || die "usage: release <name> <artifact> <environment>"
    upd '.release = ((.release // {}) + {name: $n, artifact: $a, environment: $e})' --arg n "$1" --arg a "$2" --arg e "$3"
    ;;
  cr-open)
    need_state; [ $# -ge 3 ] || die "usage: cr-open <gate> <reason> --approved-by <human> <path>..."
    gate="$1" reason="$2"; shift 2
    approver="" rest=""
    while [ $# -gt 0 ]; do
      case "$1" in
        --approved-by) approver="${2:-}"; shift 2 ;;
        *) rest="${rest}${1}
"; shift ;;
      esac
    done
    [ -n "$approver" ] || die "a change request reopens an approved decision, so it needs the human's explicit approval first (decision-policy: major decisions). Ask with AskUserQuestion, then: cr-open <gate> \"<reason>\" --approved-by \"<human>\" <path>..."
    [ -n "$rest" ] || die "usage: cr-open <gate> <reason> --approved-by <human> <path>..."
    paths=$(printf '%s' "$rest" | while IFS= read -r p; do [ -n "$p" ] && { rel "$p"; echo; }; done | jq -R . | jq -s 'map(select(length > 0))')
    id="CR-$(( $(jq '.change_requests | length' "$STATE") + 1 ))"
    upd '.change_requests += [{id: $id, gate: $g, paths: $p, reason: $r, approved_by: $a, status: "open", ts: $now}]
         | if .gates[$g].status == "approved" then .gates[$g].status = "invalidated" else . end' \
      --arg id "$id" --arg g "$gate" --arg r "$reason" --arg a "$approver" --argjson p "$paths"
    log_gate "$gate" "change-request $id" "-" "$approver" "$reason"
    echo "$id"
    ;;
  cr-close)
    need_state; [ $# -eq 1 ] || die "usage: cr-close <CR-id>"
    upd '(.change_requests[] | select(.id == $id) | .status) = "closed"' --arg id "$1"
    ;;
  usage)
    need_state; sub="${1:-}"; shift || true
    case "$sub" in
      sync)
        SINCE=$(jq -r '.started_at // ""' "$STATE"); atype=""; files=""; all=0
        while [ $# -gt 0 ]; do
          case "$1" in
            --agent-type) atype="${2:-}"; shift 2 ;;
            --since) SINCE="${2:-}"; shift 2 ;;
            --all) all=1; shift ;;
            *) files="${files}$1
"; shift ;;
          esac
        done
        if [ -z "$files" ] || [ "$all" -eq 1 ]; then
          # Catch-up: every main-session transcript Claude Code keeps for this project.
          tdir="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/projects/$(printf '%s' "$ROOT" | sed 's/[^A-Za-z0-9]/-/g')"
          [ -d "$tdir" ] || die "no transcripts found for this project in $tdir"
          [ -n "$SINCE" ] || die "this run has no start time recorded; pass --since <ISO time> so earlier sessions are not counted"
          for f in "$tdir"/*.jsonl; do [ -f "$f" ] && files="${files}${f}
"; done
        fi
        main=$(jq -r '.agent // "main-session"' .claude/settings.json 2>/dev/null || echo main-session)
        usage_lock
        [ -f "$USAGE" ] || printf '%s\n' "$U_ZERO" > "$USAGE"
        while IFS= read -r f; do
          { [ -n "$f" ] && [ -f "$f" ]; } || continue
          b=$(basename "$f" .jsonl)
          case "$b" in
            agent-*)
              a=$(jq -r '.agentType // empty' "${f%.jsonl}.meta.json" 2>/dev/null || true)
              usage_sync_one "$f" "$(basename "$(dirname "$(dirname "$f")")")/$b" "${a:-${atype:-subagent}}" subagent ;;
            *)
              usage_sync_one "$f" "$b" "$main" session
              for s in "${f%.jsonl}"/subagents/agent-*.jsonl; do
                [ -f "$s" ] || continue
                a=$(jq -r '.agentType // empty' "${s%.jsonl}.meta.json" 2>/dev/null || true)
                usage_sync_one "$s" "$b/$(basename "$s" .jsonl)" "${a:-subagent}" subagent
              done ;;
          esac
        done <<EOF
$files
EOF
        usage_unlock
        rc=0; usage_status || rc=$?; exit "$rc"
        ;;
      check) rc=0; usage_status || rc=$?; exit "$rc" ;;
      budget)
        [ $# -eq 3 ] && [ "$2" = "--approved-by" ] && [ -n "$3" ] || die "usage: usage budget <tokens> --approved-by \"<human>\" (0 = no budget)"
        case "$1" in ''|*[!0-9]*) die "tokens must be a whole number" ;; esac
        usage_lock
        [ -f "$USAGE" ] || printf '%s\n' "$U_ZERO" > "$USAGE"
        tmp=$(mktemp "${USAGE}.XXXXXX")
        jq --argjson t "$1" --arg by "$3" --arg now "$(now)" '.budget = {tokens: $t, approved_by: $by, ts: $now}' "$USAGE" > "$tmp" && mv "$tmp" "$USAGE"
        usage_unlock
        upd '.notes = ((.notes // []) + [{ts: $now, text: ("token budget set to " + $t + " by " + $by)}])' --arg t "$1" --arg by "$3"
        rc=0; usage_status || rc=$?; exit "$rc"
        ;;
      summary)
        usage_json | jq -r --argjson b "$(usage_budget)" '
          def tot: .input + .cache_write + .cache_read + .output;
          def sum(f): map(f) | add // 0;
          (.entries // []) as $e | ($e | sum(tot)) as $t
          | "Tokens: \($t)   (input \($e | sum(.input)) · cache writes \($e | sum(.cache_write)) · cache reads \($e | sum(.cache_read)) · output \($e | sum(.output)); \($e | sum(.calls)) API calls)"
              + (if $b > 0 then "   Budget: \($b) (\($t * 100 / $b | floor)% used)" else "" end),
            "Recorded from: \([.sources[]? | select(.kind == "session")] | length) main-session transcripts, \([.sources[]? | select(.kind == "subagent")] | length) agent runs",
            "By model: " + ([$e | group_by(.model)[] | "\(.[0].model)=\(sum(tot))"] | join("  ")),
            "By agent (top 8): " + ([$e | group_by(.agent)[] | {a: .[0].agent, t: sum(tot), n: ([.[].source] | unique | length)}] | sort_by(-.t) | .[0:8] | map("\(.a)=\(.t)/\(.n) runs") | join("  ")),
            "By lane: " + ([$e | group_by(.step | split("/")[0])[] | "\(.[0].step | split("/")[0])=\(sum(tot))"] | join("  ")),
            ([.sources // {} | to_entries[] | select(.value.kind == "subagent" and (.value.peak_context // 0) > 0)] | sort_by(-.value.peak_context) | .[0:5]
              | if length > 0 then "Largest agent contexts: " + (map("\(.value.agent) \(.key | split("/agent-")[-1]) peak \(.value.peak_context) now \(.value.last_context) (\([.value.models[]?.calls] | add // 0) calls)") | join("  ")) else empty end)'
        usage_status | grep '^BUDGET_' || true
        ;;
      context)
        # usage context <agent-id | agent key>: continue the agent, or start it fresh with the handover (cost.md §3 rule 5)
        [ $# -eq 1 ] || die "usage: usage context <agent-id | key from 'agent set', e.g. ticket:T-004>"
        id="$1"
        case "$id" in *:*) id=$(jq -r --arg k "$1" '(.agents // {})[$k] // empty' "$STATE"); [ -n "$id" ] || die "no agent id saved for $1 (agent set)";; esac
        limit="${DELIVERY_FRESH_CONTEXT:-100000}"; case "$limit" in ''|*[!0-9]*) limit=100000 ;; esac
        line=$(usage_json | jq -r --arg id "$id" '[.sources | to_entries[] | select((.key | endswith("/agent-" + $id)) or .key == $id)] | last
          | if . == null then empty else "\(.value.last_context // 0)\t\(.value.peak_context // 0)\t\(.value.agent)\t\([.value.models[]?.calls] | add // 0)" end')
        [ -n "$line" ] || die "no usage recorded for agent $id yet (record-usage.sh records it when the agent stops)"
        IFS='	' read -r last peak agent calls <<EOF
$line
EOF
        if [ "$last" -gt "$limit" ]; then advice="fresh"; else advice="continue"; fi
        echo "agent ${id} (${agent}): context ${last} tokens now, peak ${peak}, ${calls} API calls; limit ${limit} -> ${advice}"
        ;;
      add) die "usage add was removed: usage is now recorded automatically from Claude Code's transcripts (the record-usage.sh hook runs 'usage sync'). See cost.md §4." ;;
      *) die "usage: usage sync|check|budget|summary" ;;
    esac
    ;;
  ticket)
    need_state; sub="${1:-}"; shift || true
    case "$sub" in
      add)
        [ $# -ge 4 ] || die "usage: ticket add <id> <role> <milestone> <title> [deps] [--type t] [--size S|M|L] [--status ready|backlog] [--of <id>|none] [--severity P1|P2|P3] [--found-in <where>] [--paths <glob,glob>] [--checklist \"item|item\"]"
        id="$1" role="$2" ms="$3" title="$4"; shift 4
        deps="" type="feature" size="" of="" sev="" found="" st="ready" paths="" checklist=""
        if [ $# -gt 0 ] && [ "${1#--}" = "$1" ]; then deps="$1"; shift; fi
        while [ $# -gt 0 ]; do
          [ $# -ge 2 ] || die "option $1 needs a value"
          case "$1" in
            --type) type="$2" ;;
            --size) size="$2" ;;
            --of) of="$2" ;;
            --severity) sev="$2" ;;
            --found-in) found="$2" ;;
            --status) st="$2" ;;
            --paths) paths="$2" ;;
            --checklist) checklist="$2" ;;
            *) die "unknown option: $1" ;;
          esac
          shift 2
        done
        [ "$(jq -r --arg i "$id" '.tickets[$i] // empty' "$STATE")" = "" ] || die "ticket $id exists"
        in_list "$type" $TICKET_TYPES || die "type must be one of: $TICKET_TYPES"
        in_list "$st" "ready backlog" || die "a new ticket starts as ready or backlog"
        [ -z "$size" ] || in_list "$size" "S M L" || die "size must be S, M or L (split anything larger)"
        if [ "$type" = "bug" ]; then
          [ -n "$of" ] || die "a bug needs --of <original ticket id> (or --of none, with the reason in --found-in)"
          in_list "$sev" $SEVERITIES || die "a bug needs --severity P1|P2 (a P3 goes to the polish ticket: ticket polish)"
          [ "$sev" != "P3" ] || die "a P3 finding never becomes a ticket of its own (triage.md). Add it to the role's polish ticket: ticket polish $role $ms \"$title\""
          if [ "$of" != "none" ]; then
            [ "$(jq -r --arg o "$of" '.tickets[$o] // empty' "$STATE")" != "" ] || die "original ticket $of not found"
          fi
        else
          [ -z "$of" ] || die "--of is only for bugs (--type bug)"
        fi
        upd '.tickets[$i] = {title: $t, type: $ty, role: $r, milestone: $m, status: $st,
              size: (if $sz == "" then null else $sz end), attempts: 0,
              depends_on: ($d | split(",") | map(select(length > 0))), paths: ($p | split(",") | map(select(length > 0))), branch: null, tracker_ref: null,
              checklist: ($cl | split("|") | map(gsub("^ +| +$"; "")) | map(select(length > 0)) | map({item: ., done: false})),
              bug_of: (if $of == "" or $of == "none" then null else $of end),
              severity: (if $sev == "" then null else $sev end),
              found_in: (if $f == "" then null else $f end), bugs: [],
              history: [{from: null, to: $st, ts: $now, note: "created"}]}
            | if $of != "" and $of != "none" then .tickets[$of].bugs = ((.tickets[$of].bugs // []) + [$i]) else . end' \
          --arg i "$id" --arg r "$role" --arg m "$ms" --arg t "$title" --arg d "$deps" --arg ty "$type" \
          --arg sz "$size" --arg of "$of" --arg sev "$sev" --arg f "$found" --arg st "$st" --arg p "$paths" --arg cl "$checklist"
        ;;
      polish)
        # one chore per role and milestone collects the P3 findings, so none of them costs a build and review cycle
        [ $# -eq 3 ] && [ -n "$3" ] || die "usage: ticket polish <role> <ms-n> \"<finding>\""
        item=$(printf '%s' "$3" | tr '|\n' '/ ')
        id=$(jq -r --arg r "$1" --arg m "$2" '[.tickets | to_entries[] | select(.value.polish and .value.role == $r and .value.milestone == $m)][0].key // empty' "$STATE")
        if [ -n "$id" ]; then
          st=$(jq -r --arg i "$id" '.tickets[$i].status' "$STATE")
          in_list "$st" "backlog ready" || die "$id, the $1 polish ticket of $2, is already $st: add this finding to the next milestone's polish ticket"
        else
          id=$(jq -r '[.tickets | keys[] | capture("^T-(?<n>[0-9]+)$").n | tonumber] | (max // 0) + 1 | tostring | "T-" + ("000"[length:] + .)' "$STATE")
          upd '.tickets[$i] = {title: "Polish: small review findings", type: "chore", polish: true, role: $r, milestone: $m, status: "backlog", size: "S",
                attempts: 0, depends_on: [], paths: [], branch: null, tracker_ref: null, checklist: [], bug_of: null, severity: null, found_in: null, bugs: [],
                history: [{from: null, to: "backlog", ts: $now, note: "created for P3 findings"}]}' --arg i "$id" --arg r "$1" --arg m "$2"
        fi
        upd 'if any(.tickets[$i].checklist[]; .item == $it) then . else .tickets[$i].checklist += [{item: $it, done: false}] end' --arg i "$id" --arg it "$item"
        progress_auto "$id"
        jq -r --arg i "$id" '"\($i) (\(.tickets[$i].role) polish, \(.tickets[$i].milestone)): \(.tickets[$i].checklist | length) finding(s)"' "$STATE"
        ;;
      status)
        [ $# -ge 2 ] || die "usage: ticket status <id> <status> [--note \"<text>\"] [--force \"<reason>\"]"
        id="$1" to="$2"; shift 2; note="" force=""
        while [ $# -gt 0 ]; do
          [ $# -ge 2 ] || die "option $1 needs a value"
          case "$1" in
            --note) note="$2" ;;
            --force) force="$2" ;;
            *) die "unknown option: $1" ;;
          esac
          shift 2
        done
        in_list "$to" $TICKET_STATUSES || die "unknown status: $to (one of: $TICKET_STATUSES)"
        from=$(jq -r --arg i "$id" '.tickets[$i].status // empty' "$STATE")
        [ -n "$from" ] || die "no ticket $id"
        [ "$from" != "$to" ] || die "$id is already $to"
        if [ -z "$force" ] && ! in_list "$to" $(allowed_next "$from"); then
          die "$id: $from -> $to is not allowed. From $from: $(allowed_next "$from"). Use --force \"<reason>\" only to correct a wrong status."
        fi
        upd '.tickets[$i].status = $to
             | .tickets[$i].history = ((.tickets[$i].history // []) + [{from: $fr, to: $to, ts: $now}
                 + (if $n != "" then {note: $n} else {} end) + (if $fo != "" then {forced: $fo} else {} end)])' \
          --arg i "$id" --arg fr "$from" --arg to "$to" --arg n "$note" --arg fo "$force"
        ;;
      show)
        [ $# -eq 1 ] || die "usage: ticket show <id>"
        [ "$(jq -r --arg i "$1" '.tickets[$i] // empty' "$STATE")" != "" ] || die "no ticket $1"
        jq -r --arg i "$1" '.tickets[$i] as $t
          | "\($i) · \($t.title)",
            "type: \($t.type // "feature")  role: \($t.role)  milestone: \($t.milestone)  size: \($t.size // "-")  status: \($t.status)  attempts: \($t.attempts // 0)",
            "depends_on: \((($t.depends_on // []) | join(", ")) as $d | if $d == "" then "-" else $d end)",
            (if $t.branch then "branch: \($t.branch)  base: \($t.base // "-")" else empty end),
            (if ($t.type // "") == "bug" then "bug of: \($t.bug_of // "none")  severity: \($t.severity)  found in: \($t.found_in // "-")" else empty end),
            (if (($t.bugs // []) | length) > 0 then "bugs: " + ($t.bugs | join(", ")) else empty end),
            (if (($t.checklist // []) | length) > 0 then "checklist: \([$t.checklist[] | select(.done)] | length)/\($t.checklist | length)", ($t.checklist | to_entries[] | "  \(.key + 1). [\(if .value.done then "x" else " " end)] \(.value.item)") else empty end),
            "history:",
            (($t.history // [])[] | "  \(.ts)  \(.from // "new") -> \(.to)" + (if .note then "  (\(.note))" else "" end) + (if .forced then "  [forced: \(.forced)]" else "" end))' "$STATE"
        ;;
      attempt)
        [ $# -eq 1 ] || die "usage: ticket attempt <id>"
        upd '.tickets[$i].attempts = ((.tickets[$i].attempts // 0) + 1)' --arg i "$1"
        n=$(jq -r --arg i "$1" '.tickets[$i].attempts' "$STATE"); echo "$n"
        if [ "$n" -ge "$ATTEMPTS" ]; then progress_auto; echo "CAP_REACHED"; exit 3; fi
        ;;
      set)
        [ $# -eq 3 ] || die "usage: ticket set <id> <field> <value>"
        in_list "$2" "branch tracker_ref title size checklist paths depends_on" || die "field must be branch, tracker_ref, title, size, checklist, paths or depends_on"
        [ "$(jq -r --arg i "$1" '.tickets[$i] // empty' "$STATE")" != "" ] || die "no ticket $1"
        [ "$2" != "size" ] || in_list "$3" "S M L" || die "size must be S, M or L"
        if [ "$2" = "checklist" ]; then
          # re-planning replaces the items; an item whose text is unchanged keeps its tick
          upd '(.tickets[$i].checklist // []) as $old
               | .tickets[$i].checklist = ($v | split("|") | map(gsub("^ +| +$"; "")) | map(select(length > 0))
                   | map(. as $it | {item: $it, done: (any($old[]; .item == $it and .done))}))' --arg i "$1" --arg v "$3"
        elif [ "$2" = "paths" ] || [ "$2" = "depends_on" ]; then   # comma-separated, as in ticket add
          st=$(jq -r --arg i "$1" '.tickets[$i].status' "$STATE")   # agents already work from the old values once it started
          in_list "$st" "backlog ready blocked" || die "$2 can change only before the work starts (backlog, ready or blocked); $1 is $st"
          if [ "$2" = "depends_on" ]; then
            for d in $(printf '%s' "$3" | tr ',' ' '); do
              [ "$d" != "$1" ] || die "$1 can't depend on itself"
              [ "$(jq -r --arg i "$d" '.tickets[$i] // empty' "$STATE")" != "" ] || die "no ticket $d"
            done
          fi
          upd '.tickets[$i][$f] = ($v | split(",") | map(gsub("^ +| +$"; "")) | map(select(length > 0)))' --arg i "$1" --arg f "$2" --arg v "$3"
        else
          upd '.tickets[$i][$f] = $v' --arg i "$1" --arg f "$2" --arg v "$3"
        fi
        ;;
      tick)
        [ $# -ge 2 ] || die "usage: ticket tick <id> <n>[,<n>...] [--undo]"
        id="$1" items="$2" val=true; [ "${3:-}" = "--undo" ] && val=false
        n=$(jq -r --arg i "$id" '(.tickets[$i].checklist // null) | if . == null then -1 else length end' "$STATE")
        [ "$n" != "-1" ] || die "no ticket $id"
        [ "$n" -gt 0 ] || die "$id has no checklist (ticket add --checklist, or ticket set $id checklist \"a|b\")"
        for k in $(printf '%s' "$items" | tr ',' ' '); do
          case "$k" in ''|*[!0-9]*) die "checklist items are numbers from 1 to $n (got: $k)" ;; esac
          { [ "$k" -ge 1 ] && [ "$k" -le "$n" ]; } || die "checklist items are numbers from 1 to $n (got: $k)"
        done
        upd 'reduce ($ks | split(",") | map(select(length > 0) | tonumber - 1))[] as $k (.; .tickets[$i].checklist[$k].done = $v)' \
          --arg i "$id" --arg ks "$items" --argjson v "$val"
        jq -r --arg i "$id" '.tickets[$i].checklist as $c | "\($i) checklist: \([$c[] | select(.done)] | length)/\($c | length)"' "$STATE"
        ;;
      *) die "usage: ticket add|status|show|attempt|set|tick|polish ..." ;;
    esac
    ;;
  branch)
    # Git Flow (.claude/rules/git.md): main = released code, develop = integrated milestones,
    # ms-<n>/integration = the milestone join, <type>/<id>-<slug> = one ticket, release/<vX.Y.Z> = the candidate.
    need_state; sub="${1:-}"; shift || true
    git rev-parse --git-dir >/dev/null 2>&1 || die "not a git repository"
    ref_ok() { git rev-parse -q --verify "refs/heads/$1" >/dev/null 2>&1 || git rev-parse -q --verify "refs/remotes/origin/$1" >/dev/null 2>&1; }
    ref_of() { # the newest known copy: origin/<b> after a fetch when the remote has it, else the local branch
      if git rev-parse -q --verify "refs/remotes/origin/$1" >/dev/null 2>&1; then echo "origin/$1"; else echo "$1"; fi; }
    new_branch() { # new_branch <name> <base>: create the local branch unless it exists
      git rev-parse -q --verify "refs/heads/$1" >/dev/null 2>&1 && return 0
      git branch -q "$1" "$(ref_of "$2")" || die "could not create $1 from $2"; }
    merged() { git merge-base --is-ancestor "$(ref_of "$1")" "$(ref_of develop)"; }
    if git remote | grep -qx origin; then git fetch -q origin 2>/dev/null || echo "warning: git fetch origin failed; using local branches" >&2; fi
    DEF=$(jq -r '.ci.default_branch // empty' .claude/project.json 2>/dev/null || true)
    if [ -z "$DEF" ]; then
      for b in main master; do ref_ok "$b" && { DEF="$b"; break; }; done
      [ -n "$DEF" ] || DEF=$(git rev-parse --abbrev-ref HEAD)
    fi
    case "$sub" in
      milestone)
        [ $# -eq 1 ] || die "usage: branch milestone <ms-n>"
        n="${1#ms-}"; case "$n" in ''|*[!0-9]*) die "a milestone looks like ms-<n>" ;; esac
        if ! ref_ok develop; then
          ref_ok "$DEF" || die "default branch $DEF not found (project.json ci.default_branch)"
          new_branch develop "$DEF"; echo "created develop from $DEF (publish it once: git push -u origin develop)"
        fi
        if [ "$n" -gt 1 ]; then
          prev="ms-$((n - 1))"
          if ref_ok "$prev/integration"; then
            merged "$prev/integration" || die "$prev/integration is not merged into develop yet. Merge its PR/MR (after gate mbr:$prev) and retry"
          else
            [ "$(jq -r --arg g "mbr:$prev" '.gates[$g].status // "pending"' "$STATE")" = "approved" ] \
              || die "gate mbr:$prev is not approved and $prev/integration does not exist: finish $prev first"
          fi
        fi
        new_branch "ms-$n/integration" develop
        echo "ms-$n/integration (from develop @ $(git rev-parse --short "$(ref_of develop)"))"
        ;;
      ticket)
        [ $# -ge 1 ] || die "usage: branch ticket <id> [--base <branch>]"
        id="$1"; shift; base=""
        if [ "${1:-}" = "--base" ]; then base="${2:-}"; [ -n "$base" ] || die "--base needs a branch"; fi
        t=$(jq -c --arg i "$id" '.tickets[$i] // empty' "$STATE"); [ -n "$t" ] || die "no ticket $id"
        cur=$(printf '%s' "$t" | jq -r '.branch // empty')
        if [ -n "$cur" ]; then # idempotent: correction rounds reuse the branch
          printf '%s\t%s\n' "$cur" "$(printf '%s' "$t" | jq -r '.base // "-"')"; exit 0
        fi
        ms=$(printf '%s' "$t" | jq -r '.milestone'); [ -n "$base" ] || base="$ms/integration"
        ref_ok "$base" || die "base branch $base not found (start the milestone first: branch milestone $ms)"
        case "$(printf '%s' "$t" | jq -r '.type // "feature"')" in
          chore) prefix="chore" ;; spike) prefix="spike" ;; bug) prefix="bugfix" ;; *) prefix="feature" ;;
        esac
        [ "$base" != "$DEF" ] || prefix="hotfix"
        slug=$(printf '%s' "$t" | jq -r '.title' | tr '[:upper:]' '[:lower:]' | sed -E 's/[^a-z0-9]+/-/g; s/^-+//' | cut -c1-40 | sed -E 's/-+$//')
        name="$prefix/$(printf '%s' "$id" | tr '[:upper:]' '[:lower:]')${slug:+-$slug}"
        new_branch "$name" "$base"
        upd '.tickets[$i].branch = $b | .tickets[$i].base = $s' --arg i "$id" --arg b "$name" --arg s "$base"
        printf '%s\t%s\n' "$name" "$base"
        ;;
      release)
        [ $# -eq 1 ] || die "usage: branch release <vX.Y.Z>"
        printf '%s' "$1" | grep -Eq '^v[0-9]+\.[0-9]+\.[0-9]+$' || die "a release version looks like v1.2.0 (semver with a leading v)"
        ref_ok develop || die "develop not found: start the first milestone with branch milestone ms-1"
        for ms in $(jq -r '[.tickets[].milestone] | unique[]' "$STATE"); do
          if ref_ok "$ms/integration"; then merged "$ms/integration" || die "$ms/integration is not merged into develop yet"; fi
        done
        new_branch "release/$1" develop
        upd '.release = ((.release // {}) + {branch: $b})' --arg b "release/$1"
        echo "release/$1 (from develop @ $(git rev-parse --short "$(ref_of develop)"))"
        ;;
      cleanup)
        [ $# -eq 1 ] || die "usage: branch cleanup <ms-n>"
        ref_ok "$1/integration" && { merged "$1/integration" || die "$1/integration is not merged into develop yet: nothing removed"; }
        for b in $(jq -r --arg m "$1" '.tickets[] | select(.milestone == $m and (.status | IN("done", "verified", "cancelled")) and .branch) | .branch' "$STATE"); do
          wt=$(git worktree list --porcelain | awk -v b="refs/heads/$b" '/^worktree /{p=substr($0, 10)} $0 == "branch " b {print p}')
          if [ -n "$wt" ]; then git worktree remove "$wt" 2>/dev/null || { echo "kept $b: its worktree $wt has uncommitted changes"; continue; }; fi
          git rev-parse -q --verify "refs/heads/$b" >/dev/null 2>&1 && git branch -q -D "$b" && echo "removed $b"
        done
        git worktree prune
        ;;
      handover)
        # branch handover <id>: free the ticket branch from the previous agent's worktree so a fresh agent can switch to
        # it (git refuses a branch checked out in two worktrees). Only a clean worktree is released; with uncommitted
        # work it refuses (exit 1) and the orchestrator continues the previous agent instead, so no work is lost.
        [ $# -eq 1 ] || die "usage: branch handover <ticket-id>"
        b=$(jq -r --arg id "$1" '.tickets[$id].branch // empty' "$STATE"); [ -n "$b" ] || die "no branch recorded for $1"
        wt=$(git worktree list --porcelain | awk -v b="refs/heads/$b" '/^worktree /{p=substr($0, 10)} $0 == "branch " b {print p}')
        if [ -z "$wt" ]; then echo "$b is free"; exit 0; fi
        [ "$(cd "$wt" && pwd -P)" != "$ROOT" ] || die "$b is checked out in the main working tree; switch it away there first"
        [ -z "$(git -C "$wt" status --porcelain 2>/dev/null)" ] || die "the worktree $wt has uncommitted work on $b: continue the previous agent instead of starting fresh"
        git -C "$wt" switch -q --detach && echo "$b is free (released from $wt)"
        ;;
      *) die "usage: branch milestone|ticket|release|cleanup|handover ..." ;;
    esac
    ;;
  ready)
    need_state; [ $# -eq 1 ] || die "usage: ready <ms-n>"
    jq -r --arg m "$1" '.tickets as $t | $t | to_entries[]
      | select(.value.milestone == $m and .value.status == "ready")
      | select(all(.value.depends_on[]?; (($t[.].status // "") | IN("done", "verified"))))
      | "\(.key)\t\(.value.role)\t\(.value.title)"' "$STATE"
    ;;
  plan-check)
    need_state; [ $# -eq 1 ] || die "usage: plan-check <ms-n>"
    res=$(jq -r --arg m "$1" '
      def root: split("*")[0] | sub("/$"; "");
      def overlap($a; $b): ($a | root) as $x | ($b | root) as $y
        | ($x == $y) or ($x == "") or ($y == "") or ($x | startswith($y + "/")) or ($y | startswith($x + "/"));
      .tickets as $t
      | [$t | to_entries[] | select(.value.milestone == $m and .value.status != "cancelled")] as $ms
      | ($ms | map(select((.value.type // "feature") != "chore"))) as $feat
      | ( $feat[] | . as $a | ($a.value.depends_on // [])[] as $d
          | select(($t[$d].milestone // "") == $m and (($t[$d].type // "feature") != "chore"))
          | "FAIL\t\($a.key) depends on \($d) in the same milestone: feature tickets must be independent (depend only on foundation tickets or an earlier milestone)" ),
        ( range(0; $ms | length) as $i | range($i + 1; $ms | length) as $j | $ms[$i] as $a | $ms[$j] as $b
          | select((($a.value.depends_on // []) | index($b.key)) == null and (($b.value.depends_on // []) | index($a.key)) == null)
          | [ ($a.value.paths // [])[] as $pa | ($b.value.paths // [])[] as $pb | select(overlap($pa; $pb)) | "\($pa) and \($pb)" ] as $o
          | select(($o | length) > 0)
          | "FAIL\t\($a.key) and \($b.key) can run at the same time but touch the same files (\($o[0])): split the files, or put the shared file in a foundation ticket" ),
        ( $ms[] | select(((.value.paths // []) | length) == 0 and (.value.polish | not)) | "WARN\t\(.key) has no paths, so overlaps cannot be checked (ticket add --paths)" ),
        ( [$t[] | (.depends_on // [])[]] as $needed   # foundation: a chore that another ticket waits for, or named so
          | ([$ms[] | select((.value.type // "feature") == "feature")] | length) as $nf
          | ([$ms[] | select((.value.type // "") == "chore" and (.key | IN($needed[]) | not) and (.value.title | test("foundation"; "i") | not))] | length) as $nc
          | ([$ms[] | select((.value.type // "") == "bug")] | length) as $nb
          | select($nc + $nb > $nf)
          | "WARN\t\($m) has more follow-up work than features (\($nc) chores and \($nb) bugs, \($nf) features; foundation tickets not counted): bundle small chores of one role (up to 5 in one ticket) and move P3 findings to the polish ticket" ),
        ( ($feat | map(select(all((.value.depends_on // [])[]; ($t[.].milestone != $m) or (($t[.].type // "feature") == "chore")))) | length) as $par
          | "plan: \($ms | length) tickets in \($m), \($feat | length) feature tickets, \($par) can start together once the foundation is done" )' "$STATE")
    printf '%s\n' "$res"
    # the plan sizes work by content, never by time (plan-delivery): flag time estimates in the plan sections
    if [ -f "$PLAN" ]; then
      awk -v b="$PROGRESS_BEGIN" -v e="$PROGRESS_END" '
        index($0, b) == 1 {skip = 1} index($0, e) == 1 {skip = 0; next} skip {next}
        /^# / {on = ($0 ~ /^# (Delivery plan|Tickets|Milestones)/)}
        /^## (Milestones|Tickets|ms-[0-9])/ {on = 1}
        on && tolower($0) ~ /([0-9] ?(ticket-|person-)?(days?|hours?|weeks?)([^a-z]|$))|ticket-days|person-(days|weeks)/ {
          printf "WARN\t%s line %d has a time estimate (size by content, never by time): %s\n", FILENAME, NR, substr($0, 1, 90) }' "$PLAN" | head -5
    fi
    for tf in "$TICKETS"/*.md; do
      [ -f "$tf" ] || continue
      awk -v b="$TSTAT_BEGIN" -v e="$TSTAT_END" '
        index($0, b) == 1 {skip = 1} index($0, e) == 1 {skip = 0; next} skip {next}
        tolower($0) ~ /([0-9] ?(ticket-|person-)?(days?|hours?|weeks?)([^a-z]|$))|ticket-days|person-(days|weeks)/ {
          printf "WARN\t%s line %d has a time estimate (size by content, never by time): %s\n", FILENAME, FNR, substr($0, 1, 90) }' "$tf"
    done | head -5
    printf '%s\n' "$res" | grep -q '^FAIL' && exit 1
    exit 0
    ;;
  board)
    need_state
    jq -r '(.agents // {}) as $ag
      | [.tickets | to_entries[] | select(.value.status | IN("in_progress", "in_review", "changes_requested", "reopened", "blocked", "approved"))] as $a
      | if ($a | length) == 0 then "board: nothing in progress"
        else ("TICKET\tROLE\tSTATUS\tATTEMPTS\tSINCE (UTC)\tAGENT\tTITLE",
              ($a[] | "\(.key)\t\(.value.role)\t\(.value.status)\t\(.value.attempts // 0)\t\((.value.history // [])[-1].ts // "-")\t\($ag["ticket:" + .key] // "-")\t\(.value.title)")) end' "$STATE"
    ;;
  stats)
    need_state
    jq -r --arg m "${1:-}" --slurpfile U <(usage_json) '
      def returns: [(.value.history // [])[] | select(.to == "changes_requested" or .to == "reopened")] | length;
      [.tickets | to_entries[] | select($m == "" or .value.milestone == $m)] as $ts
      | "Tickets: \($ts | length)   done: \([$ts[] | select(.value.status | IN("done", "verified"))] | length)   bugs: \([$ts[] | select((.value.type // "") == "bug")] | length)",
        ( $ts | group_by(.value.role)[] | . as $g
          | "\($g[0].value.role): \($g | length) tickets, \([$g[].value.attempts // 0] | add) attempts, \([$g[] | returns] | add) sent back by review or reopened, \([$g[] | select(((.value.bugs // []) | length) > 0)] | length) with bugs found later" ),
        ( [$ts[] | {k: .key, n: returns, a: (.value.attempts // 0)} | select((.n + .a) > 1)] | sort_by(-(.n + .a)) | .[0:5]
          | if length > 0 then "Most rework: " + (map("\(.k) (\(.a) attempts, \(.n) returns)") | join(", ")) else "Most rework: none" end ),
        ( (($U[0].entries // []) | map(. + {t: (.input + .cache_write + .cache_read + .output)})) as $u | if ($u | length) > 0
          then "Tokens by agent (whole run): " + ([$u | group_by(.agent)[] | {a: .[0].agent, t: ([.[].t] | add), n: ([.[].source] | unique | length)}] | sort_by(-.t) | .[0:8] | map("\(.a) \(.t) in \(.n) runs") | join(" · "))
          else empty end )' "$STATE"
    ;;
  bugs)
    need_state; scope="${1:-open}"; ms="${2:-}"
    in_list "$scope" "open all" || die "usage: bugs [open|all] [ms-n]"
    jq -r --arg sc "$scope" --arg m "$ms" '.tickets | to_entries[] | select(.value.type == "bug")
      | select($m == "" or .value.milestone == $m)
      | select($sc == "all" or ((.value.status | IN("done", "verified", "cancelled")) | not))
      | "\(.key)\t\(.value.severity)\t\(.value.status)\tof:\(.value.bug_of // "none")\t\(.value.title)"' "$STATE"
    ;;
  fail)
    need_state; [ $# -eq 4 ] || die "usage: fail <ticket> <role> <attempts> <report>"
    upd '.failures += [{ticket: $t, role: $r, attempts: ($a | tonumber), report: $p, ts: $now}]
         | if .tickets[$t] then
             .tickets[$t].history = ((.tickets[$t].history // []) + [{from: .tickets[$t].status, to: "blocked", ts: $now, note: "failure report \($p)"}])
             | .tickets[$t].status = "blocked"
           else . end' \
      --arg t "$1" --arg r "$2" --arg a "$3" --arg p "$4"
    ;;
  msg)
    need_state; sub="${1:-}"; shift || true
    case "$sub" in
      add)
        [ $# -ge 5 ] || die "usage: msg add <from> <to> <type> <re> <body> [blocking]"
        in_list "$3" $MSG_TYPES || die "type must be one of: $MSG_TYPES"
        id="M-$(( $(jq '(.messages // []) | length' "$STATE") + 1 ))"
        bl=false; case "${6:-}" in blocking|yes|true) bl=true ;; esac
        upd '.messages = ((.messages // []) + [{id: $id, from: $f, to: $t, type: $ty, re: $re, body: $b,
              blocking: ($bl == "true"), status: "open", answer: null, ts: $now}])' \
          --arg id "$id" --arg f "$1" --arg t "$2" --arg ty "$3" --arg re "$4" --arg b "$5" --arg bl "$bl"
        log_msg "$id" "$1" "$2" "$3" "$4" "$5"
        echo "$id"
        ;;
      answer)
        [ $# -eq 3 ] || die "usage: msg answer <M-id> <from> <body>"
        [ "$(jq -r --arg i "$1" '(.messages // [])[] | select(.id == $i) | .id' "$STATE")" = "$1" ] || die "no message $1"
        upd '(.messages[] | select(.id == $i)) |= (.status = "answered" | .answer = {from: $f, body: $b, ts: $now})' \
          --arg i "$1" --arg f "$2" --arg b "$3"
        log_msg "$1" "$2" "(reply)" "answer" "$1" "$3"
        ;;
      close)
        [ $# -eq 1 ] || die "usage: msg close <M-id>"
        upd '(.messages[] | select(.id == $i) | .status) = "closed"' --arg i "$1"
        ;;
      open)
        jq -r --arg t "${1:-}" '(.messages // [])[] | select(.status == "open") | select($t == "" or .to == $t)
          | "\(.id)\t\(.from) -> \(.to)\t\(.type)\(if .blocking then " BLOCKING" else "" end)\t\(.re)\t\(.body)"' "$STATE"
        ;;
      *) die "usage: msg add|answer|close|open ..." ;;
    esac
    ;;
  agent)
    need_state; sub="${1:-}"; shift || true
    case "$sub" in
      set) [ $# -eq 2 ] || die "usage: agent set <key> <agent-id>"; upd '.agents = ((.agents // {}) + {($k): $v})
             | if ($k | startswith("ticket:")) then .agent_runs = ((.agent_runs // []) + [{key: $k, agent_id: $v, ts: $now}]) else . end' --arg k "$1" --arg v "$2" ;;
      get) [ $# -eq 1 ] || die "usage: agent get <key>"; jq -r --arg k "$1" '(.agents // {})[$k] // empty' "$STATE" ;;
      *) die "usage: agent set|get ..." ;;
    esac
    ;;
  report) need_state; report_cmd "$@" ;;
  progress)
    need_state
    case "${1:-}" in
      --check)
        rc=0; progress_write --check || rc=1
        for t in $(jq -r '.tickets | keys[]' "$STATE"); do ticket_write "$t" --check || rc=1; done
        [ "$rc" -eq 0 ] && echo "tickets: up to date"; exit "$rc" ;;
      --print) progress_render ;;
      "") progress_write
          n=0; for t in $(jq -r '.tickets | keys[]' "$STATE"); do ticket_write "$t" && n=$((n + 1)); done
          echo "progress: $PLAN and $n ticket file(s) in $TICKETS updated" ;;
      *) die "usage: progress [--check|--print]" ;;
    esac
    ;;
  help|-h|--help) usage ;;
  *) usage; exit 1 ;;
esac

# every change to the run is shown right away: the PLAN.md progress board and the changed ticket's file
case "$cmd" in
  ticket) case "$A1" in add|status|tick|set|attempt) progress_auto "$A2" ;; *) progress_auto ;; esac ;;
  fail) progress_auto "$A1" ;;
  branch) case "$A1" in ticket|handover) progress_auto "$A2" ;; esac ;;
  agent) case "$A1:$A2" in set:ticket:*) progress_auto "${A2#ticket:}" ;; esac ;;
  init|set-step|milestone|approve|approve-baseline|reject|cr-open|cr-close|msg|note|wait|round-reset) progress_auto ;;
esac
# the short whole-project report is refreshed at every gate decision and milestone
case "$cmd:$A1:$A2" in approve:*|approve-baseline:*|reject:*|milestone:*|set-step:build:mbr) report_auto ;; esac
