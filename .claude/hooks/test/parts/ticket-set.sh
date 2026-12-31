echo; echo "ticket set paths and depends_on (re-planning without a hand edit)"
pg ticket add T-050 backend ms-1 "Re-planned" --size S
pg ticket set T-050 paths "apps/api/src/a/**, apps/api/src/b/**"; pg ticket set T-050 depends_on "T-001"
[ $c -eq 0 ] && jq -e '.tickets["T-050"] | .paths == ["apps/api/src/a/**", "apps/api/src/b/**"] and .depends_on == ["T-001"]' "$PR/.claude/delivery/state.json" >/dev/null; yes $? "paths and dependencies can be changed after planning"
pg ticket set T-050 depends_on "T-999"; [ $c -ne 0 ]; yes $? "a dependency on a ticket that does not exist is refused"
pg ticket set T-050 depends_on "T-050"; [ $c -ne 0 ]; yes $? "a ticket can't depend on itself"
pg ticket status T-050 in_progress; pg ticket set T-050 paths "apps/web/**"; [ $c -ne 0 ] && printf '%s' "$out" | grep -q 'before the work starts'; yes $? "paths can't change once the work has started"
