#!/usr/bin/env bash
# factory.sh: the autopilot. Keeps a delivery run going between your approvals, inside a token cap you set.
# It starts one fresh headless Claude Code session per step (claude -p "/deliver resume …"), so the orchestrator never
# carries old context along, and stops with a clear reason as soon as the run needs you. It never approves anything:
# DELIVERY_AUTOPILOT=1 makes delivery-state.sh refuse every command that records a human decision.
# The permission rules of .claude/settings.json and all guard hooks apply; whatever is not pre-approved is refused.
# How it works, what it stops for, limits: .claude/skills/deliver/references/factory.md. Needs jq and claude. Bash 3.2+.
#
#   factory.sh run --max-tokens <n> [--until gate|milestone] [--hours <n>]
#   factory.sh status
#   factory.sh stop          after the current step; a second `stop` (or Ctrl-C in its terminal) ends the step now
#
# Environment (all optional): DELIVERY_NOTIFY_CMD (a shell command run at every stop; the message is $1),
#   DELIVERY_POLL_SECONDS (how often the token use of a running step is checked, default 60),
#   DELIVERY_RETRY_SECONDS (pause after a failed session, default 60),
#   DELIVERY_AGENT_WAIT_MINUTES (how long a session waits for its agents after its last turn, default 120).
set -uo pipefail

HERE=$(cd "$(dirname "$0")" && pwd -P)
ROOT=$(cd "$HERE/../../../.." && pwd -P)
# From an agent's worktree, work on the main checkout: the run state lives there.
common=$(git -C "$ROOT" rev-parse --path-format=absolute --git-common-dir 2>/dev/null || true)
case "$common" in */.git) [ -f "${common%/.git}/.claude/skills/deliver/scripts/factory.sh" ] && ROOT="${common%/.git}" ;; esac
cd "$ROOT" || exit 1
export CLAUDE_PROJECT_DIR="$ROOT"

DIR=".claude/delivery"; STATE="$DIR/state.json"; LOG="$DIR/factory.log"
LOCK="$DIR/factory.lock"; STOP="$DIR/factory.stop"; OUT="$DIR/factory-last.json"; ERR="$DIR/factory-last.err"
STATE_SH=".claude/skills/deliver/scripts/delivery-state.sh"
PROMPT="/deliver resume. Autopilot: nobody is at the keyboard. Follow .claude/skills/deliver/references/factory.md: do the next step of the run only, then end your turn. Write every command out plainly, for example: bash .claude/skills/deliver/scripts/delivery-state.sh summary. A command with a shell variable (S=...; bash \$S) or \$(...) is refused, because only pre-approved commands run. A refusal is about that one command: Bash still works, so write it plainly and go on."

die() { echo "factory: $*" >&2; exit 1; }
now() { date -u +%Y-%m-%dT%H:%M:%SZ; }
number() { case "${1:-}" in ''|*[!0-9]*) return 1 ;; esac; [ "$1" -gt 0 ]; }
human() { awk -v n="$1" 'BEGIN { if (n >= 1000000) printf "%.1fM", n / 1000000; else if (n >= 1000) printf "%.1fk", n / 1000; else printf "%d", n }'; }
state() { bash "$STATE_SH" "$@"; }
log() { mkdir -p "$DIR"; printf '%s %s\n' "$(now)" "$*" >> "$LOG"; }
total() { state usage check 2>/dev/null | awk '/^total tokens:/ {print $3; exit}'; }
position() { jq -r '"\(.lane)/\(.step)"' "$STATE"; }
# fingerprint: the run state without the parts that change when nothing moved forward
fingerprint() { jq -cS 'del(.updated_at, .notes, .agents)' "$STATE" | cksum; }

# ---- the lock: one runner per project ---------------------------------------------------------------------------
lock_pid() { [ -f "$LOCK" ] && jq -r '.pid // empty' "$LOCK" 2>/dev/null; }
lock_alive() { # the recorded pid runs and is a factory.sh (a pid can be reused by another program)
  local p; p=$(lock_pid); [ -n "$p" ] && kill -0 "$p" 2>/dev/null && ps -p "$p" -o command= 2>/dev/null | grep -q 'factory\.sh'
}
lock_take() { # lock_take <json>: atomic (a hard link fails when the lock exists); a dead runner's lock is replaced
  local tmp="$LOCK.$$"
  printf '%s\n' "$1" > "$tmp"
  if ! ln "$tmp" "$LOCK" 2>/dev/null; then
    if lock_alive; then rm -f "$tmp"; return 1; fi
    log "recovered a stale lock (its runner is gone)"
    rm -f "$LOCK"
    ln "$tmp" "$LOCK" 2>/dev/null || { rm -f "$tmp"; return 1; }
  fi
  rm -f "$tmp"
}

