# Project manifest: `.claude/project.json`

The **solution-architect** writes this file at the `boundaries` step (lane plan). It is validated at the `foundation` step (lane build). Every agent, hook and adapter reads it. **Commands and paths are never hardcoded in the kit.** They always come from here. Until the architect creates it, the hooks fall back to safe defaults.

## Schema
```jsonc
{
  "version": 1,
  "name": "<project-slug>",
  "architecture": {                   // the patterns in design-architecture → FOLDER_STRUCTURES; check-structure.sh reads them
    "repo": "<single-app|monorepo>",
    "backend": "<three-tier|modular-monolith|microservices|serverless|hosted:supabase|hosted:firebase|none>",   // hosted:* = the client talks to the platform directly (FOLDER_STRUCTURES §15)
    "web": "<feature-folders|none>", "mobile": "<feature-folders|none>",
    "addons": [],                     // only with a trigger: "hexagonal:<module>", "events", "cqrs", "bff", "micro-frontends"
    "strict": true,                   // false for an adopted codebase: structure violations warn and go to the BASELINE debt register
    "deviation_adr": null             // "ADR-00n" when these choices differ from recommend-architecture.sh; the ADR must exist in docs/adr/
  },
  "stack": {                          // a free choice; one ADR per significant choice in docs/adr/
    "package_manager": "<…>",
    "languages": ["<…>"],
    "frontend": "<framework|null>", "backend": "<framework|null>", "mobile": "<framework|null>",
    "orm": "<…|null>", "database": "<…|null>",
    "test": "<unit test runner>", "e2e": "<web e2e tool|null>", "mobile_e2e": "<…|null>"
  },
  "roles": {                          // enable only the roles the PRD needs
    "frontend": { "enabled": true,  "agent": "frontend-engineer", "reviewer": "frontend-reviewer",
                  "paths": ["<frontend-root>/**"], "guides": ["typescript", "react", "nextjs"],
                  "commands": { "lint": "<cmd>", "typecheck": "<cmd>", "test": "<cmd>" } },
    "backend":  { "enabled": true,  "agent": "backend-engineer",  "reviewer": "backend-reviewer",
                  "paths": ["<backend-root>/**"], "guides": ["typescript", "node", "nestjs"],   // coding-foundations guides (file names, lowercase); OOP_AND_PATTERNS and PERFORMANCE always apply; add "realtime" / "workers" only when the architecture uses them
                  "commands": { "lint": "<cmd>", "typecheck": "<cmd>", "test": "<cmd>" } },
    "mobile":   { "enabled": false, "agent": "mobile-engineer",   "reviewer": "mobile-reviewer",
                  "paths": ["<mobile-root>/**"], "commands": {} },
    "integration": { "enabled": false, "agent": "integration-engineer", "reviewer": "integration-reviewer",
                  "paths": ["<integrations-root>/**"], "commands": { "test": "<cmd>" } },   // enable when the product talks to external providers
    "devops":   { "enabled": true,  "agent": "devops-engineer",   "reviewer": "devops-reviewer",
                  "paths": ["<ci-config-path>", "<infra-root>/**", "<container-files>"],
                  "commands": { "lint": "<pipeline/IaC validate cmd>" } },
    "qa":       { "enabled": true,  "agent": "qa-agent",          "reviewer": "frontend-reviewer",
                  "paths": ["<e2e-root>/**"], "commands": { "test": "<e2e cmd>" } },
    "security": { "enabled": false, "agent": "cybersecurity-agent", "reviewer": "security-reviewer",
                  "paths": [], "commands": {} }
  },
  "shared_files": {                   // glob → the single owner (a role name or "integrator")
    "<root dependency manifest>": "integrator",
    "<lockfile>": "integrator",
    "<migrations-root>/**": "backend"
  },
  "contracts": { "type": "<openapi|graphql|rpc|…>", "paths": ["contracts/**"], "codegen_cmd": "<cmd>" },
  "pre_build_paths": ["<extra globs allowed before g2, e.g. mock-server config>"],   // optional; guard-coding.sh
  "commands": {                       // repo-wide; used by the integrator and by the commit gate on main-session commits
                                      // each value is ONE call of the project's own script under its standard name, e.g. "pnpm test",
                                      // "make test" (setup-docker → PROJECT_COMMANDS.md); never a chain. check-hygiene.sh › commands
    "install": "<cmd>", "dev": "<cmd>", "lint": "<cmd>", "typecheck": "<cmd>",
    "test": "<cmd>", "e2e": "<cmd>", "build": "<cmd>", "migrate": "<cmd>",   // dev, test and build are REQUIRED once the foundation is done: app.sh start|test|build call them
    "seed": "<optional: sample data>", "services_up": "<optional: pnpm infra:up; default: docker compose up -d --wait>", "services_down": "<optional: pnpm infra:down>",
    "perf": "<optional: Lighthouse / load-test cmd used by the performance-specialist>",
    "unused": "<optional: unused files/exports/dependencies check, e.g. knip, vulture; used by check-hygiene.sh>"
  },
  "docs": { "layout": "lean", "limits": {} },   // layout: "lean" (default; deliver/references/documents.md) | "classic" (a run that started before the lean set keeps its documents)
                                      // limits: this project's own line limits, e.g. { "PRD.md": 1000 }; the human decides (documents.md: never cut a required format)
  "hygiene": { "allow": [ { "path": "<glob>", "reason": "<why this file or folder is a deliberate exception>" } ] },   // optional; read by integrate-milestone/scripts/check-hygiene.sh. An entry without a reason fails the check
  "dev_url": "http://localhost:<port>",
  "services": [                        // backing services for dev/test (see setup-docker → LOCAL_SERVICES.md)
    { "name": "db",   "kind": "postgres", "provider": "docker", "image": "postgres:16-alpine", "env": ["DATABASE_URL"] },
    { "name": "mail", "kind": "smtp",     "provider": "docker", "image": "axllent/mailpit",    "env": ["SMTP_HOST", "SMTP_PORT"] }
    // "provider": "remote" only when Docker is unavailable or there's no local substitute; the human sets the values in .env
  ],
  "tracker": { "kind": "local|linear|github", "project": "<key or repo>", "team": "<team|null>" },
  "ci":      { "kind": "github|gitlab", "default_branch": "main" },   // released code; develop and the Git Flow branches come from rules/git.md
  "deploy": {
    "target": "vercel|docker-vps|fly|railway|render|aws",
    "mobile_target": "eas|null",
    "backend_platform": "supabase|firebase|null",   // a hosted backend's own deploy (ship/targets/supabase.md, paas.md › Firebase); null otherwise
    "staging_url": "<url>", "prod_url": "<url>", "health_path": "/health",
    "required_secrets": ["<SECRET_NAME>", "…"],      // names only, never values
    "prod_markers": ["prod", "production"]           // words that mark a production pipeline trigger
  },
  "tools": { "gitleaks": false, "sonarqube": false, "coderabbit": false, "strix": false },   // detected, never assumed
  "validated_at": null
}
```

