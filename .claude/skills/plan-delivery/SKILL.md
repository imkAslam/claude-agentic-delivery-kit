---
name: plan-delivery
description: "Delivery planning: slices aligned designs into demoable milestones, writes single-role, parallel-safe tickets with dependencies, acceptance criteria, contract operations and owned paths, publishes them through the tracker adapter, and writes the quality and release plan."
when_to_use: "Use at the planning step after the design join, when ticket dependencies must be revised, or when triage creates new tickets that need planning rules."
---

# Plan delivery

For the **delivery-planner** in lane `plan`, step `planning`. Its output joins the **g2** package.

## When to Use
- After the design join (contracts, UI/UX, test cases and DevOps plan aligned)
- Revising ticket dependencies (*ticket dependency revisions*)
- Re-planning a milestone after a change request

## Instructions

### Step 0: Load the inputs
`PRD.md` (release slicing, AC), `ARCHITECTURE.md` (modules, contracts index), `DESIGN.md › UX` (the screen inventory), `PLAN.md › Test cases`, `ARCHITECTURE.md › Operations`, `project.json` (roles, owned paths, shared files, tracker), and `SYSTEM-PROFILE.md` (which quality tools actually exist).

### Step 1: Milestones
Use the [DELIVERY_PLAN_TEMPLATE.md](references/DELIVERY_PLAN_TEMPLATE.md). **ms-1 always starts with the foundation tickets:** **one foundation ticket per enabled role** (scaffold, lint/format/typecheck/test config, health endpoint, contract codegen wired up, env example), one CI pipeline ticket (including the **pre-push git hook** that runs lint, typecheck, test and build: ci skill → `pre-push-hook`), and a walking skeleton deployed to **staging** through CI. Workspace files, ignore rules, config files and pins are checklist items inside these tickets, never tickets of their own. **The foundation is done only when the three app commands work as single commands** (`app.sh start`, `app.sh test`, `app.sh build`, from `project.json → commands.dev|test|build`), with one database container. The devops foundation ticket adds **the project's own scripts under the standard names** (`dev`, `build`, `test`, `lint`, `typecheck`, `db:migrate`, `infra:up`, … : setup-docker → PROJECT_COMMANDS.md) and `project.json` names them; the devops foundation ticket also adds **the structure guards**: for a monorepo the workspace and task runner (`pnpm-workspace.yaml`, `turbo.json`: design-architecture → FOLDER_STRUCTURES §4), the boundary lint and the copy-paste check (`coding-foundations` → BOUNDARIES.md), both run by `commands.lint`. The frontend and mobile foundation tickets create the **shared homes** first (`components/ui`, `components/shared`, `hooks/`, `lib/utils.ts`, an empty `src/features/`: FOLDER_STRUCTURES §6 rule 4), and the backend foundation ticket the module skeleton (`module-registry.ts`, `shared/`, one module with its `index.ts` door: §2), so feature tickets only add folders. The backend foundation ticket adds **the shared test-database setup** (one database per worker inside the running container, copied from a migrated template: setup-docker → TEST_DATABASE.md) that every later test uses. Each foundation ticket's checklist also includes **"remove the scaffold's starter content"** (starter pages, sample components, default logos, example tests, boilerplate README) and, where the architect pinned one, wiring `commands.unused`. The **last ticket of each role in a release's final milestone** carries a short cleanup item (unused files, exports, dependencies and flags of that release), never a separate cleanup ticket; hygiene findings from integration are the exception (one chore ticket per role, `triage.md`). Every milestone ends with one usable journey, demoable end to end.
**Design foundation (when the product has a UI), also in ms-1, before any screen ticket:** frontend `T-…` the UI library set up (PROJECT.md "Web UI layer") and tokens.json → the web theme (CSS variables mapped to the library's theme variables, light + dark if in scope) + a lint or test that fails on raw color literals; frontend base components from DESIGN.md › Components used by the ms-1 screens, shown on a **dev-only component gallery page** (excluded from production builds) that every later UI ticket adds to; frontend brand assets and the **animated illustrations** wired in as components (build-design-system → ILLUSTRATIONS_AND_ANIMATION.md §5; favicon set, manifest icons, social preview, error pages); mobile (if enabled) the theme, app icon and splash; backend email templates using the email header asset. Every screen ticket depends on its role's design-foundation ticket and lists `mockups:` and `components:`.
**Landing page (only when the PRD has `F-LANDING`):** one frontend ticket *"frontend · Landing page"* (M) in the milestone that ships the sign-up or contact journey; and in **every later release**, the **last milestone of that release** gets *"frontend · Landing page refresh for <release>"* (S), depending on every feature ticket of the release, so the refresh is inside the accepted candidate. Re-planning after an approved change request that changes user-visible features adds the same refresh ticket (build-design-system → LANDING_PAGE.md §6).

### Step 2: Tickets
Use [TICKET_TEMPLATE.md](references/TICKET_TEMPLATE.md). Planning rules:
1. **One role per ticket, and tickets that do not wait for each other.** Split cross-role work into a backend ticket and a frontend ticket that run **at the same time**: both build against the frozen contract (the frontend uses the generated mocks). End-to-end tests are **not tickets**: QA runs each milestone's journeys once, after integration.
1a. **Foundation first, then features.** *Foundation* (type `chore`, short, sequential): scaffold, shared files, and the **registration points** that let each feature add its own file instead of editing a shared one (route and navigation registries, module loaders, an i18n folder per feature). *Features* (everything else): each depends only on foundation tickets or on an earlier milestone, **never on another feature ticket of the same milestone**. If B truly needs A, merge them into one ticket or move B to the next milestone.
1b. **Register every ticket with its files** (`delivery-state.sh ticket add … --paths "<globs>"`) and run `delivery-state.sh plan-check <ms>` before publishing. It fails on a same-milestone feature dependency or on two parallel tickets that touch the same files, and prints how many can start together. Fix the plan until it passes; aim for every feature ticket of a milestone being able to start at once.
2. **Right-size every ticket: one cohesive capability of one module, for one role** ([TICKET_TEMPLATE.md](references/TICKET_TEMPLATE.md) → "Sizing"). Example: *backend · Auth API* covers signup, login, logout, refresh, email verification, OTP send/verify and forgot/reset password in **one** ticket; *frontend · Auth screens* covers all the auth screens in another.
   - Sizes measure **content, never time**: **S** 1–2 operations or one screen state (bugs, chores, small changes only), **M** 3–5 operations or 2–4 screens (the default), **L** 6–8 operations or 5–6 screens, at most ~15 AC (the maximum, with a checklist). Anything bigger is split **by capability** (Auth core vs MFA), never by layer (no "auth DTOs" or "auth migrations" ticket).
   - **Too small, merge it:** a single endpoint, screen, component or config file whose siblings in the same module ship in the same milestone; a ticket with one AC; setup chores (fold into the role's foundation ticket). **Small chores of one role are bundled**, up to 5 in one ticket with a checklist.
   - **Too big, split it:** more than about 8 API operations or 6 screens, more than about 15 AC, or more than one module. Split in this order, taking the first that gives two usable parts: the workflow's steps → business-rule variations → data variations (types, sources) → AC complexity (simple case first) → an external dependency on its own → a spike for the unknown part. Never horizontally (by layer).
   - **Sanity check before publishing:** typically 2–6 tickets per role per milestone and 20–60 for a whole MVP. More than 8 per role in a milestone means the slicing is too fine; merge before publishing.
3. **Parallel safety:** tickets that can run together **must not touch the same files** (`plan-check` verifies it). Each shared file (`shared_files`) is changed only in a foundation ticket by its owner.
4. Every ticket cites its `AC-`, `TC-`, contract operation ids and the owned-path subset.
6. **Type every ticket:** `feature` (a capability from the PRD), `chore` (foundation, tooling, upgrades), `spike` (time-boxed research; its output is an ADR or notes, never production code). Bugs are created later by triage, always linked to their original ticket, for P1 and P2 findings only; P3 findings share one polish ticket per role and milestone (`ticket polish`, triage.md). `plan-check` warns when a milestone's chores and bugs outnumber its features (foundation tickets not counted).
7. **Checklist:** every M or L ticket lists its parts (each operation, screen or state) as a `## Checklist`, which the engineer ticks, so progress is visible inside the ticket.
8. **No time estimates.** Write no days, hours, ticket-days, schedules, critical-path durations or dates in `PLAN.md` or a ticket: agents build in parallel and each free slot takes the next ready ticket, so a duration is guesswork that costs tokens. Show **what can start together** instead (the first set, and what each merge unlocks). The human sets dates. `plan-check` warns about time words.
5. Contract consumers depend on the contract being frozen at G2, not on the backend implementation. They build against the generated mocks, so frontend and backend can run in parallel.

### Step 3: Publish
Write **each ticket as its own file**, `docs/delivery/tickets/<ID>-<slug>.md` ([TICKET_TEMPLATE.md](references/TICKET_TEMPLATE.md)), and one index row per ticket in `PLAN.md › Tickets` linking to it. Create them through the **tracker** skill (`project.json → tracker.kind`) in dependency order, recording each `tracker_ref` in the ticket file. The orchestrator then registers them with `delivery-state.sh ticket add <id> <role> <ms> "<title>" <deps> --type <type> --size <S|M|L> --paths "<globs>" --checklist "<item>|<item>"` (the checklist items exactly as in the ticket). Every registration and status change redraws the **progress board** at the top of `PLAN.md`, so the human always sees each ticket's status and checklist progress there. Leave the `<!-- progress:begin/end -->` block alone. Statuses then move only along the lifecycle in the `tracker` skill.

### Step 4: Quality and release plan
Use [QUALITY_RELEASE_PLAN_TEMPLATE.md](references/QUALITY_RELEASE_PLAN_TEMPLATE.md): the definition of done, test levels for each milestone, only the quality and security tools that were detected, thresholds, release criteria and rollback expectations.

## Integration with Other Skills
- **tracker:** publishing and status
- **design-architecture:** modules, contracts and owned paths
- **write-tests:** the TC ids per ticket
- **deliver:** the orchestrator dispatches ready tickets from this plan

## File Structure
```
.claude/skills/plan-delivery/
├── SKILL.md
└── references/
    ├── DELIVERY_PLAN_TEMPLATE.md
    ├── TICKET_TEMPLATE.md
    └── QUALITY_RELEASE_PLAN_TEMPLATE.md
```
