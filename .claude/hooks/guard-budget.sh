#!/usr/bin/env bash
# PreToolUse (Agent|Task|SendMessage): no new or continued agent work once the token budget is reached.
# The budget is the one the human approved (`delivery-state.sh usage budget`), else DELIVERY_TOKEN_BUDGET (0 = none).
# It first brings the usage ledger up to date from this session's transcript, so the check counts the orchestrator
# and every finished agent with the provider-reported numbers. Applies only while a delivery run exists.
# In autopilot (factory.sh) it also keeps the runner's own limits: no new agent work above 90% of the run's token cap
# (DELIVERY_RUN_SOFT_LIMIT, a ledger total) or after its time limit (DELIVERY_RUN_DEADLINE, epoch seconds).
DL_INPUT="$(cat)"
. "$(dirname "$0")/lib.sh"
dl_has_jq || exit 0
[ -f "$DL_STATE" ] || exit 0
budget_set() {
  local u="$DL_ROOT/.claude/delivery/usage.json" v=""
  [ -f "$u" ] && v=$(jq -r '.budget.tokens // empty' "$u" 2>/dev/null)
  [ -n "$v" ] || v="${DELIVERY_TOKEN_BUDGET:-0}"
  case "$v" in ''|*[!0-9]*|0) return 1 ;; esac
  return 0
}
autopilot=0; [ "${DELIVERY_AUTOPILOT:-0}" = "1" ] && autopilot=1
end_turn="Start and continue no more agents: let the running ones finish, record their results in the run state, and end your turn. The runner tells the human."
if [ "$autopilot" -eq 1 ] && [ "${DELIVERY_RUN_DEADLINE:-0}" -gt 0 ] 2>/dev/null && [ "$(date +%s)" -ge "$DELIVERY_RUN_DEADLINE" ]; then
  dl_block "Blocked: the autopilot's time limit is reached." "$end_turn"
fi
budget_set || [ "$autopilot" -eq 1 ] || exit 0
t=$(dl_json '.transcript_path // empty')
if [ -n "$t" ] && [ -f "$t" ]; then out=$(bash "$DL_STATE_SH" usage sync "$t" 2>/dev/null); rc=$?
else out=$(bash "$DL_STATE_SH" usage check 2>/dev/null); rc=$?; fi
if [ "$autopilot" -eq 1 ]; then
  used=$(printf '%s\n' "$out" | awk '/^total tokens:/ {print $3; exit}')
  if [ "$rc" -eq 4 ]; then dl_block "Blocked: the project's token budget is reached." "$end_turn"; fi
  if [ "${DELIVERY_RUN_SOFT_LIMIT:-0}" -gt 0 ] 2>/dev/null && [ "${used:-0}" -ge "$DELIVERY_RUN_SOFT_LIMIT" ]; then
    dl_block "Blocked: this autopilot run has used 90% of its token cap; the rest is kept for the work already running." "$end_turn"
  fi
fi
[ "$rc" -eq 4 ] || exit 0
dl_block "Blocked: the token budget is reached ($(printf '%s' "$out" | grep '^total tokens' | head -n 1))." \
  "This is a major decision (decision-policy): stop and ask the human with AskUserQuestion. Options: raise the budget (once they approve, run: delivery-state.sh usage budget <tokens> --approved-by \"<name>\"), switch to DELIVERY_PROFILE=lean, or pause the run. Show 'delivery-state.sh usage summary' so they see where the tokens went."
