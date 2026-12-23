#!/usr/bin/env bash
# check-structure.sh [--root <dir>]
# Checks the real repository tree against .claude/project.json -> architecture (FOLDER_STRUCTURES.md). The integrator
# runs it at every integration; check-architecture.sh checks the documents, this checks the code.
#   owners      every top-level folder, app (apps/<x>) and package (packages/<x>) that holds files has an owner in
#               roles.*.paths (enabled roles), shared_files or contracts.paths (rules 7, 10)
#   monorepo    no root services/ folder; no catch-all package (common, shared, helpers, misc, utils-all,
#               integrations, lib); (warning) pnpm-workspace.yaml and turbo.json or nx.json exist (§4)
#   modules     modular-monolith: (warning) every */modules/<name>/ with code has a door (index.ts, index.js or
#               __init__.py); no queries/ or platform/ folder beside modules/ (§2, §9)
#   tiers       three-tier: (warning) src/presentation, src/business or src/data are named controllers, services,
#               repositories (§1)
#   features    web or mobile feature-folders: no components/features/, no hooks/api/, no src/features/<f>/model/;
#               (warning) no src/features/<f>/index.ts(x) barrel; mobile: (warning) no root app/ beside src/ (§6, §12)
#   hexagonal   per "hexagonal:<module>" add-on: (warning) adapters are named driving/ and driven/, not in/ and out/ (§3)
#   lint        (warning) commands.lint, the roles' lint commands or a package.json lint script run a boundary lint
#               (BOUNDARIES.md) and a copy-paste check (jscpd) (rule 12)
#   hosted      backend hosted:supabase or deploy.backend_platform supabase: no SUPABASE_SERVICE_ROLE_KEY or service_role
#               in client code (the frontend and mobile role paths, apps/web, apps/mobile, src/ outside src/server);
#               hosted:firebase or backend_platform firebase: no firebase-admin import there; hosted:supabase:
#               (warning) a supabase/ folder and the generated types (db.types.ts or database.types.ts) exist (§15)
# Files: git ls-files plus untracked files that are not ignored (find outside git); .claude/, docs/ and
# node_modules/ are skipped. architecture.strict false (adopted codebases) prints every FAIL as WARN and exits 0.
# Output: FAIL|WARN|ok <TAB> path <TAB> reason with the fix, then one summary line.
# Never changes a file. Exit 0 = clean (warnings allowed) · 1 = findings · 2 = usage or setup error.
set -uo pipefail

root=""
while [ $# -gt 0 ]; do
  case "$1" in
    --root) root="${2:-}"; [ -n "$root" ] || { echo "check-structure: --root needs a directory" >&2; exit 2; }; shift 2 ;;
    -h|--help) sed -n 2,25p "$0"; exit 0 ;;
    *) echo "usage: check-structure.sh [--root <dir>]" >&2; exit 2 ;;
  esac
done
[ -n "$root" ] || root="${CLAUDE_PROJECT_DIR:-$(git rev-parse --show-toplevel 2>/dev/null || pwd)}"
cd "$root" 2>/dev/null || { echo "check-structure: cannot open $root" >&2; exit 2; }
command -v jq >/dev/null 2>&1 || { echo "check-structure: jq is required" >&2; exit 2; }

MAN=".claude/project.json"
if [ ! -f "$MAN" ]; then
  printf 'WARN\t%s\t%s\n' "$MAN" "no project.json yet: nothing to check until the solution-architect writes it (boundaries step)"
  echo "check-structure: 0 failure(s), 1 warning(s) (no project.json)"; exit 0
fi
jq -e . "$MAN" >/dev/null 2>&1 || { echo "check-structure: $MAN is not valid JSON" >&2; exit 2; }
if [ "$(jq -r 'has("architecture") and (.architecture | type == "object")' "$MAN")" != "true" ]; then
  printf 'WARN\t%s\t%s\n' "$MAN" "no architecture block yet: the solution-architect records repo, backend, web, mobile and addons (deliver/references/manifest.md)"
  echo "check-structure: 0 failure(s), 1 warning(s) (no architecture block)"; exit 0
fi

