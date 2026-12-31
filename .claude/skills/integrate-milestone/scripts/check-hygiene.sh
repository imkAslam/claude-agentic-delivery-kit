#!/usr/bin/env bash
# check-hygiene.sh [--base <ref>] [--no-unused] [--root <dir>]
# Keeps the codebase neat: reports leftovers that should not survive a ticket or a milestone.
#   stray      tracked junk: .DS_Store, logs, temp/backup files, build output, dependency folders, .env files
#   scaffold   framework starter leftovers: default logos, starter page text, boilerplate README
#   debug      console.log / console.debug / debugger / pdb / breakpoint() in source (not in scripts/)
#   todo       TODO / FIXME / HACK / XXX without a ticket id (T-12, ABC-123 or #123) on the same line
#   unused     the project's own unused-code check, only if project.json -> commands.unused is set
#   deadlink   links in README.md and docs/*.md, and paths in docs/CODEMAP.md, that point to nothing
#   commented  (warning) 3+ consecutive lines of commented-out code
#   emptydir   (warning) empty folders in the working tree
#   services   more than one container of the same database in a compose file, a database container for tests,
#              a Testcontainers dependency, or test code and test scripts that start containers (docker run,
#              compose up): tests use a test database inside the one running container (setup-docker → TEST_DATABASE.md)
#   commands   a project.json command that chains several steps, or a command with no script of the standard name
#              in the root package.json or Makefile (setup-docker → PROJECT_COMMANDS.md)
#   scripts    a shell script nothing uses (no named script, CI job, compose file, Dockerfile, other script or
#              document mentions it), or a proof/evidence script; (warning) more than 12 shell scripts
#   comments   (warning) files with many comment lines: one doc comment at the top of a function or class is enough
#   docs       only the lean document set in docs/delivery/, each within its length limit (skipped when
#              project.json -> docs.layout is "classic")
# --base <ref>  check only files changed since <ref> (a ticket diff); default: every tracked file.
# Exceptions: project.json -> hygiene.allow: [{ "path": "<glob>", "reason": "<why>" }] (a reason is required),
#             or the marker "hygiene:allow <reason>" on the line itself.
# Never deletes anything. Exit 0 = clean (warnings allowed) · 1 = findings · 2 = usage or setup error.
set -uo pipefail

base="" unused=1 root=""
while [ $# -gt 0 ]; do
  case "$1" in
    --base) base="${2:-}"; [ -n "$base" ] || { echo "--base needs a ref" >&2; exit 2; }; shift 2 ;;
    --no-unused) unused=0; shift ;;
    --root) root="${2:-}"; [ -n "$root" ] || { echo "--root needs a directory" >&2; exit 2; }; shift 2 ;;
    -h|--help) sed -n 2,20p "$0"; exit 0 ;;
    *) echo "usage: check-hygiene.sh [--base <ref>] [--no-unused] [--root <dir>]" >&2; exit 2 ;;
  esac
done
[ -n "$root" ] || root="${CLAUDE_PROJECT_DIR:-$(git rev-parse --show-toplevel 2>/dev/null)}"
[ -n "$root" ] && cd "$root" 2>/dev/null || { echo "check-hygiene: not inside a project" >&2; exit 2; }
git rev-parse --git-dir >/dev/null 2>&1 || { echo "check-hygiene: not a git repository" >&2; exit 2; }

MAN=".claude/project.json"; allow_globs=""; out=""
add() { out="${out}${1}
"; }
if [ -f "$MAN" ] && command -v jq >/dev/null 2>&1; then
  noreason=$(jq -r '.hygiene.allow // [] | .[] | select(((.reason // "") | length) == 0) | .path' "$MAN" 2>/dev/null)
  for p in $noreason; do add "FAIL	allow	$MAN	hygiene.allow entry \"$p\" has no reason"; done
  allow_globs=$(jq -r '.hygiene.allow // [] | .[] | select(((.reason // "") | length) > 0) | .path' "$MAN" 2>/dev/null)
fi
allowed() { # allowed <path>: true when the path matches an allow glob
  local g
  set -f
  for g in $allow_globs; do
    # shellcheck disable=SC2254
    case "$1" in $g) set +f; return 0 ;; esac
  done
  set +f; return 1
}

tmp=$(mktemp -d "${TMPDIR:-/tmp}/hygiene.XXXXXX") || exit 2
trap 'rm -rf "$tmp"' EXIT

