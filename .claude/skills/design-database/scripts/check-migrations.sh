#!/usr/bin/env bash
# check-migrations.sh [--base <git-ref>] [file...]
# Scans migration files for statements that are unsafe for zero-downtime deploys or that lose data.
# Called by the database-reviewer and the integrator (and by backend engineers before committing).
#  - No files given: scans migration files changed between <base> (default HEAD~1) and HEAD,
#    i.e. *.sql, plus files under migration directories.
#  - BLOCK findings → exit 1. WARN findings are printed but don't fail.
#  - A statement containing "migration:allow <reason>" is reported as ALLOWED (contract-phase drops with a runbook step).
#  - Row-level security (hosted:supabase, FOLDER_STRUCTURES §15): for every checked file under a supabase/migrations/
#    folder (every checked .sql file when project.json architecture.backend is hosted:supabase), each CREATE TABLE
#    needs an ALTER TABLE <name> ENABLE ROW LEVEL SECURITY, and each table with RLS enabled needs a
#    CREATE POLICY … ON <name>, anywhere in the migrations (the checked files, their folders and
#    supabase/migrations/). Names match case-insensitively, without quotes and schema (public.orders = orders). BLOCK.
# Exit: 0 clean (warnings possible), 1 blocking findings, 2 usage error. Compatible with bash 3.2+.
set -uo pipefail

base="HEAD~1"; files=()
while [ $# -gt 0 ]; do
  case "$1" in
    --base) base="${2:-}"; shift 2 ;;
    -h|--help) sed -n '2,15p' "$0"; exit 0 ;;
    *) files+=("$1"); shift ;;
  esac
done

