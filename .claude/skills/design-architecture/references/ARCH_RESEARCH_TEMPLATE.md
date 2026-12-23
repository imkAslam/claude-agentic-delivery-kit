# ARCHITECTURE.md › Research template

````markdown
> Status: in-review · Owner: solution-architect · Sources: PRD.md, PRD.md › Analysis, web (cited below) · Updated: <ISO>

# Architecture research

## 1. Drivers (from the PRD)
| Driver | Value | PRD ref | Weight (1–5) |
|---|---|---|---|
| Expected users / growth | 5k MAU → 100k in 18 months | §1, §6 | 4 |
| Latency target | p95 < 300 ms | §6 | 4 |
| Realtime | order status updates | F-3 | 3 |
| Data sensitivity | personal data, payments via provider | §6 | 5 |
| Team skills | TypeScript | intake D-9 | 5 |
| Budget / hosting | < <amount>/month, managed preferred | intake D-4 | 3 |

## 1a. Facts (the `architecture-facts` block, read by recommend-architecture.sh)
Fill every key from an input, never from habit. The script reads the first fenced block whose info string is `json architecture-facts`; keep it valid JSON (no comments).
```json architecture-facts
{ "clients": ["web", "mobile"], "entities": 12, "modules": 5, "rules": "medium",
  "rule_heavy_modules": ["payments"], "integrations": ["stripe", "email"], "async_work": true,
  "reporting_across_modules": false, "read_write_ratio": 5, "traffic": "steady",
  "realtime": false, "offline": false, "other_languages": [],
  "team": { "devs": 3, "teams": 1, "independent_deploys": false, "web_teams": 0 },
  "client_shapes_differ": false, "hosted_backend": "none", "compliance": [] }
```
| Fact | Values | Source |
|---|---|---|
| `clients` | `web`, `mobile`, `partner-api`, … | PRD §1 scope, BA personas |
| `entities` · `modules` | counts | BA conceptual entities · BA features grouped by capability |
| `rules` · `rule_heavy_modules` | `low` (CRUD checks) · `medium` · `high` (calculations, state machines, many BR ids); modules with rich rules or 2+ providers behind one port | BA business rules (BR ids per module) |
| `integrations` | provider names | BA features, intake (payments, email, SMS, identity, AI) |
| `async_work` | true when work must follow a change outside the request, or runs longer than a request (with more than 3 integrations it counts as heavy) | BA journeys, PRD §6 NFRs |
| `reporting_across_modules` · `read_write_ratio` | true/false · reads per write | BA reports and dashboards · PRD §6 (expected traffic) |
| `traffic` | `steady` · `spiky` · `low` | PRD §6, intake (usage pattern) |
| `realtime` · `offline` | true/false | PRD features, NFRs |
| `other_languages` | e.g. `["python"]` for an AI or data service | intake, integrations, team skills |
| `team` | developers, teams, whether teams need independent deploys; optional `web_teams` (teams that each own part of the web app, default 0) | intake |
| `client_shapes_differ` | true when the clients need very different data per screen | BA journeys per client |
| `hosted_backend` | `none` · `supabase` · `firebase` | intake (client preference or existing platform) |
| `compliance` | e.g. `["gdpr", "hipaa"]` | intake, THREAT-MODEL.md |

Then run `bash .claude/skills/design-architecture/scripts/recommend-architecture.sh --from docs/delivery/ARCHITECTURE.md` and paste its output into §5. A choice that differs from it needs an ADR, named in `project.json → architecture.deviation_adr`.

## 2. Sources fetched
| # | Title | URL | Tier | Fetched | Supports claim |
|---|---|---|---|---|---|
| S1 | <title> | <url> | 1 | <date> | Modular monolith first; extract services when … |
| … (at least 5) | | | | | |

## 3. Candidate architectures
### C1 Modular monolith + managed Postgres + queue for async
- **Fits because:** … (S1, S3)
- **Scales by:** … (S2)
- **Risks:** …
### C2 <alternative>
### C3 <alternative>

## 4. Scoring
| Driver (weight) | C1 | C2 | C3 | Evidence |
|---|---|---|---|---|
| Team skills (5) | 5 | 3 | 3 | — |
| Scalability to target (4) | 4 | 5 | 4 | S2, S4 |
| … | | | | |
| **Weighted total** | | | | |

## 5. Recommendation
**C1**, *evidence-backed* (S1, S2, S4). Scaling path: stages 1→3 (see ARCHITECTURE §12).
Recommended by the facts (recommend-architecture.sh): repo … · backend … · addons … · chosen: … (same, or ADR-00n for the difference).
Conditions that would change this choice: …

## 6. Technology choices per layer (summary; ADRs follow)
| Layer | Choice | Alternatives | Evidence | ADR |
|---|---|---|---|---|

## 7. Open questions for G1
| Question | Options | Consequence |
````
