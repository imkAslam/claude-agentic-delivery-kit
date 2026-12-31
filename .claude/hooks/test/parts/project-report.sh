# The whole-project report: run times read from transcripts, the numbers, the short summary and the page.
# One day of a small run with known times (all 2026-01-05, UTC) and known tokens.
echo "Project report (delivery-state.sh report)"
RP="$TMP/project-report"; mkdir -p "$RP/.claude"; for part in agents hooks rules skills settings.json; do cp -R "$KIT/$part" "$RP/.claude/"; done
(cd "$RP" && git init -q && git config user.email t@t && git config user.name t)
RP=$(cd "$RP" && pwd -P); RCFG="$TMP/report-config"; RTR="$RCFG/projects/$(printf '%s' "$RP" | sed 's/[^A-Za-z0-9]/-/g')"; mkdir -p "$RTR/s1/subagents"
rp() { out=$(cd "$RP" && env -u DELIVERY_PROGRESS -u DELIVERY_TOKEN_BUDGET CLAUDE_CONFIG_DIR="$RCFG" CLAUDE_PROJECT_DIR="$RP" bash "$RP/.claude/skills/deliver/scripts/delivery-state.sh" "$@" 2>&1); c=$?; }
rj() { rp report --json; printf '%s' "$out" | jq -e "$1" >/dev/null 2>&1; yes $? "$2"; }   # rj <jq test> <name>
RS="$RP/.claude/delivery/state.json"; RU="$RP/.claude/delivery/usage.json"

# a run with no tickets and no usage: everything still draws, and nothing is shown as 0 tokens
rp init; rp report; [ $c -eq 0 ] && printf '%s' "$out" | grep -q '| Tokens | not recorded |'; yes $? "a new run without usage: tokens are \"not recorded\", not 0"
rp report --html; [ $c -eq 0 ] && [ -s "$RP/.claude/delivery/report.html" ]; yes $? "a new run without usage: the page is written"
rj '.tokens == null and .time.agent_seconds == null and .time.waiting_for_you == null and .progress.percent == null' "a new run without usage: unknown values are null in the JSON"

jq '.started_at = "2026-01-05T08:00:00Z" | .lane = "build" | .step = "build-fork" | .milestone = "ms-1"
  | def d: "2026-01-05T\(.):00Z"; def h($l): [$l | split(" ")[] | split("=") | {to: .[1], ts: (.[0] | d)}] | [range(0; length) as $i | {from: (if $i > 0 then .[$i - 1].to else null end)} + .[$i]];
  def t($title; $type; $status; $h): {title: $title, type: $type, role: "backend", milestone: "ms-1", size: "M", status: $status, attempts: 1, depends_on: [], bugs: [], history: h($h)};
  .tickets = {
    "T-001": (t("Backend base"; "chore"; "done"; "08:00=ready 08:00=in_progress 09:00=in_review 09:30=approved 10:00=done") + {bugs: ["T-003"]}),
    "T-002": (t("Search <b>x</b> & more | wide"; "feature"; "done"; "08:00=ready 10:20=in_progress 11:00=in_review 11:10=changes_requested 11:20=in_progress 11:30=in_review 11:40=approved 12:10=done") + {depends_on: ["T-001"]}),
    "T-003": (t("Login error"; "bug"; "ready"; "12:10=ready") + {bug_of: "T-001", severity: "P2"}),
    "T-004": t("Dropped"; "feature"; "cancelled"; "08:00=backlog 08:10=cancelled"),
    "T-005": (t("No agent known"; "chore"; "done"; "10:00=ready 10:00=in_progress 10:30=in_review 10:30=approved 10:30=done") + {size: null}) }
  | .gates["mbr:ms-1"] = {status: "approved", decision: "approve", approver: "Client", ts: "2026-01-05T14:10:30Z", package: {}}
  | .agent_runs = [{key: "ticket:T-002", agent_id: "a4", ts: "2026-01-05T11:00:00Z"}]' "$RS" > "$RS.new" && mv "$RS.new" "$RS"
