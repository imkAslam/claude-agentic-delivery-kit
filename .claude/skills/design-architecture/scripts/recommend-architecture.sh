#!/usr/bin/env bash
# recommend-architecture.sh [--facts <file.json> | --from <ARCHITECTURE.md>] [--json]
# Turns the architect's `architecture-facts` (design-architecture Step 1; STACK_SELECTION §1 structure drivers) into the
# recommended patterns for project.json -> architecture (FOLDER_STRUCTURES). check-architecture.sh (`recommend`) compares
# the two; a difference needs architecture.deviation_adr.
#   --facts <file>  a JSON file holding the facts object
#   --from <file>   a Markdown file (ARCHITECTURE.md › Research): the first fenced block whose opening line is
#                   exactly ```json architecture-facts   (a plain ```json block is not read)
#   --json          print only {"repo":…,"backend":…,"web":…,"mobile":…,"addons":[…]}
# Facts (all required): clients [names], entities n, modules n, rules low|medium|high, rule_heavy_modules [names],
#   integrations [names], async_work bool, reporting_across_modules bool, read_write_ratio n, traffic steady|spiky|low,
#   realtime bool, offline bool, other_languages [names], team {devs n, teams n, independent_deploys bool},
#   client_shapes_differ bool, hosted_backend none|supabase|firebase, compliance [names].
#   Optional: team.web_teams n (default 0), the number of teams that each own part of the web app.
# Rules, first match wins for the backend (FOLDER_STRUCTURES › Choosing the patterns):
#   heavy async work = async_work true AND more than 3 integrations
#   repo     monorepo: 2+ clients, a mobile client, another language, or microservices · else single-app
#   backend  hosted:<platform> (direct): a hosted backend is wanted, 1–2 clients, rules low or medium, <= 3 integrations,
#              no heavy async work, <= 5 devs (otherwise the platform is used as infrastructure under the rules below)
#            three-tier: <= 5 entities, rules low, <= 1 integration
#            microservices: 3+ teams that need independent deploys (record an ADR)
#            serverless: traffic spiky or low, no async work (no long jobs), no realtime (no websockets)
#            modular-monolith: everything else
#   web      feature-folders when clients include web · else none;  mobile: the same for mobile
#   addons   hexagonal:<m> per rule-heavy module · events with async work · cqrs with cross-module reporting or a
#            read/write ratio >= 10 · bff with 2+ clients whose data shapes differ · micro-frontends with 3+ web teams
# Never edits a file. Exit 0 = a recommendation printed · 2 = usage error, or missing or invalid facts.
set -uo pipefail

facts=""; from=""; as_json=0
usage() { echo "usage: recommend-architecture.sh [--facts <file.json> | --from <ARCHITECTURE.md>] [--json]" >&2; exit 2; }
while [ $# -gt 0 ]; do
  case "$1" in
    --facts) facts="${2:-}"; [ -n "$facts" ] || usage; shift 2 ;;
    --from) from="${2:-}"; [ -n "$from" ] || usage; shift 2 ;;
    --json) as_json=1; shift ;;
    -h|--help) sed -n 2,26p "$0"; exit 0 ;;
    *) usage ;;
  esac
done
[ -n "$facts" ] || [ -n "$from" ] || usage
[ -z "$facts" ] || [ -z "$from" ] || { echo "recommend-architecture: give --facts or --from, not both" >&2; exit 2; }
command -v jq >/dev/null 2>&1 || { echo "recommend-architecture: jq is required" >&2; exit 2; }

