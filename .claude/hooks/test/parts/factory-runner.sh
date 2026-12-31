# The autopilot (factory.sh), the wait record, the context guard and the follow-up limits. No real Claude sessions:
# a fake `claude` on the PATH writes a transcript with token usage and then runs the test's own step ($FK/do).
FK="$TMP/factory"; FP="$FK/app"; FBIN="$FK/bin"
mkdir -p "$FP/.claude" "$FBIN" "$FK/config"
for part in agents hooks rules skills settings.json; do cp -R "$KIT/$part" "$FP/.claude/"; done
( cd "$FP" && git init -q && git config user.email t@t && git config user.name t && mkdir -p docs/delivery && echo x > docs/delivery/PRD.md )
FS="$FP/.claude/skills/deliver/scripts/factory.sh"; FST="$FP/.claude/skills/deliver/scripts/delivery-state.sh"
cat > "$FBIN/claude" <<'FAKE'
#!/usr/bin/env bash
id=""; echo "session" >> "$FK/sessions"; printf '%s\n' "$*" >> "$FK/args"
env | grep -E '^(DELIVERY_AUTOPILOT|CLAUDECODE|CLAUDE_CODE_PRINT_BG_WAIT_CEILING_MS)=' > "$FK/env"
while [ $# -gt 0 ]; do [ "$1" = "--session-id" ] && id="$2"; shift; done
mkdir -p "$CLAUDE_CONFIG_DIR/projects/p"
[ -n "${FAKE_NO_USAGE:-}" ] || jq -nc --arg t "$(date -u +%Y-%m-%dT%H:%M:%SZ)" --arg id "$id" --argjson n "${FAKE_TOKENS:-1000}" \
  '{type: "assistant", timestamp: $t, message: {id: $id, model: "m", usage: {input_tokens: $n, output_tokens: 0}}}' > "$CLAUDE_CONFIG_DIR/projects/p/$id.jsonl"
S="$CLAUDE_PROJECT_DIR/.claude/skills/deliver/scripts/delivery-state.sh"
. "$FK/do"
echo '{"is_error": false, "result": "SECRET-SESSION-TEXT", "permission_denials": []}'
FAKE
printf '#!/bin/sh\nexit 0\n' > "$FBIN/caffeinate"
printf '#!/bin/sh\necho mac >> "$FK/notified"\n' > "$FBIN/osascript"
chmod +x "$FBIN"/*
export FK
fst() { env -u DELIVERY_AUTOPILOT CLAUDE_PROJECT_DIR="$FP" DELIVERY_PROGRESS="${FPROG:-off}" bash "$FST" "$@"; }
# frun <factory.sh args>: runs the runner with the fakes; sets out and c
frun() {
  out=$(cd "$FP" && PATH="$FBIN:$PATH" CLAUDE_CONFIG_DIR="$FK/config" CLAUDECODE=1 DELIVERY_RETRY_SECONDS=0 DELIVERY_POLL_SECONDS="${FPOLL:-60}" \
    DELIVERY_NOTIFY_CMD='printf "%s\n" "$1" >> "$FK/notified"' bash "$FS" "$@" 2>&1); c=$?
}
# fresh <lane> <step>: a new run at this step; the next sessions do what is on stdin
fresh() {
  rm -rf "$FP/.claude/delivery" "$FK/config/projects"; rm -f "$FK/sessions" "$FK/args" "$FK/notified"; : > "$FK/sessions"; : > "$FK/args"
  fst init >/dev/null; fst set-step "$1" "$2" >/dev/null; fst milestone ms-1; cat > "$FK/do"
}
fsays() { printf '%s' "$out" | grep -q -- "$1"; }
fsessions() { wc -l < "$FK/sessions" | tr -d ' '; }

echo "factory.sh: starting"
fresh plan design-join <<< ':'
frun run; [ $c -ne 0 ] && fsays 'max-tokens is required' && [ "$(fsessions)" = 0 ]; yes $? "refuses to run without --max-tokens"
frun run --max-tokens 0; [ $c -ne 0 ]; yes $? "refuses a cap of 0"
frun run --max-tokens 1000 --until never; [ $c -ne 0 ] && fsays 'gate or milestone'; yes $? "refuses an unknown --until"
out=$(cd "$FP" && PATH="$FBIN:$PATH" DELIVERY_AUTOPILOT=1 bash "$FS" run --max-tokens 9 2>&1); c=$?; [ $c -ne 0 ]; yes $? "the autopilot can't start another autopilot"
frun status; fsays 'Not running'; yes $? "status says when nothing runs"

echo "factory.sh: stopping"
fresh plan planning <<< 'bash "$S" set-step plan g2'
frun run --max-tokens 100000
[ $c -eq 0 ] && fsays 'gate g2 needs your decision' && [ "$(fsessions)" = 1 ]; yes $? "stops at a gate, after the step that reached it"
[ "$(fst needs-human)" = "gate	g2" ] && ! grep -q '"approved"' "$FP/.claude/delivery/state.json"; yes $? "the gate is still open: nothing was approved"
grep -q -- '--agent orchestrator' "$FK/args" && grep -q -- '--permission-mode dontAsk --permission-prompts none' "$FK/args" && ! grep -qi 'bypass\|dangerously' "$FK/args"; yes $? "each session runs as the orchestrator, with only pre-approved commands"
grep -q '/deliver resume. .*Write every command out plainly' "$FK/args" && grep -qF 'S=...; bash $S' "$FK/args"; yes $? "the prompt resumes the run and says how to write commands that aren't refused"
grep -q '^DELIVERY_AUTOPILOT=1' "$FK/env" && grep -q '^CLAUDE_CODE_PRINT_BG_WAIT_CEILING_MS=7200000' "$FK/env" && ! grep -q '^CLAUDECODE=' "$FK/env"; yes $? "the session waits for its agents, knows it is on autopilot, and isn't tied to an outer session"
grep -q 'gate g2 needs' "$FK/notified" && grep -q '^mac$' "$FK/notified"; yes $? "both notifications are sent at the stop"
L="$FP/.claude/delivery/factory.log"
grep -q 'step 1 plan/planning -> plan/g2 tokens 1000 .*result: ok' "$L"; yes $? "the log has the step, the tokens and the result"
! grep -qiE 'nobody is at the keyboard|/deliver|SECRET-SESSION-TEXT' "$L"; yes $? "the log holds no prompt and no session text"
[ ! -e "$FP/.claude/delivery/factory.lock" ]; yes $? "the lock is released at the stop"

fresh plan design-join <<< 'bash "$S" wait "Free plan: 3 or 5 projects?" --options "3|5"'
frun run --max-tokens 100000; fsays 'Free plan: 3 or 5 projects?' && [ "$(fsessions)" = 1 ]; yes $? "stops at a wait record and shows the question"
! grep -q 'Free plan' "$L"; yes $? "the question itself stays out of the log"

fresh plan design-join <<< 'n=$(wc -l < "$FK/sessions" | tr -d " "); bash "$S" set-step plan "part-$n"'
FAKE_TOKENS=1000; export FAKE_TOKENS
frun run --max-tokens 3000; fsays 'token cap is reached' && [ "$(fsessions)" = 3 ]; yes $? "stops at the cap, counted from the ledger"
frun run --max-tokens 1000; fsays 'token cap is reached' && [ "$(fsessions)" = 4 ]; yes $? "a new run counts from its own start, not from earlier use"
fresh plan design-join <<< 'sleep 30'
FPOLL=1; FAKE_TOKENS=5000; t=$(date +%s); frun run --max-tokens 3000; t=$(( $(date +%s) - t )); FPOLL=60; FAKE_TOKENS=1000
fsays 'cap was reached during a step' && [ "$t" -lt 25 ]; yes $? "a step that passes the cap is ended while it runs"

fresh plan design-join <<< ':'
frun run --max-tokens 100000; fsays 'two steps in a row changed nothing' && [ "$(fsessions)" = 2 ]; yes $? "stops after two steps without progress"
fresh plan design-join <<< 'bash "$S" note "still here"'
frun run --max-tokens 100000; fsays 'changed nothing' && [ "$(fsessions)" = 2 ]; yes $? "a note alone is not progress"
fresh plan design-join <<< 'exit 1'
frun run --max-tokens 100000; fsays 'failed twice' && [ "$(fsessions)" = 2 ]; yes $? "stops when the session fails twice"
fresh plan design-join <<< 'bash "$S" set-step plan x; echo "Background tasks still running 15s after the last turn; stopping them." >&2'
frun run --max-tokens 100000; fsays 'failed twice' && grep -q 'an agent was cut off' "$L"; yes $? "a session that cut off its agents counts as failed, although it exits 0"
fresh plan design-join <<< 'echo "Ignoring 84 permissions.allow entries: this workspace has not been trusted." >&2; sleep 30'
frun run --max-tokens 100000; fsays 'until you trust the folder' && [ "$(fsessions)" = 1 ]; yes $? "stops at once in a folder Claude Code does not trust"
fresh plan design-join <<< 'bash "$S" set-step plan "x$RANDOM"'
FAKE_NO_USAGE=1 frun run --max-tokens 100000; fsays "cap can't be kept" && [ "$(fsessions)" = 1 ]; yes $? "never goes on when token use is not recorded"
fresh plan design-join <<< ':'; fst usage budget 1 --approved-by Human >/dev/null; echo '{"type":"assistant","timestamp":"2999-01-01T00:00:00Z","message":{"id":"a","model":"m","usage":{"input_tokens":5}}}' > "$FK/t.jsonl"; fst usage sync "$FK/t.jsonl" >/dev/null
frun run --max-tokens 100000; fsays "project's token budget" && [ "$(fsessions)" = 0 ]; yes $? "starts no step once the project budget is reached"

fresh build build-fork <<< 'bash "$S" fail T-001 backend 3 docs/delivery/failures/T-001.md'
fst ticket add T-001 backend ms-1 "Auth API"; fst ticket status T-001 in_progress; fst ticket add T-002 frontend ms-1 "Auth screens" T-001
frun run --max-tokens 100000; fsays 'nothing can go on without you: T-001 (Auth API)' && [ "$(fsessions)" = 1 ]; yes $? "stops when a ticket is blocked and nothing else can proceed"
fst ticket add T-003 backend ms-1 "Other work"; [ "$(fst needs-human)" = "none" ]; yes $? "goes on while another ticket can proceed"
fresh build build-fork <<< 'bash "$S" ticket status T-001 done'
fst ticket add T-001 backend ms-1 "Auth API"; for s in in_progress in_review approved; do fst ticket status T-001 $s; done
frun run --max-tokens 100000 --until milestone; fsays 'every ticket of ms-1 is done' && [ "$(fsessions)" = 1 ]; yes $? "--until milestone stops when the milestone's tickets are done"

echo "factory.sh: one runner at a time"
fresh plan design-join <<< 'sleep 20'
( cd "$FP" && PATH="$FBIN:$PATH" CLAUDE_CONFIG_DIR="$FK/config" exec bash "$FS" run --max-tokens 100000 > "$FK/first.out" 2>&1 ) & fpid=$!
n=0; while [ ! -s "$FK/sessions" ] && [ $n -lt 100 ]; do sleep 0.1; n=$((n + 1)); done
frun run --max-tokens 5; [ $c -ne 0 ] && fsays 'already running here'; yes $? "refuses a second runner"
frun status; fsays 'Running since'; yes $? "status shows the running one"
frun stop; fsays 'after the current step'; frun stop; wait $fpid 2>/dev/null
grep -q 'it was interrupted' "$FK/first.out" && [ ! -e "$FP/.claude/delivery/factory.lock" ]; yes $? "a second stop ends the running step and releases the lock"
fresh plan planning <<< 'bash "$S" set-step plan g2'
( exit 0 ) & dead=$!; wait $dead; jq -nc --argjson p $dead '{pid: $p}' > "$FP/.claude/delivery/factory.lock"
frun run --max-tokens 100000; fsays 'gate g2' && grep -q 'recovered a stale lock' "$L"; yes $? "takes over the lock of a runner that died"

echo "autopilot: only the human decides"
fresh plan g2 <<< ':'
auto() { out=$(DELIVERY_AUTOPILOT=1 CLAUDE_PROJECT_DIR="$FP" bash "$FST" "$@" 2>&1); c=$?; }
before=$(jq -c .gates "$FP/.claude/delivery/state.json"); bad=0
auto approve g2 approve Human ok docs/delivery/PRD.md; [ $c -ne 0 ] || bad=1
auto approve-baseline Human ok docs/delivery/PRD.md; [ $c -ne 0 ] || bad=1
auto reject g2 revise Human no; [ $c -ne 0 ] || bad=1
auto cr-open g1 why --approved-by Human docs/delivery/PRD.md; [ $c -ne 0 ] || bad=1
auto usage budget 5 --approved-by Human; [ $c -ne 0 ] || bad=1
[ $bad -eq 0 ] && [ "$before" = "$(jq -c .gates "$FP/.claude/delivery/state.json")" ] && fsays 'records a human decision'; yes $? "approve, approve-baseline, reject, cr-open and usage budget are refused in autopilot"
auto wait "One or two?"; [ $c -eq 0 ]; yes $? "wait works in autopilot"
auto wait clear; [ $c -ne 0 ]; yes $? "the autopilot can't clear its own question"
hk() { out=$(printf '%s' "$2" | DELIVERY_AUTOPILOT="${3:-1}" CLAUDE_PROJECT_DIR="$FP" bash "$FP/.claude/hooks/$1" 2>&1); c=$?; }
hk guard-prod.sh "$(bash_json 'env -u DELIVERY_AUTOPILOT bash .claude/skills/deliver/scripts/delivery-state.sh approve g2 approve H ok docs')"; [ $c -eq 2 ]; yes $? "the hook blocks a command that lifts the autopilot rule"
hk guard-prod.sh "$(bash_json 'bash .claude/skills/deliver/scripts/delivery-state.sh note "approve g2 next"')"; [ $c -eq 0 ]; yes $? "ordinary state commands pass in autopilot"
hk guard-prod.sh "$(bash_json 'bash .claude/skills/deliver/scripts/delivery-state.sh approve g2 approve H ok docs')" 0; [ $c -eq 0 ]; yes $? "the human's approval works outside autopilot"
aj=$(jq -nc '{tool_name: "Agent", tool_input: {subagent_type: "backend-engineer"}}')
export DELIVERY_RUN_SOFT_LIMIT=10; echo '{"type":"assistant","timestamp":"2999-01-01T00:00:00Z","message":{"id":"b","model":"m","usage":{"input_tokens":50}}}' > "$FK/t2.jsonl"; fst usage sync "$FK/t2.jsonl" >/dev/null
hk guard-budget.sh "$aj"; [ $c -eq 2 ] && fsays '90% of its token cap'; yes $? "no new agent near the run's token cap"
export DELIVERY_RUN_SOFT_LIMIT=1000; hk guard-budget.sh "$aj"; [ $c -eq 0 ]; yes $? "agents start while the cap has room"
DELIVERY_RUN_DEADLINE=1; export DELIVERY_RUN_DEADLINE; hk guard-budget.sh "$aj"; [ $c -eq 2 ]; yes $? "no new agent after the time limit"
unset DELIVERY_RUN_SOFT_LIMIT DELIVERY_RUN_DEADLINE

echo "wait: a question for the human"
fresh plan design-join <<< ':'
FPROG=on fst wait "Free plan: 3 or 5 projects?" --options "3 | 5" >/dev/null
fst summary | grep -q 'Waiting for you (1): Free plan: 3 or 5 projects? \[3 | 5\]'; yes $? "summary shows the question and its options"
grep -q '^\*\*Waiting on:\*\* your answer: Free plan: 3 or 5 projects? (3 / 5)' "$FP/docs/delivery/PLAN.md"; yes $? "the progress board waits on the answer"
CLAUDE_PROJECT_DIR="$FP" bash "$FP/.claude/hooks/session-context.sh" <<< '{}' | grep -q 'your answer: Free plan'; yes $? "a new session starts with the question"
fst wait "Free plan: 3 or 5 projects?" >/dev/null; [ "$(fst wait list | wc -l | tr -d ' ')" = 1 ]; yes $? "the same question is recorded once"
fst wait "Second?" >/dev/null; fst wait clear 1; fst wait list | grep -q 'Second?' && [ "$(fst wait list | wc -l | tr -d ' ')" = 1 ]; yes $? "wait clear <n> removes one question"
fst wait clear; [ "$(fst needs-human)" = "none" ]; yes $? "wait clear removes all, and the run can go on"

echo "guard-context: a big agent is not continued"
fst ticket add T-001 backend ms-1 "Auth API"; fst agent set ticket:T-001 big1
mkdir -p "$FK/s1/subagents"; for a in "big1 150000" "small1 20000"; do set -- $a
  echo "{\"type\":\"assistant\",\"timestamp\":\"2999-01-01T00:00:00Z\",\"message\":{\"id\":\"$1\",\"model\":\"m\",\"usage\":{\"input_tokens\":$2}}}" > "$FK/s1/subagents/agent-$1.jsonl"
  fst usage sync "$FK/s1/subagents/agent-$1.jsonl" >/dev/null; done
sm() { jq -nc --arg to "$1" --argjson n "$2" '{tool_name: "SendMessage", tool_input: {to: $to, message: ("x" * $n)}}'; }
hk guard-context.sh "$(sm big1 2000)" 0; [ $c -eq 2 ] && fsays 'branch handover T-001'; yes $? "more work for a big agent is blocked, with the handover command"
hk guard-context.sh "$(sm big1 200)" 0; [ $c -eq 0 ]; yes $? "a short question to a big agent passes"
hk guard-context.sh "$(sm small1 2000)" 0; [ $c -eq 0 ]; yes $? "a small agent is continued"
hk guard-context.sh "$(sm nobody 2000)" 0; [ $c -eq 0 ]; yes $? "an agent without recorded usage is not blocked"
jq -e '[.hooks.PreToolUse[] | select(.matcher == "SendMessage") | .hooks[].command | select(test("guard-context"))] | length == 1' "$FP/.claude/settings.json" >/dev/null; yes $? "guard-context.sh is wired to SendMessage"

echo "fewer small tickets"
fresh build build-fork <<< ':'
fst ticket add T-001 backend ms-1 "Backend foundation" --type chore --paths "api/core/**"; fst ticket add T-002 backend ms-1 "Auth API" T-001 --paths "api/auth/**"
fst plan-check ms-1 | grep -q 'more follow-up work'; [ $? -ne 0 ]; yes $? "plan-check doesn't count foundation tickets as follow-up work"
fst ticket add T-003 backend ms-1 "Rename a script" --type chore --paths "api/x.ts"; fst ticket add T-004 backend ms-1 "Login fails" --type bug --of T-002 --severity P2 --paths "api/y.ts"
out=$(fst plan-check ms-1); c=$?; fsays '1 chores and 1 bugs, 1 features' && [ $c -eq 0 ]; yes $? "plan-check warns, without failing, when chores and bugs outnumber features"
out=$(fst ticket add T-005 backend ms-1 "Nit" --type bug --of T-002 --severity P3 2>&1); c=$?; [ $c -ne 0 ] && fsays 'ticket polish backend ms-1'; yes $? "a P3 finding is refused as a ticket of its own"
fst ticket polish backend ms-1 "Spacing | off" >/dev/null; out=$(fst ticket polish backend ms-1 "Label typo"); fsays 'T-005 (backend polish, ms-1): 2 finding'; yes $? "P3 findings of one role and milestone share one polish ticket"
fst ticket polish frontend ms-1 "Icon size" | grep -q '^T-006 (frontend polish'; yes $? "another role gets its own polish ticket"
fst ticket status T-005 ready; fst ticket status T-005 in_progress; out=$(fst ticket polish backend ms-1 "Late" 2>&1); c=$?; [ $c -ne 0 ] && fsays "next milestone"; yes $? "a polish ticket that is being built takes no new findings"
unset FAKE_TOKENS FK
