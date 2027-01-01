---
name: review-checklists
description: "Review checklists for independent role reviewers (Common, Frontend, Backend, API, Integration, Database, Mobile, DevOps, Security, Design) with the severity scale and verdict rules. Reviewers judge the diff and the evidence, re-run checks themselves, and never edit."
when_to_use: "Use when reviewing a role engineer's diff, a pipeline/IaC change, or a security fix."
user-invocable: false
---

# Review checklists

**Verdict:** `APPROVE` only when there are no P1 or P2 findings (no CRITICAL/HIGH for security). P3 findings are allowed and get listed as notes: they **never start another round** (the engineer fixes them only while touching that code anyway). The same rule holds for every document review loop (PRD, architecture, design, release). Each finding: `[sev] file:line — problem — required change`.
**Severity:** P1 = wrong behavior, data loss, a security hole, or a broken contract or boundary · P2 = a missing AC/state/test, or a maintainability or performance risk that will bite · P3 = style or a nit.

**P3 findings** go to the orchestrator as notes; it collects them in the role's one polish ticket of the milestone (triage.md). Never ask for a separate ticket for a P3.
**Size S tickets have one reviewer.** When the diff touches the database or a security-sensitive area, that specialist reviews instead of the role reviewer (security first when both are touched) and covers the Common list, the role's list and their own. Re-run lint, typecheck and only the affected tests; `commit-gate.sh` has run the role's full commands at the commit. Size M and L: specialists review in addition, with the role's full commands.

## Common (every review)
- [ ] Every changed path is inside the role's owned paths. No contract or unowned shared-file edits.
- [ ] The code follows the chosen patterns (design-architecture → FOLDER_STRUCTURES, `project.json → architecture`): new code sits in its module or feature folder, other modules are used only through their door, no feature imports another feature, nothing lands in a catch-all folder.
- [ ] **Nothing is rewritten that already exists** (DRY): a component, hook, helper or building block duplicated from a shared home (`components/ui`, `components/shared`, `hooks/`, `lib/`, `shared/`, `packages/`) is P2; so is a shared abstraction built before a second use needs it (YAGNI, P3).
- [ ] Each AC in the ticket is implemented **and** covered by a test that would fail without it.
- [ ] You re-ran the role's lint, typecheck and test yourself (size S: only the affected tests), and they're green.
- [ ] No secrets, credentials or personal data in code, config, fixtures or logs.
- [ ] Errors are handled at the boundaries. No swallowed exceptions or silent fallbacks.
- [ ] Comments: one doc comment at the top of each function, method and class; no line-by-line comments in bodies.
- [ ] Tests: the module is tested at feature level for every AC; no test-per-function padding; no second database container.
- [ ] No dead code, debug output, commented-out blocks or TODOs without a ticket. `bash .claude/skills/integrate-milestone/scripts/check-hygiene.sh --base <integration-branch> --no-unused` is clean for the diff: no scaffold leftovers, stray files or dead doc links, and whatever the ticket replaced was removed.
- [ ] Adopted codebases: the diff follows the existing conventions; untested code it changes got characterization tests first; no unrelated debt was "fixed" inside the ticket; new debt found is reported.
- [ ] Webhooks (when the diff has any): the review checklist in `build-webhooks` → WEBHOOK_STANDARDS.md.
- [ ] Performance: the PERFORMANCE.md checklist for the touched area (no N+1, no unbounded reads, lists paginated or virtualized, slow work off the request path); REALTIME.md and WORKERS.md checklists when the diff uses them.
- [ ] Comments explain the why (constraints, gotchas, BR-/ADR refs), public APIs have doc comments, and any significant technical decision in the diff has an ADR (`documentation` rule).
- [ ] The **Review checklist** of OOP_AND_PATTERNS.md and of each stack guide in the brief's `GUIDES:` line (`coding-foundations`). A violated *must* is P2 (P1 when it affects correctness, security or data); a *prefer* is P3.
- [ ] Follows `engineering-principles.md` and `coding-standards.md`: domain naming, size and complexity limits, typed and validated boundaries, no swallowed errors, timeouts on remote calls, structured logs without PII, no magic values, no new lint suppressions without a reason and a ticket.
- [ ] The commit message follows the git rules and references the ticket.
- [ ] Review comments explain why, cite the file and line, give the fix, and name what was done well.

