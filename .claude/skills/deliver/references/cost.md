# Cost and token efficiency (orchestrator playbook)

Every subagent run costs tokens: its prompt, the skills it preloads, every file it reads and every tool result. The rules below keep a full run affordable without skipping gates, reviews or evidence.

## 1. Profiles (`DELIVERY_PROFILE` in `.claude/settings.json`)
| Setting | `lean` | `standard` (default) | `thorough` |
|---|---|---|---|
| Researcher | Only for an unfamiliar domain | When the scope is broad or unfamiliar | Always |
| Brand directions (each profile: also three layouts for each of the two main screens) | 2 (or the audit, if a brand exists) | 3 (or the audit) | 3 + a refinement round |
| Mockups | Key screens: default + one unhappy state; other states described in the states matrix | The same (key screens only) | Every screen and state, desktop + mobile + dark |
| Review rounds cap | 2 | `DELIVERY_MAX_ROUNDS` (2) | 3 |
| Ticket review (size S: always one reviewer) | One reviewer (the role reviewer); the database or security reviewer only when the diff touches their area | Role reviewer + specialist reviewers by area | Same + a second opinion on P1 areas |
| Performance review | The candidate only (Lane 4) | Each milestone that changes screens or data paths + the candidate | Every milestone + the candidate |
| Security audit (Lane 4) | Automated scans; manual audit only with personal/payment data or public APIs | As the threat model warrants | Always |
| Parallel agents | 3 | `DELIVERY_MAX_PARALLEL` (5) | 5 |
| Documents | The lean set ([documents.md](documents.md)) in every profile | | |
The profile never changes the gates, the hooks or the testing rule. More agents at once finish a milestone sooner for the same total tokens; the token cuts below lower the total.

