# Mockup template (uiux-agent)

Mockups are **static, self-contained HTML** in `docs/delivery/mockups/<screen-id>-<state>.html` (no external network requests), rendered to PNG next to each file. After G2 they are the visual contract.

## Naming
`<screen-id>-<state>.html` → `S-03-orders-list-default.html`, `S-03-orders-list-empty.html`, `S-03-orders-list-error.html`. Every screen in the `DESIGN.md › UX` inventory has at least default, empty/loading and error variants where they apply.

## Build from the kit
Start each key screen from the layout the client chose at G1, or else a composition from `APP_COMPOSITIONS.md` (app screens) or `PAGE_LAYOUTS.md`, and compose it from **`mockup-kit.css`**: copy `.claude/skills/build-design-system/assets/mockup-kit.css` once to `docs/delivery/mockups/mockup-kit.css` and link it right after the token `<style>` block (`<link rel="stylesheet" href="mockup-kit.css">`). The kit gives the app shell, page header, cards, KPI tiles, buttons, fields, badges, tables, tabs, alerts, empty states and the auth split, all from the tokens; a screen's own `<style>` only adds what its component spec needs. Before review, do the polish pass (UI_QUALITY_BAR §3 step 0).

## Mark the regions
Put `data-ui="<name>"` on the 5–12 parts that make up the screen: navigation, page header, main action, the signature element, each main block and what stands out inside it. Names are short, in kebab-case, say what the part is (`waiting-list`, not `card-2`), and appear once per screen (on a repeated row or card, mark the first only). Put the mark on the element that draws the background and corners. The engineer uses the same names in the built screen, and `build-design-system/scripts/check-fidelity.sh` compares the two.

## Sample data
Every mockup, the demo seed and the review screenshots show the same people and records, from **`docs/delivery/mockups/sample-data.json`**. The uiux-agent owns it and writes it before the first mockup, from the entities and glossary in `PRD.md › Analysis`:
```json
{ "scenario": "One sentence: whose day this is, and the date it plays on",
  "entities": { "<entity>": [ { "<field>": "<value>" } ] },
  "cases": { "empty": "<entity with no records>", "longest": "<entity>/<id>", "extreme": "<entity>/<id>: why" } }
```
- 8–15 records for each entity the key screens show, with the field names of the BA's entities, linked by id, consistent with each other (totals add up, dates in order).
- Names of different lengths and origins ("Bo Li", "Maximiliane Oyelaran-Fitzgerald"); uneven numbers (1,238, never 1,000); at least one long text, one missing optional value, one zero, one very large value and one overdue date.
- All made up: no real person, no secret; emails end in `example.com`. Never "Test User", "Item 1" or a random code after a name.

## Skeleton
```html
<!doctype html>
<html lang="en" data-theme="light">
<head>
<meta charset="utf-8">
<script>document.documentElement.dataset.theme = new URLSearchParams(location.search).get('theme') || 'light'</script>
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>S-03 Orders list (default)</title>
<!-- covers: AC-ORD-1, AC-ORD-5 -->
<style>
  /* Paste the output of: bash .claude/skills/build-design-system/scripts/check-tokens.sh --css --theme docs/delivery/tokens.dark.json docs/delivery/tokens.json
     (it emits :root for light and [data-theme="dark"] for dark). Never type values by hand. */
  :root { --color-bg-default: #ffffff; --color-text-default: #0f172a; /* … the generated variables … */ }
  * { box-sizing: border-box; }
  body { margin: 0; font-family: var(--font-family-sans); font-size: var(--font-size-base); line-height: var(--font-lineHeight-body); color: var(--color-text-default); background: var(--color-bg-default); }
  .btn { border-radius: var(--radius-md); padding: var(--space-2) var(--space-4); border: 1px solid var(--color-border-strong); background: var(--color-surface-default); color: var(--color-text-default); }
  .btn-primary { background: var(--button-primary-bg, var(--color-primary-default)); color: var(--color-primary-on); border-color: transparent; }
  :focus-visible { outline: 2px solid var(--color-focus-ring); outline-offset: 2px; }
</style>
</head>
<body>
  <header data-ui="top-bar"><!-- top bar --></header>
  <main><!-- data-ui="page-header", data-ui="<block>"…, states --></main>
</body>
</html>
```
The example values are placeholders. The variables always come from `tokens.json` through `check-tokens.sh --css`; only components specified in DESIGN.md › Components appear in a mockup.

## Render to PNG
```bash
R=.claude/skills/build-design-system/scripts/render-png.sh
bash $R docs/delivery/mockups/S-03-orders-list-default.html docs/delivery/mockups/S-03-orders-list-default.png 1440x900
bash $R docs/delivery/mockups/S-03-orders-list-default.html docs/delivery/mockups/S-03-orders-list-default.mobile.png 390x844
bash $R docs/delivery/mockups/S-03-orders-list-default.html docs/delivery/mockups/S-03-orders-list-default.dark.png 1440x900 dark
```
Every screen's **default** state is also rendered in dark (`.dark.png`, desktop size); other states in dark only where they look different. Skip the dark render only for a recorded single-theme brand.
The renderer uses Playwright when its browser is installed, otherwise an installed Chrome/Chromium. Exit 3 = no renderer: keep the HTML and report "not rendered". Never fabricate a PNG.

## DESIGN.md › UX screen inventory row
| Screen id | Name | Persona | Journey | States (mockup files) | AC covered | Contract operations | Components |
|---|---|---|---|---|---|---|---|
| S-03 | Orders list | Customer | J-2 | default, empty, error, loading | AC-ORD-1, AC-ORD-5 | listOrders | Table, Badge, Pagination, Empty state |
