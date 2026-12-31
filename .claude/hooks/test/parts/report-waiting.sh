echo; echo "the report shows the questions the autopilot left for the human"
pg wait "Which plan: basic or pro?" --options "Basic|Pro"; pg report
[ $c -eq 0 ] && printf '%s' "$out" | grep -q 'Which plan: basic or pro? (Basic / Pro)'; yes $? "a waiting question is listed under what waits for you, with its options"
pg wait clear; pg report; ! printf '%s' "$out" | grep -q 'Which plan'; yes $? "an answered question is gone from the report"