a_repo=$(jq -r '.architecture.repo // "none"' "$MAN")
a_backend=$(jq -r '.architecture.backend // "none"' "$MAN")
a_web=$(jq -r '.architecture.web // "none"' "$MAN")
a_mobile=$(jq -r '.architecture.mobile // "none"' "$MAN")
a_strict=$(jq -r 'if .architecture.strict == false then "false" else "true" end' "$MAN")

tmp=$(mktemp -d "${TMPDIR:-/tmp}/structure.XXXXXX") || exit 2
trap 'rm -rf "$tmp"' EXIT
out=""
add() { out="${out}$1	$2	$3	$4
"; }   # add <FAIL|WARN> <check> <path> <reason>

case "$a_repo" in single-app|monorepo|none) ;; *) add WARN config "$MAN" "architecture.repo \"$a_repo\" is unknown: use single-app or monorepo" ;; esac
case "$a_backend" in three-tier|modular-monolith|microservices|serverless|hosted:supabase|hosted:firebase|none) ;; *) add WARN config "$MAN" "architecture.backend \"$a_backend\" is unknown: use three-tier, modular-monolith, microservices, serverless, hosted:supabase, hosted:firebase or none" ;; esac
case "$a_web" in feature-folders|none) ;; *) add WARN config "$MAN" "architecture.web \"$a_web\" is unknown: use feature-folders or none" ;; esac
case "$a_mobile" in feature-folders|none) ;; *) add WARN config "$MAN" "architecture.mobile \"$a_mobile\" is unknown: use feature-folders or none" ;; esac

# The files: tracked plus untracked-not-ignored, minus deleted; the kit, docs and dependencies are not product code
if git rev-parse --git-dir >/dev/null 2>&1; then
  git ls-files --deleted 2>/dev/null | sort -u > "$tmp/deleted"
  git ls-files --cached --others --exclude-standard 2>/dev/null | sort -u | comm -23 - "$tmp/deleted" > "$tmp/raw"
else
  find . -type f -not -path './.git/*' -not -path '*/node_modules/*' 2>/dev/null | sed 's#^\./##' \
    | grep -vE '(^|/)(dist|build|out|coverage|\.next|\.turbo|\.venv|__pycache__)/' | sort -u > "$tmp/raw"
fi
grep -vE '^(\.claude|docs|\.git)/|(^|/)node_modules/' "$tmp/raw" > "$tmp/files" || true
# every folder that holds a file, at any depth
awk -F/ '{ p = ""; for (i = 1; i < NF; i++) { p = (i == 1 ? $1 : p "/" $i); print p } }' "$tmp/files" | sort -u > "$tmp/dirs"
hasdir() { grep -qxF -- "$1" "$tmp/dirs"; }
hasfile() { grep -qxF -- "$1" "$tmp/files"; }
dirs_like() { grep -E -- "$1" "$tmp/dirs" || true; }   # dirs_like <regex>

# 1. owners: the same glob rules as the hooks (hooks/lib.sh dl_glob_re)
glob_re() {
  printf '%s' "$1" | sed -e 's/\\/\\\\/g' -e 's/[.+()|^$]/\\&/g' -e 's/[][{}]/\\&/g' \
    -e 's#\*\*/#@DS@#g' -e 's#\*\*#@DD@#g' -e 's#\*#[^/]*#g' -e 's#?#[^/]#g' \
    -e 's#@DS@#(.*/)?#g' -e 's#@DD@#.*#g'
}
jq -r '[(.roles // {} | to_entries[] | select(.value.enabled != false) | .value.paths[]?), ((.shared_files // {}) | keys[]), (.contracts.paths // [] | .[])] | .[]' "$MAN" 2>/dev/null \
  | grep -v '^$' > "$tmp/globs" || true
re=""
while IFS= read -r g; do
  case "$g" in */) g="${g}**" ;; esac
  case "$g" in *'*'*|*'?'*) r=$(glob_re "$g") ;; *) r="$(glob_re "$g")(/.*)?" ;; esac
  re="${re:+$re|}$r"