if [ -n "$from" ]; then
  [ -f "$from" ] || { echo "recommend-architecture: no such file: $from" >&2; exit 2; }
  body=$(awk '
    !f && /^[[:space:]]*```json[[:space:]]+architecture-facts[[:space:]]*$/ { f = 1; next }
    f && /^[[:space:]]*```/ { done = 1; exit }
    f { print }
    END { if (!done) exit 1 }' "$from") \
    || { echo "recommend-architecture: no \`\`\`json architecture-facts block in $from (ARCH_RESEARCH_TEMPLATE › Facts)" >&2; exit 2; }
else
  [ -f "$facts" ] || { echo "recommend-architecture: no such file: $facts" >&2; exit 2; }
  body=$(cat "$facts")
fi
printf '%s' "$body" | jq -e 'type == "object"' >/dev/null 2>&1 \
  || { echo "recommend-architecture: the facts are not a JSON object" >&2; exit 2; }

# Missing or invalid facts, one per line
errors=$(printf '%s' "$body" | jq -r '
  def arr($k): if (.[$k] | type) == "array" and all(.[$k][]; type == "string") then empty else "\($k): a list of names" end;
  def num($v; $k): if ($v | type) == "number" and $v >= 0 then empty else "\($k): a number" end;
  def bool($v; $k): if ($v | type) == "boolean" then empty else "\($k): true or false" end;
  def one($v; $k; $ok): if ($ok | index($v)) != null then empty else "\($k): one of \($ok | join(", "))" end;
  arr("clients"), (if (.clients | type) == "array" and (.clients | length) == 0 then "clients: at least one client" else empty end),
  num(.entities; "entities"), num(.modules; "modules"), one(.rules; "rules"; ["low", "medium", "high"]),
  arr("rule_heavy_modules"), arr("integrations"), bool(.async_work; "async_work"),
  bool(.reporting_across_modules; "reporting_across_modules"), num(.read_write_ratio; "read_write_ratio"),
  one(.traffic; "traffic"; ["steady", "spiky", "low"]), bool(.realtime; "realtime"), bool(.offline; "offline"),
  arr("other_languages"),
  (if (.team | type) == "object" then
     num(.team.devs; "team.devs"), num(.team.teams; "team.teams"), bool(.team.independent_deploys; "team.independent_deploys"),
     (if .team | has("web_teams") then num(.team.web_teams; "team.web_teams") else empty end)
   else "team: an object {devs, teams, independent_deploys}" end),
  bool(.client_shapes_differ; "client_shapes_differ"), one(.hosted_backend; "hosted_backend"; ["none", "supabase", "firebase"]),
  arr("compliance")')
if [ -n "$errors" ]; then
  echo "recommend-architecture: the facts are incomplete or invalid (ARCH_RESEARCH_TEMPLATE › Facts):" >&2
  printf '%s\n' "$errors" | sed 's/^/  - /' >&2
  exit 2
fi

rec=$(printf '%s' "$body" | jq -c '
  def n($a): $a | length;
  def list($a): $a | join(", ");
  (.clients | map(ascii_downcase)) as $cl
  | (n(.integrations)) as $ni
  | (.async_work and $ni > 3) as $heavy
  | (.team.web_teams // 0) as $wt
  | (if .hosted_backend != "none" and n($cl) <= 2 and (.rules == "low" or .rules == "medium") and $ni <= 3
         and ($heavy | not) and .team.devs <= 5
     then ["hosted:\(.hosted_backend)", "\(.hosted_backend) wanted, \(n($cl)) client(s), \(.rules) rules, \($ni) integration(s), no heavy async work, \(.team.devs) devs: the apps call \(.hosted_backend) directly, protected by row-level security or security rules"]
     else
       (if .hosted_backend != "none" then "; \(.hosted_backend) is used as infrastructure behind our own API (direct mode needs 1–2 clients, low or medium rules, <= 3 integrations, no heavy async work, <= 5 devs)" else "" end) as $infra
       | if .entities <= 5 and .rules == "low" and $ni <= 1 then ["three-tier", "\(.entities) entities, low rules, \($ni) integration(s): a small CRUD app\($infra)"]
         elif .team.teams >= 3 and .team.independent_deploys then ["microservices", "\(.team.teams) teams that need independent deploys (record an ADR)\($infra)"]
         elif (.traffic == "spiky" or .traffic == "low") and (.async_work | not) and (.realtime | not) then ["serverless", "\(.traffic) traffic with no long jobs and no websockets\($infra)"]
         else ["modular-monolith", "\(.entities) entities, \(.rules) rules, \($ni) integration(s), \(.team.teams) team(s): one deployable with clear module doors\($infra)"] end
     end) as $be
  | (n($cl) >= 2 or ($cl | index("mobile")) != null or n(.other_languages) > 0 or $be[0] == "microservices") as $mono
  | { repo: (if $mono then "monorepo" else "single-app" end),
      repo_why: (if $mono then
          ([ (if n($cl) >= 2 then "\(n($cl)) clients (\(list($cl)))" else empty end),
             (if n($cl) < 2 and ($cl | index("mobile")) != null then "a mobile client" else empty end),
             (if n(.other_languages) > 0 then "other languages (\(list(.other_languages)))" else empty end),
             (if $be[0] == "microservices" then "several services" else empty end) ] | join(", ")) + ": every deployable in apps/, shared code in packages/"
        else "one \($cl[0]) client with its server code in the same framework" end),
      backend: $be[0], backend_why: $be[1],
      web: (if ($cl | index("web")) != null then "feature-folders" else "none" end),
      web_why: (if ($cl | index("web")) != null then "a web client: one folder per feature" else "no web client" end),
      mobile: (if ($cl | index("mobile")) != null then "feature-folders" else "none" end),
      mobile_why: (if ($cl | index("mobile")) != null then "a mobile client: one folder per feature" else "no mobile client" end),
      addons_why: [
        (.rule_heavy_modules[] | ["hexagonal:\(.)", "\(.) has heavy rules or several providers"]),
        (if .async_work then ["events", "async work"] else empty end),
        (if .reporting_across_modules or .read_write_ratio >= 10 then
           ["cqrs", (if .reporting_across_modules then "reporting across modules" else "read/write ratio \(.read_write_ratio)" end)] else empty end),
        (if n($cl) >= 2 and .client_shapes_differ then ["bff", "\(n($cl)) clients need different data"] else empty end),
        (if $wt >= 3 then ["micro-frontends", "\($wt) web teams"] else empty end) ] }
  | . + { addons: (reduce .addons_why[][0] as $a ([]; if index([$a]) then . else . + [$a] end)) }')

if [ "$as_json" -eq 1 ]; then
  printf '%s' "$rec" | jq -c '{repo, backend, web, mobile, addons}'
  exit 0
fi
printf '%s' "$rec" | jq -r '
  "repo: \(.repo) — \(.repo_why)",
  "backend: \(.backend) — \(.backend_why)",
  "web: \(.web) — \(.web_why)",
  "mobile: \(.mobile) — \(.mobile_why)",
  (if (.addons | length) == 0 then "addons: none — no rule-heavy module, async work, cross-module reporting, differing clients or web teams"
   else "addons: \(.addons | join(", ")) — \(reduce .addons_why[][1] as $r ([]; if index([$r]) then . else . + [$r] end) | join("; "))" end)'
exit 0