if [ ${#files[@]} -eq 0 ]; then
  while IFS= read -r f; do
    [ -n "$f" ] && [ -f "$f" ] && files+=("$f")
  done < <(git diff --name-only --diff-filter=AM "${base}...HEAD" 2>/dev/null | grep -Ei '(\.sql$|/migrations?/|/alembic/versions/|/db/migrate/)')
fi
[ ${#files[@]} -gt 0 ] || { echo "check-migrations: no migration files to check"; exit 0; }

blocks=0
for f in "${files[@]}"; do
  [ -f "$f" ] || { echo "check-migrations: not found: $f" >&2; exit 2; }
  out=$(awk -v FILE="$f" '
    BEGIN { RS = ";"; line = 1 }
    {
      stmt = $0; start = line
      n = gsub(/\n/, "\n", stmt); line += n
      s = tolower(stmt)
      allow = (s ~ /migration:allow/)
      # strip SQL line comments per line (before collapsing whitespace), then normalize
      gsub(/--[^\n]*/, "", s)
      gsub(/[ \t\r\n]+/, " ", s)
      sub(/^ +/, "", s)
      if (s ~ /^ *$/) next
      lvl = ""; msg = ""
      if (s ~ /drop table/)                                         { lvl = "BLOCK"; msg = "DROP TABLE loses data: drop only in a contract-phase migration after a backup" }
      else if (s ~ /drop column/)                                   { lvl = "BLOCK"; msg = "DROP COLUMN loses data and breaks the running version: use expand -> migrate -> contract" }
      else if (s ~ /(^| )truncate /)                                { lvl = "BLOCK"; msg = "TRUNCATE deletes all rows" }
      else if (s ~ /alter column [a-z0-9_"]+ (set data )?type /)    { lvl = "BLOCK"; msg = "Column type change rewrites/locks the table: add a new column, dual-write, backfill, switch" }
      else if (s ~ /rename column/ || s ~ /alter table [a-z0-9_."]+ rename to /) { lvl = "BLOCK"; msg = "RENAME breaks the running app version: expand/contract instead" }
      else if (s ~ /add column/ && s ~ /not null/ && s !~ /default/) { lvl = "BLOCK"; msg = "ADD COLUMN NOT NULL without DEFAULT fails on existing rows: add nullable, backfill, then enforce" }
      else if (s ~ /^delete from / && s !~ / where /)               { lvl = "BLOCK"; msg = "DELETE without WHERE" }
      else if (s ~ /^update [a-z0-9_."]+ set / && s !~ / where /)   { lvl = "BLOCK"; msg = "UPDATE without WHERE: backfills must be batched and bounded" }
      else if (s ~ /(drop_column|dropcolumn|drop_table|droptable|removecolumn|renamecolumn|rename_column)/) { lvl = "BLOCK"; msg = "Destructive ORM migration call (drop/rename): use expand -> migrate -> contract" }
      else if (s ~ /create (unique )?index/ && s !~ /concurrently/) { lvl = "WARN";  msg = "CREATE INDEX without CONCURRENTLY locks writes on large tables (PostgreSQL)" }
      else if (s ~ /foreign key/ && s ~ /add constraint/ && s !~ /not valid/) { lvl = "WARN"; msg = "ADD FOREIGN KEY without NOT VALID scans and locks the table: add NOT VALID, then VALIDATE" }
      else if (s ~ /set not null/)                                  { lvl = "WARN";  msg = "SET NOT NULL scans the table: validate a CHECK (col IS NOT NULL) NOT VALID constraint first" }
      else if (s ~ /lock table/)                                    { lvl = "WARN";  msg = "Explicit LOCK TABLE in a migration" }
      else if (s ~ /(price|amount|total|balance|cost)[a-z_]* (real|float|double)/) { lvl = "WARN"; msg = "Money stored as floating point: use integer minor units or numeric" }
      if (lvl != "") {
        if (allow && lvl == "BLOCK") lvl = "ALLOWED"
        snippet = substr(s, 1, 100)
        printf "%s\t%s:%d\t%s\t%s\n", lvl, FILE, start, msg, snippet
      }
    }' "$f")
  if [ -n "$out" ]; then
    printf '%s\n' "$out"
    c=$(printf '%s\n' "$out" | grep -c '^BLOCK' || true)
    blocks=$((blocks + c))
  fi
done

# Row-level security on Supabase tables: tables created in the checked files, RLS and policies anywhere in the migrations
root=$(git rev-parse --show-toplevel 2>/dev/null || pwd)
backend=""
[ -f "$root/.claude/project.json" ] && command -v jq >/dev/null 2>&1 \
  && backend=$(jq -r '.architecture.backend // empty' "$root/.claude/project.json" 2>/dev/null)
subject=(); corpus=()
for f in "${files[@]}"; do
  case "$f" in
    *supabase/migrations/*.sql) subject+=("$f") ;;
    *.sql) [ "$backend" = "hosted:supabase" ] && subject+=("$f") ;;
  esac
done
if [ ${#subject[@]} -gt 0 ]; then
  for f in "${subject[@]}"; do
    corpus+=("$f")
    for g in "$(dirname "$f")"/*.sql "$root"/supabase/migrations/*.sql; do [ -f "$g" ] && corpus+=("$g"); done
  done
  # every CREATE TABLE, ENABLE ROW LEVEL SECURITY and CREATE POLICY: kind <TAB> table <TAB> file <TAB> line
  facts=$(awk '
    function bare(n) { gsub(/"/, "", n); sub(/^.*\./, "", n); return n }
    FNR == 1 { line = 1 }
    {
      s = tolower($0); start = line; n = gsub(/\n/, "\n", s); line += n
      gsub(/--[^\n]*/, "", s); gsub(/[ \t\r\n]+/, " ", s); sub(/^ +/, "", s)
      if (match(s, /create table (if not exists )?[a-z0-9_."]+/)) {
        t = substr(s, RSTART, RLENGTH); sub(/^create table (if not exists )?/, "", t)
        printf "table\t%s\t%s\t%d\n", bare(t), FILENAME, start
      }
      if (match(s, /alter table (if exists )?(only )?[a-z0-9_."]+ enable row level security/)) {
        t = substr(s, RSTART, RLENGTH); sub(/^alter table (if exists )?(only )?/, "", t); sub(/ enable row level security$/, "", t)
        printf "rls\t%s\t%s\t%d\n", bare(t), FILENAME, start
      }
      if (match(s, /create policy ("[^"]*"|[a-z0-9_]+) on [a-z0-9_."]+/)) {
        t = substr(s, RSTART, RLENGTH); sub(/^.* on /, "", t)
        printf "policy\t%s\t%s\t%d\n", bare(t), FILENAME, start
      }
    }' RS=";" "${corpus[@]}")
  subj_list=$(mktemp "${TMPDIR:-/tmp}/rls.XXXXXX") || exit 2
  printf '%s\n' "${subject[@]}" > "$subj_list"
  # a table created in a checked file needs RLS; a table created or RLS-enabled in a checked file needs a policy
  rls_out=$(printf '%s\n' "$facts" | awk -F'\t' '
    NR == FNR { S[$0] = 1; next }
    $1 == "rls"    { rls[$2] = 1; if (($3 in S) && !($2 in rat)) rat[$2] = $3 ":" $4 }
    $1 == "policy" { pol[$2] = 1 }
    $1 == "table" && ($3 in S) && !($2 in tat) { tat[$2] = $3 ":" $4; order[++k] = $2 }
    END {
      for (i = 1; i <= k; i++) {
        t = order[i]; seen[t] = 1
        if (!(t in rls)) printf "BLOCK\t%s\tTable %s has no row-level security: add ALTER TABLE %s ENABLE ROW LEVEL SECURITY and its policies (every table is denied by default)\tcreate table %s\n", tat[t], t, t, t
        else if (!(t in pol)) printf "BLOCK\t%s\tTable %s enables row-level security but has no policy: add CREATE POLICY ... ON %s for each allowed role and operation (DATA-MODEL › RLS matrix)\tcreate table %s\n", tat[t], t, t, t
      }
      for (t in rat) if (!(t in seen) && !(t in pol)) printf "BLOCK\t%s\tTable %s enables row-level security but has no policy: add CREATE POLICY ... ON %s for each allowed role and operation (DATA-MODEL › RLS matrix)\talter table %s\n", rat[t], t, t, t
    }' "$subj_list" -)
  rm -f "$subj_list"
  if [ -n "$rls_out" ]; then
    printf '%s\n' "$rls_out"
    c=$(printf '%s\n' "$rls_out" | grep -c '^BLOCK' || true)
    blocks=$((blocks + c))
  fi
fi

if [ $blocks -gt 0 ]; then
  echo "check-migrations: ${blocks} blocking finding(s). See .claude/skills/design-database/references/MIGRATIONS.md"
  exit 1
fi
echo "check-migrations: OK (${#files[@]} file(s))"
exit 0
