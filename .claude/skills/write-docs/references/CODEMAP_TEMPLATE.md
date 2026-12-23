# docs/CODEMAP.md: where the code lives

The map agents read **before** opening code, so they go straight to the right files instead of exploring. Built from the real tree (`git ls-files`, the entry points in `project.json`, the folder structure in PRD §11) at every `milestone` run. Keep it to about 150 lines: point, don't describe.

```markdown
<!-- built-from: <short sha of HEAD when the map was last updated> -->
# Code map
> Updated: <ISO> after <ms-n> · Maintained by docs-writer · Planned structure: PRD §11 · Patterns: <project.json → architecture>

## Modules
| Path | Role (owner) | Purpose | Entry point | Depends on |
|---|---|---|---|---|
| <apps/web/> | frontend | <web app> | <src/main.tsx> | <contracts client> |
| <apps/api/> | backend | <HTTP API> | <src/main.ts> | <db, queue> |
| <packages/contracts/> | api-designer (frozen at g2) | <OpenAPI + generated clients> | <openapi.yaml> | — |

## Features → code
| Feature | Screens / routes | API operations | Backend module | Tables | Tests |
|---|---|---|---|---|---|
| F-1 <name> | <path> | <operationId> | <path> | <table> | <path> |

## Reuse before you write (the shared homes)
Search these first; extend what is here instead of writing a second one (FOLDER_STRUCTURES rule 4).
| Home | What is in it (names, one line each) |
|---|---|
| <apps/web/src/components/ui/> | <Button, Input, Dialog, Table, …> |
| <apps/web/src/components/shared/> | <DataTable, EmptyState, Pagination, ConfirmDialog, …> |
| <apps/web/src/hooks/> | <useDebounce, useMediaQuery, usePagination, …> |
| <apps/web/src/lib/utils.ts> | <cn, formatMoney, formatDate, …> |
| <apps/api/src/shared/> | <kernel (ids, money, errors), db (base repository, transactions), auth, events> |
| <apps/api/src/integrations/> | <one adapter per provider: email, storage, payments> |
| <packages/*> | <one line per package: its job and its owner> |

## Shared files (single owner)
| File | Owner | Change by |
|---|---|---|
| <lockfile> | integrator | regenerated at merge |
| <migrations/> | backend | backend ticket + database-reviewer |
| <CI config> | devops | devops ticket |

## Conventions that save searching
- <where tests live next to code, naming>
- <where config and env names are read>
- <generated code: never edit; regenerate with commands.codegen>
```

**Rules:** paths must exist (verify with `git ls-files`); no code excerpts; a path that moved is updated, not left dead; a module with no owner in `project.json` is a finding for the solution-architect.
