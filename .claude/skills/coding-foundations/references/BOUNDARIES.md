# Boundaries guide (import rules and copy-paste check)

The folder patterns in `design-architecture/references/FOLDER_STRUCTURES.md` only hold if a tool fails the build when someone crosses them. The **devops foundation ticket** adds the starter config below for the confirmed stack, plus `.jscpd.json`, and wires both into the project's `lint` script, so `commands.lint` (and the pre-push hook and CI) runs them. `check-structure.sh` warns when the lint script runs neither. Adapt the paths to the PRD §11 tree; never loosen a rule without an ADR.

The rules every stack enforces:
1. **Features never import other features**, at all (web and mobile have no barrel files, so there is no door to allow). Compose two features in a route, or move what both need to a shared home.
2. **Shared homes never import features or routes** (`components/`, `hooks/`, `lib/`, `config/`, `stores/`, `types/`, `styles/`).
3. **Backend modules talk only through each other's door** (`index.ts`, `__init__.py`, the module's base package) or by events.
4. **Apps never import apps; packages never import apps.**
5. **The domain imports no framework, ORM or SDK**, and nothing from its own module's outer layers.
6. **Client code never imports server code** (`src/server/`, server-only modules).
7. **No circular dependencies.**

## TypeScript: dependency-cruiser (the default)
Install `dependency-cruiser` at the root. One file covers a monorepo and a single app: the paths below match `apps/<app>/src/…` and `src/…`. The `$1` in `to` is the group captured by `from.path`, so one rule covers every feature and every module, and a new feature never edits this file.
```js
// .dependency-cruiser.cjs
/** @type {import('dependency-cruiser').IConfiguration} */
module.exports = {
  forbidden: [
    { name: 'no-circular', severity: 'error', from: {}, to: { circular: true } },
    { name: 'feature-to-feature', severity: 'error', comment: 'A feature never imports another feature (rule 1)',
      from: { path: '^((?:apps/[^/]+/)?src/features/[^/]+)/' },
      to: { path: 'src/features/', pathNot: '^$1/' } },
    { name: 'shared-to-feature', severity: 'error', comment: 'Shared homes never import features or routes (rule 2)',
      from: { path: '(^|/)src/(components|hooks|lib|config|stores|types|styles)/' },
      to: { path: '(^|/)src/(features|app)/' } },
    { name: 'module-door', severity: 'error', comment: "Only another module's index.ts (rule 3)",
      from: { path: '^((?:apps/[^/]+/)?src/(?:server/)?modules/[^/]+)/' },
      to: { path: '/modules/[^/]+/.+', pathNot: '^$1/|/modules/[^/]+/index\\.(ts|js)$|node_modules' } },
    { name: 'app-to-app', severity: 'error', comment: 'Apps never import apps (rule 4)',
      from: { path: '^apps/([^/]+)/' }, to: { path: '^apps/', pathNot: '^apps/$1/' } },
    { name: 'package-to-app', severity: 'error', comment: 'Packages never import apps (rule 4)',
      from: { path: '^packages/' }, to: { path: '^apps/' } },
    { name: 'domain-pure', severity: 'error', comment: 'The domain imports no framework or outer layer (rule 5)',
      from: { path: '/modules/[^/]+/domain/' },
      to: { path: 'node_modules|/modules/[^/]+/(application|infrastructure|http|adapters)/' } },
    { name: 'client-to-server', severity: 'error', comment: 'Client code never imports server code (rule 6)',
      from: { path: '(^|/)src/', pathNot: '(^|/)src/(server|app/api)/' },
      to: { path: '(^|/)src/server/' } },
  ],
  options: {
    doNotFollow: { path: 'node_modules' },
    exclude: { path: '(^|/)(dist|build|\\.next|coverage|generated|__generated__)/' },
    tsPreCompilationDeps: true,
    tsConfig: { fileName: 'tsconfig.json' },
    enhancedResolveOptions: { exportsFields: ['exports'], conditionNames: ['import', 'require', 'node', 'default', 'types'] },
  },
};
```
Wiring (root `package.json`): `"lint": "turbo run lint && depcruise apps packages --config .dependency-cruiser.cjs && jscpd apps packages"`; a single app uses `depcruise src`. Deep imports past a package's `exports` already fail in TypeScript with `"moduleResolution": "bundler"` (or `nodenext`).

## TypeScript: ESLint zones (when the team prefers ESLint)
`import/no-restricted-paths` from `eslint-plugin-import` (or `eslint-plugin-import-x`), in the style of bulletproof-react. Zones have no group matching, so **every feature needs its own zone**: the design-foundation ticket lists the planned features, and a new feature adds one line. That shared line is why dependency-cruiser is the default. Use one config per app (`apps/web/eslint.config.js`):
```js
import importPlugin from 'eslint-plugin-import';

const features = ['cart', 'catalog', 'checkout', 'orders'];   // one entry per src/features/<feature>
export default [
  {
    plugins: { import: importPlugin },
    settings: { 'import/resolver': { typescript: true } },
    rules: {
      'import/no-cycle': 'error',
      'import/no-restricted-paths': ['error', { zones: [
        ...features.map((f) => ({ target: `./src/features/${f}`, from: './src/features', except: [`./${f}`] })),
        { target: './src/features', from: './src/app' },
        { target: ['./src/components', './src/hooks', './src/lib', './src/config', './src/stores', './src/types'],
          from: ['./src/features', './src/app'] },
      ] }],
    },
  },
];
```
A single app (§5) adds one zone per client folder from the server, such as `{ target: './src/features', from: './src/server' }` (and `components`, `hooks`, `lib`), so only `src/app/api` reaches `src/server`. Apps-to-apps and packages-to-apps still need dependency-cruiser or the workspace's `exports`.