## Frontend
- [ ] It matches the approved mockups and the DESIGN.md › Components component specs: `check-fidelity.sh <mockup.html> <the running screen URL>` is clean, or each line is explained, for every screen this ticket built (you re-ran it). Without a renderer, compare the screenshots with `mockups/` and say "not checked".
- [ ] Visual values come only from the generated token theme: no raw colors, sizes, radii, shadows or durations in components.
- [ ] Loading, empty, error, success and no-permission states all exist.
- [ ] Accessibility: labels, focus order and visibility, keyboard operation, contrast, ARIA only where needed.
- [ ] Dialogs: focus moves in on open and returns to the trigger on close; the page behind does not scroll while it is open; opening and closing it fast (twice within 60 ms) or clicking its trigger 5 times quickly leaves one dialog and a working page.
- [ ] `check-ui.sh <the running screen URL>` (needs Node + playwright, which the E2E setup installs) shows no unexplained finding on the screens this ticket built, at any of its five widths, `testData` included: the screenshots show the demo seed, not test leftovers.
- [ ] Not the default AI look (design-inspiration UI_QUALITY_BAR §5a): palette, radii, shadows and layout come from the design system.
- [ ] API calls use the generated client, handle every contract error, and don't trust client-side checks for security.
- [ ] Forms (FORMS_AND_VALIDATION.md): the project's form and schema library, the shared/contract schema, validation on blur and submit, first-invalid focus, accessible errors, server field errors mapped, no double submit, schema tests with boundary values.
- [ ] No needless re-renders, waterfalls or unbounded lists. Assets are sized.
- [ ] Motion follows MOTION_AND_3D.md: the technique fits the need, only `transform`/`opacity` animate, timing from the motion tokens, reduced motion honoured; illustrations, Lottie, video and 3D load lazily behind a static frame; 3D only where the direction or PRD calls for it, with pixel ratio capped, render on demand, disposal and a WebGL fallback.

## Backend
- [ ] Every input rule is enforced server-side and matches the form rules exactly (FORMS_AND_VALIDATION.md); unknown fields rejected; validation errors use the contract's `validation_failed` body with per-field details.
- [ ] It conforms to the contract: paths, schemas, status codes, error model, pagination, idempotency.
- [ ] Authorization is checked server-side on every operation (object-level, not just route-level).
- [ ] Inputs are validated. Queries are parameterized. No N+1 queries. Indexes exist for new filters.
- [ ] Transactions cover multi-step writes. No read-modify-write races on counters or balances.
- [ ] Migrations are safe (backward compatible, reversible or documented) and owned by backend.
- [ ] Logs are structured, with no PII or secrets.
- [ ] Tests use the shared test database (`TEST_DATABASE_URL`, one database per worker copied from the template; `setup-docker` → TEST_DATABASE.md). No test, fixture or test script starts a container (`docker run`, Testcontainers, `compose up`).
- [ ] Hosted backend (`hosted:*` or `deploy.backend_platform`): the `service_role` key or admin SDK appears only in edge functions, Cloud Functions or server code, never under the web or mobile paths or in a public env variable; every edge function authenticates the caller and re-checks ownership before using it; writes that span tables run in one database function or edge function, not as several client calls.

## API (architect-reviewer on contracts; backend-reviewer on implementations)
- [ ] Every operation follows ARCHITECTURE.md › API conventions (naming, methods, status codes, the standard error body with stable codes)
- [ ] Auth and scopes declared, object-level authorization stated and implemented, no secrets or PII in URLs
- [ ] Lists paginated (cursor, limit capped) with documented filters and sorts; writes document validation errors
- [ ] Idempotency-Key on retried creates; ETag/If-Match (or a version field) where lost updates matter; async uses 202 + a status resource
- [ ] Changes are additive within the version, or have a deprecation plan + a changelog entry; the contract lints clean
- [ ] Responses conform to the contract (contract or schema-validation tests)

## Integration (integration-reviewer)
- [ ] The provider sits behind a port; no provider types in the domain or contracts
- [ ] Timeouts on every call; retries only where safe, with backoff + jitter; circuit breaker + user-facing fallback; limits respected
- [ ] Inbound webhooks: signature over the raw body, timestamp tolerance, event-id dedup, fast ack + async processing
- [ ] Outbound webhooks: signed, retried with backoff, DLQ, delivery log, subscriber URLs validated (SSRF)
- [ ] Responses validated and mapped; only the needed data sent; residency and classification respected
- [ ] Secrets by name; tests use local mocks or recorded responses, never real providers
- [ ] The ARCHITECTURE.md › Integrations entry is updated with the chosen timeouts, retries and breaker settings

