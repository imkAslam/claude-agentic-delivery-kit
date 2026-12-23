# Local tracker (markdown files)

Default backend. It works offline and needs no credentials. Linear and GitHub keep the same ticket files in the repo, with `tracker_ref` linking to the issue.

## Layout
- **`docs/delivery/tickets/<ID>-<slug>.md`**: one file per ticket, in one flat folder (for example `T-012-auth-api.md`; a bug: `T-077-login-error-not-shown.md`). The milestone is written inside the file, so a ticket that moves milestone keeps its path and links.
- **`docs/delivery/PLAN.md › Tickets`**: the index, one row per ticket linking to its file. No ticket content is repeated there.
- **`.claude/delivery/state.json`**: the live status, history, attempts, branch and checklist ticks (`delivery-state.sh ticket …`).

## Ticket file
The delivery-planner writes the file from [TICKET_TEMPLATE.md](../../plan-delivery/references/TICKET_TEMPLATE.md) (triage writes bug files from its bug section). Under the title, `delivery-state.sh` keeps a **generated status block** between `<!-- ticket-status:begin -->` and `<!-- ticket-status:end -->`, rewritten after every change to that ticket:
```markdown
# T-012 · backend · Auth API: signup, login and recovery

<!-- ticket-status:begin -->
**Status:** in review · **Milestone:** ms-1 · **Role:** backend · **Type:** feature · **Size:** L
**Checklist:** 3/5 · **Attempts:** 2 · **Branch:** `feature/t-012-auth-api` · **Agent:** a7ef0c12
**Depends on:** [T-002](T-002-backend-foundation.md) · **Bugs:** [T-077](T-077-login-error-not-shown.md)
- [x] signup … (each checklist item, ticked from the engineer's CHECKLIST line)
<details> the status history: when, from → to, note </details>
<!-- ticket-status:end -->

type: feature   role: backend   milestone: ms-1   size: L   …   (the planner's content, never touched by the script)
## Goal · ## Checklist · ## Scope · ## Notes · ## Definition of done
```
- Nobody edits the status block by hand. Everything below it is the planner's (or triage's) content.
- A ticket registered before its file exists gets a stub (title + a scope placeholder) that the planner then fills.
- Gate hashes ignore the status block, so an approved ticket file stays approved while its status changes.

## Index (`PLAN.md › Tickets`)
`| [T-012](tickets/T-012-auth-api.md) | feature | Auth API | backend | ms-1 | L | T-002 | AC-AUTH-1…7 |` (id with link, type, title, role, milestone, size, depends on, acceptance). The live status is on the progress board at the top of `PLAN.md` (generated, with the same links) and in each file's status block.

## Operations
- **create:** take the next free number, write `tickets/<ID>-<slug>.md` from the template, add the index row, and register it (`delivery-state.sh ticket add … --paths … --checklist "…|…"`). The status block appears on registration.
- **list / get:** `delivery-state.sh ready <ms>`, `ticket show <id>`, or open the file.
- **create-bug:** write the bug file (TICKET_TEMPLATE › Bug tickets) and its index row, and register it with `--type bug --of <original-id>`; both files then link to each other.
- **update-status:** `delivery-state.sh ticket status <id> <status>` (the state records the history; the board and the file update themselves). Checklist ticks: `delivery-state.sh ticket tick <id> <n>[,<n>…]`.
- **comment:** a note in the state (`ticket status … --note`), shown in the file's status history; never a growing comment thread in the file.
- **check:** `delivery-state.sh progress --check` fails when the board or any ticket file is missing or out of date; `progress` redraws them all.
