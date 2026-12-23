# Application folder structures

The architect picks three things, records them in `project.json → architecture` (`deliver/references/manifest.md`), and copies the matching trees, adapted, into PRD §11 and `ARCHITECTURE.md §13`. **Every top-level folder maps to exactly one owner** in `project.json → roles.*.paths` or `shared_files`. `check-architecture.sh` checks the documents; `check-structure.sh` checks the real code at every integration.

| Choice | Options (pattern) | Default |
|---|---|---|
| 1 · Repo shape (`architecture.repo`) | `single-app` (§5) · `monorepo` (§4) | `monorepo` for 2+ clients, a mobile client or another language; `single-app` for one web client (How the choices are made) |
| 2 · Backend style (`architecture.backend`) | `three-tier` (§1) · `modular-monolith` (§2) · `microservices` (§10) · `serverless` (§11) · `hosted:supabase` · `hosted:firebase` (§15, direct) · `none` | `modular-monolith`; `three-tier` only for ~5 entities of plain CRUD |
| 3 · Add-ons (`architecture.addons`), each only with a trigger | `hexagonal` per module (§3) · `events` (§8) · `cqrs` (§9) · `bff` (§7) · `micro-frontends` (§14) | none |
| Clients | web (§6) · mobile (§12) · another language (§13) | |

## How the choices are made
The architect fills the `architecture-facts` block in `ARCHITECTURE.md › Research` (ARCH_RESEARCH_TEMPLATE §1a), then runs `bash .claude/skills/design-architecture/scripts/recommend-architecture.sh --from docs/delivery/ARCHITECTURE.md`. It prints the recommended `repo`, `backend`, `web`, `mobile` and `addons`, each with a reason, from these thresholds:
| Choice | Rule (backend: checked in this order, the first match wins) |
|---|---|
| repo | 2+ clients, a mobile client, another language or microservices → `monorepo` (§4); otherwise (one web client, its server code in the same app) → `single-app` (§5) |
| backend | 1. a hosted backend is wanted, 1–2 clients, rules low or medium, ≤ 3 integrations, no heavy async work (async work with more than 3 integrations), ≤ 5 devs → `hosted:<platform>` (§15, direct) |
| | 2. ≤ 5 entities, low rules, ≤ 1 integration → `three-tier` (§1) |
| | 3. 3+ teams that need independent deploys → `microservices` (§10, ADR) |
| | 4. spiky or low traffic, no long jobs, no websockets → `serverless` (§11) |
| | 5. otherwise → `modular-monolith` (§2) |
| addons | `hexagonal:<module>` (§3) for each rule-heavy module or one with 2+ providers · `events` (§8) when there is async work · `cqrs` (§9) for reports across modules or reads ≥ 10 × writes · `bff` (§7) when 2+ clients need different data · `micro-frontends` (§14) for 3+ web teams (`team.web_teams`) |

A hosted backend that misses rule 1 is used **as infrastructure** under the backend that rules 2–5 pick (§15). The script never edits `project.json`. A different choice needs an ADR named in `architecture.deviation_adr`; `check-architecture.sh` fails the mismatch without one, and the G1 summary shows "Recommended by the facts: X · chosen: Y (ADR-n)". Re-run it whenever the facts change, including measured ones at a milestone review (LAYERED_BLUEPRINT › Scaling stages).

Names follow official docs and the most-used references, not the kit's habits: Spring stereotypes and NestJS modules (controllers, services, repositories), Turborepo (`apps/`, `packages/`), bulletproof-react (`src/features`), shadcn/ui (`components/ui`, `lib/utils.ts`, `hooks/`), Expo Router (`src/app`), fastapi-best-practices (domain folders), Cockburn (driving and driven adapters), modular-monolith-with-ddd and the Clean Architecture templates (`application`, `domain`, `infrastructure`, `shared`), go.dev (`cmd/`, `internal/`).