## 2. Model policy (the `model:` and `effort:` in each agent)
The names are aliases: Claude Code points each one at its newest version, so a new release needs no change here. `effort` is how long the model thinks before it acts; it is always set, because an agent without it takes over the level of the main session.
| Model | Effort | Agents | Why |
|---|---|---|---|
| **opus** | high | solution-architect, security-auditor | Decisions that are expensive to reverse; thinking like an attacker |
| **opus** | medium | product-manager, database-architect, api-designer, delivery-planner, uiux-agent, design-reviewer, architect-reviewer, cybersecurity-agent, security-reviewer | They decide what everyone else builds, or guard what must not go wrong, and use few tokens (about 3% of a measured run) |
| **sonnet** | high | backend-engineer, frontend-engineer, mobile-engineer, devops-engineer, integration-engineer, backend-reviewer, frontend-reviewer, mobile-reviewer, devops-reviewer, integration-reviewer, database-reviewer, product-owner-reviewer, release-reviewer, performance-specialist, quality-security-agent | Most of the work, and where rework starts: in a measured run 45% of the reviewed tickets were sent back at least once. Without this line newer sonnet versions run at medium. Not proven yet: compare "sent back" in `report` after a milestone, and go to medium if high does not lower it |
| **sonnet** | medium | intake-agent, researcher-agent, ba-agent, qa-agent, integrator | Clear, bounded work with long inputs |
| **haiku** | medium | system-detector, docs-writer | Mechanical detection and documentation upkeep |
The orchestrator runs on the model and effort the human chose for the session (`/model`, `/effort`).
**Escalate** to opus for one call (the Agent tool's `model: "opus"`) only when a sonnet agent failed the same task twice. When an opus agent failed twice, it goes to the human. **De-escalate** to haiku for mechanical reruns (re-rendering, re-running a checker, status updates). A continued agent keeps its model, so start a new one when the model changes.
**Never on your own judgment:** the `fable` model (it can bill to paid usage credits: spending is the human's decision), or a per-call `effort` other than the agent's own.
**haiku is cheapest below 100,000 tokens of context;** above it every token costs five times as much, so give the docs-writer one document or one milestone per call.

## 3. Context discipline
1. **Briefs carry paths and IDs, never pasted documents** (briefs.md). Name the sections to read (`PRD §4 F-3, §6`), not whole files.
2. **Agents read only what their step needs:** the sections named in INPUTS, plus the references their skill points to for this step. Preloaded skills are limited to each agent's primary skill; the others are listed under Skills & Resources and read on demand.
3. **Return blocks stay short** (SUMMARY ≤ 5 lines). The work lives in files; the orchestrator keeps only return blocks in context.
4. **The orchestrator never reads whole artifacts** to decide routing. It reads return blocks, `delivery-state.sh summary`, and at gates only the summary sections it presents.
5. **Continue a small agent; restart a big one.** Every call an agent makes re-reads its whole context, so a correction round on a 300k-token agent re-reads 300k on every one of its calls. Before a correction round, run `delivery-state.sh usage context <key>`:
   - **`continue`** (context at most `DELIVERY_FRESH_CONTEXT`, default 100,000): continue it (SendMessage with the id from `agent get`).
   - **`fresh`**: start a new agent of the same type with the **handover**: the original brief (same `BRANCH:`), its last return block, the open findings, and `git diff --stat <base>...<branch>`. First run `delivery-state.sh branch handover <id>`: it frees the branch from the old agent's worktree, and refuses if that worktree has uncommitted work (then send the old agent one short message, "commit your work on the branch and stop", and hand over). Then `agent set <key> <new-id>`. The code is committed on the branch, so nothing is lost; the new agent reads only what the findings touch.
   - A single question or a short message (under 600 characters, one or two calls) always continues the agent, whatever its size.
   - `guard-context.sh` enforces this: it blocks a longer SendMessage to an agent whose recorded context is above the limit.
   - **QA runs one journey per agent:** a browser session fills a context fast (one QA agent reached 664,000 tokens). Start one `qa-agent` per journey or per group of about 10 test cases, never one for all of them.
   - If the id can't be reached (an earlier session), use the same handover ([memory.md](memory.md) §6).
   - Write the handover as one block of load-bearing lines, never a retelling of the history:
     ```
     HANDOVER: Goal <the ticket outcome> · State <what is committed on the branch, from the diff stat>
     Files in play: <paths> · Tried and failed: <what, and why, one line each>
     Next: <the open findings, numbered> · Constraints: <contracts, owned paths, anything the reviewer insisted on>
     ```
6. **Re-review only what changed.** A correction round's reviewer gets the diff since its last verdict and the open findings, not the whole package again.
7. **Bundle small work:** up to 5 small chores of one role in one ticket, all P3 findings of a role and milestone in one polish ticket (triage.md), and a light path for size S: one reviewer, affected tests, the same commit gate.
8. **Skip conditional steps** whose condition doesn't hold, and record why (`delivery-state.sh note`).
9. **Scripts before agents:** deterministic checks (check-tokens, check-diagrams, check-migrations, check-ownership, lint/test commands) run as commands, not as agent reasoning.
10. **Clear at boundaries:** each gate summary and each milestone end suggest **`/clear` then `/deliver resume`** to the human (the orchestrator can't run either). Everything that matters is already on disk (the state, the progress board in `PLAN.md`, the documents), and the SessionStart hook (`startup|resume|clear|compact`) restores a short digest. Clearing costs nothing; a long session re-reads its whole history on every call. `/compact` is only for the middle of a long step ([memory.md](memory.md) §5).
10a. **The orchestrator's own context is the biggest single cost.** In one real run the main session used 132M of 353M tokens before coding started. Never `cat` a document, a diff or a long log: read return blocks, `summary`, `board` and `progress --print`, and pipe long command output through `tail -n 40`. Keep each agent's return block, not its reasoning.
10b. **Images are expensive context.** View a rendered PNG at most once, and only for key screens. Let `check-ui.sh`, `check-fidelity.sh` and `check-tokens.sh` report problems as text instead of looking again.
11. **Query logs, never read them whole:** GATE-LOG.md, LESSONS.md, `failures/` and `git log` only grow; use `msg open`, `grep -n <id>`, `tail` ([memory.md](memory.md) §3).
12. **Code map before code:** build briefs point to `docs/CODEMAP.md`; engineers open only the files it names and search with `grep` instead of reading directories ([memory.md](memory.md) §8).
13. **How agents work** (`.claude/rules/agent-conduct.md` › Work efficiently, loaded by every agent): batch independent calls, read only the lines needed, keep success output short, and keep feedback loops fast. While building, narrow tests with the runner's filter; the full commands run before the report (testing.md).
14. **Lean set-up.** Every agent loads `CLAUDE.md`, the always-on rules, the tool definitions and every enabled plugin, MCP server and skill on every call: 26–32k tokens before it does anything. Keep `CLAUDE.md` and the always-on rules short (details live in skills and references, read on demand). For a delivery project, disable the plugins and MCP servers the run doesn't use for this project (`/plugin`, `/mcp`, or `enabledPlugins` in `.claude/settings.local.json`); each one you remove shrinks every call of every agent.

**The quality floor (never traded for tokens).** None of these rules removes or shortens a check. Every ticket still runs the role's full lint, typecheck and test before its report and again in `commit-gate.sh`. Every ticket still gets its independent reviewer APPROVE, and specialist reviewers by area (size S: the specialist instead of the role reviewer). End-to-end journeys still run once per milestone, along with design QA, the performance budgets, security scans, all 7 gates and the review-round cap. If a saving would weaken one of these, the check wins. In the real run that set these rules, reviews and the architect together cost about 3% of the total; agents building with a large, growing context cost most of it.

## 4. Usage ledger and budget
The ledger records the **tokens the provider reported**, not an estimate. Claude Code writes the API's `usage` on every assistant line of its transcripts. The `record-usage.sh` hook reads them whenever the main session ends a turn (`Stop`), a subagent finishes (`SubagentStop`) and a session ends (`SessionEnd`), then runs `delivery-state.sh usage sync`. Nobody types a number.
- **What is counted:** every API call of the main session (the orchestrator) and of every subagent, each response once (Claude Code writes one response as several lines), from the moment the run started (`started_at` in the state). It counts the four numbers the provider bills separately: **input, cache writes, cache reads and output**. The total is their sum.
- **Why not the Agent result's token count:** that number is the size of the agent's last turn, not what the agent used across all its calls. It also leaves out the orchestrator. On a real run it was under 1% of the provider's total.
- **Attribution:** usage goes to the lane and step the run is on when it is synced. A continued agent adds only what it used since its last sync. A repeated sync adds nothing.
- **Catch-up:** `delivery-state.sh usage sync --all` re-reads every session of this project since the run started, for example after the hooks were off. `--since <ISO>` sets the start time for runs created before `started_at` existed.
- **Reading it:** `usage summary` shows the total with its four parts and the API calls, then by model, agent (with its runs) and lane. `/delivery-status` and `stats` show it too. Cache reads are usually most of the total; they cost a small fraction of fresh input, so give the human the four parts next to the total.
- **Budget:** the one the human approved (`usage budget <tokens> --approved-by "<name>"`, recorded with a note), else `DELIVERY_TOKEN_BUDGET` (0 = none), counted on the same total. At 80% the helper prints `BUDGET_WARNING` (mention it in the next gate summary). At 100%, `guard-budget.sh` blocks every new or continued agent (Agent, Task, SendMessage) and the helper exits 4 with `BUDGET_REACHED`. The orchestrator **stops and asks the human**: raise the budget, switch to `lean`, or pause. That is a major decision.
- **Autopilot cap:** `factory.sh run --max-tokens <n>` counts the same ledger from its own start, next to this budget. No new agent starts above 90% of it, and the running step is ended at 100% ([factory.md](factory.md)).
- Each gate summary includes one line: tokens used in this lane and in total, with the four parts.