if [ -n "$base" ]; then
  git diff --name-only --diff-filter=ACMR "${base}...HEAD" > "$tmp/all" 2>/dev/null || { echo "check-hygiene: cannot diff ${base}...HEAD" >&2; exit 2; }
else
  git ls-files > "$tmp/all"
fi
# The kit itself and delivery artifacts are not product code.
grep -vE '^(\.claude/|docs/delivery/|docs/intake/)' "$tmp/all" | while IFS= read -r f; do
  [ -e "$f" ] && ! allowed "$f" && printf '%s\n' "$f"
done > "$tmp/files"

SRC='\.(ts|tsx|js|jsx|mjs|cjs|vue|svelte|astro|py|go|java|kt|cs|rb|php|rs|swift|dart|css|scss|html|sql|sh|ya?ml)$'
grep -E "$SRC" "$tmp/files" | grep -vE '(^|/)(package-lock\.json|pnpm-lock\.yaml|yarn\.lock)$|\.min\.(js|css)$|(^|/)(vendor|generated|__generated__)/' > "$tmp/src" || true
scan() { # scan <file-list> <grep -E pattern>: prints file:line:text, skipping lines marked hygiene:allow
  [ -s "$1" ] || return 0
  tr '\n' '\0' < "$1" | xargs -0 grep -nHE -- "$2" 2>/dev/null | grep -v 'hygiene:allow' || true
}
report() { # report <FAIL|WARN> <check> <detail>: reads file:line:text lines on stdin
  local loc text
  while IFS= read -r line; do
    [ -n "$line" ] || continue
    loc=$(printf '%s' "$line" | cut -d: -f1,2); text=$(printf '%s' "$line" | cut -d: -f3- | sed 's/^[[:space:]]*//' | cut -c1-100)
    add "$1	$2	$loc	$3: $text"
  done
}

# 1. stray files
grep -E '(^|/)(\.DS_Store|Thumbs\.db|npm-debug\.log.*|yarn-error\.log)$|\.(log|tmp|bak|orig|rej|swp|pyc)$|~$|(^|/)(node_modules|dist|build|\.next|\.nuxt|\.svelte-kit|coverage|__pycache__|\.turbo|\.cache)/|(^|/)\.env(\.[A-Za-z0-9_-]+)?$' "$tmp/files" \
  | grep -vE '(^|/)\.env\.(example|sample|template)$' > "$tmp/stray" || true
while IFS= read -r f; do [ -n "$f" ] && add "FAIL	stray	$f	junk, build output or an env file is tracked: remove it and ignore it"; done < "$tmp/stray"

# 2. scaffold leftovers
grep -E '(^|/)(next\.svg|vercel\.svg|vite\.svg|react\.svg|logo192\.png|logo512\.png)$' "$tmp/files" > "$tmp/scaffiles" || true
while IFS= read -r f; do [ -n "$f" ] && add "FAIL	scaffold	$f	framework starter asset: remove it (the brand asset kit replaces it)"; done < "$tmp/scaffiles"
grep -E "$SRC|\.md$" "$tmp/files" | grep -vE '^docs/' > "$tmp/scafsrc" || true
scan "$tmp/scafsrc" 'Get started by editing|bootstrapped with \[?`?(create-next-app|Create React App)|Getting Started with Create React App|Learn React|Vite \+ (React|Vue|Svelte)|Welcome to (Next\.js|Nuxt|SvelteKit|your Expo app)|Edit <code>src/App' > "$tmp/r"
report FAIL scaffold "framework starter text" < "$tmp/r"

# 3. debug output
grep -E '\.(ts|tsx|js|jsx|mjs|cjs|vue|svelte|astro)$' "$tmp/src" | grep -vE '(^|/)scripts/' > "$tmp/js" || true
scan "$tmp/js" '(^|[^A-Za-z0-9_.])console\.(log|debug)\(|^[[:space:]]*debugger;?[[:space:]]*$' > "$tmp/r"
report FAIL debug "debug output" < "$tmp/r"
grep -E '\.py$' "$tmp/src" | grep -vE '(^|/)scripts/' > "$tmp/py" || true
scan "$tmp/py" '^[[:space:]]*(breakpoint\(\)|import pdb|pdb\.set_trace\(\))' > "$tmp/r"
report FAIL debug "debugger call" < "$tmp/r"

