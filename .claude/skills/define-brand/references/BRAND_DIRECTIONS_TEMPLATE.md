# DESIGN.md › Directions template (G1)

```markdown
> Status: in-review · Owner: uiux-agent · Sources: Intake-Readiness.md, design-references/*, PRD.md › Research notes, PRD.md › Analysis · Updated: <ISO>

# Brand directions

## 1. Starting point and foundation
Case A / B / C (BRAND_DISCOVERY.md) and why. Purpose · audience · personality (is / is not) · positioning · the competitor landscape summary and the gap.

## 1a. Design research (DESIGN_RESEARCH.md)
| # | Source (URL, date seen) | What it is | What works | Fits our personas? | Used in direction |
|---|---|---|---|---|---|
Trends seen · table stakes and clichés · what we take (patterns only). Or: "not performed (no web access)".

## 2. Directions at a glance
| | A · <name> (safe) | B · <name> (evolved) | C · <name> (bold) |
|---|---|---|---|
| In one line | | | |
| Visual style (VISUAL_STYLES.md; a different one per direction) | Minimalism: where the effect is used, where not, its fallback | | |
| Mood words | | | |
| Sliders (classic→modern, serious→playful, calm→energetic, minimal→rich) | 2·2·2·1 | | |
| Dominant 60 / secondary 30 / accent 10 | neutral-0 / #… / #… | | |
| Color rationale (COLOR_METHOD) | why these hues, what they avoid | | |
| Research references (§1a) | #2, #5: the pattern taken from each | | |
| **Signature element** | <what it is, on which key screens> · because <the fact from this product's domain> | | |
| Type (headings / body) | <font> / <font> (license) | | |
| Shape and density | radius, borders, spacing | | |
| Iconography / imagery | | | |
| Contrast + distinctness check (light and dark) | `tokens: n checks pass, 0 failures, n warnings` | | |
| Device and browser cost of the style | none (flat) · or blur layers, fallbacks | | |
| Board | brand/directions/A-board.png | | |
| Cost or licensing impact | none (open fonts) | | |

### Difference test (fill before review; the design-reviewer checks it)
Compare the boards as **greyscale wireframes side by side**, not their descriptions.
| Pair | Skeleton (layout masses) | Type | Colour | Hero visual | Shared |
|---|---|---|---|---|---|
| A · B | different | same family | different | different | 1 |
| A · C | | | | | |
| B · C | | | | | |
- Any two directions share **at most one** of skeleton, type, colour and hero visual. Squint at the block masses: the same distribution (big left, small right) means the skeleton is shared.
- At least one direction **breaks the category cliché** (for AI and developer tools: black background, purple-blue glow, floating particles, pill buttons; name the cliché of this product's category).
- No filler direction: every one must fit the brand foundation and be buildable within the budget; a "safe minimal" option that exists only to make the others look bold is replaced.
Adapted from oil-oil/oil-ui (MIT; NOTICE.md).

### Signature element
One element per direction that only makes sense for this product: it comes from the domain (its objects, units, rhythm or documents), carries information or an action, and appears on the key screens. For example a dental chart as the navigation of a case, or a cash curve that runs through every page of a budget app; not a gradient, a blob or a mascot. **The test:** put another product's name on the screen. If the element still makes sense, it is not a signature (UI_QUALITY_BAR §2 veto).
Show it beside captures of 2–3 real reference products on `.claude/delivery/design-refs/signature-<A|B|C>.html` (+ PNG): the references solve the same problem or set the level of finish, each with one line on what we learn from it. That page stays local, because captures of other products never enter the repository; the board itself names the sources.

## 2a. Layouts for the two most important screens (all in the recommended direction's look)
| Screen, and why it is one of the two | Layout 1 | Layout 2 | Layout 3 |
|---|---|---|---|
| <screen> (<journey, how often, what depends on it>) | <composition (APP_COMPOSITIONS)>: biggest <…>, read <a → b → c>, navigation <…>, density <…> | | |
Recommended: <screen A → n, screen B → n>, because <journey reason>. Default template used? <no, or the written reason>.
Files: `brand/layouts/<screen>-{1,2,3}.html` · comparison: `brand/layouts/compare.html` + `compare.png`. **Chosen at G1:** <filled in with the answer, before the approval is recorded>.

## 3. Recommendation
Direction <X>, because <tie to the personas, goals and the competitor gap>. What the client gives up by choosing it.

## 4. Questions for G1 (business only)
- Q-B1: Which visual direction? Options A / B / C (recommended: <X>).
- Q-B2: Which layout for <screen A> and <screen B>? One question for both (recommended: <A n, B n>).
- Client-only items, merged into one question (name, logo ownership, trademark, paid assets), each with a default.
```

## Direction board (`docs/delivery/brand/directions/<A|B|C>-board.html`, 1440×900)
One self-contained page with these blocks, in this order:
1. **Header:** direction name, 3–5 mood words, the one-line idea
2. **Wordmark proposal:** the product name in the heading font, on light and on dark, plus a small mark (favicon size preview at 16/32 px)
3. **Palette:** for light and for dark, swatches sized by their 60/30/10 share (dominant, secondary, accent), then the status colors; each with hex, OKLCH, its role and the contrast ratio of each text pair; the color rationale in one line and the `check-tokens.sh` summary (contrast + distinctness, both themes)
4. **Typography:** the display, heading and body samples with the scale (e.g. 36/30/24/20/16/14); at most two families
5. **Style, shape and density:** an inline error and an error badge placed right next to the primary button (so the reader sees that an error never looks like the brand); the visual style applied for real (glass over its background, soft extrusion, depth layers, or flat), with its fallback beside it; buttons (primary, secondary, ghost), an input with its error state, a card, a badge, a toast
6. **Key screen:** the product's most important screen (from the BA journeys), at real content density, with its 60/30/10 split labeled, **in light and in dark** (side by side)
7. **Signature element:** drawn at real size with real content, one line on why it belongs to this product, and the names and links of its references
8. **Imagery and iconography:** the icon set and its style (stroke, corners); three logo concepts (LOGO_AND_ICONS.md); the illustration treatment with a static frame of the auth illustration drawn in SVG about this product (no stock images, no network)

Use the same HTML conventions as the mockups (build-design-system → DESIGN_TOKENS.md for the CSS variables).