notify() {
  if command -v osascript >/dev/null 2>&1; then
    osascript -e 'on run argv' -e 'display notification (item 1 of argv) with title "Delivery autopilot"' -e 'end run' "$1" >/dev/null 2>&1 || true
  fi
  [ -z "${DELIVERY_NOTIFY_CMD:-}" ] || bash -c "$DELIVERY_NOTIFY_CMD" notify "$1" >/dev/null 2>&1 || true
}

# ---- one step: a fresh headless session ---------------------------------------------------------------------------
CHILD=""; END=""
end_child() { # ends the session; Claude Code exits on TERM, after its SessionEnd hook has recorded the tokens
  local n=0
  { [ -n "$CHILD" ] && kill -0 "$CHILD" 2>/dev/null; } || return 0
  kill -TERM "$CHILD" 2>/dev/null
  while kill -0 "$CHILD" 2>/dev/null && [ "$n" -lt 30 ]; do sleep 1; n=$((n + 1)); done
  kill -KILL "$CHILD" 2>/dev/null || true
}
sync_session() { # adds what the session and its agents used so far to the ledger
  local f
  for f in "${CLAUDE_CONFIG_DIR:-$HOME/.claude}"/projects/*/"$1".jsonl; do
    [ ! -f "$f" ] || state usage sync "$f" >/dev/null 2>&1 || true
  done
}
# run_session: starts the session and watches it. Sets END when the runner itself ended it: cap | trust.
run_session() {
  local id waited=0 poll="${DELIVERY_POLL_SECONDS:-60}" used
  number "$poll" || poll=60
  id=$(uuidgen 2>/dev/null || cat /proc/sys/kernel/random/uuid) || die "uuidgen is missing"
  id=$(printf '%s' "$id" | tr '[:upper:]' '[:lower:]'); END=""
  (
    # A runner started from inside a Claude Code session must not pass that session's identity on.
    unset CLAUDECODE AI_AGENT CLAUDE_PID CLAUDE_EFFORT CLAUDE_CODE_SESSION_ID CLAUDE_CODE_CHILD_SESSION CLAUDE_CODE_ENTRYPOINT \
      CLAUDE_CODE_MESSAGING_SOCKET CLAUDE_CODE_MESSAGING_TOKEN CLAUDE_CODE_SESSION_ATTENDED CLAUDE_CODE_CHILD_NOTES_DIR
    # Without this, claude -p stops background agents 10 minutes after its last turn and still reports success.
    export CLAUDE_CODE_PRINT_BG_WAIT_CEILING_MS=$(( WAIT_MINUTES * 60000 ))
    export DELIVERY_AUTOPILOT=1 DELIVERY_RUN_SOFT_LIMIT="$SOFT" DELIVERY_RUN_DEADLINE="$DEADLINE"
    exec claude -p "$PROMPT" --agent orchestrator --permission-mode dontAsk --permission-prompts none \
      --session-id "$id" --output-format json
  ) < /dev/null > "$OUT" 2> "$ERR" &
  CHILD=$!
  while kill -0 "$CHILD" 2>/dev/null; do
    sleep 1 & wait $! 2>/dev/null   # `wait` lets a stop signal through at once
    waited=$((waited + 1))
    if grep -q 'has not been trusted' "$ERR" 2>/dev/null; then END="trust"; end_child; break; fi
    if [ $((waited % poll)) -eq 0 ]; then
      sync_session "$id"; used=$(total)
      if [ "${used:-0}" -ge "$HARD" ]; then END="cap"; end_child; break; fi
    fi
  done
  wait "$CHILD" 2>/dev/null; RC=$?
  CHILD=""
  sync_session "$id"
}
session_ok() { # exit 0, a result that is not an error, and no agent cut off by the wait limit
  [ "$RC" -eq 0 ] && jq -e '(.is_error // false) | not' "$OUT" >/dev/null 2>&1 && ! grep -q 'Background tasks still running' "$ERR"
}
failure_kind() { # a short cause for the log, never the session's text
  if grep -q 'Background tasks still running' "$ERR" 2>/dev/null; then echo "an agent was cut off after ${WAIT_MINUTES} minutes"
  else jq -r --arg rc "$RC" 'if .api_error_status then "API status \(.api_error_status)" else "exit \($rc)" end' "$OUT" 2>/dev/null || echo "exit $RC"; fi
}

# ---- run ----------------------------------------------------------------------------------------------------------
finish() { # finish <short reason for the log> <message for the human>
  trap - INT TERM HUP
  end_child
  local used; used=$(( $(total) - BASE )); [ "$used" -ge 0 ] || used=0
  log "stopped after $STEPS step(s), $used tokens: $1"
  [ "$(lock_pid)" = "$$" ] && rm -f "$LOCK"
  rm -f "$STOP"
  echo; echo "The autopilot stopped: $2"
  echo "It ran $STEPS step(s) and used $(human "$used") of $(human "$CAP") tokens. Position: $(position)."
  notify "$2"
  exit 0
}
# stop_check: calls finish when the next step must not start
stop_check() {
  local need kind text used
  [ "$(lock_pid)" = "$$" ] || finish "lost the lock" "another autopilot took over this project."
  [ ! -f "$STOP" ] || finish "stop requested" "you asked it to stop."
  need=$(state needs-human) || finish "the run state is unreadable" "the run state can't be read. Run: bash $STATE_SH summary"
  kind=${need%%	*}; text=${need#*	}
  case "$kind" in
    done) finish "the run is complete" "the run is complete." ;;
    gate) finish "waiting at gate $text" "gate $text needs your decision. Open claude in this project and run /deliver resume." ;;
    question) finish "a question waits for the human" "a question needs your answer: $text Open claude in this project and run /deliver resume." ;;
    stuck) finish "stuck tickets" "nothing can go on without you: $text. The failure reports are in docs/delivery/failures/. Open claude and run /deliver resume." ;;
  esac
  if [ "$UNTIL" = "milestone" ] && jq -e '.milestone as $m | .lane == "build" and ([.tickets[] | select(.milestone == $m and .status != "cancelled")] as $t
       | ($t | length) > 0 and all($t[]; .status | IN("done", "verified")))' "$STATE" >/dev/null; then
    finish "every ticket of the milestone is done" "every ticket of $(jq -r .milestone "$STATE") is done and merged. Next: the end-of-milestone checks."
  fi
  used=$(total)
  [ "${used:-0}" -lt "$SOFT" ] || finish "token cap" "the token cap is reached: $(human $((used - BASE))) of $(human "$CAP") used (no new step starts above 90%)."
  [ "$DEADLINE" -eq 0 ] || [ "$(date +%s)" -lt "$DEADLINE" ] || finish "time limit" "the time limit of $HOURS hour(s) is reached."
  state usage check >/dev/null 2>&1; [ $? -ne 4 ] || finish "project token budget" "the project's token budget is reached. Raising it is your decision: /deliver resume."
}

cmd_run() {
  CAP=""; UNTIL="gate"; HOURS=0; STEPS=0
  while [ $# -gt 0 ]; do
    [ $# -ge 2 ] || die "option $1 needs a value"
    case "$1" in
      --max-tokens) CAP="$2" ;; --until) UNTIL="$2" ;; --hours) HOURS="$2" ;;
      *) die "unknown option: $1 (run --max-tokens <n> [--until gate|milestone] [--hours <n>])" ;;
    esac
    shift 2
  done
  [ "${DELIVERY_AUTOPILOT:-0}" != "1" ] || die "the autopilot can't start another autopilot"
  [ -n "$CAP" ] || die "--max-tokens is required: how many tokens may this run use? For example: factory.sh run --max-tokens 50000000"
  number "$CAP" || die "--max-tokens must be a whole number above 0"
  case "$UNTIL" in gate|milestone) ;; *) die "--until is gate or milestone" ;; esac
  [ "$HOURS" = "0" ] || number "$HOURS" || die "--hours must be a whole number above 0"
  command -v jq >/dev/null 2>&1 || die "jq is required"
  command -v claude >/dev/null 2>&1 || die "Claude Code (claude) is not on the PATH"
  [ -f "$STATE" ] || die "no run here yet: start it with /deliver"
  WAIT_MINUTES="${DELIVERY_AGENT_WAIT_MINUTES:-120}"; number "$WAIT_MINUTES" || WAIT_MINUTES=120
  RETRY="${DELIVERY_RETRY_SECONDS:-60}"; case "$RETRY" in ''|*[!0-9]*) RETRY=60 ;; esac

  # The cap counts from here, so bring the ledger up to date first: earlier sessions are not this run's use.
  state usage sync --all >/dev/null 2>&1 || true
  BASE=$(total); BASE=${BASE:-0}
  HARD=$((BASE + CAP)); SOFT=$((BASE + CAP * 9 / 10)); DEADLINE=0
  [ "$HOURS" = "0" ] || DEADLINE=$(( $(date +%s) + HOURS * 3600 ))
  lock_take "$(jq -nc --argjson p $$ --arg t "$(now)" --argjson c "$CAP" --argjson b "$BASE" --arg u "$UNTIL" --argjson h "$HOURS" \
    '{pid: $p, started: $t, max_tokens: $c, start_total: $b, until: $u, hours: $h}')" \
    || die "an autopilot is already running here (pid $(lock_pid)). See: factory.sh status"
  rm -f "$STOP"
  trap 'finish "interrupted" "it was interrupted. What was finished is saved; the next run picks up from there."' INT TERM HUP
  if command -v caffeinate >/dev/null 2>&1; then caffeinate -i -w $$ >/dev/null 2>&1 & fi   # ends with this process
  log "started: cap $CAP tokens, until $UNTIL, hours $HOURS"
  echo "Autopilot started (cap $(human "$CAP") tokens, until $UNTIL). Log: $LOG. Stop it with: bash .claude/skills/deliver/scripts/factory.sh stop"

  local failed=0 idle=0 before t0 t1 at result refused started
  while :; do
    stop_check
    before=$(fingerprint); t0=$(total); at=$(position); started=$(date +%s); STEPS=$((STEPS + 1))
    echo "Step $STEPS: $at …"
    run_session
    t1=$(total); refused=$(jq -r '(.permission_denials // []) | length' "$OUT" 2>/dev/null); result="ok"
    if [ -n "$END" ]; then result="ended by the runner ($END)"
    elif ! session_ok; then result="failed ($(failure_kind))"
    elif [ "$(fingerprint)" = "$before" ]; then result="no change"; fi
    log "step $STEPS $at -> $(position) tokens $((t1 - t0)) seconds $(( $(date +%s) - started )) refused-commands ${refused:-0} result: $result"
    echo "  $result, $(human $((t1 - t0))) tokens; now at $(position)"
    case "$END" in
      cap) finish "token cap during a step" "the token cap was reached during a step, so the step was ended. Unfinished work is still in its worktree." ;;
      trust) finish "the folder is not trusted" "Claude Code ignores this project's permission rules until you trust the folder: run claude here once, accept the question, then start the autopilot again." ;;
    esac
    case "$result" in
      failed*)
        failed=$((failed + 1))
        [ "$failed" -lt 2 ] || finish "the session failed twice" "the session failed twice in a row: $(failure_kind). Details: $OUT and $ERR"
        [ ! -f "$STOP" ] || continue
        sleep "$RETRY" & wait $! ;;
      *)
        failed=0
        # The cap can only be kept while token use is recorded: never go on blind.
        [ "$t1" -gt "$t0" ] || finish "no token use was recorded" "the last step recorded no token use, so the cap can't be kept. Check: bash $STATE_SH usage summary"
        if [ "$result" = "no change" ]; then
          idle=$((idle + 1))
          [ "$idle" -lt 2 ] || finish "two steps changed nothing" "two steps in a row changed nothing.$([ "${refused:-0}" -eq 0 ] || echo " The last one had $refused command(s) refused because they are not pre-approved (permission_denials in $OUT).") Open claude and run /deliver resume to see what holds it up."
        else idle=0; fi ;;
    esac
  done
}

cmd_status() {
  if lock_alive; then
    local used; used=$(( $(total) - $(jq -r '.start_total' "$LOCK") ))
    echo "Running since $(jq -r '.started' "$LOCK") (pid $(lock_pid)): $(human "$used") of $(human "$(jq -r '.max_tokens' "$LOCK")") tokens used, until $(jq -r '.until' "$LOCK")."
    [ ! -f "$STOP" ] || echo "A stop is requested: it ends after the current step."
  else echo "Not running."; fi
  if [ -f "$STATE" ]; then echo "Position: $(position). Needs you: $(state needs-human | tr '\t' ' ')."; fi
  [ ! -f "$LOG" ] || { echo "Last entries of $LOG:"; tail -n 5 "$LOG"; }
}

cmd_stop() {
  lock_alive || { echo "Not running."; return 0; }
  if [ -f "$STOP" ]; then kill -TERM "$(lock_pid)" 2>/dev/null; echo "Ending the running step now."
  else : > "$STOP"; echo "It stops after the current step. To end the step now, run stop again."; fi
}

sub="${1:-help}"; shift || true
case "$sub" in
  run) cmd_run "$@" ;;
  status) cmd_status ;;
  stop) cmd_stop ;;
  *) sed -n '2,17p' "$0" | sed 's/^# \{0,1\}//'; [ "$sub" = "help" ] || exit 1 ;;
esac