# 4. TODO without a ticket
scan "$tmp/src" '(^|[^A-Za-z0-9_])(TODO|FIXME|HACK|XXX)([^A-Za-z0-9_]|$)' | grep -vE '([A-Z][A-Z0-9]*-[0-9]+|#[0-9]+)' > "$tmp/r" || true
report FAIL todo "no ticket id" < "$tmp/r"

# 5. commented-out code (warning)
grep -E '\.(ts|tsx|js|jsx|mjs|cjs|go|java|kt|cs|rs|swift|dart|py|rb)$' "$tmp/src" > "$tmp/cc" || true
: > "$tmp/r"
if [ -s "$tmp/cc" ]; then
  tr '\n' '\0' < "$tmp/cc" | xargs -0 awk '
    function flush() { if (run >= 3) printf "%s:%d:%d lines\n", file, start, run; run = 0 }
    FNR == 1 { flush(); file = FILENAME }
    {
      c = (file ~ /\.(py|rb)$/) ? "^[ \t]*#[ \t]*" : "^[ \t]*//[ \t]*"
      if ($0 ~ c && $0 !~ /hygiene:allow/) {
        body = $0; sub(c, "", body)
        if (body ~ /[;{}][ \t]*$/ || body ~ /^(const|let|var|import|export|return|if|for|while|def|function|class|await)[ (]/) { if (run == 0) start = FNR; run++; next }
      }
      flush()
    }
    END { flush() }' > "$tmp/r" 2>/dev/null
fi
report WARN commented "commented-out code" < "$tmp/r"

# 6. empty folders (warning, whole-tree runs only)
if [ -z "$base" ]; then
  find . -type d -empty -not -path './.git/*' -not -path '*/node_modules/*' -not -path './.claude' -not -path './.claude/*' 2>/dev/null | sed 's|^\./||' | while IFS= read -r d; do
    allowed "$d" || git check-ignore -q "$d" 2>/dev/null || printf '%s\n' "$d"
  done > "$tmp/empty"
  while IFS= read -r d; do [ -n "$d" ] && add "WARN	emptydir	$d	empty folder"; done < "$tmp/empty"
fi

# 7. the project's unused-code check
if [ "$unused" = 1 ] && [ -f "$MAN" ] && command -v jq >/dev/null 2>&1; then
  cmd=$(jq -r '.commands.unused // empty' "$MAN" 2>/dev/null)
  if [ -n "$cmd" ]; then
    if ! bash -c "$cmd" > "$tmp/unused" 2>&1; then
      add "FAIL	unused	(commands.unused)	the unused-code check failed: $(tail -n 15 "$tmp/unused" | tr '\n' ' ' | cut -c1-600)"
    fi
  fi
fi

# 8. dead links in the living documents
: > "$tmp/dead"
for doc in README.md docs/CODEMAP.md docs/SYSTEM-FLOWS.md docs/database/DATABASE.md docs/delivery/PLAN.md; do
  [ -f "$doc" ] || continue
  dir=$(dirname "$doc")
  grep -noE '\]\([^)# ]+' "$doc" | sed 's/](/:/' | while IFS=: read -r ln _ target; do
    case "$target" in http://*|https://*|mailto:*|\<*|'') continue ;; esac
    case "$target" in /*) path=".${target}" ;; *) path="$dir/$target" ;; esac
    [ -e "$path" ] || printf '%s:%s:%s\n' "$doc" "$ln" "$target"
  done >> "$tmp/dead"
done
if [ -f docs/CODEMAP.md ]; then
  grep -noE '`[A-Za-z0-9_.@()/-]+/[A-Za-z0-9_.@()/-]*`' docs/CODEMAP.md | tr -d '`' | while IFS=: read -r ln p; do
    case "$p" in */) : ;; *) case "${p##*/}" in *.*) : ;; *) continue ;; esac ;; esac
    [ -e "$p" ] || allowed "$p" || printf 'docs/CODEMAP.md:%s:%s\n' "$ln" "$p"
  done >> "$tmp/dead"
fi
report FAIL deadlink "points to a file that does not exist" < "$tmp/dead"

# 9a. services: one container per database, shared by development and tests
git ls-files 2>/dev/null | grep -E '(^|/)(docker-)?compose[^/]*\.ya?ml$' > "$tmp/compose" || true
while IFS= read -r f; do
  [ -f "$f" ] || continue
  for fam in 'postgres|postgis|timescale' 'mysql|mariadb' 'mongo'; do
    n=$(grep -cE "^[[:space:]]*image:[[:space:]]*[\"']?([^[:space:]\"']*/)?(${fam})" "$f" || true)
    name=${fam%%|*}
    [ "$n" -le 1 ] || add "FAIL	services	$f	$n ${name} containers: use one container; tests get their own database inside it"
    case "$(basename "$f")" in *test*|*e2e*|*drill*)
      [ "$n" -eq 0 ] || add "FAIL	services	$f	a separate ${name} container for tests: tests use a test database inside the development container" ;;
    esac
  done
