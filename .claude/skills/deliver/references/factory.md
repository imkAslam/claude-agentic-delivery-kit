# Autopilot (`factory.sh`)

Keeps the run going between the human's approvals, inside a token cap the human sets.

```bash
bash .claude/skills/deliver/scripts/factory.sh run --max-tokens 50000000 [--until gate|milestone] [--hours 8]
bash .claude/skills/deliver/scripts/factory.sh status
bash .claude/skills/deliver/scripts/factory.sh stop      # after the current step; a second stop ends the step now
```
Only the human starts it and chooses the cap. Run it in a terminal that stays open; `/deliver resume` takes over again after a stop. Don't work in the same project in another session meanwhile: its tokens count against the cap, and two orchestrators would change the same run.

## For the orchestrator: how to work in autopilot
You are in autopilot when the prompt says so (`DELIVERY_AUTOPILOT=1`). Everything in the `deliver` skill holds, with these differences:
1. **One step, then end the turn.** A fresh session does the next step. Set the state before you end (`set-step`, `ticket status`): two steps in a row that change nothing in the run state stop the autopilot.
2. **Start by collecting what is left over.** Agents of earlier sessions are gone. A ticket that is still `in_progress`, `in_review` or `changes_requested` is taken over first, with a fresh agent and the handover ([cost.md](cost.md) §3 rule 5). `branch handover` refuses while the old worktree has uncommitted work: give the fresh agent that worktree's path in its brief and tell it to continue and commit there.
3. **Lane `build` is one step per handful of tickets.** Keep the line full (workflow.md → "Keep the line full"). After about twice `DELIVERY_MAX_PARALLEL` agent calls, start no new tickets: let the running agents finish, review and merge what they return, and end the turn, so your own context stays small.
4. **Start agents in the background and end your turn.** The session stays open until they return and wakes you for each one. Never sleep or poll. An agent that hasn't returned 120 minutes after your last turn is cut off, and the step counts as failed.
5. **Nobody can answer.** AskUserQuestion isn't available. When you need a human's decision: `delivery-state.sh wait "<one plain-language question>" --options "<recommended>|<other>"`, then go on in this step with work that doesn't depend on the answer, and end the turn. At a gate step, prepare the package and end the turn; the human sees the gate in a normal session.
6. **Never record a human's decision.** `approve`, `approve-baseline`, `reject`, `cr-open`, `usage budget` and `wait clear` are refused. Don't look for a way around it.
7. **A refused command stays refused.** Only commands pre-approved in `.claude/settings.json` run. **It is about that one command, not about Bash:** write it plainly and go on. Refused forms: shell variables (`S=…; bash $S`), `$(…)`, loops, `git -C <dir>`. Use the project's named scripts and plain `git` commands from the right folder, one after another or joined with `&&`. **Copy this rule into the `CONSTRAINTS` of every brief**: the agents work under the same permissions. If the work can't be done without the command, record it with `wait`.

**After a stop, in a normal session:** show the waiting question (`wait list`) or the gate, ask with AskUserQuestion, record the decision where it belongs, then `wait clear <n>`.

## When it stops
| Reason | What the human does |
|---|---|
| A gate or a question waits | Decide in `/deliver resume` |
| Blocked tickets, and nothing else can proceed | Read the failure report, decide |
| The token cap, `--hours`, `--until milestone` or the project budget is reached | Start it again with a new cap, or raise the budget |
| Two steps changed nothing (often a command that isn't pre-approved: `refused-commands` in the log), or the session failed twice | Look in `/deliver resume`; details in `.claude/delivery/factory-last.json` and `.err` |
| The folder isn't trusted | Run `claude` here once and accept the question: until then Claude Code ignores the project's permission rules |

Every stop shows a macOS notification and runs `DELIVERY_NOTIFY_CMD` when it is set (the message is `$1`).

## How the cap works
It counts the ledger's provider-reported tokens from the moment `run` starts, cache reads included. At 90% no new agent or step starts, so running work can finish. At 100% the running step is ended; the ledger is read about once a minute, so the total can pass the cap by what is used in that minute. Unfinished work stays in its worktree. If a step records no tokens, the autopilot stops, because it can't keep the cap.

`--until gate` (the default) runs to the next gate. `--until milestone` stops earlier, when every ticket of the milestone is done, before the end-of-milestone checks. The log, `.claude/delivery/factory.log`, holds times, steps, tokens and results, never prompts or answers.
