---
name: write-docs
description: "Project documentation toolkit: the feature catalog (docs/delivery/PLAN.md › Features), the database design and as-built data dictionary (docs/database/DATABASE.md), ADRs for major decisions, the code map (docs/CODEMAP.md), the root README and CHANGELOG, and inline-documentation rules. Documents decisions and the why, not just the what, so future engineers and agents can work without re-deciding."
when_to_use: "Use when creating or updating the feature list, the database document, ADRs, the README or the CHANGELOG; after planning, after each milestone and at release; and when a significant technical decision needs an ADR."
argument-hint: "[init | plan | milestone <ms> | release <version> | adr]"
---

# Write docs

Living documentation, kept current at fixed points of the workflow. **Approved artifacts are the source of truth** (PRD, DATA-MODEL, contracts, ADRs); these documents index, summarize and track them. They are never part of a gate package, so they can be updated freely.

## When to Use
| Mode | When (workflow step) | Output |
|---|---|---|
| `plan` | After `planning`, before **g2** | docs/delivery/PLAN.md › Features + milestones, tickets, screens, operations; `docs/database/DATABASE.md` (design, from DATA-MODEL); ADR index |
| `milestone` | After `integrate` passes, before **mbr** | docs/delivery/PLAN.md › Features status; DATABASE.md as built (from the real migrations); `docs/SYSTEM-FLOWS.md` (the flows the milestone built or changed); `docs/CODEMAP.md` (from the real tree); stale entries removed; CHANGELOG `[Unreleased]`; README quick start and commands; ADR index |
| `release` | Lane release, `release-prep` | CHANGELOG version section; README badges/links; final docs index; SYSTEM-FLOWS.md and DATABASE.md checked against the release candidate |
| `adr` | Any agent making a significant technical decision | `docs/adr/ADR-<nnn>-<slug>.md` + index row |

## Instructions

### Step 0: Inputs (read only the sections you need)
PRD §1–§4 and §7 (features, slicing), `PLAN.md › Tickets`, `PLAN.md › Milestones`, `DATA-MODEL.md`, the migration files under the backend's paths, `docs/adr/*`, `project.json → commands`, `milestones/<ms>/REVIEW.md › Tickets` and `REVIEW.md › Run guide`, `git log` since the last docs update.

### Step 1: Stay inside the lean set
Write only the documents and sections in `.claude/skills/deliver/references/documents.md`, within their limits. There is no docs index, no separate feature file and no ADR index. Never create a document that is not in the set.

### Step 2: Feature catalog
Maintain `docs/delivery/PLAN.md › Features` with [FEATURES_TEMPLATE.md](references/FEATURES_TEMPLATE.md). Every PRD feature appears once with its id, priority, release, AC, screens, operations, tickets and status. The PRD stays the authority; a mismatch is reported as a finding to the product-manager, never "fixed" here.

### Step 3: Database document
Maintain `docs/database/DATABASE.md` with [DATABASE_DOC_TEMPLATE.md](references/DATABASE_DOC_TEMPLATE.md): the design summary (from DATA-MODEL), then the **as-built** data dictionary from the migrations, the migration log, and how to run, seed, back up and restore. A difference between as built and the approved DATA-MODEL is a finding for the database-reviewer.

### Step 3b: System flows (`milestone` mode)
Maintain `docs/SYSTEM-FLOWS.md` with [SYSTEM_FLOWS_TEMPLATE.md](references/SYSTEM_FLOWS_TEMPLATE.md): for each journey the milestone delivered or changed, the as-built step table (client → API → data → integrations, with operations, rules and checks), permissions, errors and side effects; the entity state machines; and the cross-cutting behavior (validation, error shape, session lifecycle, rate limits, CORS). Build it from the merged code and the contracts. Reference diagrams by id; never redraw them. A built flow that differs from the approved journey without a CR is a finding, never a silent edit.

### Step 4: ADRs
Follow [ADR_GUIDE.md](references/ADR_GUIDE.md): when an ADR is required, the template (context, decision, alternatives with pros/cons/why rejected, consequences), the lifecycle (proposed → accepted → superseded/deprecated; never deleted or rewritten), and the index in `docs/adr/README.md`.

### Step 5: README and CHANGELOG
Use [README_CHANGELOG.md](references/README_CHANGELOG.md). The README's commands come **only** from `project.json`, and its quick start is tested against `REVIEW.md › Run guide`. The CHANGELOG follows Keep a Changelog, one line per user-visible change with the ticket id.

### Step 5b: Code map (`milestone` mode)
Update `docs/CODEMAP.md` with [CODEMAP_TEMPLATE.md](references/CODEMAP_TEMPLATE.md) from `git ls-files`, the entry points and PRD §11: modules with owners, features → code, shared files, conventions. About 150 lines; every path must exist. **Incremental:** read the `<!-- built-from: <sha> -->` stamp on its first line and run `git diff --name-status <sha>..HEAD`. No change under a code path → **SKIP** (report "CODEMAP unchanged", spend nothing). Otherwise rewrite only the rows of the modules that changed (a new top-level module or a moved folder: rebuild the whole map). Finish by setting the stamp to `git rev-parse --short HEAD`; the SessionStart hook flags the map as stale when the stamp is behind HEAD. Engineers read it before opening code, so a stale map wastes every later ticket's context.

### Step 5c: Remove what is stale (`milestone` and `release` modes)
Documents describe the product **as it is now**. Remove or update every entry whose subject no longer exists: a deleted screen, operation, table, column, job, file or feature (a deferred or removed feature keeps its FEATURES row with the decision that removed it). Then run `bash .claude/skills/integrate-milestone/scripts/check-hygiene.sh --no-unused` and fix every `deadlink` finding in the documents you own. Report other hygiene findings as `finding` messages; never delete code.

### Step 6: Verify
Every link resolves; every feature, table and ADR in the sources appears in the documents; nothing contradicts an approved artifact. Report the counts in the return block.

## Rules
- Document the **why**: decisions, constraints, trade-offs and rejected alternatives. Don't restate code.
- Never edit approved artifacts (PRD, DATA-MODEL, contracts, accepted ADRs). Supersede an ADR with a new one.
- No secrets, personal data or internal hostnames in any document.
- Diagrams stay in the PRD and its mirror, ARCHITECTURE §14; the living documents link to them by id and never redraw them.
- Keep it short. A table row beats a paragraph.

## Integration with Other Skills
- **design-architecture / design-database / design-api / build-integration:** authors of ADRs (template here and in ADR_TEMPLATE.md)
- **plan-delivery:** milestones and tickets feed docs/delivery/PLAN.md › Features
- **integrate-milestone:** the milestone package triggers the `milestone` mode
- **release-docs:** the release version feeds the CHANGELOG

## File Structure
```
.claude/skills/write-docs/
├── SKILL.md
└── references/
    ├── FEATURES_TEMPLATE.md      # docs/delivery/PLAN.md › Features: the feature catalog
    ├── DATABASE_DOC_TEMPLATE.md  # docs/database/DATABASE.md: design summary, as-built dictionary, indexes, access/RLS, pooling, seeds, capacity, operations
    ├── SYSTEM_FLOWS_TEMPLATE.md  # docs/SYSTEM-FLOWS.md: as-built flow per journey, state machines, cross-cutting behavior
    ├── ADR_GUIDE.md              # when to write an ADR, template, lifecycle, index
    ├── README_CHANGELOG.md       # root README.md and CHANGELOG.md formats
    └── CODEMAP_TEMPLATE.md       # docs/CODEMAP.md: modules, features → code, shared files
```
