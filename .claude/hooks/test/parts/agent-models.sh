# Every agent's model and effort: set, valid, and the same in cost.md §2 and the README's team table
# Only in the kit itself: a project may choose other models, and its README is its own.
AM_README="$KIT/../README.md"
if grep -q '^## The agent team' "$AM_README" 2>/dev/null; then
  AM_COST="$REPO/.claude/skills/deliver/references/cost.md"; am_bad=""; am_doc=""; am_readme=""
  for f in "$REPO"/.claude/agents/*.md; do
    a=$(basename "$f" .md); [ "$a" = orchestrator ] && continue      # runs on the model of the session
    m=$(sed -n '2,/^---$/s/^model: *//p' "$f"); e=$(sed -n '2,/^---$/s/^effort: *//p' "$f")
    case "$m/$e" in opus/medium|opus/high|sonnet/medium|sonnet/high|haiku/medium) ;; *) am_bad="$am_bad $a($m/$e)" ;; esac
    grep -E "^\| \*\*$m\*\* \| $e \|" "$AM_COST" | grep -qE "[| ]$a(,| \|)" || am_doc="$am_doc $a"
    grep -E "^\|[^|]*\|[^|]*[ ]$a [^|]*\|" "$AM_README" | grep -qE "\| (\*\*)?$m(\*\*)?, $e \|" || am_readme="$am_readme $a"
  done
  [ -z "$am_bad" ]; yes $? "every agent names a current model alias and an effort${am_bad:+:$am_bad}"
  [ -z "$am_doc" ]; yes $? "cost.md §2 lists every agent under its own model and effort${am_doc:+:$am_doc}"
  [ -z "$am_readme" ]; yes $? "the README's team table shows every agent's model and effort${am_readme:+:$am_readme}"
  ! grep -lE '^model: *(fable|claude-)' "$REPO"/.claude/agents/*.md >/dev/null; yes $? "no agent is pinned to one version or to a model that can cost extra"
fi