say() { jq -nc --arg t "2026-01-05T$1.500Z" --arg x "$2" '{type: "user", timestamp: $t, message: {role: "user", content: $x}}'; }
work() { tline "$2" claude-opus 10 100 1000 5 "2026-01-05T$1.500Z"; }   # 1115 tokens, of which 1000 re-read
{ say 08:00:00 "go"; work 08:01:00 m1
  jq -nc '{type: "assistant", timestamp: "2026-01-05T12:10:00.000Z", message: {id: "m2", model: "claude-opus", content: [{type: "tool_use", id: "q1", name: "AskUserQuestion", input: {}}], usage: {input_tokens: 10, cache_creation_input_tokens: 100, cache_read_input_tokens: 1000, output_tokens: 5}}}'
  jq -nc '{type: "user", timestamp: "2026-01-05T14:10:00.000Z", message: {content: [{type: "tool_result", tool_use_id: "q1", content: "yes"}]}}'
  work 14:10:20 m3; } > "$RTR/s1.jsonl"
run_of() { echo "{\"agentType\":\"$2\"}" > "$RTR/s1/subagents/agent-$1.meta.json"; cat > "$RTR/s1/subagents/agent-$1.jsonl"; }
{ say 08:00:00 "ROLE: backend-engineer
TICKET: docs/delivery/PLAN.md T-001, not T-002"; work 08:04:00 a; work 08:09:00 b; work 08:30:00 c; work 08:31:00 d; } | run_of a1 backend-engineer
{ say 10:20:00 "Build T-002, which needs T-001"; work 10:22:00 a; } | run_of a2 backend-engineer
{ say 11:41:00 "Merge T-001 and T-002"; work 11:42:00 a; } | run_of a3 integrator
{ say 11:01:00 "Review the branch"; work 11:03:00 a; } | run_of a4 backend-reviewer

rp usage sync --all
src() { jq -e --arg k "s1/agent-$1" ".sources[\$k] | $2" "$RU" >/dev/null; }
src a1 '.active_seconds == 600 and .started == "2026-01-05T08:00:00Z" and .ended == "2026-01-05T08:31:00Z"'; yes $? "run time: a gap of 5 minutes counts, one of 21 minutes does not"
src a1 '.ticket == "T-001" and .ticket_from == "brief"' && src a2 '.ticket == "T-002" and .ticket_from == "mention"'; yes $? "the ticket comes from the brief's TICKET: line, else the first ticket it names"
src a3 'has("ticket") | not'; yes $? "a merge of several tickets is not booked on one of them"
rp usage check; led=$(printf '%s' "$out" | sed -n 's/^total tokens: //p'); [ "$led" = 11150 ]; yes $? "the ledger total is unchanged by the run times (10 calls)"
rj "(.tokens.total == $led) and ([.tokens.by_agent[].total] | add == $led) and ([.tokens.by_model[].total] | add == $led) and ([.tokens.by_milestone[].total] | add == $led) and .tokens.cached == 10000" "report tokens equal the ledger, by agent, model and milestone"
rj '.finished | map({(.id): .}) | add | .["T-001"].tokens == 4460 and .["T-001"].active_seconds == 600 and .["T-002"].tokens == 2230 and .["T-002"].agent == "backend-engineer" and .["T-002"].sent_back == 1' "each finished ticket has the tokens and time of its own runs"
rj '.finished[] | select(.id == "T-005") | .tokens == null and .active_seconds == null and .size == null' "a ticket without a linked run has null tokens and time"
rj '.progress | .done == 3 and .total == 4 and .cancelled == 1 and .percent == 75' "progress leaves cancelled tickets out"
rj '.time | .elapsed_seconds == 22230 and .active_seconds == 15030 and .nothing_running_seconds == 7200' "active time leaves out the 2 hour gap"
rj '.time.waiting_for_you | .questions == 1 and .clock_seconds == 7200 and .idle_seconds == 7200' "time waiting for the human is the time from the question to the answer"
rj '.gates[] | select(.id == "mbr:ms-1") | .waited_seconds == 7200 and .approver == "Client"' "an approval shows how long its question was open"
rj '.time.tickets | map({(.phase): .}) | add | .building.active_seconds == 8400 and .review.active_seconds == 3000 and .merge.active_seconds == 3600 and .correction.active_seconds == 600' "ticket time in building, review, correction and waiting for the merge is right"
rj '.time.tickets[] | select(.phase == "start") | .active_seconds == 1230 and .clock_seconds == 8430' "waiting to start begins when the tickets it depends on are finished"
rj '.quality | .reviewed == 3 and .sent_back_tickets == 1 and .bugs == 1 and .bugs_open[0].severity == "P2"' "quality counts returns from review and bugs"

cp "$RU" "$RU.keep"; jq '.sources["s1/agent-a9"] = {agent: "backend-engineer", kind: "subagent", models: {}, ticket: "T-005", ticket_from: "brief", active_seconds: 90}' "$RU.keep" > "$RU"
rj '(.finished[] | select(.id == "T-005") | .tokens == null and .active_seconds == 90) and .coverage.with_tokens == 4 and .coverage.agent_runs == 5' "a run whose tokens were never recorded stays \"not recorded\", its time still counts"; mv "$RU.keep" "$RU"
before=$(jq -cS '.entries' "$RU"); jq '.sources |= map_values(del(.active_seconds, .spans, .started, .ended, .ticket, .ticket_from, .asks))' "$RU" > "$RU.new" && mv "$RU.new" "$RU"
rp report; printf '%s' "$out" | grep -q '4 of 4 agent runs have no recorded run time' && printf '%s' "$out" | grep -q '| Agent work | not recorded'; yes $? "an old ledger says its run times are not recorded and how to fill them in"
rp usage sync --all; [ "$(jq -cS '.entries' "$RU")" = "$before" ] && src a1 '.active_seconds == 600 and .ticket == "T-001"'; yes $? "usage sync --all fills in old run times without changing a token"
work 08:32:00 e >> "$RTR/s1/subagents/agent-a1.jsonl"; rp usage sync "$RTR/s1/subagents/agent-a1.jsonl"; rp usage sync --all
src a1 '.active_seconds == 660' && jq -e '[.entries[] | .input + .cache_write + .cache_read + .output] | add == 12265' "$RU" >/dev/null; yes $? "a longer transcript replaces the run time and adds only its new tokens"
rp agent set ticket:T-003 a7; rp agent set ticket:T-003 a8; jq -e '.agents["ticket:T-003"] == "a8" and ([.agent_runs[] | select(.key == "ticket:T-003") | .agent_id] == ["a7", "a8"]) and (.agent_runs[-1].ts | length == 20)' "$RS" >/dev/null; yes $? "agent set keeps every run of a ticket, not only the latest"

rp report --html; H1="$RP/.claude/delivery/report.html"
grep -q 'Search &lt;b&gt;x&lt;/b&gt; &amp; more' "$H1" && ! grep -q '<b>x</b>' "$H1"; yes $? "the page escapes a title that contains HTML"
! grep -qE 'https?://|src=|<link|@import|url\(' "$H1"; yes $? "the page is one file and asks the network for nothing"
grep -q 'not recorded' "$H1"; yes $? "the page says \"not recorded\" for the ticket without a known run"
rp report --html "$RP/out.html"; [ $c -eq 0 ] && [ -s "$RP/out.html" ]; yes $? "report --html takes a file name"; rm -f "$RP/out.html"
rp report --bogus; [ $c -eq 1 ]; yes $? "report refuses an unknown option"

# docs/delivery/REPORT.md
RM="$RP/docs/delivery/REPORT.md"; rm -f "$RM"; rp milestone ms-1; [ -s "$RM" ] && grep -q 'Do not edit' "$RM" && [ "$(wc -l < "$RM")" -le 60 ]; yes $? "the milestone command writes the short REPORT.md"
grep -q '3 of 4 tickets are finished (75%)' "$RM" && ! grep -q '<b>' "$RM"; yes $? "REPORT.md opens with the progress of the whole project"
rm -f "$RM"; echo "# PRD" > "$RP/docs/delivery/PRD.md"; rp approve g1 approve Client ok docs/delivery/PRD.md; [ -s "$RM" ]; yes $? "a gate approval refreshes REPORT.md"
rp approve g2 approve Client ok docs/delivery/PRD.md docs/delivery/REPORT.md; rp milestone ms-2; grep -q 'ms-2' "$RM"; rp verify g2; [ $c -eq 0 ]; yes $? "refreshing REPORT.md never invalidates an approved package that contains it"
out=$(cd "$RP" && CLAUDE_PROJECT_DIR="$RP" bash "$RP/.claude/skills/integrate-milestone/scripts/check-hygiene.sh" --no-unused 2>&1); ! printf '%s' "$out" | grep -q 'REPORT.md'; yes $? "the documents check accepts REPORT.md"

# a ledger larger than one command line may hold (1 MB on macOS)
jq '.sources["pad"] = {agent: "x", kind: "session", models: {}, file: ("x" * 1300000)}' "$RU" > "$RU.new" && mv "$RU.new" "$RU"
rp progress; rp progress; rp progress --check; [ $c -eq 0 ] && rp summary && printf '%s' "$out" | grep -q '^Usage: 12265 tokens' && rp report && [ $c -eq 0 ]; yes $? "a ledger over 1 MB still draws the board, the summary and the report"
