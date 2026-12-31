#!/usr/bin/env bash
# PreToolUse (SendMessage): a big agent is not continued with more work (cost.md §3 rule 5). Every call an agent makes
# re-reads its whole context, so above DELIVERY_FRESH_CONTEXT tokens (default 100000) a correction round goes to a fresh
# agent with the handover. A short message (under 600 characters: one question, "commit your work") always goes through.
# The context size comes from the usage ledger (recorded when the agent last stopped); an unknown agent is not blocked.
DL_INPUT="$(cat)"
. "$(dirname "$0")/lib.sh"
dl_has_jq || exit 0
[ -f "$DL_STATE" ] || exit 0
to=$(dl_json '.tool_input.to // empty')
[ -n "$to" ] || exit 0
len=$(dl_json '.tool_input.message // "" | if type == "string" then . else tojson end | length')
[ "${len:-0}" -ge 600 ] || exit 0
line=$(bash "$DL_STATE_SH" usage context "$to" 2>/dev/null) || exit 0
case "$line" in *"-> fresh") ;; *) exit 0 ;; esac
key=$(dl_state --arg id "$to" '(.agents // {}) | to_entries[] | select(.value == $id) | .key' | head -n 1)
case "$key" in ticket:*) free="bash .claude/skills/deliver/scripts/delivery-state.sh branch handover ${key#ticket:}" ;; *) free="" ;; esac
dl_block "Blocked: this agent is too big to continue with more work. ${line}" \
  "Start a fresh agent of the same type with the HANDOVER block (cost.md §3 rule 5): the original brief, its last return block, the open findings and the diff stat." \
  "${free:+First free its branch: ${free} (if it refuses because of uncommitted work, send the old agent one short message: commit your work on the branch and stop). }Then save the new id with 'agent set'." \
  "A single question under 600 characters may still go to this agent."
