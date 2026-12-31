#!/usr/bin/env bash
# SessionStart (startup|resume|compact): puts the delivery run state into context so the orchestrator can resume.
DL_INPUT="$(cat)"
. "$(dirname "$0")/lib.sh"

if ! dl_has_jq; then
  echo "Delivery kit: jq is not installed, so the delivery hooks are inactive. Ask the user to install jq."
  exit 0
fi
KJ="$CLAUDE_PROJECT_DIR/.claude/kit.json"   # written by kit-upgrade.sh
[ -f "$KJ" ] && jq -r 'select(.commit) | "Kit: \(.commit[0:7]) of \(.date // "unknown date")"' "$KJ" 2>/dev/null
[ -f "$DL_STATE" ] || exit 0

echo "## Delivery run (digest; the full checklist is the progress board at the top of docs/delivery/PLAN.md)"
# keep the board current, then lead with where the run is and what it waits on
if ! bash "$DL_STATE_SH" progress --check >/dev/null 2>&1; then bash "$DL_STATE_SH" progress >/dev/null 2>&1 || true; fi
bash "$DL_STATE_SH" progress --print 2>/dev/null | grep -E '^\*\*(Now|Waiting on|Done):' || true
# long lines (rounds, notes) are cut: this text is re-read on every call of the session
bash "$DL_STATE_SH" summary 2>/dev/null | cut -c1-300 || echo "(state unreadable; run: bash .claude/skills/deliver/scripts/delivery-state.sh summary)"
notes=$(dl_state '(.notes // [])[-3:][] | "- \(.ts[0:16] | sub("T"; " ")) \(.text[0:180])"' 2>/dev/null)
[ -n "$notes" ] && printf 'Recent notes:\n%s\n' "$notes"
CM="$CLAUDE_PROJECT_DIR/docs/CODEMAP.md"
if [ -f "$CM" ]; then
  built=$(sed -n '1s/.*built-from: *\([0-9a-f]\{7,40\}\).*/\1/p' "$CM")
  if [ -n "$built" ] && head=$(git -C "$CLAUDE_PROJECT_DIR" rev-parse HEAD 2>/dev/null) && [ "${head#"$built"}" = "$head" ]; then
    # only code counts: committing the map itself (docs/) or kit files (.claude/) does not make it stale
    changed=$(git -C "$CLAUDE_PROJECT_DIR" diff --name-only "$built" HEAD -- . ':(exclude)docs' ':(exclude).claude' 2>/dev/null | grep -c . || true)
    [ "${changed:-0}" -gt 0 ] && echo "CODEMAP: stale since $built ($changed code file(s) changed); the docs-writer updates only the changed modules at the next milestone."
  fi
fi
case "$(dl_gate_status g2)" in
  approved|invalidated) echo "Coding: approved at g2." ;;
  *) echo "Coding: NOT approved. Only documents and contracts may be written until the human approves g2 (guard-coding.sh)." ;;
esac
echo "Profile: ${DELIVERY_PROFILE:-standard} · max parallel agents: ${DELIVERY_MAX_PARALLEL:-5} · review rounds: ${DELIVERY_MAX_ROUNDS:-2} · token budget: ${DELIVERY_TOKEN_BUDGET:-0} (0 = none; an approved 'usage budget' overrides it). Token use is recorded automatically from the transcripts (record-usage.sh); see: delivery-state.sh usage summary."
L="$CLAUDE_PROJECT_DIR/docs/delivery/LESSONS.md"
[ -f "$L" ] && echo "Lessons: $(grep -c '^- \[' "$L" 2>/dev/null || echo 0) lines in docs/delivery/LESSONS.md (pass the role's lines in briefs; never read the file whole)."
echo "Memory: files, not this conversation (.claude/skills/deliver/references/memory.md). Saved agent ids may be unreachable after a restart: respawn with the brief + last return block."
echo "Cheapest way to continue after a gate or a milestone: /clear, then /deliver resume (cost.md §3 rule 10)."
echo "Resume with /deliver resume. Before acting, re-read the current step in .claude/skills/deliver/references/workflow.md. Never redo approved gates."
exit 0