done < "$tmp/globs"
{ awk -F/ 'NF > 1 { print $1 }' "$tmp/files"; dirs_like '^(apps|packages)/[^/]+$'; } | sort -u > "$tmp/units.all"
# apps/ and packages/ are judged by their children when they have any
awk -F/ 'NR == FNR { if (NF > 1) kids[$1] = 1; next } !(NF == 1 && ($1 == "apps" || $1 == "packages") && kids[$1])' "$tmp/units.all" "$tmp/units.all" > "$tmp/units"
n_own=0
while IFS= read -r u; do
  [ -n "$u" ] || continue
  if [ -z "$re" ] || ! awk -v p="$u/" 'index($0, p) == 1' "$tmp/files" | grep -qE "^($re)\$"; then
    add FAIL owners "$u/" "no owner: add it to one role's paths or to shared_files in project.json (FOLDER_STRUCTURES rule 7), or move it under an owned folder"
    n_own=$((n_own + 1))
  fi
done < "$tmp/units"
[ "$n_own" -gt 0 ] || add ok owners . "every top-level folder, app and package has an owner"

# 2. monorepo (§4)
if [ "$a_repo" = monorepo ]; then
  before="$out"
  hasdir services && add FAIL monorepo "services/" "every deployable lives in apps/ (Turborepo): move services/<name> to apps/<name>"
  dirs_like '^packages/(common|shared|helpers|misc|utils-all|integrations|lib)$' > "$tmp/catch"
  while IFS= read -r p; do
    [ -n "$p" ] && add FAIL monorepo "$p/" "a catch-all package: give each package one job and one owner (packages/ui, packages/utils, packages/integration-<provider>) and move the code there (FOLDER_STRUCTURES rule 4)"
  done < "$tmp/catch"
  if hasfile package.json && ! hasfile pnpm-workspace.yaml; then
    add WARN monorepo pnpm-workspace.yaml "missing: list apps/* and packages/* in pnpm-workspace.yaml (§4)"
  fi
  hasfile turbo.json || hasfile nx.json || add WARN monorepo turbo.json "missing: add turbo.json for the task graph and changed-only CI, or nx.json when the client already uses Nx (§4)"
  [ "$out" != "$before" ] || add ok monorepo . "apps/ and packages/ follow the monorepo layout"
fi

# 3. modular monolith (§2, §9)
if [ "$a_backend" = modular-monolith ]; then
  before="$out"
  dirs_like '(^|/)modules/[^/]+$' > "$tmp/mods"
  while IFS= read -r m; do
    [ -n "$m" ] || continue
    awk -v p="$m/" 'index($0, p) == 1' "$tmp/files" | grep -qE '\.(ts|tsx|js|mjs|cjs|py)$' || continue
    hasfile "$m/index.ts" || hasfile "$m/index.js" || hasfile "$m/__init__.py" \
      || add WARN modules "$m/" "no door: add $m/index.ts (Python: __init__.py) exporting what other modules may use; everything else stays private (FOLDER_STRUCTURES rule 2)"
  done < "$tmp/mods"
  dirs_like '(^|/)modules$' > "$tmp/modroots"
  while IFS= read -r m; do
    [ -n "$m" ] || continue
    case "$m" in */*) parent="${m%/*}/" ;; *) parent="" ;; esac
    hasdir "${parent}queries" && add WARN modules "${parent}queries/" "cross-module reads belong in a reporting module built from events (modules/reporting/), not in a queries/ folder beside modules/ (FOLDER_STRUCTURES §9)"
    hasdir "${parent}platform" && add WARN modules "${parent}platform/" "use shared/ for building blocks every module uses (FOLDER_STRUCTURES §2)"
  done < "$tmp/modroots"
  [ "$out" != "$before" ] || add ok modules . "every module has a door"
fi

# 4. three-tier (§1)
if [ "$a_backend" = three-tier ]; then
  before="$out"
  dirs_like '(^|/)src/(presentation|business|data)$' > "$tmp/tiers"
  while IFS= read -r d; do
    [ -n "$d" ] || continue
    case "${d##*/}" in presentation) to=controllers ;; business) to=services ;; *) to=repositories ;; esac
    add WARN tiers "$d/" "rename to ${d%/*}/$to/: the three tiers are controllers, services and repositories (FOLDER_STRUCTURES §1)"
  done < "$tmp/tiers"
  [ "$out" != "$before" ] || add ok tiers . "the tiers are named controllers, services and repositories"
fi