## Database (database-reviewer, plus the backend-reviewer for data-access code)
- [ ] Design principles (`database-standards.md`): constraints in the database, normalized unless an ADR says otherwise, correct types, no EAV or JSON for queried fields, soft delete only where required, migrations tested up/down on a fresh database.
- [ ] `check-migrations.sh` passes: no blocking findings, or justified `migration:allow` markers in contract-phase migrations only.
- [ ] Schema changes match the approved `DATA-MODEL.md` (tables, columns, types, keys, relationships); deviations have a CR.
- [ ] Constraints enforce the invariants: PK, FK with explicit `ON DELETE`, UNIQUE (partial with soft delete), CHECK, NOT NULL.
- [ ] Migrations are zero-downtime (expand → migrate → contract), lock-safe, with separate batched backfills and documented rollback.
- [ ] Every new FK and filter/join/sort column is indexed; hot queries checked with EXPLAIN; no N+1; keyset pagination for large lists.
- [ ] Transactions are short; concurrency is handled (optimistic version, atomic updates, row locks); side effects go through the outbox.
- [ ] Tenant scoping on every tenant-owned query (and RLS where the model requires it).
- [ ] Hosted backend (direct mode): every new table enables RLS in the migration that creates it and has the policies the RLS policy matrix lists (deny by default, one role and operation per policy); each policy has a pgTAP test, allowed and denied; the generated DB types are regenerated in the same change.
- [ ] Naming follows the conventions; money isn't stored as float; timestamps are timestamptz in UTC.
- [ ] Personal and sensitive columns are handled per the classification (encryption, masking, retention); no PII in logs or seeds.

## Mobile
- [ ] It matches the mobile mockups. Safe areas and dynamic type are handled.
- [ ] It works offline or on a poor network as the PRD requires (retries, clear messaging).
- [ ] Lifecycle (background/foreground), permissions and deep links are handled.
- [ ] Platform screen readers and touch-target sizes are covered.
- [ ] No secrets in the bundle. The generated API client is used.

## DevOps
- [ ] Stage order runs checks before any deploy, and production is manual or protected.
- [ ] The same immutable artifact is promoted from staging to production.
- [ ] Secrets are referenced by name, with least-privilege credentials (OIDC where possible).
- [ ] Versions and actions/images are pinned. Caching is correct.
- [ ] A health check, smoke test, rollback path and backup exist, matching `ARCHITECTURE.md › Operations`.
- [ ] Nothing was applied or deployed from the workstation. Only dry-run validation was used.
- [ ] Every task is a named script under the standard name, and `project.json` commands are single calls of them (`setup-docker` → PROJECT_COMMANDS.md). New shell scripts do what no tool can, are used by something, and none is a proof or evidence script. One compose file with a fixed `name:`, one container per service.

## Security
- [ ] Authn/session: secure cookie flags or token handling, expiry, rotation, logout.
- [ ] Authz: no IDOR, no privilege escalation. Deny by default.
- [ ] Injection (SQL/NoSQL/command/template/LDAP), XSS, CSRF, SSRF, open redirects, path traversal.
- [ ] File uploads: type and size limits, storage outside the web root, malware scan if the threat model asks for it.
- [ ] Crypto: vetted libraries, no custom crypto, strong password hashing, TLS everywhere.
- [ ] Rate limiting and lockout on sensitive endpoints. Error messages don't leak internals.
- [ ] Dependencies have no known critical or high vulnerabilities, or carry a documented exception.
- [ ] Every fix has a test that fails without it.

## Design (design-reviewer on designs; uiux-agent at milestone design QA)
- [ ] Every journey has a flow, every flow screen is in the inventory, and every `AC-` maps to a screen and a state.
- [ ] `check-tokens.sh` passes for every theme (contrast and distinctness); mockups and code use tokens only.
- [ ] Colors follow COLOR_METHOD: a stated rationale, the 60-30-10 split per screen, brand colors never mistakable for status colors.
- [ ] If `F-LANDING`: the landing page shows only released features, every section has its LANDING_PAGE.md source, client copy is marked and approved.
- [ ] Every component shown is specified in DESIGN.md › Components, with all its states, and looks the same everywhere.
- [ ] Every component and key screen passes design-inspiration → `UI_QUALITY_BAR.md` (16 of 20, no zero) and follows its `COMPONENTS_*.md` entry; built components are on the dev-only gallery page.
- [ ] Every key screen (default + one unhappy state) exists at desktop and mobile size as a real render; every other state is a described row in the states matrix (every state rendered only in the thorough profile).
- [ ] `check-ui.sh` has run on every key screen; each finding is fixed or explained. The UI_QUALITY_BAR §2 vetoes and the three-second test pass; brand directions pass the difference test, each with a signature element that fails the product-name swap; the layout variants differ in structure (APP_COMPOSITIONS §2).
- [ ] Sample data looks real (UI_QUALITY_BAR check 9): uneven numbers, varied timestamps, names of different lengths, one shared scenario, all from `mockups/sample-data.json`.
- [ ] Logo and custom icons: researched references recorded, original, readable at 16 px, custom icons on the set's grid (LOGO_AND_ICONS.md). Illustrations are about this product, animated calmly with a reduced-motion frame, within budget; generated images only with recorded approval. `check-assets.sh` passes.
- [ ] Copy follows the brand voice, the word list and the BA glossary; client copy is marked.
- [ ] Accessibility: contrast, visible focus, targets, labels, landmarks and headings, no color-only meaning, 320 px reflow, reduced motion.
- [ ] Nothing imitates another company's identity; fonts and images have recorded licenses.
