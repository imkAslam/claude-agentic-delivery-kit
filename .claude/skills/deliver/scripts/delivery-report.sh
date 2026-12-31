#!/usr/bin/env bash
# delivery-report.sh: the whole-project report. Sourced by delivery-state.sh (never run on its own); it uses its
# $STATE, $USAGE, $ROOT, now(), die() and usage_json(). Reads the run state and the usage ledger and writes no state.
#   run_times          real run time and ticket of one agent run, read from its transcript (called by `usage sync`)
#   report_json        every number of the report, as JSON; the two pages below only draw it
#   report_md          the one-screen summary (docs/delivery/REPORT.md)
#   report_html        the full page (.claude/delivery/report.html), self-contained
# A value the run did not record is null in the JSON and "not recorded" on the pages, never 0.
REPORT_MD="docs/delivery/REPORT.md"
REPORT_HTML=".claude/delivery/report.html"

# run_times <transcript> <session|subagent> <agent-type>: {started, ended, active_seconds, spans, asks?, ticket?, ticket_from?}
#   active_seconds  the sum of the gaps between consecutive messages; a gap over 5 minutes counts as 0
#   spans           the same time as [[from, to], ...] in epoch seconds, so the report can overlay runs
#   asks            main sessions: [[asked, answered], ...] for each question put to the human
#   ticket          subagents: the brief's TICKET: line ("brief"), else the first T-nnn in it ("mention"). An agent whose
#                   job covers many tickets (integrator, planner, writer) gets one only when it names exactly one.
# Always computed from the whole transcript, so a later sync replaces the values instead of adding to them.
run_times() {
  # lines without a message (attachments, bookkeeping) are dropped before the JSON parser sees them
  grep -E '"type":[[:space:]]*"(user|assistant)"' "$1" 2>/dev/null | jq -nRc --arg since "${SINCE:-}" --arg kind "$2" --arg agent "$3" '
    def text: if type == "string" then . elif type == "array" then (map(.text? // "") | join("\n")) else "" end;
    def blocks: if type == "array" then .[] else empty end;
    [ inputs | (fromjson? // empty) | select((.type == "user" or .type == "assistant") and (.timestamp | type) == "string")
      | select($since == "" or .timestamp[0:19] >= $since[0:19])
      | { t: (.timestamp[0:19] + "Z" | fromdateiso8601) }
        + (if $kind == "session" then
             { ask: [.message.content? | blocks | select(.type == "tool_use" and .name == "AskUserQuestion") | .id],
               ans: [.message.content? | blocks | select(.type == "tool_result") | .tool_use_id] }
           elif .type == "user" then { brief: (.message.content? | text | .[0:20000]) } else {} end) ] as $e
    | ($e | map(.t) | sort) as $t
    | if ($t | length) == 0 then {active_seconds: null} else
        (reduce $t[] as $x ([]; if length > 0 and $x - .[-1][1] <= 300 then .[-1][1] = $x else .[length] = [$x, $x] end)) as $spans
        | { started: ($t[0] | todateiso8601), ended: ($t[-1] | todateiso8601),
            active_seconds: ($spans | map(.[1] - .[0]) | add), spans: $spans }
          + (if $kind == "session" then
               (reduce ($e[] | .t as $x | .ans[] | {id: ., t: $x}) as $a ({}; .[$a.id] //= $a.t)) as $answered
               | { asks: [ $e[] | .t as $x | .ask[] | select($answered[.]) | [$x, $answered[.]] ] }
             else
               ([$e[] | .brief // empty | select(length > 0)][0] // "") as $b
               | ([$b | match("TICKETS?:[^\n]*?(T-[0-9]+)")][0].captures[0].string // null) as $line
               | ([$b | scan("T-[0-9]+")]) as $ids
               | if $line then {ticket: $line, ticket_from: "brief"}
                 elif ($ids | length) > 0 and (($ids | unique | length) == 1 or ($agent | test("(engineer|reviewer|qa-agent)$")))
                 then {ticket: $ids[0], ticket_from: "mention"}
                 else {} end
             end)
      end'
}
# usage_put_times <source key> <run_times JSON>: fills in the run time of a source that is already in the ledger
usage_put_times() {
  local tmp; tmp=$(mktemp "${USAGE}.XXXXXX")
  if jq --arg k "$1" --argjson t "$2" '.sources[$k] += $t' "$USAGE" > "$tmp"; then mv "$tmp" "$USAGE"; else rm -f "$tmp"; fi
}

# report_json: the numbers. Times are seconds, dates are UTC ISO.
report_json() {
  jq -c --slurpfile Uf <(usage_json) --argjson L "$PROGRESS_LANES" --arg now "$(now)" --arg project "$(basename "$ROOT")" '
    def ep: if type == "string" and length >= 19 then (.[0:19] + "Z" | fromdateiso8601) else null end;
    def iso: if . == null then null else todateiso8601 end;
    def num: (ltrimstr("T-") | ltrimstr("ms-") | tonumber? // 0);
    def merge($gap): map(select(.[0] != null and .[1] != null)) | sort
      | reduce .[] as $i ([]; if length > 0 and $i[0] - .[-1][1] <= $gap then (if $i[1] > .[-1][1] then .[-1][1] = $i[1] else . end) else .[length] = $i end);
    def secs: map(.[1] - .[0]) | add // 0;
    def within($a; $b; $w): reduce $w[] as $i (0; ([$i[1], $b] | min) as $hi | ([$i[0], $a] | max) as $lo | if $hi > $lo then . + $hi - $lo else . end);
    def minus($w): . as $x | ($x | secs) - ([$x[] | within(.[0]; .[1]; $w)] | add // 0);
    def finished: IN("done", "verified");
    def sumof(f): map(f) | add // 0;
    def known(f): map(f) | map(select(. != null)) | if length == 0 then null else add end;
    def toks: {total: sumof(.total), new: sumof(.new), cached: sumof(.cached)};
    def share($n): if $n > 0 then (1000 * . / $n | round) / 10 else null end;
    . as $s | ($Uf[0] // {}) as $U | ($s.tickets // {}) as $T | ($s.gates // {}) as $G
    | (($U.entries // []) | map(. + {total: (.input + .cache_write + .cache_read + .output), cached: .cache_read, new: (.input + .cache_write + .output)})) as $E
    | (($E | length) > 0) as $ledger

    # ---- agent runs, each with its tokens (from the ledger entries, so they always add up to the total) and tickets
    | (reduce $E[] as $e ({}; .[$e.source] |= ((. // {total: 0, new: 0, cached: 0}) | .total += $e.total | .new += $e.new | .cached += $e.cached))) as $bysrc
    | (reduce ((($s.agent_runs // [])[] | {k: .key, a: .agent_id}), (($s.agents // {}) | to_entries[] | {k: .key, a: .value})) as $r ({};
        if ($r.k | startswith("ticket:")) then .[$r.a] += [$r.k[7:]] else . end)) as $set
    | [ ($U.sources // {}) | to_entries[] | .key as $k | .value as $v
        | (($set[$k | split("/agent-")[1] // $k] // []) + (if $v.ticket_from == "brief" then [$v.ticket] else [] end) | unique | map(select($T[.]))) as $named
        | { key: $k, agent: $v.agent, kind: $v.kind, active: $v.active_seconds, spans: ($v.spans // []), asks: ($v.asks // []),
            tickets: (if ($named | length) > 0 then $named elif $v.ticket and $T[$v.ticket] then [$v.ticket] else [] end) }
          + ($bysrc[$k] // {total: 0, new: 0, cached: 0}) + {has_tokens: ($bysrc[$k] != null)}
        | select(.kind == "subagent" or .total > 0 or (.active // 0) > 0) ] as $runs
    | [ $runs[] | select(.kind == "subagent") ] as $agentruns
    # one run on several tickets is shared out equally between them
    | (reduce ($runs[] | . as $r | (.tickets | length) as $n | .tickets[] | {id: ., n: $n, r: $r}) as $x ({};
        .[$x.id] |= ((. // {runs: 0, total: 0, new: 0, cached: 0, has_tokens: false, active: null, by: {}})
          | .runs += 1 | .has_tokens = (.has_tokens or $x.r.has_tokens) | .total += $x.r.total / $x.n | .new += $x.r.new / $x.n | .cached += $x.r.cached / $x.n
          | (if $x.r.active != null then .active = (.active // 0) + $x.r.active / $x.n else . end)
          | .by[$x.r.agent] += 1 + $x.r.total / $x.n))) as $work
    | def builder: [(.by // {}) | to_entries[] | select(.key | test("reviewer|auditor|integrator") | not)] | max_by(.value) | .key? // null;

    # ---- time: everything the run recorded, merged into periods of activity
      [ ($s.started_at, ($T[] | (.history // [])[].ts), $G[].ts, (($s.messages // [])[] | .ts, .answer.ts?), (($s.notes // [])[].ts),
         (($s.change_requests // [])[].ts), (($s.failures // [])[].ts), (($s.agent_runs // [])[].ts)) | ep | select(. != null) ] as $points
    | [ $runs[] | .spans[] ] as $spans
    | ($s.started_at | ep // ($points | min)) as $start
    | (([$points[], $spans[][1]] | max) // $start) as $end
    | (($points | map([., .])) + $spans | merge(3600)) as $active
    | ([$runs[] | .asks[]] | merge(0)) as $asks
    | (($end // 0) - ($start // 0)) as $elapsed
    | ($active | secs) as $busy
    | ($asks | map([.[0], ([.[1], $end] | min)]) | minus($active)) as $askidle

    # ---- tickets: how long each stayed in each status, by the clock and within active time only
    | (reduce ($T | to_entries[]) as $t ({}; .[$t.key] = ([($t.value.history // [])[] | select(.to == "done") | .ts | ep] | {first: min, last: max}))) as $done
    | (reduce ($T[] | .milestone as $m | (.history // [])[] | select(.to == "in_progress") | {m: ($m // "-"), t: (.ts | ep)}) as $x ({};
        .[$x.m] = ([.[$x.m], $x.t] | map(select(. != null)) | min))) as $msstart
    | {in_progress: "building", in_review: "review", changes_requested: "correction", reopened: "correction", ready: "start", approved: "merge", blocked: "blocked"} as $phase
    | [ $T | to_entries[] | .key as $id | .value as $t | ($t.history // []) as $h | range(0; $h | length) as $i
        | $phase[$h[$i].to] as $p | select($p) | ($h[$i].ts | ep) as $a0 | (($h[$i + 1].ts? | ep) // $end) as $b
        # a planned ticket only waits once its milestone has started and the tickets it needs are finished
        | (if $p == "start" then ([$a0, ($msstart[$t.milestone // "-"] // $b),
             (($t.depends_on // [])[] | select($T[.] and $T[.].status != "cancelled") | $done[.].first // $b)] | max) else $a0 end) as $a
        | select($a != null and $b > $a) | {id: $id, p: $p, clock: ($b - $a), active: within($a; $b; $active)} ] as $seg
    | (["building", "review", "correction", "start", "merge", "blocked"] | map(. as $p | [$seg[] | select(.p == $p)] as $g
        | {phase: $p, tickets: ([$g[].id] | unique | length), active_seconds: ($g | sumof(.active)), clock_seconds: ($g | sumof(.clock))})) as $phases

    | def returns: [(.history // [])[] | select(.to == "changes_requested")] | length;
      def reopened: [(.history // [])[] | select(.to == "reopened")] | length;
      def row: .key as $id | .value as $t | $work[$id] as $w
        | {id: $id, title: ($t.title // ""), role: $t.role, type: ($t.type // "feature"), size: $t.size, milestone: $t.milestone, status: $t.status, severity: $t.severity,
           finished: (if ($t.status | finished) then ($done[$id].last | iso) else null end), since: ($t.history // [] | last | .ts?),
           agent: ($w | if . then builder else null end), agents: ($w | if . then (.by | keys) else [] end), runs: $w.runs,
           active_seconds: ($w.active | if . then round else null end),
           tokens: (if $w.has_tokens then ($w.total | round) else null end), tokens_new: (if $w.has_tokens then ($w.new | round) else null end),
           tokens_cached: (if $w.has_tokens then ($w.cached | round) else null end), sent_back: ($t | returns), attempts: ($t.attempts // 0)};
      [ $T | to_entries[] | row ] as $rows
    | [ $rows[] | select(.status != "cancelled") ] as $live
    | [ $live[] | select(.status | finished) ] as $fin
    # tickets parked outside a milestone ("backlog") are listed last and have no review
    | ([$live[].milestone, $s.milestone] | map(select(. != null)) | unique | sort_by([startswith("ms-") | not, num])) as $mss
    | def gname: if startswith("mbr:") then "Milestone review: " + .[4:] else {intake: "Intake: the evidence is complete", baseline: "Baseline of the existing system",
          g1: "G1: requirements, architecture and visual direction", g2: "G2: plan approved, coding may start", acceptance: "Client acceptance",
          g3: "G3: release", ops_ack: "Handover to operations"}[.] // . end;
      ((if ($s.mode // "new") == "adopt" then ["baseline"] else ["intake"] end) + ["g1", "g2"] + ($mss | map(select(startswith("ms-")) | "mbr:" + .)) + ["acceptance", "g3", "ops_ack"]) as $order
    | [ ($order + (($G | keys) - $order))[] as $g | ($G[$g] // {}) as $v | ($v.ts | ep) as $at
        | {id: $g, name: ($g | gname), status: ($v.status // "pending"), decision: $v.decision, approver: $v.approver, ts: $v.ts,
           # the question that led to the approval: the last one answered in the hour before it was recorded
           waited_seconds: (if $v.status == "approved" and $at != null then ([$asks[] | select(.[1] <= $at + 60 and .[1] >= $at - 3600)] | last | if . then .[1] - .[0] else null end) else null end)} ] as $gates
    | ($L[$s.lane].steps // [] | map(select(.[0] == $s.step)) | .[0]) as $step
    | [($s.messages // [])[] | select(.status == "open" and .type != "info" and ((.to // "") | ascii_downcase | IN("human", "client", "user", "owner")))] as $open
    | def group(f): group_by(f) | map({name: (.[0] | f)} + toks) | sort_by(-.total);
      def tokens_of($list): $list | map(. + {share: (.total | share($E | sumof(.total)))});

    {
      generated_at: $now, project: $project, mode: ($s.mode // "new"),
      run: {started_at: ($start | iso), last_activity: ($end | iso), lane: $s.lane, lane_name: ($L[$s.lane].name // $s.lane), step: $s.step,
            step_name: ($step[1]? // $s.step), milestone: $s.milestone, finished: ($s.lane == "done")},
      progress: {
        total: ($live | length), done: ($fin | length), cancelled: (($rows | length) - ($live | length)),
        percent: (if ($live | length) > 0 then (100 * ($fin | length) / ($live | length) | floor) else null end),
        by_type: (["feature", "chore", "bug", "spike"] | map(. as $k | {type: $k, total: ([$live[] | select(.type == $k)] | length), done: ([$fin[] | select(.type == $k)] | length)}) | map(select(.total > 0))),
        milestones: ($mss | map(. as $m | [$live[] | select(.milestone == $m)] as $all | [$fin[] | select(.milestone == $m)] as $d
          | {id: $m, total: ($all | length), done: ($d | length), in_progress: ([$all[] | select(.status | IN("in_progress", "in_review", "changes_requested", "reopened", "approved"))] | length),
             started: ($msstart[$m] | iso), last_finished: ([$d[].finished | select(.)] | max), review: (if $m | startswith("ms-") then ($G["mbr:" + $m].status // "pending") else null end),
             by_type: (["feature", "chore", "bug", "spike"] | map(. as $k | {type: $k, total: ([$all[] | select(.type == $k)] | length), done: ([$d[] | select(.type == $k)] | length)}) | map(select(.total > 0)))}))
      },
      finished: ($fin | sort_by(.finished // "", (.id | num)) | reverse),
      gates: $gates,
      time: {
        elapsed_seconds: $elapsed, active_seconds: $busy, nothing_running_seconds: ($elapsed - $busy), sittings: ($active | length),
        active_from_status_changes_only: ($points | map([., .]) | merge(3600) | secs),
        waiting_for_you: (if ([$runs[] | select(.kind == "session" and .active != null)] | length) == 0 then null
          else {questions: ([$runs[] | .asks[]] | length), clock_seconds: ($asks | secs), idle_seconds: $askidle} end),
        agent_seconds: ($agentruns | known(.active)), orchestrator_seconds: ([$runs[] | select(.kind == "session")] | known(.active)),
        agents_at_once: (($agentruns | [.[].spans[]] | merge(0) | secs) as $u | if $u > 0 then ($agentruns | known(.active)) / $u | . * 10 | round / 10 else null end),
        building_at_once: (if $busy > 0 and ($rows | length) > 0 then ($phases[0].active_seconds / $busy * 10 | round / 10) else null end),
        tickets: $phases,
        how: "Active time is time with recorded activity: status changes, messages, decisions and agent work, with every gap of more than 1 hour left out. The run time of one agent leaves out every gap of more than 5 minutes."
      },
      agents: ($runs | group_by([.kind, .agent]) | map(.[0].agent as $a | . as $g | ([$g[] | select(.active != null)] | length) as $timed | ([$g[] | select(.has_tokens)] | length) as $counted
        | [$rows[] | select(.agent == $a and .runs != null)] as $built
        | {agent: $a, kind: .[0].kind, runs: length, timed_runs: $timed, active_seconds: known(.active),
           average_active_seconds: (if $timed > 0 then known(.active) / $timed | round else null end),
           tokens: (if $counted > 0 then sumof(.total) else null end), tokens_cached: (if $counted > 0 then sumof(.cached) else null end),
           average_tokens: (if $counted > 0 then (sumof(.total) / $counted | round) else null end),
           tickets_built: ($built | length), sent_back: (if ($built | length) > 0 then ($built | sumof(.sent_back)) else null end)}) | sort_by(-(.active_seconds // 0), -(.tokens // 0))),
      tokens: (if $ledger | not then null else ($E | toks) + {
        input: ($E | sumof(.input)), cache_write: ($E | sumof(.cache_write)), output: ($E | sumof(.output)),
        per_finished_ticket: (if ($fin | length) > 0 then ($E | sumof(.total)) / ($fin | length) | round else null end),
        by_agent: tokens_of($E | group(.agent)), by_model: tokens_of($E | group(.model)),
        by_lane: tokens_of($E | group(.step | split("/")[0]) | map(.name |= ($L[.].name // .))),
        by_milestone: tokens_of(
          [ ($mss[] as $m | {name: $m} + ([$T | to_entries[] | select(.value.milestone == $m) | $work[.key] // empty] | toks | map_values(round))),
            ({name: "The orchestrator (all milestones)"} + ([$runs[] | select(.kind == "session" and (.tickets | length) == 0)] | toks)),
            ({name: "Agents not tied to one ticket"} + ([$runs[] | select(.kind == "subagent" and (.tickets | length) == 0)] | toks)) ] | map(select(.total > 0))),
        top_tickets: ([$rows[] | select(.tokens != null)] | sort_by(-.tokens) | .[0:10])
      } end),
      quality: {
        reviewed: ([$rows[] | select($T[.id].history // [] | any(.to == "in_review"))] | length),
        sent_back_tickets: ([$rows[] | select(.sent_back > 0)] | length), sent_back_times: ($rows | sumof(.sent_back)),
        reopened: ([$T[] | reopened] | add // 0),
        bugs: ([$rows[] | select(.type == "bug")] | length), bugs_cancelled: ([$rows[] | select(.type == "bug" and .status == "cancelled")] | length),
        bugs_open: ([$live[] | select(.type == "bug" and (.status | finished | not))] | group_by(.severity // "") | map({severity: .[0].severity, count: length})),
        tickets_with_bugs: ([$T[] | select(((.bugs // []) | length) > 0)] | length),
        most_sent_back: ([$rows[] | select(.sent_back > 0)] | sort_by(-.sent_back) | .[0:5] | map({id, title, sent_back}))
      },
      now: {
        in_progress: [$live[] | select(.status | IN("in_progress", "in_review", "changes_requested", "reopened"))],
        left: [$live[] | select(.status | IN("approved", "ready", "backlog"))],
        for_you: ([ (if $step[2]? and (($G[if $step[2] == "mbr" then "mbr:" + ($s.milestone // "") else $step[2] end].status // "pending") | IN("approved", "rejected") | not)
                     then {what: "Your decision: \((if $step[2] == "mbr" then "mbr:" + ($s.milestone // "") else $step[2] end) | gname)", since: null} else empty end),
                    (($s.waiting // [])[] | {what: "A question for you: \(.question)\(if ((.options // []) | length) > 0 then " (\(.options | join(" / ")))" else "" end)", since: (.ts // null)}),
                    ($gates[] | select(.status == "invalidated") | {what: "Approve again after a change request: \(.name)", since: .ts}),
                    ($gates[] | select(.status == "rejected") | {what: "On hold after your decision (\(.decision // "revise")): \(.name)", since: .ts}),
                    ($open[] | select(.blocking) | {what: "Work is stopped on this question. \(.re): \(.body)", since: .ts}),
                    ($live[] | select(.status == "blocked") | {what: "Stuck: \(.id) (\(.title))", since: .since}) ] | unique_by(.what)),
        # decisions the agents collected for the next gate; work goes on with their recommendation meanwhile
        questions: [$open[] | select(.blocking | not) | {id, about: .re, text: .body, since: .ts}]
      },
      coverage: {agent_runs: ($agentruns | length), timed: ([$agentruns[] | select(.active != null)] | length), with_tokens: ([$agentruns[] | select(.has_tokens)] | length), linked: ([$agentruns[] | select((.tickets | length) > 0)] | length), ledger: $ledger}
    }' "$STATE"
}

# Words for people: durations, token counts and the plain names of phases, statuses and lanes.
REPORT_FMT='
  def nr: "not recorded";
  def commas: tostring | [while(length > 0; .[:-3]) | .[-3:]] | reverse | join(",");
  def dur: if . == null then nr elif . < 60 then "under 1 min" elif . < 3600 then "\(. / 60 | floor) min"
    elif . < 36000 then "\(. / 3600 | floor) h" + (if . % 3600 >= 60 then " \(. % 3600 / 60 | floor) min" else "" end) else "\(. / 3600 | round | commas) h" end;
  def fix($n): (. * pow(10; $n) | round | tostring) as $d | (("0" * ($n + 1 - ($d | length)) // "") + $d) as $p | $p[:-$n] + "." + $p[-$n:];
  def tok: if . == null then nr elif . >= 1000000000 then "\(. / 1000000000 | fix(2)) billion" elif . >= 1000000 then "\(. / 1000000 | fix(1)) million"
    elif . >= 1000 then "\(. / 1000 | round) thousand" else tostring end;
  def day: if . == null then nr else .[0:10] end;
  def minute: if . == null then nr else .[0:16] | sub("T"; " ") end;
  def orrec: if . == null or . == "" then nr else tostring end;
  def pct: if . == null then nr else "\(.)%" end;
  def pl($one; $many): "\(commas) \(if . == 1 then $one else $many end)";
  def typename: {feature: "features", chore: "chores", bug: "bugs", spike: "investigations"}[.] // .;
  def phasename: {building: "Being built", review: "In review", correction: "Sent back, being corrected", start: "Ready, waiting to start", merge: "Approved, waiting for the merge", blocked: "Stuck"}[.];
  def statusname: {in_progress: "being built", in_review: "in review", changes_requested: "sent back", reopened: "reopened", approved: "approved, waiting for the merge", ready: "ready to start", backlog: "planned"}[.] // .;
  def msname: if startswith("ms-") then . else "Not in a milestone (\(.))" end;
  def gatestate: if .status == null then "–" elif .status == "approved" then "approved" elif .status == "invalidated" then "needs approval again" elif .status == "rejected" then "on hold" else "not yet" end;
  def types: map("\(.done) of \(.total) \(.type | typename)") | join(" · ");
  def headline: if .progress.total == 0 then "No tickets are planned yet" else "\(.progress.done) of \(.progress.total) tickets are finished" end;
  def where: if .run.finished then "The run is complete and handed over."
    else "Now in: \(.run.lane_name), \(.run.step_name | ascii_downcase)\(if .run.lane == "build" and .run.milestone then " (\(.run.milestone))" else "" end)." end;
  def pc($n): if $n > 0 then (1000 * . / $n | round) / 10 else 0 end;
  def missing: [ (if .coverage.ledger | not then "No agent usage has been recorded yet, so agent time and tokens are missing." else empty end),
      (if .coverage.timed < .coverage.agent_runs then "\(.coverage.agent_runs - .coverage.timed) of \(.coverage.agent_runs) agent runs have no recorded run time. `delivery-state.sh usage sync --all` fills in the ones whose transcripts still exist." else empty end),
      (if .coverage.ledger and .coverage.with_tokens < .coverage.agent_runs then "\(.coverage.agent_runs - .coverage.with_tokens) agent runs have no recorded tokens, so the real total is higher." else empty end) ];
'

# report_md [--plain]: the one-screen summary from the JSON on stdin; --plain leaves the markers out (for the screen)
report_md() {
  jq -r --arg b "$REPORT_BEGIN" --arg e "$REPORT_END" --arg plain "${1:-}" "$REPORT_FMT"'
    def cell: orrec | gsub("[|\n\r]+"; " ") | gsub("<"; "&lt;");
    def short($n): if length > $n then .[0:$n - 1] + "…" else . end;
    . as $r
    | (if $plain == "" then $b, "<!-- Generated by delivery-state.sh report. Do not edit: the next gate or milestone rewrites it. -->" else empty end),
    "# Project report",
    "",
    "**\(headline)\(if .progress.percent != null then " (\(.progress.percent)%)" else "" end).** \(where)",
    "Waiting for you: \(if (.now.for_you | length) == 0 then "nothing" else ([.now.for_you[] | .what | short(140) | cell] | .[0:3] | join("; ")) end)\(if (.now.questions | length) > 0 then " (\(.now.questions | length | pl("smaller question is"; "smaller questions are")) kept for your next approval)" else "" end). As of \(.generated_at | minute) UTC.",
    "",
    "| Milestone | Finished | By kind | Your review |", "|---|---|---|---|",
    (.progress.milestones[] | . as $m | "| \(.id | msname | cell) | \(.done) of \(.total) | \(.by_type | types) | \({status: .review} | gatestate) |"),
    (if (.progress.milestones | length) == 0 then "| not planned yet | | | |" else empty end),
    "",
    "| Time and tokens | |", "|---|---|",
    "| Since the start (\(.run.started_at | day)) | \(.time.elapsed_seconds | dur) |",
    "| With work going on | \(.time.active_seconds | dur) (\(.time.active_seconds | pc($r.time.elapsed_seconds))%), in \(.time.sittings | pl("sitting"; "sittings")) |",
    "| Nothing running | \(.time.nothing_running_seconds | dur) |",
    "| Waiting for your answers | \(if .time.waiting_for_you then "\(.time.waiting_for_you.clock_seconds | dur) for \(.time.waiting_for_you.questions | pl("question"; "questions"))" else nr end) |",
    (.time.tickets[] | select(.phase | IN("building", "review", "start", "merge")) | "| Tickets: \(.phase | phasename | ascii_downcase) | \(if .tickets == 0 then "none" else "\(.active_seconds | dur) in all, over \(.tickets | pl("ticket"; "tickets"))" end) |"),
    "| Agent work | \(.time.agent_seconds | dur) in \(.coverage.agent_runs | pl("run"; "runs")) |",
    "| Tokens | \(if .tokens then "\(.tokens.total | tok), of which \(.tokens.cached | tok) is re-reading saved context; \(.tokens.per_finished_ticket | tok) per finished ticket" else nr end) |",
    "",
    "| Agents using the most | Runs | Run time | Tokens |", "|---|---|---|---|",
    ((.agents | sort_by(-(.tokens // 0)) | .[0:5])[] | "| \(.agent | cell) | \(.runs) | \(.active_seconds | dur) | \(.tokens | tok) |"),
    (if (.agents | length) == 0 then "| not recorded | | | |" else empty end),
    "",
    "**Quality:** \(.quality.sent_back_tickets) of \(.quality.reviewed) reviewed tickets were sent back at least once. \(.quality.bugs | pl("bug"; "bugs")) reported\(([.quality.bugs_open[].count] | add // 0) as $o | if $o > 0 then ", \($o) still open" else "" end).",
    "**In progress:** \(if (.now.in_progress | length) == 0 then "nothing" else ([.now.in_progress[] | "\(.id) (\(.title | short(60) | cell), \(.status | statusname))"] | .[0:5] | join("; ")) + (if (.now.in_progress | length) > 5 then "; and \((.now.in_progress | length) - 5) more" else "" end) end). **Left:** \(.now.left | length | pl("ticket"; "tickets")).",
    (missing[] | "", "_\(.)_"),
    "",
    "Every finished ticket, approval and agent: run `delivery-state.sh report --html` and open `.claude/delivery/report.html`.",
    "_\(.time.how)_",
    (if $plain == "" then $e else empty end)'
}

# report_write_md [file]: refreshes docs/delivery/REPORT.md
report_write_md() {
  local out="${1:-$REPORT_MD}" tmp
  mkdir -p "$(dirname "$out")"; tmp=$(mktemp "${out}.XXXXXX")
  if report_json | report_md > "$tmp" && [ -s "$tmp" ]; then chmod 644 "$tmp"; mv "$tmp" "$out"; else rm -f "$tmp"; return 1; fi
}
# report_auto: after a gate decision or a milestone change; never fails the caller. Off with DELIVERY_PROGRESS=off.
report_auto() { [ "${DELIVERY_PROGRESS:-on}" = "off" ] || report_write_md >/dev/null 2>&1 || true; }

report_cmd() {
  local out tmp
  case "${1:-}" in
    "") report_json | report_md --plain ;;
    --json) report_json | jq . ;;
    --md) report_write_md "${2:-}" || die "the report could not be written"; echo "report: ${2:-$REPORT_MD}" ;;
    --html)
      out="${2:-$REPORT_HTML}"; mkdir -p "$(dirname "$out")"; tmp=$(mktemp "${out}.XXXXXX")
      if report_json | report_html > "$tmp" && [ -s "$tmp" ]; then chmod 644 "$tmp"; mv "$tmp" "$out"; else rm -f "$tmp"; die "the report could not be written"; fi
      case "$out" in /*) echo "report: $out" ;; *) echo "report: $ROOT/$out" ;; esac ;;
    *) die "usage: report [--html [file]|--json|--md [file]]" ;;
  esac
}

# ---- The page -------------------------------------------------------------------------------------------------------
# One accent colour (petrol) means "work"; everything else is ink, grey and hairlines. System fonts, no requests.
REPORT_CSS='
:root{color-scheme:light;--bg:#fcfcfb;--ink:#1a2224;--soft:#586467;--line:#dde2e2;--track:#e7ebeb;--accent:#0b6f72;--accent2:#7fb9b8;--mark:#eef5f4}
@media (prefers-color-scheme:dark){:root:where(:not([data-theme="light"])){color-scheme:dark;--bg:#14191a;--ink:#e7ecec;--soft:#9cabad;--line:#2b3436;--track:#263032;--accent:#47b5b0;--accent2:#2f6f70;--mark:#1b2626}}
:root[data-theme="dark"]{color-scheme:dark;--bg:#14191a;--ink:#e7ecec;--soft:#9cabad;--line:#2b3436;--track:#263032;--accent:#47b5b0;--accent2:#2f6f70;--mark:#1b2626}
*{box-sizing:border-box}
body{margin:0;background:var(--bg);color:var(--ink);font:16px/1.5 system-ui,-apple-system,"Segoe UI",Roboto,sans-serif;font-variant-numeric:tabular-nums;-webkit-text-size-adjust:100%}
main{max-width:1080px;margin:0 auto;padding:40px 24px 80px}
h1{font-size:clamp(30px,5vw,46px);line-height:1.1;font-weight:500;letter-spacing:-.02em;margin:6px 0 20px;max-width:18ch;text-wrap:balance}
h2{font-size:19px;line-height:1.3;font-weight:600;margin:0}
h3{font-size:15px;font-weight:600;margin:28px 0 8px}
p{margin:0 0 10px;max-width:68ch}
.soft,.note{color:var(--soft)} .note{font-size:14px}
.project{color:var(--soft);margin:0}
.bar{display:flex;height:14px;gap:2px;border-radius:4px;overflow:hidden;background:var(--track)}
.bar i{display:block;height:100%;background:var(--accent)} .bar i.b{background:var(--accent2)} .bar i.c{background:var(--track)}
.bar.thin{height:8px}
.lede{margin:16px 0 0;font-size:18px}
.facts{display:grid;grid-template-columns:repeat(4,1fr);margin:32px 0 0;padding:0;border-top:1px solid var(--ink)}
.facts div{padding:12px 16px 0 0}
.facts dt{color:var(--soft);font-size:14px}
.facts dd{margin:2px 0 0;font-size:22px;line-height:1.25}
.facts dd small{display:block;font-size:14px;line-height:1.4;color:var(--soft);margin-top:2px}
section{display:grid;grid-template-columns:210px minmax(0,1fr);gap:0 32px;margin-top:44px;padding-top:18px;border-top:1px solid var(--line)}
section>header p{font-size:14px;color:var(--soft);margin-top:6px}
.you{border-top:2px solid var(--accent)}
.you ul{list-style:none;margin:0;padding:0} .you li{padding:0 0 10px;font-size:17px;max-width:68ch;overflow-wrap:anywhere} .you li small{color:var(--soft);font-size:14px;white-space:nowrap}
.key{display:flex;flex-wrap:wrap;gap:6px 24px;margin:10px 0 0;padding:0;list-style:none;font-size:15px}
.key i{display:inline-block;width:10px;height:10px;border-radius:2px;margin-right:7px;background:var(--accent)} .key i.b{background:var(--accent2)} .key i.c{background:var(--track);outline:1px solid var(--soft);outline-offset:-1px}
.scroll{overflow-x:auto;-webkit-overflow-scrolling:touch}
table{border-collapse:collapse;width:100%;font-size:15px}
caption{text-align:left;color:var(--soft);font-size:14px;padding-bottom:6px}
th{font-weight:500;color:var(--soft);font-size:14px;text-align:left;vertical-align:bottom;padding:0 14px 6px 0;border-bottom:1px solid var(--line);white-space:nowrap}
td{padding:8px 14px 8px 0;border-bottom:1px solid var(--line);vertical-align:top}
th:last-child,td:last-child{padding-right:0}
.n{text-align:right;white-space:nowrap} .nr{color:var(--soft);font-style:italic;font-size:14px}
td small{display:block;color:var(--soft);font-size:13px} .t{min-width:200px;overflow-wrap:anywhere} .w{width:22%;min-width:90px;padding-top:16px} .a{white-space:nowrap}
th button{all:unset;cursor:pointer} th button:hover{color:var(--ink)} th button:focus-visible{outline:2px solid var(--accent);outline-offset:3px}
th[aria-sort] button{color:var(--ink)} th[aria-sort=ascending] button::after{content:" ↑"} th[aria-sort=descending] button::after{content:" ↓"}
details{margin-top:14px} summary{cursor:pointer;color:var(--accent);padding:4px 0} summary:focus-visible{outline:2px solid var(--accent);outline-offset:3px}
.wide{grid-template-columns:1fr;gap:14px} .wide>header{max-width:68ch}
.find{display:block;margin:0 0 14px;font-size:14px;color:var(--soft)}
.find input{display:block;margin-top:4px;width:100%;max-width:340px;font:inherit;font-size:16px;color:var(--ink);background:transparent;border:0;border-bottom:1px solid var(--soft);padding:6px 0;border-radius:0}
.find input:focus{outline:0;border-bottom:2px solid var(--accent);padding-bottom:5px}
@media (max-width:760px){main{padding:24px 16px 56px}section{grid-template-columns:1fr;gap:12px;margin-top:34px}.facts{grid-template-columns:1fr 1fr}.opt{display:none}td,th{padding-right:10px}.lede{font-size:17px}.w{min-width:64px}.a{white-space:normal}}
@media print{details>*{display:block}.find{display:none}}
'
REPORT_JS='
(function(){
  var t=/[?&]theme=(dark|light)\b/.exec(location.search); if(t) document.documentElement.dataset.theme=t[1];
  document.querySelectorAll("table.sort").forEach(function(table){
    table.querySelectorAll("th").forEach(function(th,i){
      var b=document.createElement("button"); b.type="button"; b.textContent=th.textContent; th.textContent=""; th.appendChild(b);
      b.addEventListener("click",function(){
        var down=th.getAttribute("aria-sort")!=="descending", body=table.tBodies[0];
        table.querySelectorAll("th").forEach(function(x){x.removeAttribute("aria-sort")});
        th.setAttribute("aria-sort",down?"descending":"ascending");
        Array.prototype.slice.call(body.rows).sort(function(a,c){
          var x=a.cells[i].dataset.v, y=c.cells[i].dataset.v, r;
          if(x===""||y==="") return x===y?0:(x===""?1:-1);
          r=isNaN(x)||isNaN(y)?x.localeCompare(y,"en",{numeric:true}):x-y; return down?-r:r;
        }).forEach(function(row){body.appendChild(row)});
      });
    });
  });
  var q=document.getElementById("find"); if(q) q.addEventListener("input",function(){
    var s=q.value.toLowerCase(); document.querySelectorAll("#finished tbody tr").forEach(function(r){r.hidden=r.textContent.toLowerCase().indexOf(s)<0});
  });
})();
'
# report_html: the full page from the JSON on stdin. Every text from the project goes through h (@html).
report_html() {
  jq -r --arg css "$REPORT_CSS" --arg js "$REPORT_JS" "$REPORT_FMT"'
    def h: tostring | @html;
    def val: if . == nr then "<span class=\"nr\">\(nr)</span>" else h end;
    def cell($v): "<td class=\"n\" data-v=\"\($v // "" | h)\">\(. | val)</td>";
    def bar($max): "<div class=\"bar thin\" aria-hidden=\"true\"><i style=\"width:\(. | pc($max))%\"></i></div>";
    def sec($title; $sub; $body): "<section><header><h2>\($title)</h2>" + (if $sub == "" then "" else "<p>\($sub)</p>" end) + "</header><div>\($body)</div></section>";
    def table($cap; $head; $rows): "<div class=\"scroll\"><table>" + (if $cap == "" then "" else "<caption>\($cap)</caption>" end) + "<thead><tr>\($head)</tr></thead><tbody>\($rows | join(""))</tbody></table></div>";
    def th: "<th scope=\"col\">\(.)</th>"; def thn: "<th scope=\"col\" class=\"n\">\(.)</th>"; def tho: "<th scope=\"col\" class=\"n opt\">\(.)</th>";
    def title: "\(.title | h)<small>\(.id | h)</small>";
    def none($t): "<p class=\"soft\">\($t)</p>";
    . as $r | .time as $T | .tokens as $K | .progress as $P
    | def split_table($cap; $list): ($list | map(.total) | max // 0) as $mx | table($cap; ("" | th) + ("All tokens" | thn) + ("New work" | tho) + ("Re-reading" | tho) + ("Share" | thn) + "<th class=\"w\"></th>";
        $list | map("<tr><td class=\"t\">\(.name | h)</td>" + (.total | tok | cell(null)) + "<td class=\"n opt\">\(.new | tok | val)</td><td class=\"n opt\">\(.cached | tok | val)</td>" + "<td class=\"n\">\(.share | pct)</td><td class=\"w\">\(.total | bar($mx))</td></tr>"));

    "<!DOCTYPE html>",
    "<html lang=\"en\"><head><meta charset=\"utf-8\"><meta name=\"viewport\" content=\"width=device-width,initial-scale=1\">",
    "<meta http-equiv=\"Content-Security-Policy\" content=\"default-src \u0027none\u0027; style-src \u0027unsafe-inline\u0027; script-src \u0027unsafe-inline\u0027\">",
    "<title>Project report: \(.project | h)</title><style>\($css)</style></head><body><main>",
    "<p class=\"project\">\(.project | h) · project report, \(.generated_at | minute) UTC</p>",
    "<h1>\(headline)</h1>",
    "<div class=\"bar\" role=\"img\" aria-label=\"\($P.percent // 0)% finished\"><i style=\"width:\($P.percent // 0)%\"></i></div>",
    "<p class=\"lede\">" + (if $P.percent != null then "\($P.percent)% of the planned tickets. " else "" end) + "\(where | h) Finished so far: \(if $P.total > 0 then ($P.by_type | types | h) else "nothing yet" end)." + (if $P.cancelled > 0 then " \($P.cancelled | pl("cancelled ticket is"; "cancelled tickets are")) left out." else "" end) + "</p>",

    "<dl class=\"facts\">",
    "<div><dt>Since the start</dt><dd>\($T.elapsed_seconds | dur)<small>from \(.run.started_at | day)</small></dd></div>",
    "<div><dt>With work going on</dt><dd>\($T.active_seconds | dur)<small>\($T.active_seconds | pc($T.elapsed_seconds))% of that, in \($T.sittings | pl("sitting"; "sittings"))</small></dd></div>",
    "<div><dt>Agent run time</dt><dd>\($T.agent_seconds | dur | val)<small>\(.coverage.agent_runs | pl("run"; "runs"))" + (if $T.agents_at_once then ", \($T.agents_at_once) at once on average" else "" end) + "</small></dd></div>",
    "<div><dt>Tokens</dt><dd>\($K.total? | tok | val)" + (if $K then "<small>\($K.per_finished_ticket | tok) per finished ticket</small>" else "" end) + "</dd></div>",
    "</dl>",
    (missing[] | "<p class=\"note\" style=\"margin-top:16px\">\(gsub("`"; "") | h)</p>"),

    "<section class=\"you\"><header><h2>Waiting for you</h2></header><div>" + (if (.now.for_you | length) == 0 then none("Nothing. The run can go on without you.")
      else "<ul>" + (.now.for_you | .[0:8] | map("<li>\(.what | if length > 320 then .[0:319] + "…" else . end | h)" + (if .since then " <small>since \(.since | day)</small>" else "" end) + "</li>") | join("")) + "</ul>"
        + (if (.now.for_you | length) > 8 then "<p class=\"soft\">And \((.now.for_you | length) - 8) more.</p>" else "" end) end)
      + (if (.now.questions | length) > 0 then "<details><summary>\(.now.questions | length | pl("smaller question"; "smaller questions")) kept for your next approval</summary><p class=\"soft\">Work goes on with the recommended answer until you decide.</p>"
          + table(""; ("About" | th) + ("Question" | th) + "<th scope=\"col\" class=\"n opt\">Asked</th>"; .now.questions | map("<tr><td>\(.about | h)</td><td class=\"t\">\(.text | h)</td><td class=\"n opt\">\(.since | day)</td></tr>")) + "</details>" else "" end) + "</div></section>",

    sec("Milestones"; "A milestone closes with your review."; if ($P.milestones | length) == 0 then none("Not planned yet.") else
      table(""; ("Milestone" | th) + ("Finished" | thn) + "<th class=\"w opt\"></th>" + ("Your review" | th) + "<th scope=\"col\" class=\"opt\">Work period</th>";
        $P.milestones | map(. as $m | "<tr><td class=\"t\">\(.id | msname | h)<small>\(.by_type | types | h)</small></td><td class=\"n\">\(.done) of \(.total)</td><td class=\"w opt\">\(.done | bar($m.total))</td><td class=\"a\">\({status: .review} | gatestate)</td><td class=\"opt a\">"
          + (if .started then "\(.started | day) to \(if .done == .total then (.last_finished | day) else "now" end)" else "not started" end) + "</td></tr>")) end),

    sec("Where the time went"; "Clock time first, then the hours tickets spent in each state.";
      ($T.waiting_for_you.idle_seconds? // 0) as $idle | ($T.nothing_running_seconds - $idle) as $off
      | "<div class=\"bar\" role=\"img\" aria-label=\"Work going on \($T.active_seconds | dur), stopped on a question \($idle | dur), nothing running \($off | dur)\">"
        + "<i style=\"width:\($T.active_seconds | pc($T.elapsed_seconds))%\"></i>" + (if $idle > 0 then "<i class=\"b\" style=\"width:\($idle | pc($T.elapsed_seconds))%\"></i>" else "" end) + "</div>"
        + "<ul class=\"key\"><li><i></i>Work going on: \($T.active_seconds | dur)</li>" + (if $T.waiting_for_you then "<li><i class=\"b\"></i>Stopped on a question to you: \($idle | dur)</li>" else "" end) + "<li><i class=\"c\"></i>Nothing running: \($off | dur)</li></ul>"
        + "<p style=\"margin-top:14px\">" + (if $T.waiting_for_you then "You were asked \($T.waiting_for_you.questions | pl("question"; "questions")); the answers took \($T.waiting_for_you.clock_seconds | dur) in all, including questions other work went on beside." else "Time spent waiting for your answers is \(nr | val)." end)
        + (if $T.building_at_once then " While work went on, \($T.building_at_once) tickets were being built at once on average." else "" end) + "</p>"
        + "<h3>Ticket time, all tickets added up</h3>"
        + (($T.tickets | map(select(.tickets > 0))) as $ph | ($ph | map(.active_seconds) | max // 0) as $mx | if ($ph | length) == 0 then none("No ticket has started yet.") else
          table("Counted only while work was going on. The last column is the full clock time, nights included."; ("State" | th) + ("Tickets" | thn) + ("Active time" | thn) + "<th class=\"w\"></th>" + ("By the clock" | tho);
            $ph | map("<tr><td>\(.phase | phasename)</td><td class=\"n\">\(.tickets)</td><td class=\"n\">\(.active_seconds | dur)</td><td class=\"w\">\(.active_seconds | bar($mx))</td><td class=\"n opt\">\(.clock_seconds | dur)</td></tr>")) end)
        + "<p class=\"note\" style=\"margin-top:12px\">\($T.how)</p>"),

    sec("Agents"; "Run time is when an agent was really working. Sent back counts the returns on tickets it built."; if (.agents | length) == 0 then none("Agent runs are not recorded yet.") else
      (.agents | map(.active_seconds // 0) | max) as $mx
      | (.agents | map("<tr><td class=\"a\">\(.agent | h)</td><td class=\"n\">\(.runs)</td><td class=\"n\">\(.active_seconds | dur | val)</td><td class=\"w opt\">\((.active_seconds // 0) | bar($mx))</td><td class=\"n opt\">\(.average_active_seconds | dur | val)</td><td class=\"n\">\(.tokens | tok | val)</td><td class=\"n opt\">\(.average_tokens | tok | val)</td><td class=\"n opt\">"
          + (if .sent_back == null then "–" else "\(.sent_back) on \(.tickets_built | pl("ticket"; "tickets"))" end) + "</td></tr>")) as $rows
      | (("Agent" | th) + ("Runs" | thn) + ("Run time" | thn) + "<th class=\"w opt\"></th>" + ("Average" | tho) + ("Tokens" | thn) + ("Per run" | tho) + ("Sent back" | tho)) as $head
      | table(""; $head; $rows[0:10]) + (if ($rows | length) > 10 then "<details><summary>\(($rows | length) - 10) more agents</summary>" + table(""; $head; $rows[10:]) + "</details>" else "" end) end),

    sec("Tokens"; "What the AI provider reported. Prices change, so no money is shown."; if $K == null then none("Token use is not recorded yet.") else
      "<div class=\"bar\" role=\"img\" aria-label=\"New work \($K.new | tok), re-reading \($K.cached | tok)\"><i style=\"width:\($K.new | pc($K.total))%\"></i><i class=\"b\" style=\"width:\($K.cached | pc($K.total))%\"></i></div>"
      + "<ul class=\"key\"><li><i></i>New work: \($K.new | tok) (\($K.new | pc($K.total))%)</li><li><i class=\"b\"></i>Re-reading saved context: \($K.cached | tok) (\($K.cached | pc($K.total))%)</li></ul>"
      + "<p class=\"note\" style=\"margin-top:12px\">Before every step an agent reads again everything it already knows. That is the re-reading; it grows with the length of a run.</p>"
      + "<h3>The \($K.top_tickets | length) most expensive tickets</h3>" + (if ($K.top_tickets | length) == 0 then none("No run is linked to a ticket yet.") else
          table("Work of the agents linked to the ticket, without the orchestrator."; ("Ticket" | th) + ("Tokens" | thn) + ("Re-reading" | tho) + ("Agent time" | thn) + ("Runs" | thn) + ("Sent back" | tho);
            $K.top_tickets | map("<tr><td class=\"t\">\(title)</td><td class=\"n\">\(.tokens | tok | val)</td><td class=\"n opt\">\(.tokens_cached | tok | val)</td><td class=\"n\">\(.active_seconds | dur | val)</td><td class=\"n\">\(.runs)</td><td class=\"n opt\">\(.sent_back)</td></tr>")) end)
      + "<h3>By milestone</h3>" + split_table(""; $K.by_milestone)
      + "<h3>By model</h3>" + split_table(""; $K.by_model)
      + "<details><summary>By agent and by stage of the project</summary>" + split_table(""; $K.by_agent) + "<h3>By stage</h3>" + split_table("The stage the project was in when the use was written down."; $K.by_lane) + "</details>" end),

    sec("Quality"; "Every ticket is checked by a second agent before it is merged.";
      .quality as $q | ([$q.bugs_open[].count] | add // 0) as $open
      | "<p>\(if $q.reviewed == 0 then "No ticket has been reviewed yet." else "\($q.reviewed - $q.sent_back_tickets) of \($q.reviewed) reviewed tickets passed at the first review. \($q.sent_back_tickets) were sent back, \($q.sent_back_times) times in all" + (if $q.reopened > 0 then ", and finished work was reopened \($q.reopened) times" else "" end) + "." end)</p>"
      + "<p>\(if $q.bugs == 0 then "No bugs were reported." else "\($q.bugs | pl("bug was"; "bugs were")) reported against \($q.tickets_with_bugs | pl("ticket"; "tickets")). " + (if $open > 0 then "\($open) still open: \($q.bugs_open | map("\(.count) \({P1: "serious", P2: "important", P3: "minor"}[.severity // ""] // "not rated")") | join(", "))." else "None is still open." end) end)</p>"
      + (if ($q.most_sent_back | length) > 0 then table("Sent back most often"; ("Ticket" | th) + ("Times" | thn); $q.most_sent_back | map("<tr><td class=\"t\">\(title)</td><td class=\"n\">\(.sent_back)</td></tr>")) else "" end)),

    sec("Approvals"; "The decisions only you can make."; table(""; ("Decision" | th) + ("Status" | th) + ("By" | th) + ("When" | thn) + ("Answer took" | tho);
      .gates | map("<tr><td class=\"t\">\(.name | h)</td><td>\(gatestate)</td>" + (if .status == "pending" then "<td></td><td></td><td class=\"opt\"></td>" else "<td>\(.approver | orrec | val)</td><td class=\"n\">\(.ts | day | val)</td><td class=\"n opt\">\(if .status == "approved" then (.waited_seconds | dur | val) else "" end)</td>" end) + "</tr>"))),

    sec("In progress"; ""; if (.now.in_progress | length) == 0 then none("Nothing is being built right now.") else
      table(""; ("Ticket" | th) + ("State" | th) + ("Agent" | th) + ("Since (UTC)" | thn);
        .now.in_progress | map("<tr><td class=\"t\">\(title)</td><td>\(.status | statusname)</td><td>\(.agent // .role | orrec | val)</td><td class=\"n\">\(.since | minute | val)</td></tr>")) end),

    sec("What is left"; ""; (.now.left) as $l | if ($l | length) == 0 then none("No other tickets are planned.") else
      "<p>\($l | length | pl("ticket"; "tickets")): \($l | group_by(.status) | map("\(length) \(.[0].status | statusname)") | join(", ")).</p><details><summary>Show the list</summary>"
      + table(""; ("Ticket" | th) + ("Milestone" | th) + ("State" | th); $l | sort_by(.milestone // "") | map("<tr><td class=\"t\">\(title)</td><td>\(.milestone | orrec | val)</td><td>\(.status | statusname)</td></tr>")) + "</details>" end),

    "<section class=\"wide\"><header><h2>Every finished ticket</h2><p>Newest first. Agent time and tokens cover every agent run linked to the ticket. Choose a column title to sort.</p></header><div>"
      + (if (.finished | length) == 0 then none("None yet.") else
        "<label class=\"find\">Find a ticket, person or milestone<input id=\"find\" type=\"search\" autocomplete=\"off\"></label><div class=\"scroll\"><table class=\"sort\" id=\"finished\"><thead><tr>"
        + ("Ticket" | th) + ("Milestone" | th) + "<th scope=\"col\" class=\"opt\">Kind</th><th scope=\"col\" class=\"opt\">Size</th><th scope=\"col\" class=\"opt\">Built by</th>" + ("Finished" | thn) + ("Agent time" | thn) + ("Tokens" | thn) + "</tr></thead><tbody>"
        + (.finished | map("<tr><td class=\"t\" data-v=\"\(.title | h)\">\(title)</td><td data-v=\"\(.milestone // "" | h)\">\(.milestone | orrec | val)</td><td class=\"opt\" data-v=\"\(.type | h)\">\(.type | h)</td><td class=\"opt\" data-v=\"\({S: 1, M: 2, L: 3}[.size // ""] // "")\">\(.size | orrec | val)</td>"
            + "<td class=\"opt\" data-v=\"\(.agent // "" | h)\">\(.agent | orrec | val)<small>role: \(.role | orrec | h)</small></td>" + (.finished as $f | $f | day | cell($f)) + (.active_seconds as $a | $a | dur | cell($a)) + (.tokens as $k | $k | tok | cell($k)) + "</tr>") | join(""))
        + "</tbody></table></div>" end) + "</div></section>",
    "</main><script>\($js)</script></body></html>"'
}
