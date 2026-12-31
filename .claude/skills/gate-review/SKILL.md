---
name: gate-review
description: "Presents a human gate's review package, asks the human for a decision, and records the approval tied to the package's file hashes. Covers intake, g1, g2, milestone build review, acceptance, g3 and ops_ack. Also opens and closes change requests on approved artifacts."
when_to_use: "Use when the delivery workflow reaches a gate step, when the user asks to approve, reject or review a gate, or when an approved artifact needs a change request."
argument-hint: "<gate-id> [cr-open|cr-close]"
allowed-tools: Bash(bash ${CLAUDE_PROJECT_DIR}/.claude/skills/deliver/scripts/delivery-state.sh *)
---

# Gate review

Gate definitions, packages and reviewers: [gates.md](../deliver/references/gates.md).
State helper: `bash ${CLAUDE_PROJECT_DIR}/.claude/skills/deliver/scripts/delivery-state.sh`.

## Procedure
1. **Identify the gate** (`$ARGUMENTS`, or the current step in the run state). Look up its package in `gates.md`. For `mbr:<ms>`, use the current milestone folder.
2. **Check the package:** every listed file exists and is non-empty. Each artifact header says `Status: in-review`. No `QUESTION:` marked critical is unanswered. If anything is missing, don't present the gate. Send it back to the owning agent.
3. **Filter the questions** with `.claude/rules/decision-policy.md`. Collect the queued business questions for this gate, drop any technical ones (send them back to their agent to decide), merge duplicates, and keep **at most 5**, each in plain language with options, the consequences and a recommended default.
4. **Present** a summary of no more than about 25 lines:
   - **Decisions made (for information):** the key technical choices by the agents, one line each with the ADR link. Not asked about, but the human may override them.
   - What's being decided, and what approval unlocks, with one line **"What this means for you"** (cost, time, what you will be able to see or use)
   - Key content: scope or stack, or milestone results, or release identity, depending on the gate. For `g1`, point the human to the diagrams **inside the PRD** (§10 D1 main system diagram and "Why this architecture", §12 the rest) (the same set is mirrored in ARCHITECTURE.md §14) and quote the latest `check-diagrams.sh --mirror` and `check-architecture.sh` results. Also show the brand directions: the board PNG paths from `DESIGN.md › Directions`, one line per direction and the recommendation, asked as one business question ("Which visual direction?"). Then the **layouts** of the two main screens: `brand/layouts/compare.png` and the clickable pages, one line on each, asked as **one** question for both ("Which layout for <A> and <B>?": the recommended pair first, then the next best pair; the human can type any other, for example "A2, B1"); write the answer into `DESIGN.md › Directions` §2a before you record the approval (its hash covers the file); it holds for whichever direction is chosen. Also present the **tech stack** from PRD §10 (recommended, and the client's preference if any) as one business question: "Confirm the tech stack?" with *Use the recommended stack* (default), *Use my preferred stack* (the human types it) and *Change parts of it*. Show one line **"Recommended by the facts: <repo · backend · addons> · chosen: <same, or the difference> (ADR-n)"** from `recommend-architecture.sh` and `project.json → architecture.deviation_adr`, under "Decisions made (for information)". When a hosted backend (Supabase, Firebase) is proposed or wanted, ask it as one business question: the platform, the monthly cost at launch and at the PRD scale, the free-tier limits, the lock-in and the data region, with the recommendation (STACK_SELECTION §6)
   - For `mbr:<ms>`, the **step-ups** from `REVIEW.md › Performance` (`STEP-UP:` lines), each first decided technically by the solution-architect. One that adds cost (`+<amount>/month`) or changes the confirmed architecture (style, add-ons, hosting) is a major decision: ask it as **one business question** with the options (step up now, wait for the next milestone's measurement, accept the slower numbers as a risk), the cost and consequence of each, and the recommendation. One with no cost impact is listed under "Decisions made (for information)" with the architect's ADR. Before presenting, re-run `recommend-architecture.sh` with the measured facts and show whether the recommendation changed
   - **Read-back before any question:** what is *Known* (agreed), *Assumed* (the defaults the work used), *Missing* and *Conflicting*, one line each. Questions come only from Missing and Conflicting, never from what is already known
   - Open questions and assumptions, risks and their consequences
   - Evidence links (paths) and reviewer verdicts from the AI reviews
   - The package file list, plus the living documents for information (not approved, not frozen): `docs/CODEMAP.md`, `docs/database/DATABASE.md`, `docs/SYSTEM-FLOWS.md`
   - One line of cost: tokens used in this lane and in total, with the input, cache and output parts (`delivery-state.sh usage summary`, provider-reported), and any `BUDGET_WARNING`
5. **Ask** with AskUserQuestion: the gate decision plus the filtered business questions (at most 5 questions in all, each with its recommended default as the first option). For `g1` the five are: the decision, the visual direction, the layouts, the tech stack (a hosted backend and its cost are part of this question), and one that merges everything else (name, logo, images, open business items) as "Use these defaults?" with the list. For the gate decision, use the gate's decision options from `gates.md` (for example *Approve*, *Revise PRD*, *Revise architecture*), plus an "Other" for notes. Name the gate in the question. **For `g2`, the question says it plainly: "Approve the plan and start coding?"**, and the summary lists what will be built first (milestone 1 tickets) and the expected cost drivers. For `g1`, say that approving it does **not** start coding. Ask for the approver's name or role in the same question's notes, or in a second question if the reviewers listed for the gate include more than one party.
6. **Record:**
   - For an approve/start/accept/acknowledge decision: `delivery-state.sh approve <gate> <decision> "<approver>" "<notes>" <package paths…>`, then set the artifact headers to `Status: approved (<gate>)`, and set every `proposed` ADR the package relies on to `accepted (<gate>, <date>)` (the docs-writer updates the ADR index at its next run).
   - For `g1`, when the human chose their own stack or changes to it: record `reject g1 revise-architecture` with the stack in the notes and save it to `docs/intake/stack-preference.md`. The solution-architect re-evaluates it in one discovery round (fit against the must-have drivers, cost, risk), adopts it unless it fails a must-have, and g1 is presented again. Once confirmed, the stack ADR says `accepted (g1, <date>) · confirmed by <human>`.
   - For `baseline` (adopt runs): present the product summary and feature list, the role boundaries, the check results and the **debt register** from `BASELINE.md` (every P1 with its proposal, and any quarantined check by name); ask which P1 debts are fixed now and which risks are accepted. Write the decisions into the register's "Decision at the gate" column, commit the package, then record it with `delivery-state.sh approve-baseline "<approver>" "<notes>" <package paths…>` (it also records g1 and g2 and tags `delivery-baseline`). Tell the human that coding in the repository is unlocked and that every later change goes through an increment.
   - For `mbr:<ms>`: after the results, show the **improvement report's numbered suggestions** and ask which to apply (one question, default "none"). Apply only the chosen ones afterwards and log the choice in GATE-LOG.
   - For `g3`, run `delivery-state.sh release "<name>" "<artifact>" "<environment>"` **before** approving, so the release identity is part of the record.
   - For a revise/hold/fixes/bug-feedback decision: `delivery-state.sh reject <gate> <decision> "<approver>" "<notes>"`, then hand the human's notes to the orchestrator as findings for the correction loop named in `workflow.md`.
7. **Confirm** by running `delivery-state.sh verify <gate>` after an approval. Report the result.
8. **End** the gate message with one line: "Everything is saved. To keep this fast and cheap, run `/clear` and then `/deliver resume` after you decide." (memory.md §5)

## Change requests (`cr-open` / `cr-close`)
- Open one when an approved artifact must change, **only after the human says yes** (AskUserQuestion: what changes, why, the impact on scope, cost and timeline, the recommendation): `delivery-state.sh cr-open <gate> "<reason>" --approved-by "<human>" <paths…>`. This invalidates the gate. The owning agent edits the files, and then this gate is presented again (steps 2–6).
- Close it after the re-approval: `delivery-state.sh cr-close <CR-id>`.
- **g1 re-confirmation after `prd-sync`:** present it right before g2, in the same sitting, as a short list of the changed diagram ids with "no requirement change" (gates.md). It counts toward the 5-question limit as one question.

## Never
- Approve without an explicit human answer in this session, for this gate.
- Reuse an earlier approval for a different gate or milestone.
- Edit the package while it's being presented.
