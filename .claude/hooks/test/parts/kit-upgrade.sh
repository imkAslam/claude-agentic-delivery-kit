# Upgrading a project's kit (deliver/scripts/kit-upgrade.sh): a small fake kit repository with two versions, and a
# project that started from the first one. Sourced by ../run.sh.
echo
echo "kit-upgrade.sh: a project gets the new kit and keeps its own edits"
UK="$TMP/up-kit"; UP="$TMP/up-project"; US=.claude/skills/deliver/scripts; ug() { git -C "$1" -c user.email=t@t -c user.name=t "${@:2}"; }
ucommit() { ug "$1" add -A && ug "$1" commit -qm "$2"; }
up() { out=$(TMPDIR="$TMP" bash "$UK/$US/kit-upgrade.sh" "$@" 2>&1); c=$?; }
uhas() { printf '%s\n' "$out" | grep -qF -- "$1"; }
usnap() { (cd "$UP" && git rev-parse HEAD && git status --porcelain && git ls-files | xargs shasum) 2>/dev/null; }   # to prove that nothing changed

# the kit, version 1
mkdir -p "$UK/.claude/hooks/test" "$UK/.claude/rules" "$UK/.claude/agents" "$UK/.claude/skills"
cp -R "$KIT/skills/deliver" "$UK/.claude/skills/"
printf '#!/usr/bin/env bash\necho "passed: 1  failed: 0"\n' > "$UK/.claude/hooks/test/run.sh"
printf 'one\ntwo\nthree\nfour\nfive\nsix\nseven\n' > "$UK/.claude/rules/shared.md"
echo "v1" > "$UK/.claude/rules/plain.md"; echo "old" > "$UK/.claude/rules/dropped.md"; echo "agent" > "$UK/.claude/agents/a.md"; echo "# Kit" > "$UK/CLAUDE.md"
cat > "$UK/.claude/settings.json" <<'JSON'
{ "agent": "orchestrator", "env": { "MAX": "3", "PARALLEL": "3" }, "permissions": { "allow": ["Bash(ls:*)"] },
  "hooks": { "PreToolUse": [ { "matcher": "Bash", "hooks": [ { "type": "command", "command": "gate.sh", "timeout": 900 } ] } ] } }
JSON
git init -q "$UK"; ucommit "$UK" "feat(kit): version one"
# the project: version 1, its own edits, a run with an approved plan and no ticket files
mkdir -p "$UP/docs/delivery" "$UP/app"; cp -R "$UK/.claude" "$UK/CLAUDE.md" "$UP/"; git init -q "$UP"; git -C "$UP" config user.email t@t; git -C "$UP" config user.name t
sed -i.bak 's/^one$/one (project rule)/' "$UP/.claude/rules/shared.md"; rm -f "$UP/.claude/rules/shared.md.bak"
jq '.env.PARALLEL = "10" | .env.OWN = "1" | .permissions.allow += ["Bash(mytool:*)"] | .hooks.PreToolUse[0].hooks[0].timeout = 3600
  | .hooks.Stop = [{hooks: [{type: "command", command: "own.sh"}]}]' "$UP/.claude/settings.json" > "$TMP/s.json" && mv "$TMP/s.json" "$UP/.claude/settings.json"
echo '{"roles": {"backend": {"enabled": true, "paths": ["app/**"]}}}' > "$UP/.claude/project.json"
printf '.claude/delivery/\n' > "$UP/.gitignore"; echo "x = 1" > "$UP/app/main.py"
cat > "$UP/docs/delivery/PLAN.md" <<'MD'
# Delivery plan