done < "$tmp/compose"
# test code and test scripts that start their own containers
grep -E '(^|/)(tests?|__tests__|e2e|spec|testing|test-?support)/|\.(test|spec)\.[A-Za-z]+$|(^|/)(conftest\.py|(vitest|jest|playwright)\.config\.[a-z]+|global-?setup\.[a-z]+)$|(^|/)[^/]*test[^/]*\.sh$' "$tmp/files" | grep -vE '\.(md|txt)$' > "$tmp/testfiles" || true
q="[\"'\`]"
scan "$tmp/testfiles" "docker[[:space:]]+(run|create|start)([[:space:]]|\$)|(docker[[:space:]]+compose|docker-compose)[[:space:]].*[[:space:]](up|run)([[:space:]]|\$)|${q}docker${q}[[:space:]]*,[[:space:]]*\\[?[[:space:]]*${q}(run|create|start)${q}|${q}--(detach|rm)${q}|GenericContainer|PostgreSqlContainer|[Tt]estcontainers" > "$tmp/r"
report FAIL services "test code starts a container: use the test database inside the one running container (setup-docker → TEST_DATABASE.md)" < "$tmp/r"
scan "$tmp/testfiles" "${q}docker${q}" | grep -vF -f <(cut -d: -f1,2 "$tmp/r" | sed 's/$/:/') > "$tmp/r2" || true
report WARN services "test code calls docker: tests should need only the running services" < "$tmp/r2"
git ls-files 2>/dev/null | grep -E '(^|/)(package\.json|pyproject\.toml|requirements[^/]*\.txt|go\.mod|pom\.xml|build\.gradle(\.kts)?|[^/]*\.csproj)$' > "$tmp/manifests" || true
if [ -s "$tmp/manifests" ]; then
  tr '\n' '\0' < "$tmp/manifests" | xargs -0 grep -liE 'testcontainers' 2>/dev/null | while IFS= read -r f; do printf '%s\n' "$f"; done > "$tmp/tc"
  while IFS= read -r f; do [ -n "$f" ] && add "FAIL	services	$f	Testcontainers starts extra database containers: use the test database inside the project's one container"; done < "$tmp/tc"
fi

