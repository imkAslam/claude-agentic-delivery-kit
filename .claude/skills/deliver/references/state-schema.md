# Run state — `.claude/delivery/state.json`

This is the run cursor. The tracker holds the ticket details; this file holds position, gates, attempts, change requests and failures, so a run can resume after `/compact` or in a new session. **Change it only through `.claude/skills/deliver/scripts/delivery-state.sh`**, never by hand. The hooks read it.

```jsonc
{
  "version": 1,
  "lane": "understand",          // understand | plan | build | verify | release | done
  "step": "intake",              // a step id from workflow.md
  "milestone": null,             // "ms-1" … during lane build
  "rounds": {},                  // { "<loop id>": n }; reset when the loop exits
  "gates": {
    "<gate id>": {               // intake | g1 | g2 | mbr:<ms> | acceptance | g3 | ops_ack
      "status": "pending",       // pending | approved | rejected | invalidated
      "decision": null, "approver": null, "ts": null, "notes": null,
      "package": {}              // { "<repo-relative path>": "<sha256>" }
    }
  },
  "change_requests": [],         // { id, gate, paths[], reason, status: open|closed, ts }
  "tickets": {},                 // "<id>": { title, type, role, milestone, size, status, attempts, depends_on[], branch, base, tracker_ref,
                                 //           bug_of, bugs[], severity, found_in, paths[], checklist[{item, done}],
                                 //           history[{from, to, ts, note?, forced?}], polish? (the role's P3 collection ticket) }
                                 // type: feature | chore | spike | bug   size: S | M | L
                                 // status: backlog | ready | in_progress | in_review | changes_requested | approved | done | verified
                                 //         | reopened | blocked | cancelled   (transitions: tracker skill → "Status lifecycle")
  "failures": [],                // { ticket, role, attempts, report, ts }
  "notes": [],                   // { ts, text }, e.g. skipped steps and their reasons
  "messages": [],                // { id: "M-n", from, to, type, re, body, blocking, status: open|answered|closed, answer: {from, body, ts}, ts }
  "waiting": [],                 // { question, options[], ts }: what only the human can answer (`wait`, `wait clear`)
  "started_at": null,            // set by init; the usage ledger counts only API calls from this time on
  "agents": {},                  // { "<key, e.g. ticket:T-004 or discovery:product-manager>": "<agent id for SendMessage>" }
  "agent_runs": [],              // { key: "ticket:T-004", agent_id, ts }: every run set for a ticket, oldest first (`agents` keeps only the latest)
  "release": { "name": null, "artifact": null, "environment": null },   // + branch: "release/vX.Y.Z" once cut (branch release)
  "validated_at": null,
  "updated_at": null
}
```

## Usage ledger: `.claude/delivery/usage.json` (git-ignored; written only by `usage sync` and `usage budget`, under a lock)
```jsonc
{
  "sources": {                   // one per transcript: "<session-id>" (main session) or "<session-id>/agent-<id>" (subagent)
    "<key>": { agent, kind: "session"|"subagent", file, size, models: { "<model>": { input, cache_write, cache_read, output, calls } }, updated,
               started, ended, active_seconds, spans: [[from, to], …],   // run time: gaps over 5 minutes left out; spans in epoch seconds
               asks: [[asked, answered], …],                             // main sessions: questions put to the human
               ticket, ticket_from: "brief"|"mention" }                  // subagents: the brief's TICKET: line, else the first T-nnn in it
                                 // missing on sources recorded before run times existed: `usage sync --all` fills them in, tokens untouched
  },
  "entries": [],                 // { source, agent, kind, model, step: "<lane>/<step>", input, cache_write, cache_read, output, calls, first, last }
                                 // one per source, model and step; a sync adds only the growth since the source's last totals
  "budget": null                 // { tokens, approved_by, ts } set by `usage budget`; overrides DELIVERY_TOKEN_BUDGET
}
```

## Autopilot files: `.claude/delivery/factory.*` (git-ignored; written only by `factory.sh`)
`factory.lock` (the running autopilot: pid, start, cap, starting total) · `factory.stop` (a requested stop) · `factory.log` (time, step, tokens, result) · `factory-last.json` and `factory-last.err` (the output of the last session).

## Invariants the hooks rely on
- With `DELIVERY_AUTOPILOT=1`, `delivery-state.sh` refuses `approve`, `approve-baseline`, `reject`, `cr-open`, `usage budget` and `wait clear`, and `guard-prod.sh` blocks a command that would lift that.
- `delivery-state.sh verify g3` passes (approved + every package hash matches) → `guard-prod.sh` allows production triggers and release-tag pushes.
- A path in any `approved` gate package is editable only while an `open` change request lists it (`guard-gates.sh`).
- `g2` approved → every path matching `project.json → contracts.paths` is read-only for everyone except `solution-architect`, and for it only under an open CR on `g2` (`guard-boundary.sh`).
- The SessionStart hook prints the `summary` output after startup, resume and compaction.
- `Stop`, `SubagentStop` and `SessionEnd` run `record-usage.sh` (the ledger above); `guard-budget.sh` blocks Agent, Task and SendMessage once the total reaches the budget, and in autopilot near the run's cap; `guard-context.sh` blocks a long SendMessage to an agent above `DELIVERY_FRESH_CONTEXT`.