## Tickets
### T-001 · backend · Auth API  (feature, L, ms-1)
Scope: sign up and sign in, see [the design](DESIGN.md#auth) and [tests](#test-cases).

```text
### T-999 · not a ticket
```
Checklist: [ ] sign up [ ] sign in

### T-002 · backend · Orders API
Scope: orders.

## Test cases
TC-1 sign in
MD
ust() { (cd "$UP" && DELIVERY_PROGRESS=off CLAUDE_PROJECT_DIR="$UP" bash "$UP/$US/delivery-state.sh" "$@") >/dev/null 2>&1; }
ust init; ust milestone ms-1; ust ticket add T-001 backend ms-1 "Auth API"; ust ticket add T-002 backend ms-1 "Orders API"; ust ticket add T-003 backend ms-1 "Older ticket"
mkdir -p "$UP/docs/delivery/tickets"; printf '# T-002 orders, the older file\n' > "$UP/docs/delivery/tickets/T-002.md"
ust approve g2 approve Human ok docs/delivery/PLAN.md docs/delivery/tickets/T-002.md
ucommit "$UP" "chore: start"

# the kit, version 2
printf 'one\ntwo\nthree\nfour\nfive\nsix\nseven (new kit)\n' > "$UK/.claude/rules/shared.md"
echo "v2" > "$UK/.claude/rules/plain.md"; rm "$UK/.claude/rules/dropped.md"; echo "new" > "$UK/.claude/rules/added.md"
jq '.env.MAX = "2" | .env.NEW = "x" | .permissions.deny = ["Bash(sudo:*)"] | .hooks.PreToolUse[0].hooks += [{type: "command", command: "new-guard.sh"}]' "$UK/.claude/settings.json" > "$TMP/s.json" && mv "$TMP/s.json" "$UK/.claude/settings.json"
ucommit "$UK" "feat(kit): a second rule"; echo "not committed" > "$UK/.claude/rules/plain.md"

up "$TMP"; [ $c -eq 1 ] && uhas "is not"; yes $? "refuses a folder that is not a kit project"
before=$(usnap); up "$UP" --dry-run
[ $c -eq 0 ] && uhas "Dry run" && uhas "removed: 1" && uhas "2 ticket file(s) would be created" && uhas "New: a second rule" && [ "$before" = "$(usnap)" ]; yes $? "--dry-run prints the report and changes nothing"
echo "edit" >> "$UP/.claude/rules/plain.md"; up "$UP"; [ $c -eq 1 ] && uhas ".claude/rules/plain.md"; yes $? "refuses when kit files have uncommitted changes, and names them"
git -C "$UP" checkout -q .claude/rules/plain.md
ust ticket status T-001 in_progress; up "$UP"; [ $c -eq 1 ] && uhas "a run looks active" && uhas "T-001 (Auth API)"; yes $? "refuses while a ticket changed in the last 60 minutes"
up "$UP" --even-if-active; [ $c -eq 2 ]; yes $? "--even-if-active needs a reason"

echo "app work" >> "$UP/app/main.py"; echo "staged" > "$UP/app/staged.py"; git -C "$UP" add app/staged.py
printf '#!/usr/bin/env bash\necho "  FAIL broken"; echo "passed: 0  failed: 1"; exit 1\n' > "$UK/.claude/hooks/test/run.sh"; ug "$UK" add .claude/hooks; ug "$UK" commit -qm "test: broken"
before=$(usnap); up "$UP" --even-if-active "test"; [ $c -eq 1 ] && uhas "FAIL broken" && [ "$before" = "$(usnap)" ]; yes $? "stops with nothing changed when the kit's own tests fail on the upgraded copy"
printf '#!/usr/bin/env bash\necho "passed: 2  failed: 0"\n' > "$UK/.claude/hooks/test/run.sh"; ug "$UK" add .claude/hooks; ug "$UK" commit -qm "test: fixed"
mkdir -p "$UP/.git/hooks"; printf '#!/bin/sh\necho "hook says no"; exit 1\n' > "$UP/.git/hooks/pre-commit"; chmod +x "$UP/.git/hooks/pre-commit"
before=$(usnap); up "$UP" --even-if-active "test"; [ $c -eq 1 ] && uhas "hook says no" && [ "$before" = "$(usnap)" ]; yes $? "puts everything back when the project's own commit hook refuses"
rm "$UP/.git/hooks/pre-commit"

printf '#!/usr/bin/env bash\necho "- later" >> "%s"\necho "passed: 1  failed: 0"\n' "$UP/docs/delivery/PLAN.md" > "$UK/.claude/hooks/test/run.sh"; ug "$UK" add .claude/hooks; ug "$UK" commit -qm "test: slow"
start=$(git -C "$UP" rev-parse HEAD); up "$UP" --even-if-active "test"; [ $c -eq 1 ] && uhas "changed while" && [ "$start" = "$(git -C "$UP" rev-parse HEAD)" ] && [ ! -e "$UP/.claude/kit.json" ]; yes $? "stops when the project changes while the tests run"
git -C "$UP" checkout -q docs/delivery/PLAN.md; git -C "$UK" show HEAD~1:.claude/hooks/test/run.sh > "$UK/.claude/hooks/test/run.sh"; ug "$UK" add .claude/hooks; ug "$UK" commit -qm "test: quick"

start=$(git -C "$UP" rev-list --count HEAD); up "$UP" --even-if-active "test run"
[ $c -eq 0 ] && uhas "passed: 2" && uhas "revert" && uhas '"strict": false' && [ "$(git -C "$UP" rev-list --count HEAD)" -eq $((start + 1)) ]; yes $? "upgrades in exactly one commit, after the tests"
grep -q '^one (project rule)$' "$UP/.claude/rules/shared.md" && grep -q '^seven (new kit)$' "$UP/.claude/rules/shared.md"; yes $? "a file edited on both sides keeps the project's edit and gets the kit's change"
[ "$(cat "$UP/.claude/rules/plain.md")" = "v2" ] && [ -f "$UP/.claude/rules/added.md" ] && [ ! -e "$UP/.claude/rules/dropped.md" ]; yes $? "takes the committed kit: updates, adds and removes files"
jq -e '.env == {MAX: "2", PARALLEL: "10", NEW: "x", OWN: "1"} and (.permissions.allow | index("Bash(mytool:*)")) and .permissions.deny == ["Bash(sudo:*)"]' "$UP/.claude/settings.json" >/dev/null; yes $? "settings.json keeps the env values and permissions the project changed and gets the kit's new ones"
jq -e '(.hooks.PreToolUse[0].hooks | map(.command)) == ["gate.sh", "new-guard.sh"] and .hooks.PreToolUse[0].hooks[0].timeout == 3600 and .hooks.Stop[0].hooks[0].command == "own.sh"' "$UP/.claude/settings.json" >/dev/null; yes $? "settings.json gets the kit's hooks and keeps the project's time limit and own hook"
out=$(git -C "$UP" show --name-only --format= HEAD | grep -vE '^(\.claude/|CLAUDE\.md|docs/delivery/(PLAN\.md|tickets/))'); [ -z "$out" ] && ! git -C "$UP" show --name-only --format= HEAD | grep -q 'project.json' \
  && [ "$(git -C "$UP" status --porcelain)" = " M app/main.py
A  app/staged.py" ]; yes $? "the commit holds only kit and ticket files; other work stays as it was"
git -C "$UP" log -1 --format=%B | grep -q 'while a run was active: test run' && [ "$(jq -r .commit "$UP/.claude/kit.json")" = "$(git -C "$UK" rev-parse HEAD)" ]; yes $? "the reason is in the commit, and kit.json names the kit version"
UT="$UP/docs/delivery/tickets"; f="$UT/T-001-auth-api.md"
[ "$(head -n 1 "$f")" = "# T-001 · backend · Auth API  (feature, L, ms-1)" ] && grep -q '^\*\*Status:\*\* in progress' "$f" && grep -qF '[the design](../DESIGN.md#auth) and [tests](../PLAN.md#test-cases)' "$f" \
  && grep -q 'T-999 · not a ticket' "$f" && grep -q '^Checklist: ' "$f" && ! grep -q 'Orders\|TC-1' "$f"; yes $? "a PLAN.md block becomes a ticket file with a status block and working links"
[ ! -e "$UT/T-002-orders-api.md" ] && grep -q 'the older file' "$UT/T-002.md" && grep -q 'PLAN.md' "$UT/T-003-older-ticket.md" && [ "$(ls "$UT" | wc -l | tr -d ' ')" -eq 3 ]; yes $? "an older T-nnn.md file is kept, and a ticket without a block points to PLAN.md"
out=$(CLAUDE_PROJECT_DIR="$UP" bash "$UP/$US/delivery-state.sh" verify g2 2>&1); [ $? -eq 0 ] && grep -q 'progress:begin' "$UP/docs/delivery/PLAN.md"; yes $? "the progress board is drawn and the approved g2 is still valid"
out=$(printf '{}' | CLAUDE_PROJECT_DIR="$UP" bash "$KIT/hooks/session-context.sh" 2>&1); uhas "Kit: $(git -C "$UK" rev-parse HEAD | cut -c1-7) of $(git -C "$UK" show -s --format=%cd --date=short HEAD)"; yes $? "the session digest names the kit version"
up "$UP"; [ $c -eq 0 ] && uhas "already up to date"; yes $? "a second run says it is already up to date"

ust ticket status T-001 ready; ug "$UP" commit -qam "wip"
printf 'one (kit rule)\ntwo\nthree\nfour\nfive\nsix\nseven (new kit)\n' > "$UK/.claude/rules/shared.md"; echo "v3" > "$UK/.claude/rules/plain.md"; ucommit "$UK" "fix(rules): reword"
before=$(usnap); up "$UP" --no-tests; dir=$(printf '%s\n' "$out" | sed -n 's/^Both versions of each file are in: //p')
[ $c -eq 3 ] && uhas ".claude/rules/shared.md" && [ "$before" = "$(usnap)" ] && grep -q 'kit rule' "$dir/kit/.claude/rules/shared.md" && grep -q 'project rule' "$dir/project/.claude/rules/shared.md"; yes $? "a conflict stops with nothing changed and both versions in a folder"
up "$UP" --no-tests --resolved "$dir"; [ $c -eq 1 ] && uhas "conflict markers"; yes $? "--resolved refuses a file that still has conflict markers"
printf 'one (project and kit rule)\ntwo\nthree\nfour\nfive\nsix\nseven (new kit)\n' > "$dir/merged/.claude/rules/shared.md"
up "$UP" --no-tests --resolved "$dir"; [ $c -eq 0 ] && uhas "Fixed: reword" && grep -q '^one (project and kit rule)$' "$UP/.claude/rules/shared.md" && [ "$(cat "$UP/.claude/rules/plain.md")" = "v3" ]; yes $? "--resolved finishes the upgrade with the merged file"
