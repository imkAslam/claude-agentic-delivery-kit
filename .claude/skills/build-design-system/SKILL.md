---
name: build-design-system
description: "Design system toolkit: UX structure (information architecture, user flows, low-fidelity wireframes, screen inventory, states matrix, copy deck in DESIGN.md › UX), design tokens in the W3C DTCG format (primitive → semantic → component tiers, light and dark themes, web and mobile theme mappings), the component specification (DESIGN.md › Components: anatomy, variants, sizes, states, behavior, accessibility), a token and WCAG contrast checker, a PNG renderer for mockups, and design QA of built screens against the approved mockups."
when_to_use: "Use when writing DESIGN.md › UX, DESIGN.md › Components or tokens.json, building or rendering mockups, checking contrast, mapping tokens into a web or mobile theme, reviewing designs, or running milestone design QA."
argument-hint: "[structure | tokens | system | mockups | qa]"
---

# Build design system

Turns the approved brand into a buildable system: structure first, then tokens, then components, then high-fidelity mockups. Everything visual traces back to **tokens.json**, and every design claim has a real render behind it.

## When to Use
- **uiux-agent, design mode** (lane `plan`, `design-fork`): DESIGN.md › UX → tokens.json → DESIGN.md › Components → mockups
- **uiux-agent, design-QA mode** (lane `build`, before `mbr:<ms>`): REVIEW.md › Design QA
- **design-reviewer:** the checklists in DESIGN_QA.md §A
- **frontend / mobile engineers:** mapping tokens into the theme (DESIGN_TOKENS.md §8) and building components from their specs

## Instructions

### Step 0: Load the inputs
`DESIGN.md › Brand` (or the chosen direction in `DESIGN.md › Directions`), `PRD.md` (journeys, AC, NFRs incl. accessibility and locales), `PRD.md › Analysis` (personas, permissions, glossary), the contracts (the data each screen shows), ARCHITECTURE (realtime or polling, offline), and the design-inspiration load order.

### Step 1: Structure, low fidelity
Write `docs/delivery/DESIGN.md › UX` §1–§6 with [UX_STRUCTURE.md](references/UX_STRUCTURE.md): principles, IA and sitemap, a flow per journey, text wireframes for the key screens, the inventory and the states matrix. Send it to the **design-reviewer** (through the orchestrator) before building high-fidelity mockups. Fix structural findings first; they are cheap now and expensive later.

### Step 2: Tokens
Write `docs/delivery/tokens.json` (light) **and** `docs/delivery/tokens.dark.json` per [DESIGN_TOKENS.md](references/DESIGN_TOKENS.md), using the DESIGN.md › Brand values and the tokens the chosen visual style needs (define-brand → VISUAL_STYLES.md §2). Both themes are the default; only a client who asked for one theme (recorded in DESIGN.md › Brand) gets one file. Then run:
```bash
bash ${CLAUDE_SKILL_DIR}/scripts/check-tokens.sh --theme docs/delivery/tokens.dark.json docs/delivery/tokens.json
```
Fix every failure by adjusting the semantic mapping (pick another primitive step), not by lowering the minimum. Paste the result into DESIGN.md › Brand §3.

### Step 3: Component specification
Write `docs/delivery/DESIGN.md › Components` with [DESIGN_SYSTEM_TEMPLATE.md](references/DESIGN_SYSTEM_TEMPLATE.md): the foundations, the inventory of components the screens actually use, one spec per component (anatomy, variants, sizes, states, tokens, behavior, accessibility, content), and the patterns.