## Rules every pattern shares
1. **Organize by capability first, then by layer** inside each module or feature. No top-level `controllers/`, `models/` or `services/` buckets beyond the small 3-tier app (§1).
2. **One door per backend module and per package.** A backend module exposes `index.ts` (Python: `__init__.py`; Java: the module's base package); a package exposes its `package.json` `exports`. Everything else inside is private. **Web and mobile features have no barrel file** (barrels slow builds and defeat tree-shaking); their isolation is enforced by the import lint instead.
3. **Dependencies point inward.** Controllers → use cases → domain; infrastructure implements the ports the use cases define; the domain imports no framework, ORM or SDK.
4. **The reuse ladder (DRY, YAGNI).** Code starts where it is used. A second use in the same app moves it to the shared home for its kind (below). A second app moves it to `packages/`, with one job and one owner. Never a `common`, `helpers` or `misc` catch-all. **Search the shared homes before writing** (CODEMAP lists them); extend by props, variants and composition, never by copying.

   | Kind | Shared home (one app) | Shared home (2+ apps) |
   |---|---|---|
   | UI primitive (Button, Dialog) | `src/components/ui/` | `packages/ui` |
   | UI composite (DataTable, EmptyState) | `src/components/shared/` | `packages/ui` |
   | Hook | `src/hooks/` | `packages/ui` or `packages/utils` |
   | Pure helper | `src/lib/utils.ts` (split into `src/utils/` when it grows) | `packages/utils` |
   | Backend building block (db, auth, logging, events, kernel) | `src/shared/` | `packages/<name>` |
   | Provider adapter | `src/integrations/<provider>/` | `packages/integration-<provider>` |
5. **Two kinds of infrastructure.** Generic, reusable infrastructure (db connection, transactions, base repository, provider adapters) lives once in `shared/` or `integrations/`. A module's own `infrastructure/` holds only what reads and writes its own tables, so it stays private and moves with the module.
6. **Modules own their data.** No joins across modules' tables: call the owner's door, or read a projection (§9).
7. **One owner per folder.** Owned paths of enabled roles never overlap (rule 11). Each pattern names the role per folder.
8. **`packages/` holds only reusable, non-deployable libraries used by 2+ apps; `apps/` holds every deployable, in any language.** Apps import packages, never another app; packages never import apps.
9. **Routing follows the confirmed framework only.** Next.js route groups `(auth)/`, `[id]/` and `page.tsx` exist only in Next.js (§6a); React Router uses a route table (§6b); Expo uses `src/app/` (§12). `check-architecture.sh` fails borrowed routing syntax.
10. **The tree shows everything project.json owns:** every role path and shared file appears in the tree, and every top-level folder has an owner (`check-architecture.sh`).
11. **Nested owners are listed folder by folder.** When the integration role is enabled, the backend's `paths` name its folders under `apps/api` (`src/modules/**`, `src/shared/**`, `src/workers/**`, `migrations/**`, `tests/**`, plus its manifest files) and the integration role owns `apps/api/src/integrations/**`, so no two roles' paths overlap (`deliver/references/manifest.md`).
12. **Checked on the real code.** The devops foundation ticket installs the boundary lint for the stack (`coding-foundations` → BOUNDARIES.md) and a copy-paste check, both in `commands.lint`. The integrator runs `check-structure.sh` at every integration. New projects fail the build on a violation; adopted codebases warn and list the violations in the BASELINE debt register (`architecture.strict`).

## 1. Three-tier (layered), a small CRUD backend
Use for about 5 entities of plain CRUD, one team, a short life. Beyond ~8 entities or with rich rules, use §2, where every module is a small three-tier.
```text
<api-root>/
├── src/
│   ├── controllers/             # tier 1: HTTP only
│   │   ├── products.controller.ts
│   │   ├── orders.controller.ts
│   │   └── schemas/             # generated from the contract
│   ├── services/                # tier 2: business rules; no HTTP, no SQL
│   │   ├── products.service.ts
│   │   ├── orders.service.ts
│   │   └── rules/               # pricing.ts, stock.ts
│   ├── repositories/            # tier 3: the only code that touches storage
│   │   ├── products.repository.ts
│   │   ├── orders.repository.ts
│   │   └── db.ts
│   ├── config.ts                # env vars, validated at startup
│   └── main.ts                  # wires repositories → services → controllers
├── migrations/
└── tests/{services,api}/
```
Rules: `controllers → services → repositories`, one step at a time. Services receive plain values, never HTTP requests; repositories return domain objects, not ORM rows. Never a controller importing `repositories/`, SQL in a service, or rules in a controller. Layers: controllers = L2, services = L3 + L4, repositories = L5 + L6. Owner: backend (`src/**`, `migrations/**`).

## 2. Modular monolith (the default backend)
One deployable with one module per business capability; each module is a small three-tier with one door.
```text
apps/api/src/
├── modules/
│   ├── catalog/
│   │   ├── index.ts             # the door: the only file other modules import
│   │   ├── catalog.module.ts    # registers routes, jobs and event handlers
│   │   ├── http/                # controllers, DTO mapping                   (L2)
│   │   ├── application/         # use cases, policies, ports                (L3)
│   │   ├── domain/              # entities, value objects, events; no framework (L4)
│   │   └── infrastructure/      # ONLY this module's repositories, table mappings, queries (L5)
│   ├── orders/                  # same shape
│   └── payments/                # same shape
├── shared/                      # building blocks every module uses; no business rules
│   ├── kernel/                  # ids, money, errors, clock
│   ├── db/                      # connection, transactions, base repository, pagination
│   ├── auth/  config/  logging/  health/
│   └── events/                  # the event bus (§8)
├── integrations/<provider>/     # reusable provider adapters → integration role when enabled
├── workers/
│   └── main.worker.ts           # second entry point: same modules, consumes the bus
├── module-registry.ts           # the one list of modules (foundation ticket)
└── main.ts                      # composition root for the API
migrations/<module>/…            # each module owns its tables
```
Rules: another module only through its `index.ts` or by an event; a new module is one folder plus one line in `module-registry.ts`, so feature tickets never edit the same file; each module owns its tables (a prefix or a schema). Never import another module's `infrastructure/`, join across modules' tables, or put business rules in `shared/`. **Workers** start inside the API as a second entry point; they become their own app (`apps/worker`) only when they need separate scaling or dependencies, with an ADR. **Extraction (stage 3):** move a module's folder to `apps/<module>`; its `index.ts` becomes a client with the same functions, so callers don't change. Python equivalent: §13's domain folders. Go: `cmd/<app>/main.go` + `internal/<module>/`, no `pkg/` (go.dev).

## 3. Hexagonal (ports and adapters), per module
Only for modules with rich rules or several providers (payments, scheduling, pricing). Other modules keep §2's shape in the same app.
```text
apps/api/src/modules/payments/
├── index.ts
├── payments.module.ts           # wires each port to its adapter
├── domain/
│   ├── payment.ts               # entity: invariants enforced in the constructor
│   ├── money.ts
│   └── events.ts                # PaymentCaptured, PaymentFailed
├── application/
│   ├── capture-payment.ts       # use case
│   └── ports/
│       ├── payment-gateway.port.ts
│       └── payments-repo.port.ts
└── adapters/
    ├── driving/http/            # routes → use cases
    ├── driving/webhooks/stripe.ts   # verified provider events → use cases
    ├── driven/postgres-repo.ts  # implements payments-repo.port
    └── driven/stripe-gateway.ts # implements payment-gateway.port (integration role enabled: src/integrations/stripe/)
```
Rules: use cases depend on ports, never on adapters; tests swap adapters for fakes. Never a provider SDK in `domain/` or `application/`, or a webhook writing to the database directly. List hexagonal modules in `architecture.addons` (`"hexagonal:payments"`).

## 4. Monorepo (web + API + mobile + more)
```text
<repo>/
├── apps/                        # every deployable, any language; never import each other
│   ├── web/                     # §6                               → frontend
│   ├── api/                     # §2 (+§3 per module)              → backend
│   ├── mobile/                  # §12                              → mobile
│   └── ai/                      # another language, §13            → integration or backend
├── packages/                    # used by 2+ apps; never import apps
│   ├── contracts/               # OpenAPI, generated clients, schemas, event schemas → api-designer
│   ├── ui/                      # design system, once 2+ apps use it              → frontend
│   ├── config/                  # eslint, tsconfig, test presets                  → integrator
│   └── integration-<provider>/  # one provider adapter used by 2 deployables      → integration
├── e2e/                         # journeys across apps             → qa
├── infra/                       # IaC, containers, platform config → devops
├── pnpm-workspace.yaml          # apps/*, packages/* (no ** globs)  → integrator
├── turbo.json                   # task graph, cache, changed-only CI → devops
├── package.json                 # root scripts only: dev, build, test, lint → integrator
└── .dependency-cruiser.cjs      # the boundary rules (BOUNDARIES.md) → devops
```
Rules: pnpm workspaces + Turborepo by default (Nx only when the client already uses it). Each package has one job, an `exports` field, its own tsconfig extending `packages/config`, and one owner; packages are named `@<scope>/<name>` and referenced as `workspace:*`. CI runs only what changed: `turbo run test --filter=...[origin/develop]`. Never `apps/web` importing `apps/api`, a catch-all package (`common`, `integrations`, `shared`), deep imports past `exports`, or `../` imports between packages. A non-JavaScript app carries a minimal `package.json` whose scripts call its own toolchain, so one task graph runs everything.

## 5. Single full-stack app (Next.js, one deployable)
One web client with SEO and an app, a small team. When a second client arrives, move `src/server/` to `apps/api` (§4); the doors stay the same.
```text
<repo>/
├── src/
│   ├── app/                     # routing only (§6a)                → frontend
│   │   ├── (marketing)/ (auth)/ (app)/
│   │   └── api/                 # thin handlers: parse → call a door → backend
│   ├── features/<feature>/      # §6                                → frontend
│   ├── components/  hooks/  lib/  config/  styles/   # §6           → frontend
│   ├── server/                  # every file starts with import "server-only" → backend
│   │   ├── modules/<module>/    # §2 shape, with index.ts
│   │   ├── shared/              # db, auth, logging
│   │   └── jobs/
│   └── contracts/               # schemas shared by client and server → api-designer
├── migrations/ or prisma/       #                                   → backend
└── e2e/                         #                                   → qa
```
Rules: `app/api/**` and server actions only call `server/modules/*/index.ts`; validation schemas come from `src/contracts/`. Never a feature or component importing `src/server/`, business rules in a route handler, or a second API layer beside `app/api`. Owners split by folder, never by file: frontend owns `src/app/**` except `src/app/api/**`, plus `src/{features,components,hooks,lib,config,styles}/**`; backend owns `src/app/api/**`, `src/server/**` and the migrations.

## 6. Web app: feature folders and shared homes (every web client)
```text
apps/web/src/
├── app/                         # routes only: thin pages compose features (§6a / §6b)
├── features/
│   ├── cart/                    # one folder per feature; NO index.ts barrel
│   │   ├── components/          # CartDrawer.tsx, CartLine.tsx (built from components/ui and shared)
│   │   ├── hooks/               # useCart.ts: hooks only this feature needs
│   │   ├── api/                 # cart.queries.ts: the only caller of the contract client
│   │   ├── stores/              # client state for this feature only
│   │   ├── types/               # types only this feature uses
│   │   └── cart.test.tsx
│   ├── checkout/  catalog/  orders/
├── components/
│   ├── ui/                      # design-system primitives (shadcn/ui adds these), or packages/ui
│   ├── shared/                  # reused composites: DataTable, EmptyState, Pagination, ConfirmDialog
│   ├── layout/                  # app shell, sidebar, navbar, breadcrumbs
│   └── providers/               # theme, query client, auth session
├── hooks/                       # common hooks used by 2+ features: useDebounce, useMediaQuery, usePagination
├── lib/
│   ├── api/                     # generated-client wiring: base URL, auth, error mapping
│   └── utils.ts                 # cn() and small pure helpers (the file shadcn writes)
├── config/                      # site, navigation and route constants
├── stores/                      # app-wide UI state only (never server data)
├── types/                       # app-level types (contract types come from packages/contracts)
└── styles/                      # generated token theme (tokens.json → CSS variables)
apps/web/public/  apps/web/tests/
```
Import direction (enforced): `app → features → components / hooks / lib / config / stores / types`. A feature **never imports another feature**: compose two features in a route, or move what both need to a shared home. Shared homes never import features. Server state lives in the query cache or Server Components, never in a store. Never a second Button, Table or Modal inside a feature, or a hook or helper written twice. Owner: frontend owns all of `apps/web/`; a new feature is a new folder, so parallel tickets never edit the same file; the design-foundation ticket creates the shared homes first.

### 6a. Routing with Next.js (App Router)
```text
src/app/
├── (auth)/                       # public sign-in flows; centered layout, no app navigation
│   ├── login/page.tsx  register/page.tsx  forgot-password/page.tsx  verify-email/page.tsx
│   └── layout.tsx  error.tsx  loading.tsx
├── (app)/                        # authenticated product (name per shell: (dashboard), (admin)…)
│   ├── dashboard/{page,loading}.tsx
│   ├── <feature>/{page.tsx, [id]/page.tsx, new/page.tsx}   # pages compose src/features/<feature>
│   ├── settings/page.tsx
│   ├── layout.tsx                # app shell + the server-side auth guard
│   └── error.tsx  loading.tsx  not-found.tsx
├── (marketing)/                  # landing (F-LANDING) at "/", pricing, legal
│   └── page.tsx  pricing/page.tsx  layout.tsx
├── api/                          # route handlers: health, webhooks, BFF endpoints
├── layout.tsx                    # root layout: fonts, providers, metadata defaults
├── global-error.tsx  not-found.tsx  sitemap.ts  robots.ts
└── globals.css                   # imports the generated token theme
src/middleware.ts                 # cheap checks: auth redirect, locale, headers
```
Route-local pieces may sit in a private `_components/` folder next to the page. Server-only modules (`lib/auth`, server data access) are never imported by a client component.

### 6b. Routing with React + Vite (React Router)
```text
apps/web/
├── index.html
├── vite.config.ts                # build, aliases, dev proxy to the API
└── src/
    ├── main.tsx                  # mounts providers + the router
    └── app/                      # routing only
        ├── router.tsx            # createBrowserRouter table, lazy() per route module
        ├── layouts/              # auth-layout.tsx, app-layout.tsx, marketing-layout.tsx (F-LANDING)
        ├── guards/require-auth.tsx   # convenience only: the API enforces every permission
        └── routes/{auth,app,marketing}/…  not-found.tsx  error-boundary.tsx
```
Areas are plain folders and layout routes: parentheses mean nothing to Vite or React Router. With `F-LANDING`, prerender `marketing/` at build time. React Router's framework mode follows its own `app/routes.ts`, recorded in the stack ADR.

## 7. Backend for frontend (BFF)
When web and mobile need very different data shapes, or a partner needs its own surface. In §5, `src/app/api` already is the web BFF.
```text
apps/
├── web/  mobile/
├── bff-web/                      # composes core calls for web screens   → backend
├── bff-mobile/                   # trimmed, offline-friendly payloads     → backend
└── api/                          # §2: the core                           → backend
packages/contracts/{core,bff-web,bff-mobile}/
```
Rules: a BFF only composes and reshapes core API calls; it has no business rules and no database. Clients never call the core API and a BFF for the same screen.

## 8. Event-driven, with an outbox
For work that must follow a change but not inside the request (emails, payments, search updates).
```text
apps/api/src/
├── modules/orders/
│   ├── domain/events.ts               # OrderPlaced { orderId, total, occurredAt }
│   ├── application/place-order.ts     # saves the order + an outbox row in ONE transaction
│   └── infrastructure/outbox.repo.ts
├── modules/notifications/
│   └── application/handlers/on-order-placed.ts   # idempotent: dedupes by event id
├── shared/events/
│   ├── bus.ts                         # in-process first; a queue later, same interface
│   ├── outbox-relay.ts                # worker: publish unsent rows, mark them sent
│   └── registry.ts                    # event → handlers, one list
└── workers/main.worker.ts
packages/contracts/events/OrderPlaced.v1.json   # versioned; additive changes only
```
Rules: every handler is idempotent and keyed by the event id; failures retry with backoff, then dead-letter. Never publish straight to a queue inside the transaction.

## 9. CQRS, per module
For read screens that join several modules, or reads that far outnumber writes.
```text
apps/api/src/modules/
├── orders/
│   ├── application/commands/place-order.ts      # write side: domain + repository
│   ├── application/queries/order-history.ts     # read side: SQL on a read table, no domain objects
│   └── infrastructure/read-models/order-history.projection.ts   # updated from events
└── reporting/                                   # reads that span modules live here
    ├── index.ts
    ├── projections/sales-by-day.projection.ts
    └── queries/sales-dashboard.ts               # reads projections only
```
Rules: cross-module reads go in a `reporting` module built from events, never in a top-level `queries/` folder reading every module's tables. Each projection can be rebuilt from scratch.

## 10. Microservices (only with an ADR)
For 15+ developers in teams that need independent deploys, or very different scaling or compliance needs. Start from §2 and extract modules (stage 3).
```text
apps/
├── catalog/  orders/  payments/  notifications/   # each = one §2/§3 module: own database, pipeline job, deploy
└── gateway/                                       # routing, auth, rate limits (or a managed gateway)
packages/
├── contracts/{catalog,orders,payments,events}/    # one contract per service + versioned events
└── platform-node/                                 # logging, tracing, auth client; versioned, no business code
infra/<platform>/<service>/
```
Rules: one database per service; calls through generated clients with timeouts and circuit breakers; each service deploys alone. Never two services on one database.

## 11. Serverless functions
For spiky or low traffic and event glue; not for steady load, long jobs or WebSockets.
```text
apps/api/
├── functions/                    # one thin handler per route or trigger
│   ├── http/orders-create.ts  queue/order-placed.ts  cron/nightly-report.ts
├── src/modules/<module>/         # §2 modules, unchanged
├── src/shared/                   # db (pooled for many short-lived functions), auth, logging
└── sst.config.ts | serverless.yml | wrangler.toml
```
Rules: a handler parses the input, calls one door and returns; no business rules in handlers, so the code moves to containers without a rewrite.

## 12. Mobile app (React Native + Expo)
```text
apps/mobile/
├── src/
│   ├── app/                      # expo-router routes only: (auth)/, (tabs)/ (SDK 55+ default)
│   ├── features/<feature>/       # components/, hooks/, api/, stores/, types/ (as §6, no barrel)
│   ├── components/{ui,shared}/   # native primitives themed by tokens; reused composites
│   ├── hooks/                    # common hooks used by 2+ features
│   ├── lib/
│   │   ├── api/                  # generated client wiring, auth
│   │   ├── offline/              # write queue, retry, conflict rules
│   │   └── storage/              # secure storage for tokens
│   ├── constants/                # app-wide constants
│   └── theme/                    # generated from tokens.json
├── app.config.ts  eas.json  metro.config.js
```
Rules: §6's feature rules; shares `packages/contracts` with the web, never DOM components from `packages/ui`. Owner: mobile.

## 13. Another language in the repo (polyglot)
An AI, data or ML service in Python beside a TypeScript product: one more app, domain-first.
```text
apps/ai/                          # → the role the architect names (integration or backend)
├── package.json                  # scripts only, so turbo runs it: "test": "uv run pytest"
├── pyproject.toml  uv.lock
├── .importlinter                 # router → service → models, per domain (BOUNDARIES.md)
├── src/                          # the package itself; a sub-package only when one app holds several systems
│   ├── recommendations/          # one folder per domain
│   │   ├── router.py             # FastAPI routes
│   │   ├── service.py            # rules; no FastAPI imports
│   │   ├── schemas.py            # Pydantic request/response models
│   │   ├── models.py             # storage models
│   │   └── dependencies.py
│   ├── search/                   # same shape
│   ├── config.py  database.py  exceptions.py
│   └── main.py
├── alembic/
└── tests/
packages/contracts/ai/openapi.yaml   # the TypeScript API calls it through a generated client
```
Rules: languages meet only through a contract (HTTP or a queue), never shared code or hand-copied types; each keeps its own toolchain and lockfile. Django: one project plus apps (`<app>/{models,views,urls,admin,tests}.py`, `migrations/`).

## 14. Micro-frontends (several teams, one large web app)
```text
apps/
├── shell/                        # host: layout, auth, routing, loads remotes
├── mf-catalog/                   # team A: a module-federation remote
└── mf-checkout/                  # team B
packages/ui/  packages/contracts/  # versioned, shared
```
Rules: remotes never import each other; each deploys alone; one team owns the shell.

## 15. Hosted backend (Supabase, Firebase)
The platform provides the database, auth, storage and functions. Two modes; `recommend-architecture.sh` picks one from the facts (How the choices are made):
| Mode | Use when | `architecture.backend` | Our own API |
|---|---|---|---|
| **Direct** | 1–2 clients, rules low or medium, ≤ 3 integrations, no heavy async work, ≤ 5 devs | `hosted:supabase` · `hosted:firebase` | none: clients call the platform, protected by row-level security (RLS) or security rules; edge functions hold server-only logic |
| **As infrastructure** | anything bigger: rich rules, many integrations, background work, a larger team | what rules 2–5 pick (usually `modular-monolith`) | pattern §2 unchanged, using the platform's database, auth and storage |

Both modes set `deploy.backend_platform` (ship/targets/supabase.md; Firebase: paas.md). A managed database alone (Neon, PlanetScale, RDS) is a hosting choice: the pattern does not change.

**Direct mode, Supabase:**
```text
<repo>/
├── apps/web/  apps/mobile/       # §6 / §12; only each feature's api/ folder calls the platform client
├── supabase/                     # → backend (the database-architect designs the schema and RLS)
│   ├── config.toml               # local stack settings (supabase start, through infra:up)
│   ├── migrations/               # SQL, timestamped; every create table is followed by enable row level security + its policies
│   ├── functions/<name>/         # edge functions: server-only logic, webhooks, service-role work
│   │   └── index.ts
│   ├── tests/                    # pgTAP: one test per policy, allowed and denied
│   └── seed.sql                  # local and test data only
└── packages/contracts/           # → api-designer
    ├── db.types.ts               # supabase gen types typescript: the contract for direct table access
    └── functions/<name>.openapi.yaml   # one per edge function
```
In a single app (§5) the generated types live in `src/contracts/db.types.ts`. The platform client is created once in `lib/api/` (web) or `src/lib/api/` (mobile) with the anon key; features call it only from their `api/` folder.

**Direct mode, Firebase:**
```text
<repo>/
├── firebase.json  .firebaserc    # → devops (project ids per environment, by name)
├── firestore.rules  storage.rules  firestore.indexes.json   # → backend; deployed with the code
├── functions/src/<name>.ts       # → backend: server-only logic, triggers, admin SDK work
└── tests/rules/                  # → backend: rules tests on the emulator, allowed and denied
```

**As infrastructure:** §2 unchanged. The platform SDK lives once in `src/shared/` (db, auth, storage) or `src/integrations/<platform>/` behind ports; modules never import it. Migrations stay with the backend (`supabase/migrations/` or the ORM's), and every table still enables RLS with no public policy, so the anon key reads nothing.

Rules:
1. **RLS or security rules on every table or collection, denied by default.** A table without policies is closed; each policy is written for one role and one operation (the RLS policy matrix in DATA-MODEL.md).
2. **The `service_role` key and the admin SDK stay server-side:** only in edge functions, Cloud Functions or our own API. The anon key may ship to clients. `check-structure.sh` fails `SUPABASE_SERVICE_ROLE_KEY` or a `firebase-admin` import under the web or mobile paths.
3. **Business rules that span tables live in database functions or edge functions**, never trusted to the client. The client may only do what one RLS policy allows.
4. **Migrations, functions and rules deploy through CI only** (`guard-prod.sh` blocks the platform's deploy commands from the workstation). Locally the orchestrator starts the platform's stack once (`app.sh services`; setup-docker → LOCAL_SERVICES.md).
5. **Contracts are frozen at G2:** the generated DB types, the RLS policy matrix and an OpenAPI file per edge function (API_CONTRACTS.md › Hosted backend). Regenerate the types after every migration; CI fails when they differ.
Owners: backend owns `supabase/**` (or the Firebase rules, functions and rules tests); the database-architect designs the schema and the RLS matrix; the api-designer owns the generated types and the edge-function OpenAPI files under `contracts.paths`; devops owns the platform config per environment. Layers: edge functions = L2 + L3, RLS policies and database functions = L5 + L6, the platform client = L0's data access.

## Infrastructure folder
```text
infra/
├── docker/              # Dockerfiles, compose files
├── <iac tool>/          # terraform | cdk | pulumi
│   ├── modules/
│   └── envs/{staging,production}
├── platform/            # vercel.json, fly.toml, render.yaml, eas.json, …
└── scripts/             # backup.sh, smoke.sh
```
