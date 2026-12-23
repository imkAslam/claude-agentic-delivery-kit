# Brand discovery

## 1. Evidence to collect (from intake, references and research; ask nothing technical)
| Item | Where it usually comes from | Default if missing (label `ASSUMPTION:`) |
|---|---|---|
| Product name | Intake | The working name from the brief; the final name is a client decision |
| Existing logo, colors, fonts, guidelines | `docs/intake/**`, `design-references/` | Case C (no brand) |
| Audience and context of use | BA personas, PRD §2 | The primary persona, on the device the PRD names |
| What the client likes / dislikes | Meeting notes, reference images | Neutral, professional, calm |
| Comparable products | PRD.md › Research notes | The 5 products the researcher compared |
| Market and locales | Intake, PRD | One locale, the client's language |
| Constraints | Intake | WCAG 2.2 AA, open-license fonts, light theme only |

## 2. Brand foundation (write it in DESIGN.md › Directions §1, then DESIGN.md › Brand §1)
- **Purpose:** one sentence, the change the product makes for its users.
- **Audience:** the primary and secondary personas, and what they need to feel (confident, safe, fast, delighted…).
- **Personality:** 3–5 traits, each with **is / is not** (e.g. *Clear: is direct and plain, is not curt or technical*).
- **Positioning:** "For <audience> who <need>, <product> is the <category> that <benefit>, unlike <alternative>."
- **Differentiation:** what the visual landscape of the comparable products looks like, and where this brand sits.

## 3. Personality sliders (1–5; mark each direction on them)
| Left (1) | Right (5) |
|---|---|
| Classic | Modern |
| Serious | Playful |
| Calm | Energetic |
| Minimal | Rich |
| Corporate | Personal |
| Utilitarian | Expressive |
| Mass-market | Premium |
The safe direction stays within ±1 of the client's references; the bold one moves at least 2 steps on two sliders. Give each slider value one piece of evidence (a client quote, a reference, a persona need); a value with no evidence stays at 3.

### 3a. Turn vague words into visible decisions
Clients describe a look with words that mean nothing on a screen until they are translated. Translate every adjective from the evidence into decisions a reviewer can check on the render; a word that cannot be translated is dropped, not kept as decoration.
| The client says | Ask yourself / write down instead |
|---|---|
| "premium" | Which premium: quiet luxury (space, one serif, almost no colour), technical precision (tight grid, mono numbers, thin rules) or bold confidence (big type, one strong colour)? Pick one and name it |
| "refined", "polished" | Tolerances: one spacing grid (4 or 8), at most 2 shadow levels, at most 3 hues plus neutrals, one radius family |
| "restrained", "calm" | A saturation budget (accent ≤ 10% of the screen, COLOR_METHOD), muted neutrals, no gradients, motion only for feedback |
| "simple", "clean" | A density tier (comfortable or compact) and the list of what was cut (no sidebar, no secondary nav, one action per card) |
| "modern" | The year and kind of product it should look like ("a 2026 fintech app"), and the one cliché of that category it must avoid |
| "friendly", "warm" | A rounder radius family, a warm neutral, human copy (VOICE_AND_TONE), illustration over icons, but never lower contrast |
| "trustworthy" | Calm colour, plain type, visible proof (real numbers, sources, security cues), no hype words |

Adapted from oil-oil/oil-ui (MIT; NOTICE.md).

## 4. Competitor visual landscape (from PRD.md › Research notes; patterns, not copies)
| Product | Dominant colors | Type style | Shape / density | Imagery | Mood words |
|---|---|---|---|---|---|
Close with: the **table stakes** (what users of this category expect), the **clichés** to avoid, and the **gap** this brand can own.

## 5. Audit checklist (case A and B)
- [ ] Every brand color tested for text and UI contrast on white and on dark; failing ones get an accessible "text" variant
- [ ] Semantic colors exist (success, warning, danger, info) and don't clash with the brand colors
- [ ] Fonts are licensed for web and app embedding; a fallback stack is defined
- [ ] The logo works at 16 px (favicon), in one color, and on dark backgrounds
- [ ] Interactive states (hover, focus, pressed, disabled) are defined or derivable
- [ ] Gaps are listed with a proposed fix; nothing in the existing brand is changed without saying so