# 5. web and mobile feature folders (§6, §12)
if [ "$a_web" = feature-folders ] || [ "$a_mobile" = feature-folders ]; then
  before="$out"
  dirs_like '(^|/)components/features$' > "$tmp/cf"
  while IFS= read -r d; do
    [ -n "$d" ] && add FAIL features "$d/" "features live in src/features/<feature>/ (components/, hooks/, api/, stores/, types/); components/ holds only ui/, shared/, layout/ and providers/ (FOLDER_STRUCTURES §6)"
  done < "$tmp/cf"
  dirs_like '(^|/)hooks/api$' > "$tmp/ha"
  while IFS= read -r d; do
    [ -n "$d" ] && add FAIL features "$d/" "a feature's API hooks live in its src/features/<feature>/api/; hooks/ holds only common hooks used by 2+ features (FOLDER_STRUCTURES §6)"
  done < "$tmp/ha"
  dirs_like '(^|/)src/features/[^/]+/model$' > "$tmp/fm"
  while IFS= read -r d; do
    [ -n "$d" ] && add FAIL features "$d/" "use the feature's stores/ for client state and types/ for its types (FOLDER_STRUCTURES §6)"
  done < "$tmp/fm"
  grep -E '(^|/)src/features/[^/]+/index\.tsx?$' "$tmp/files" > "$tmp/fb" || true
  while IFS= read -r f; do
    [ -n "$f" ] && add WARN features "$f" "no barrel files in web or mobile features: import the file itself; the boundary lint keeps features apart (FOLDER_STRUCTURES rule 2)"
  done < "$tmp/fb"
  if [ "$a_mobile" = feature-folders ]; then
    { echo apps/mobile; jq -r '.roles.mobile.paths[0]? // empty' "$MAN" | sed -e 's#/\*\*$##' -e 's#/\*$##'; } | grep -v '[*?]' | grep -v '^$' | sort -u > "$tmp/mroots"
    while IFS= read -r m; do
      [ -n "$m" ] || continue
      [ "$m" = "." ] && m=""
      if hasdir "${m:+$m/}app" && hasdir "${m:+$m/}src"; then
        add WARN features "${m:+$m/}app/" "Expo SDK 55+ uses src/app/ for the routes: move app/ into src/ (FOLDER_STRUCTURES §12)"
      fi
    done < "$tmp/mroots"
  fi
  [ "$out" != "$before" ] || add ok features . "features follow src/features/<feature>/ with no barrels"
fi

# 6. hexagonal modules (§3)
jq -r '.architecture.addons // [] | .[] | select(type == "string" and startswith("hexagonal:")) | sub("^hexagonal:"; "")' "$MAN" > "$tmp/hex" 2>/dev/null || true
if [ -s "$tmp/hex" ]; then
  before="$out"
  while IFS= read -r h; do
    [ -n "$h" ] || continue
    grep -E "(^|/)modules/[^/]+/adapters/(in|out)\$" "$tmp/dirs" | awk -v h="$h" '{ n = split($0, s, "/"); if (s[n - 2] == h) print }' > "$tmp/hexdirs"
    while IFS= read -r d; do
      [ -n "$d" ] || continue
      case "${d##*/}" in in) to=driving ;; *) to=driven ;; esac
      add WARN hexagonal "$d/" "rename to ${d%/*}/$to/: driving adapters call the use cases, driven adapters implement the ports (Cockburn; FOLDER_STRUCTURES §3)"
    done < "$tmp/hexdirs"
  done < "$tmp/hex"
  [ "$out" != "$before" ] || add ok hexagonal . "hexagonal modules use driving/ and driven/ adapters"
fi

# 7. boundary lint and copy-paste check wired into lint (rule 12, BOUNDARIES.md)
{ jq -r '[.commands.lint // empty, (.roles // {} | to_entries[] | select(.value.enabled != false) | .value.commands.lint // empty)] | .[]' "$MAN" 2>/dev/null
  grep -E '(^|/)package\.json$' "$tmp/files" | while IFS= read -r p; do
    jq -r '.scripts // {} | to_entries[] | select(.key | test("^lint")) | .value' "$p" 2>/dev/null
  done
} > "$tmp/lint"
before="$out"
grep -qE 'depcruise|dependency-cruiser|eslint|lint-imports|import-linter|archunit|ArchUnit|depguard|go vet' "$tmp/lint" \
  || add WARN lint "$MAN" "commands.lint runs no boundary lint: add the stack's starter config from coding-foundations BOUNDARIES.md and call it from the lint script"
