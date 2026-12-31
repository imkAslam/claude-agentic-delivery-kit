---
name: delivery-status
description: "Status of the whole project: how much is finished, where the time and tokens went, what is being worked on now and what waits for the human, plus gate checks, open bugs and the next action. Writes the full report page on request."
when_to_use: "Use when the user asks where the project stands, what has been finished, how much time or how many tokens it took, for a project report, what is blocked, which gates are approved, or what happens next."
allowed-tools: Bash(bash ${CLAUDE_PROJECT_DIR}/.claude/skills/deliver/scripts/delivery-state.sh summary) Bash(bash ${CLAUDE_PROJECT_DIR}/.claude/skills/deliver/scripts/delivery-state.sh board) Bash(bash ${CLAUDE_PROJECT_DIR}/.claude/skills/deliver/scripts/delivery-state.sh verify *) Bash(bash ${CLAUDE_PROJECT_DIR}/.claude/skills/deliver/scripts/delivery-state.sh usage summary) Bash(bash ${CLAUDE_PROJECT_DIR}/.claude/skills/deliver/scripts/delivery-state.sh bugs *) Bash(bash ${CLAUDE_PROJECT_DIR}/.claude/skills/deliver/scripts/delivery-state.sh progress --check) Bash(bash ${CLAUDE_PROJECT_DIR}/.claude/skills/deliver/scripts/delivery-state.sh progress --print) Bash(bash ${CLAUDE_PROJECT_DIR}/.claude/skills/deliver/scripts/delivery-state.sh report) Bash(bash ${CLAUDE_PROJECT_DIR}/.claude/skills/deliver/scripts/delivery-state.sh report --json) Bash(bash ${CLAUDE_PROJECT_DIR}/.claude/skills/deliver/scripts/delivery-state.sh report --html)
---

# Delivery status

`DS` below stands for `bash ${CLAUDE_PROJECT_DIR}/.claude/skills/deliver/scripts/delivery-state.sh`.

1. Run `DS report` (the whole project on one screen) and `DS summary` (the current position). If there's no state file, say no run has started and suggest `/deliver start`.
2. **Answer in this order**, in plain language (`.claude/rules/decision-policy.md` → "Plain language"), at most one screen:
   1. **The whole project:** how many tickets are finished out of all planned, milestone by milestone, and what the person can use now because of it. Then one line each on the time (since the start, with work going on, nothing running), and on tokens and agent run time. Say "not recorded" where the report does; never turn it into 0.
   2. **Current work:** the lane and milestone in everyday words, who is working on what (`DS board`), and how many tickets are left.
   3. **Waiting for you:** the open gate, decision, stuck ticket or blocking question, or "nothing"; then what happens next.
3. **Point to the full report:** run `DS report --html` and give the path it prints (`.claude/delivery/report.html`: one page that opens in any browser, offline), with every finished ticket, approval, agent and the most expensive tickets. The step-by-step checklist is the progress board at the top of `docs/delivery/PLAN.md`; run `DS progress --check` and say so if it is out of date (the orchestrator redraws it with `progress`).
4. **Check, and mention only what is wrong:** `DS verify <gate>` for each approved gate (flag a package that changed since its approval); `DS bugs open` for serious (P1/P2) bugs with their original ticket; with a remote tracker (`.claude/project.json` → `tracker.kind`), the `tracker` skill's `list` operation against the state file.
5. **Detail only when asked, or when something is wrong:** lane, step and milestone · gates (status, decision, approver, date, hash check) · tickets by role and status, blocked ones with the reason · open change requests · failures (the report paths) · tokens by model and lane (`DS usage summary`) · the next action (`.claude/skills/deliver/references/workflow.md`).

If the report says run times are missing, tell the person that `DS usage sync --all` fills them in from the transcripts still on this computer; it changes only the usage ledger.

This skill changes no run state, no documents and no tickets. The only file it writes is the local report page.