# 9b. comments: one doc comment at the top of a function or class, not line-by-line (warning)
if [ -s "$tmp/cc" ]; then
  tr '\n' '\0' < "$tmp/cc" | xargs -0 awk '
    function flush() { if (code >= 30 && com * 10 > code * 4) printf "%s:1:%d comment lines for %d code lines\n", file, com, code; com = 0; code = 0 }
    FNR == 1 { flush(); file = FILENAME }
    /^[ \t]*$/ { next }
    { if ((file ~ /\.(py|rb)$/ && $0 ~ /^[ \t]*#/) || (file !~ /\.(py|rb)$/ && $0 ~ /^[ \t]*(\/\/|\/\*|\*)/)) com++; else code++ }
    END { flush() }' > "$tmp/r" 2>/dev/null
  report WARN comments "many comments: keep one doc comment at the top of each function or class" < "$tmp/r"
fi

# 9. documents: only the lean set, each within its length limit (deliver/references/documents.md)
layout="lean"
[ -f "$MAN" ] && command -v jq >/dev/null 2>&1 && layout=$(jq -r '.docs.layout // "lean"' "$MAN" 2>/dev/null)
if [ "$layout" = "lean" ] && [ -d docs/delivery ]; then
  { git ls-files docs/delivery; git ls-files --others --exclude-standard docs/delivery; } 2>/dev/null | sort -u | while IFS= read -r f; do
    [ -e "$f" ] || continue
    rest=${f#docs/delivery/}
    case "$rest" in
      Intake-Readiness.md|PRD.md|ARCHITECTURE.md|THREAT-MODEL.md|DATA-MODEL.md|DESIGN.md|PLAN.md|ACCEPTANCE.md|RELEASE.md|BASELINE.md|GATE-LOG.md|LESSONS.md|REPORT.md|SYSTEM-PROFILE.md) : ;;
      tokens.json|tokens.*.json|mockups/*|brand/*|design-references/*|failures/*) : ;;
      tickets/*-[0-9]*.md) : ;;
      milestones/*/REVIEW.md|milestones/*/screens/*.png|milestones/*/screens/*.jpg|milestones/*/screens/*.webp) : ;;
      *) allowed "$f" || printf '%s\n' "$f" ;;
    esac
  done > "$tmp/extra"
  while IFS= read -r f; do [ -n "$f" ] && add "FAIL	docs	$f	not in the lean document set: put it in a section of the document that owns it, or remove it"; done < "$tmp/extra"
  for pair in Intake-Readiness.md:80 PRD.md:900 ARCHITECTURE.md:750 THREAT-MODEL.md:250 DATA-MODEL.md:500 DESIGN.md:800 ACCEPTANCE.md:300 RELEASE.md:250 BASELINE.md:300; do
    f="docs/delivery/${pair%%:*}"; lim=${pair##*:}
    over=$( [ -f "$MAN" ] && jq -r --arg d "${pair%%:*}" '(.docs.limits // {})[$d] // empty' "$MAN" 2>/dev/null ); case "$over" in ''|*[!0-9]*) : ;; *) lim=$over ;; esac   # a project's own limit (project.json → docs.limits)
    [ -f "$f" ] || continue
    n=$(wc -l < "$f" | tr -d ' ')
    [ "$n" -le "$lim" ] || add "FAIL	docs	$f	$n lines, over the limit of $lim: cut what is no longer needed, never a required format (raise this project's limit in project.json → docs.limits when required content needs the room)"
  done
  if [ -f docs/delivery/PLAN.md ]; then
    n=$(awk '/^<!-- progress:begin -->/{skip=1} !skip{n++} /^<!-- progress:end -->/{skip=0} END{print n+0}' docs/delivery/PLAN.md)   # the generated board does not count
    t=$(grep -cE '^### T-|^\| \[?T-' docs/delivery/PLAN.md || true); lim=$((400 + 12 * t))
    [ "$n" -le "$lim" ] || add "FAIL	docs	docs/delivery/PLAN.md	$n lines, over the limit of $lim (400 + 12 per ticket)"
  fi
  for f in docs/delivery/milestones/*/REVIEW.md; do
    [ -f "$f" ] || continue
    n=$(wc -l < "$f" | tr -d ' '); [ "$n" -le 200 ] || add "FAIL	docs	$f	$n lines, over the limit of 200"
  done
  for pair in docs/CODEMAP.md:150 docs/database/DATABASE.md:400 docs/SYSTEM-FLOWS.md:300; do
    f=${pair%%:*}; lim=${pair##*:}
    [ -f "$f" ] || continue
    n=$(wc -l < "$f" | tr -d ' '); [ "$n" -le "$lim" ] || add "WARN	docs	$f	$n lines, over the limit of $lim"
  done
fi

# 10. commands: project.json names the project's own scripts, one call each (setup-docker → PROJECT_COMMANDS.md)
if [ -f "$MAN" ] && command -v jq >/dev/null 2>&1 && { [ -z "$base" ] || grep -qxE '\.claude/project\.json|package\.json|Makefile|justfile' "$tmp/all"; }; then
  jq -r '[(.commands // {} | to_entries[] | select(.key | IN("install", "dev", "lint", "typecheck", "test", "e2e", "build", "migrate", "seed", "services_up", "services_down", "perf")) | {k: ("commands." + .key), v: .value}),
          (.roles // {} | to_entries[] | .key as $r | (.value.commands // {}) | to_entries[] | {k: ("roles." + $r + ".commands." + .key), v: .value})]
         | .[] | select((.v | type) == "string" and (.v | length) > 0) | "\(.k)\t\(.v)"' "$MAN" 2>/dev/null > "$tmp/cmds" || true
  while IFS='	' read -r k v; do
    [ -n "$k" ] || continue
    case "$v" in
      *'&&'*|*'||'*|*';'*|*'|'*|*'$('*|*'`'*|'('*|*' ('*)
        add "FAIL	commands	$MAN	$k chains several steps ($(printf '%s' "$v" | cut -c1-60)...): make it one named script in the project's manifest and call that" ;;
    esac
  done < "$tmp/cmds"
  for pair in dev=dev build=build test=test lint=lint typecheck=typecheck e2e=test:e2e migrate=db:migrate seed=db:seed services_up=infra:up services_down=infra:down; do
    key=${pair%%=*}; script=${pair#*=}
    jq -e --arg k "$key" '((.commands // {})[$k] // "") | length > 0' "$MAN" >/dev/null 2>&1 || continue
    if [ -f package.json ]; then
      jq -e --arg s "$script" '(.scripts // {}) | has($s)' package.json >/dev/null 2>&1 \
        || add "FAIL	commands	package.json	no \"$script\" script for commands.$key: every task is a package script a developer can run without the kit"
    elif [ -f Makefile ] || [ -f justfile ]; then
      t=$(printf '%s' "$script" | tr ':' '-')
      grep -qE "^${t}[[:space:]]*:" Makefile justfile 2>/dev/null \
        || add "FAIL	commands	$( [ -f Makefile ] && echo Makefile || echo justfile )	no \"$t\" target for commands.$key: every task is a target a developer can run without the kit"
    fi
  done
fi

# 11. scripts: a shell script only where the stack's tools can't do the job, and each one used by something
grep -E '\.(sh|bash)$' "$tmp/files" > "$tmp/sh" || true
if [ -s "$tmp/sh" ]; then
  git ls-files 2>/dev/null | grep -E '(^|/)(package\.json|Makefile|justfile|[^/]*Dockerfile[^/]*|[^/]*\.ya?ml|[^/]*\.toml|[^/]*\.md|[^/]*\.(sh|bash))$|(^|/)\.husky/' | grep -vE '^(\.claude|docs/delivery|docs/intake)/' > "$tmp/refs" || true
  # A script is used when another file names it, or when a sibling that is itself named runs the folder with a
  # pattern (a runner: `for t in tests/*.test.sh`). One pass over the referencing files: "<file>:<name>" lines.
  git ls-files 2>/dev/null | grep -E '\.(sh|bash)$' | sed 's|.*/||' | sort -u > "$tmp/shnames"
  tr '\n' '\0' < "$tmp/refs" | xargs -0 grep -oHF -f "$tmp/shnames" 2>/dev/null | sort -u > "$tmp/shrefs" || true
  named() { # named <path>: another file mentions this script's name
    awk -v b="$(basename "$1")" -v f="$1" '{ i = length($0) - length(b) } i > 1 && substr($0, i) == ":" b && substr($0, 1, i - 1) != f { found = 1; exit } END { exit !found }' "$tmp/shrefs"
  }
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    b=$(basename "$f")
    case "$b" in *proof*|*evidence*)
      add "FAIL	scripts	$f	a proof or evidence script: evidence goes in the return block, not in a script"; continue ;;
    esac
    named "$f" && continue
    runner=""
    for s in $(git ls-files -- "$(dirname "$f")" 2>/dev/null | grep -E "^$(dirname "$f" | sed 's/[.[\*^$]/\\&/g')/[^/]+\.(sh|bash)\$"); do
      [ "$s" != "$f" ] && grep -qE '\*[A-Za-z0-9._-]*\.(sh|bash)' "$s" 2>/dev/null && named "$s" && { runner="$s"; break; }
    done
    if [ -z "$runner" ]; then   # or a file outside the folder runs it by pattern: bash "<folder>/${t}.test.sh", <folder>/*.sh
      d=$(dirname "$f"); de=$(printf '%s' "$d" | sed 's/[.[\*^$]/\\&/g')
      grep -vE "^${de}/" "$tmp/refs" | tr '\n' '\0' | xargs -0 grep -lE -- "(^|[^A-Za-z0-9_./-])${de}/[\$*{]" 2>/dev/null | grep -q . && runner="pattern"
    fi
    [ -n "$runner" ] || add "FAIL	scripts	$f	nothing uses this script (no named script, CI job, compose file, Dockerfile, other script or README mentions it): remove it, or call it from a named script"
  done < "$tmp/sh"
  if [ -z "$base" ]; then
    n=$(wc -l < "$tmp/sh" | tr -d ' ')
    [ "$n" -le 12 ] || add "WARN	scripts	(repository)	$n shell scripts: prefer the package manager, the framework and ORM CLIs and compose (setup-docker → PROJECT_COMMANDS.md)"
  fi
fi

printf '%s' "$out" | grep . | sort -u > "$tmp/out" || true
cat "$tmp/out"
fails=$(grep -c '^FAIL' "$tmp/out" || true); warns=$(grep -c '^WARN' "$tmp/out" || true)
echo "hygiene: ${fails} findings, ${warns} warnings"
[ "$fails" -eq 0 ]
