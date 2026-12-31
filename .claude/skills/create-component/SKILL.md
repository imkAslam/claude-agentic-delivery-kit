---
name: create-component
description: "Creates web UI components and pages adapted to the project's framework (React/Next.js, Vue/Nuxt, Angular, Svelte/SvelteKit, Solid, Astro), component library and styling, using design tokens, the generated API client, every UI state, accessibility and feature-level tests. Reads the stack from project.json and the look from the approved mockups."
when_to_use: "Use when a frontend ticket needs a new or changed component, page, form, table or layout."
---

# Create component

For the **frontend-engineer** in lane `build`. Every component traces to a ticket, its `AC-` ids, a mockup and contract operations.

## When to Use
- New UI components, pages, forms, tables, dialogs or layouts
- Feature components that fetch data, submit forms or subscribe to realtime updates
- UI fixes routed by triage

## Instructions

### Step 0: Detect the stack (don't guess)
1. Read `.claude/project.json`: `stack.frontend`, `stack.languages`, `roles.frontend.paths`, `roles.frontend.commands`, `contracts.codegen_cmd`.
2. Inside the owned paths, detect the component library (e.g. a `components.json` → a copy-in component system; a material, chakra, mantine, antd, vuetify or primevue dependency), the styling (utility CSS, CSS modules, CSS-in-JS, SCSS), and the token source (theme config, CSS custom properties, theme provider).
3. **Library first:** if the project's UI library has the component, add it with the library's command (e.g. `shadcn add <component>`) and compose it. Write a custom base component only when the library has none and DESIGN.md › Components specifies it (coding-foundations → REACT.md).
4. Find the existing conventions: the folder layout (`ui/`, `features/`, `layouts/`), naming, test location, and the story/preview setup. **Follow them over the defaults below.**
5. If anything is ambiguous, report `NEEDS_HUMAN` with the options. Don't pick one silently.

### Step 1: Resolve the inputs from artifacts (subagents don't ask the user)
| Question | Where the answer lives |
|---|---|
| What does it look like, and in which states? | `docs/delivery/mockups/<screen>-*.png`, `DESIGN.md › UX` (load the **design-inspiration** skill) |
| Which colors, spacing and type? | `docs/delivery/tokens.json` → the project's generated theme (build-design-system → DESIGN_TOKENS.md §8). Never raw values |
| Which variants, sizes and states? | The component spec in `DESIGN.md › Components` |
| Which data, and which errors? | Contract operations in the ticket → the generated client and its types |
| How much data, and how often does it update? | PRD NFRs + the ticket (decides on pagination, virtualization, polling or realtime) |
| Server or client component (SSR frameworks)? | ARCHITECTURE §8 + whether it needs interactivity |
| Which behavior must pass? | The ticket's `AC-` ids → your tests |

### Step 2: Decide the file location
Use the existing structure and the tree in PRD §11 (design-architecture → FOLDER_STRUCTURES §6; Next.js routes per §6a, inside a route group). **Search before you write:** a component that already exists in `src/components/ui/`, `src/components/shared/` or the UI library is reused or extended with a prop or variant, never copied. If there's no tree, use: `<frontend-root>/src/components/ui/` (library and base components), `…/components/shared/` (reused by 2+ features), `…/src/features/<feature>/components/` (used by one feature only; no `index.ts` barrel), `…/components/layout/`, and pages/routes per the framework's routing convention. A feature component that a second feature needs moves to `components/shared/`. Tests sit next to the component, or in the project's test folder.

### Step 3: Know what you will test (the tests are written after the module is built: `feature-testing` skill)
One test per AC: rendering of each state (loading, empty, error, success, no-permission), the user interactions (with role- and label-based queries), validation messages, calls to the API client (mocked through the generated mocks), and keyboard operation.

### Step 4: Generate the component
Read the component's entry in design-inspiration → `COMPONENTS_FORMS.md`, `COMPONENTS_DATA.md`, `COMPONENTS_NAVIGATION.md` or `COMPONENTS_FEEDBACK.md` and the UI library's documentation for it first: sizes, every state, behavior, accessibility, what to avoid.
Use the matching template in [FRAMEWORK_TEMPLATES.md](references/FRAMEWORK_TEMPLATES.md) and the data and state patterns in [DATA_AND_STATE.md](references/DATA_AND_STATE.md):
- Typed props, with no `any`
- The generated client for every API call, handling each error code the contract defines
- All states from `DESIGN.md › UX`
- Semantic HTML first, ARIA only where it's needed
- The mockup's `data-ui="<name>"` on the same regions of a page, on the element that draws the background (`check-fidelity.sh` compares them)

### Step 5: Apply the tokens
Use the project's semantic tokens (e.g. `bg-primary text-on-primary`, `var(--color-primary)`, `theme.palette.primary`). **Never hardcode hex, rgb or pixel values that have a token.** If a token is missing, report `NEEDS: uiux — token <name> — <use>`.

### Step 6: Accessibility
Labels for every control; visible focus; keyboard support (Tab order, Enter/Space, Esc closes overlays, arrow keys in menus and lists); announced errors (`aria-describedby`, `aria-live`); `aria-busy` while loading; no meaning carried by color alone.

### Step 7: Performance (when the data or update rate calls for it)
More than about 200 rendered rows → virtualize. Frequent updates → memoize, or use fine-grained state. Heavy computation → move it off the main thread. Route-level code splitting for large pages. Size images and lazy-load them. Follow coding-foundations → PERFORMANCE.md §3 and keep the PRD §6 budgets.

### Step 8: Verify and capture evidence
Run the role's `lint`, `typecheck` and `test`. Add the component to the **dev-only gallery page** in all its states with realistic content (design-inspiration → `UI_QUALITY_BAR.md` §4), start the app (`app.sh start`), check it against the ten quality checks at desktop and mobile width, and save one screenshot of the screen (and one of the component's gallery section) to `docs/delivery/milestones/<ms>/screens/`, so the reviewer can compare them with the mockups. The screenshot shows the demo seed (`mockups/sample-data.json`), never records left by tests. For each screen, `check-ui.sh` and `check-fidelity.sh` are clean or explained (frontend-engineer, step 4a).

## Integration with Other Skills
- **design-inspiration:** always load it before UI work
- **feature-testing:** build the whole module, then test it at feature level
- **role-boundaries:** if you need a contract, dependency or token change
- **review-checklists:** what the frontend-reviewer will check

## File Structure
```
.claude/skills/create-component/
├── SKILL.md
└── references/
    ├── FRAMEWORK_TEMPLATES.md   # React/Next, Vue/Nuxt, Angular, Svelte, Solid, Astro + test skeletons
    └── DATA_AND_STATE.md        # data fetching, forms, state, realtime, error mapping per framework
```