grep -q 'jscpd' "$tmp/lint" \
  || add WARN lint "$MAN" "commands.lint runs no copy-paste check: add jscpd with .jscpd.json from coding-foundations BOUNDARIES.md to the lint script"
[ "$out" != "$before" ] || add ok lint . "the lint script runs a boundary lint and jscpd"

# 8. hosted backends (§15): privileged keys and admin SDKs stay out of client code
a_platform=$(jq -r '.deploy.backend_platform // empty' "$MAN")
supa=0; fire=0
{ [ "$a_backend" = hosted:supabase ] || [ "$a_platform" = supabase ]; } && supa=1
{ [ "$a_backend" = hosted:firebase ] || [ "$a_platform" = firebase ]; } && fire=1
if [ "$supa" -eq 1 ] || [ "$fire" -eq 1 ]; then
  before="$out"
  # client code: the frontend and mobile role paths, apps/web, apps/mobile, and src/ outside src/server
  re_client='^(apps/web|apps/mobile)/|^src/'
  jq -r '[.roles.frontend, .roles.mobile] | map(select(. != null and .enabled != false) | .paths[]?) | .[]' "$MAN" 2>/dev/null > "$tmp/cglobs" || true
  while IFS= read -r g; do
    [ -n "$g" ] || continue
    case "$g" in */) g="${g}**" ;; esac
    case "$g" in *'*'*|*'?'*) r=$(glob_re "$g") ;; *) r="$(glob_re "$g")(/.*)?" ;; esac
    re_client="${re_client}|^(${r})\$"
  done < "$tmp/cglobs"
  grep -E -- "$re_client" "$tmp/files" | grep -vE '^src/server/' > "$tmp/client" || true
  : > "$tmp/hits"
  if [ -s "$tmp/client" ]; then
    if [ "$supa" -eq 1 ]; then
      tr '\n' '\0' < "$tmp/client" | xargs -0 grep -lE 'SUPABASE_SERVICE_ROLE_KEY|service_role' 2>/dev/null \
        | sed 's/$/	supabase/' >> "$tmp/hits" || true
    fi
    if [ "$fire" -eq 1 ]; then
      tr '\n' '\0' < "$tmp/client" | xargs -0 grep -lE "['\"]firebase-admin(/[^'\"]*)?['\"]" 2>/dev/null \
        | sed 's/$/	firebase/' >> "$tmp/hits" || true
    fi
  fi
  while IFS='	' read -r f kind; do
    [ -n "$f" ] || continue
    if [ "$kind" = supabase ]; then
      add FAIL hosted "$f" "the Supabase service_role key bypasses row-level security: it belongs only in supabase/functions/ or the server; client code uses the anon key (FOLDER_STRUCTURES §15)"
    else
      add FAIL hosted "$f" "firebase-admin bypasses the security rules: use it only in functions/ or the server; client code uses the Firebase client SDK (FOLDER_STRUCTURES §15)"
    fi
  done < "$tmp/hits"
  if [ "$a_backend" = hosted:supabase ]; then
    hasdir supabase || add WARN hosted "supabase/" "missing: the migrations (with RLS policies), edge functions, pgTAP tests and seed live in supabase/ (FOLDER_STRUCTURES §15)"
    grep -qE 'db\.types\.ts$|(^|/)database\.types\.ts$' "$tmp/files" \
      || add WARN hosted "packages/contracts/db.types.ts" "no generated database types: generate them with supabase gen types typescript (the contract for direct table access)"
  fi
  [ "$out" != "$before" ] || add ok hosted . "privileged keys and admin SDKs stay out of client code"
fi

# Report: three fields per line; not strict = every FAIL becomes a warning
if [ "$a_strict" = false ]; then
  out=$(printf '%s' "$out" | sed 's/^FAIL	/WARN	/')
  out="${out}
"
fi
printf '%s' "$out" | grep . | LC_ALL=C sort -t "	" -k1,1 -k2,2 -s | cut -f1,3,4 | awk '!seen[$0]++'
fails=$(printf '%s' "$out" | grep -c '^FAIL' || true); warns=$(printf '%s' "$out" | grep -c '^WARN' || true)
echo "check-structure: ${fails} failure(s), ${warns} warning(s) (repo=${a_repo} backend=${a_backend} web=${a_web} mobile=${a_mobile} strict=${a_strict})"
[ "$fails" -eq 0 ]