### Step 4: High-fidelity mockups
Write `docs/delivery/mockups/sample-data.json` first if it is missing, and extend it for the new screens. Follow the design-inspiration MOCKUP_TEMPLATE: start the two G1 screens from the layouts the client chose and the others from an APP_COMPOSITIONS or PAGE_LAYOUTS composition, mark the regions with `data-ui`, show the direction's signature element, and build from [assets/mockup-kit.css](assets/mockup-kit.css) (copied once to `docs/delivery/mockups/`), after capturing and looking at the anchor references (define-brand → DESIGN_RESEARCH §1). Generate each mockup's `:root` from `check-tokens.sh --css`, use only the specified components. Mock the **key screens only** (each milestone journey's screens, landing and auth): the default state plus one unhappy state; every other cell of the states matrix stays a described row (the `thorough` profile mocks every cell). Run `bash ${CLAUDE_SKILL_DIR}/scripts/check-ui.sh <mockup.html>` on each file and fix the findings it prints. Render every file at both sizes:
```bash
bash ${CLAUDE_SKILL_DIR}/scripts/render-png.sh docs/delivery/mockups/S-03-orders-list-default.html docs/delivery/mockups/S-03-orders-list-default.png 1440x900
bash ${CLAUDE_SKILL_DIR}/scripts/render-png.sh docs/delivery/mockups/S-03-orders-list-default.html docs/delivery/mockups/S-03-orders-list-default.mobile.png 390x844
```

For a landing page or any other public page, also follow [references/SEO.md](references/SEO.md) for metadata, canonical URLs, sitemap and robots.
The landing hero, the auth brand panel, onboarding and empty states show an **animated illustration about this product** ([references/ILLUSTRATIONS_AND_ANIMATION.md](references/ILLUSTRATIONS_AND_ANIMATION.md): subject from the PRD, the lightest format, calm motion, reduced-motion frame); mockups render its first and last frame, and `bash ${CLAUDE_SKILL_DIR}/scripts/check-assets.sh` passes.
Exit 3 means no renderer was available: keep the HTML and report "not rendered". Finish DESIGN.md › UX §7–§10 (behavior, responsive, accessibility, copy deck). Keep the 60-30-10 color split on every screen (define-brand → COLOR_METHOD §4). If the PRD has `F-LANDING`, design the landing page with [LANDING_PAGE.md](references/LANDING_PAGE.md) (every section, both sizes, copy marked `CLIENT COPY (draft)`).

### Step 5: Design review loop
The orchestrator sends the package to the design-reviewer (loop id `design-review`, cap 3). Fix every P1/P2 finding, re-run both scripts, and report what changed.

### Step 6: Milestone design QA (build lane)
Follow [DESIGN_QA.md](references/DESIGN_QA.md) §B and write `milestones/<ms>/REVIEW.md › Design QA`. Return P1/P2 mismatches as findings for triage (`UI → frontend/mobile`), each with both screenshots.

## Rules
- Tokens, not values. A needed value without a token means the token set is incomplete: add it to tokens.json (before G2) or request it through a change request (after G2).
- Specify before use: a mockup may only show components that DESIGN.md › Components specifies.
- Accessibility is checked, not assumed: contrast by the script, the rest by the checklist; never claim an untested pass.
- No network in mockups, boards or assets. No fabricated renders.
- After G2, DESIGN.md › UX, tokens, DESIGN.md › Components and the mockups change only through a change request on g2.

## Integration with Other Skills
- **define-brand:** provides DESIGN.md › Brand (the values) and the voice for the copy deck
- **design-inspiration:** the load order and the mockup skeleton
- **create-component / create-screen:** build the specified components with the token theme; `check-fidelity.sh` compares each built screen with its mockup before review
- **write-tests:** E2E visual and accessibility checks reuse the screen ids and states
- **review-checklists:** the Design checklist for reviewers

## File Structure
```
.claude/skills/build-design-system/
├── SKILL.md
├── references/
│   ├── UX_STRUCTURE.md            # DESIGN.md › UX: IA, flows, wireframes, inventory, states matrix, copy deck
│   ├── DESIGN_TOKENS.md           # DTCG tokens: tiers, naming, required tokens, contrast pairs, themes, platform mapping, templates
│   ├── DESIGN_SYSTEM_TEMPLATE.md  # DESIGN.md › Components: foundations, component specs, patterns, governance
│   ├── LANDING_PAGE.md            # opt-in landing page (F-LANDING): section sources, copy, SEO/perf baseline, refresh per release
│   ├── ILLUSTRATIONS_AND_ANIMATION.md  # product-specific animated illustrations (landing, auth, empty states): formats, budgets, motion, generated images on approval
│   └── DESIGN_QA.md               # design-review checklists + milestone design QA + REVIEW.md › Design QA template
├── assets/
│   ├── mockup-kit.css             # the token-driven base every mockup is composed from (app shell, cards, KPI tiles, forms, tables, auth)
│   ├── ui-lint.js                 # the render-time rules check-ui.sh injects (the "default AI look", test data and readability)
│   └── ui-fidelity.js             # measures the data-ui regions for check-fidelity.sh
└── scripts/
    ├── check-tokens.sh            # validates tokens.json, resolves aliases, WCAG contrast + OKLab distinctness (with CVD simulation) per theme, --css export
    ├── check-assets.sh            # SVG hygiene, reduced-motion block in animated SVGs, size budgets, no GIFs
    ├── check-ui.sh                # lints what a mockup or a running screen actually draws (five widths, phone to desktop); exit 1 = findings, 3 = no renderer
    ├── check-fidelity.sh          # built screen against its mockup, region by region + a side-by-side PNG; exit 1 = differences, 3 = no renderer
    ├── render-lib.sh              # finds Playwright or Chrome for the two checks above
    └── render-png.sh              # HTML → PNG (Playwright, else installed Chrome/Chromium); exit 3 = not rendered
```