## Python: import-linter
Install `import-linter` in the app's dev dependencies; `src/` is the package (FOLDER_STRUCTURES §13). Each domain is a container with three layers: `router` may import `service`, `service` may import `models`, never the other way. List each domain once; the domain's own ticket adds its line.
```ini
# apps/ai/.importlinter
[importlinter]
root_package = src
include_external_packages = True

[importlinter:contract:domain-layers]
name = Each domain: router -> service -> models
type = layers
containers =
    src.recommendations
    src.search
layers =
    router
    service
    models

[importlinter:contract:services-without-fastapi]
name = Services and models import no FastAPI
type = forbidden
source_modules =
    src.recommendations.service
    src.recommendations.models
    src.search.service
    src.search.models
forbidden_modules =
    fastapi
    starlette
```
Wiring (`apps/ai/package.json`): `"lint": "uv run ruff check . && uv run lint-imports"`. Django: the same `layers` contract with `views`, `services`, `models` per app.

## Java and Kotlin: ArchUnit
A test class named `ArchUnitTest` (so the lint script can name it) in the app's test sources, with `com.tngtech.archunit:archunit-junit5`. Spring Modulith's `ApplicationModules.of(App.class).verify()` adds the module-door rule when modules are base packages.
```java
@AnalyzeClasses(packages = "com.acme.app", importOptions = ImportOption.DoNotIncludeTests.class)
class ArchUnitTest {
  @ArchTest static final ArchRule layers = layeredArchitecture().consideringAllDependencies()
      .layer("Controllers").definedBy("..controller..")
      .layer("Services").definedBy("..service..")
      .layer("Repositories").definedBy("..repository..")
      .whereLayer("Controllers").mayNotBeAccessedByAnyLayer()
      .whereLayer("Services").mayOnlyBeAccessedByLayers("Controllers")
      .whereLayer("Repositories").mayOnlyBeAccessedByLayers("Services");

  @ArchTest static final ArchRule noCycles = slices().matching("com.acme.app.modules.(*)..").should().beFreeOfCycles();

  @ArchTest static final ArchRule domainPure = noClasses().that().resideInAPackage("..domain..")
      .should().dependOnClassesThat().resideInAnyPackage("org.springframework..", "jakarta.persistence..", "org.hibernate..");
}
```
Wiring (the app's `package.json`): `"lint": "./gradlew spotlessCheck test --tests '*ArchUnitTest'"`.

## Go: internal/ and depguard
The compiler already stops other modules from importing `internal/`. Inside one app, keep modules apart and the domain pure with depguard in golangci-lint, and check that a module imports only another module's root package:
```yaml
# .golangci.yml
version: "2"
linters:
  enable: [depguard]
  settings:
    depguard:
      rules:
        domain:
          files: ["**/internal/*/domain/*.go"]
          deny:
            - { pkg: "net/http", desc: "the domain imports no framework" }
            - { pkg: "database/sql", desc: "storage belongs in the module's repository" }
```
```sh
# scripts/check-imports.sh: internal/<a>/... may import internal/<b> (its door), never internal/<b>/<sub>
go list -f '{{.ImportPath}}{{range .Imports}} {{.}}{{end}}' ./internal/... | awk '{
  split($1, a, "/internal/"); split(a[2], m, "/")
  for (i = 2; i <= NF; i++) if (index($i, "/internal/")) { split($i, b, "/internal/"); split(b[2], n, "/")
    if (n[1] != m[1] && b[2] != n[1]) { print $1 " -> " $i; bad = 1 } } } END { exit bad }'
```
Wiring (the app's `package.json`): `"lint": "golangci-lint run && go vet ./... && sh scripts/check-imports.sh"`.

## Copy-paste check: jscpd (every stack)
One config at the root; it reads every language jscpd knows. A clone of 30 tokens or more counts; the build fails above 1% duplication. Tests, generated code and migrations repeat on purpose and are ignored.
```json
{
  "minTokens": 30,
  "minLines": 5,
  "threshold": 1,
  "gitignore": true,
  "reporters": ["console"],
  "ignore": [
    "**/node_modules/**", "**/dist/**", "**/build/**", "**/.next/**", "**/coverage/**",
    "**/generated/**", "**/__generated__/**", "**/*.d.ts", "**/*.lock", "**/pnpm-lock.yaml",
    "**/migrations/**", "**/tests/**", "**/e2e/**", "**/*.test.*", "**/*.spec.*", "**/test_*.py"
  ]
}
```
Wiring: `jscpd apps packages` (a single app: `jscpd src`) at the end of the root `lint` script, as in the dependency-cruiser wiring above. A real duplicate moves to its shared home (FOLDER_STRUCTURES rule 4); a deliberate one gets a `// jscpd:ignore-start` … `// jscpd:ignore-end` pair with the reason on the same line.