## Rules
- `paths` globs are relative to the repo root and use `*`, `**` and `?` only (no `{a,b}` braces). Hooks and the ownership check match against them.
- Owned paths of enabled roles **must not overlap**, except through `shared_files`, which names one owner per glob. When one role's folder sits inside another's (the integration role's `apps/api/src/integrations/**` inside the backend app), list the outer role's folders one by one instead of `<backend-root>/**` (`design-architecture/references/FOLDER_STRUCTURES.md` rule 8).
- After G2, `contracts.paths` are read-only for every role, and for the solution-architect too unless a change request on `g2` is open.
- `deploy.required_secrets` are checked by **name** only (`gh secret list` / `glab variable list`).
- `architecture` names the patterns the PRD §11 tree follows; changing it after G1 is a change request on g1, like any stack change.
- `architecture` starts from `design-architecture/scripts/recommend-architecture.sh` (the facts in `ARCHITECTURE.md › Research`). Any choice that differs from its output names its ADR in `architecture.deviation_adr`; `check-architecture.sh` fails otherwise.
- `architecture.backend: hosted:<platform>` means direct mode: the clients call the platform, protected by row-level security or security rules (FOLDER_STRUCTURES §15). Our own API on the platform's database or auth is a normal backend value plus `deploy.backend_platform`; a managed database alone (Neon, PlanetScale, RDS) changes neither field.
- `deploy.backend_platform` is set whenever migrations, functions or rules deploy to Supabase or Firebase. They deploy through CI only (`guard-prod.sh`).
- Whenever this file changes, the solution-architect also refreshes `.claude/PROJECT.md` (the short summary that `CLAUDE.md` imports).
