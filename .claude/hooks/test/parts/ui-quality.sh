# check-fidelity.sh (built screen against its mockup) and the testData rule of check-ui.sh
FQ="$TMP/ui-fidelity"; mkdir -p "$FQ"; FD="$REPO/.claude/skills/build-design-system/scripts/check-fidelity.sh"; CUQ="$REPO/.claude/skills/build-design-system/scripts/check-ui.sh"
fq_page() { # fq_page <file> <extra css> [regions to leave out]: a header, a list, a note under it and a side panel
  { printf '<!doctype html><html><head><style>body{margin:0;background:#fff;color:#111;font:16px/1.5 sans-serif}header{height:60px}div{position:absolute;box-sizing:border-box}'
    printf '#list{left:40px;top:80px;width:600px;height:200px;background:#eef;border-radius:8px}#note{left:40px;top:300px;width:600px;height:80px}#side{left:700px;top:80px;width:300px;height:200px;background:#e6f4ea}#foot{left:700px;top:500px;width:300px;height:60px}'
    printf '%s</style></head><body><header data-ui="top-bar">Orders</header>' "$2"
    for r in list note side foot; do case " ${3:-} " in *" $r "*) ;; *) printf '<div id="%s" data-ui="%s">Mara Lindqvist, %s</div>' "$r" "$r" "$r" ;; esac; done
    printf '</body></html>\n'; } > "$1"
}
out=$(bash "$FD" "$FQ/none.html" "$FQ/none.html" 2>&1); [ $? -eq 2 ]; yes $? "check-fidelity refuses a missing mockup"
out=$(bash "$FD" "$FQ/none.html" 2>&1); [ $? -eq 2 ]; yes $? "check-fidelity needs a mockup and a built page"
fq_page "$FQ/mock.html" ""
out=$(bash "$FD" "$FQ/mock.html" "$FQ/mock.html" --out "$FQ/same.png" 2>&1); c=$?
if [ $c -eq 3 ]; then yes 0 "check-fidelity and testData: skipped, no renderer on this machine"; else
  [ $c -eq 0 ] && [ -s "$FQ/same.png" ]; yes $? "check-fidelity passes identical pages and writes the side-by-side picture"
  fq_page "$FQ/noise.html" "#list{left:42px;top:78px;width:603px;background:#eeefff;border-radius:9px}#side{height:203px}"
  out=$(bash "$FD" "$FQ/mock.html" "$FQ/noise.html" --out "$FQ/x.png" 2>&1); [ $? -eq 0 ]; yes $? "check-fidelity lets a few pixels and an invisible colour change pass"
  fq_page "$FQ/built.html" "#list{height:260px}#note{top:360px;color:#b00020;font-size:20px}#side{left:760px;background:#ffd27a}" "foot"
  out=$(bash "$FD" "$FQ/mock.html" "$FQ/built.html" --out "$FQ/x.png" 2>&1); c=$?
  fq_has() { printf '%s' "$out" | grep -q "$1"; }
  [ $c -eq 1 ] && fq_has '^DIFF	side	position	is 60 px further right'; yes $? "check-fidelity reports a moved region"
  fq_has '^DIFF	list	size	is 60 px taller (260 px, mockup 200)'; yes $? "check-fidelity reports a resized region with both sizes"
  fq_has '^DIFF	side	colour	background is #ffd27a, mockup #e6f4ea' && fq_has '^DIFF	note	colour	text colour is #b00020' && fq_has '^DIFF	note	font	text size is 20 px, mockup 16 px'; yes $? "check-fidelity reports a changed background, text colour and text size"
  fq_has '^DIFF	foot	missing	'; yes $? "check-fidelity reports a missing region"
  fq_has '^note: .*: note$' && ! fq_has '^DIFF	note	position'; yes $? "check-fidelity names the cause of a shift once, not every region below it"
  printf '<p>No regions here</p>' > "$FQ/plain.html"
  out=$(bash "$FD" "$FQ/plain.html" "$FQ/mock.html" 2>&1); [ $? -eq 2 ] && printf '%s' "$out" | grep -q 'marks no regions'; yes $? "check-fidelity refuses a mockup without data-ui regions"
  [ -z "$(ls -A "$FQ" | grep check-ui)" ]; yes $? "check-fidelity leaves no temporary copy behind"

  fq_text() { # fq_text <file> <text>…: one line of text each
    local f="$1" t; shift; printf '<!doctype html><html><body style="background:#fff;color:#111;font:16px/1.5 sans-serif">' > "$f"
    for t in "$@"; do printf '<p>%s</p>' "$t" >> "$f"; done; printf '</body></html>\n' >> "$f"
  }
  fq_text "$FQ/fake.html" "Ana Smith G3ZRH" "Test User" "foo" "lorem ipsum" "Practice A"
  out=$(bash "$CUQ" "$FQ/fake.html" 2>&1); [ $? -eq 1 ] && printf '%s' "$out" | grep -q '1440px	testData	5	Ana Smith G3ZRH'; yes $? "check-ui flags names that look like test data"
  fq_text "$FQ/real.html" "C-0231" "INV-2024-118" "OK" "SMS" "Order X7K2PQ" "Flight to Oslo BA2490" "Marie-Claire Vandenberghe" "Test results" "Branch 1" "Vitamin B12"
  printf '<table><thead><tr><th>Case no.</th></tr></thead><tbody><tr><td>Oslo North G3ZRH</td></tr></tbody></table>\n' >> "$FQ/real.html"
  out=$(bash "$CUQ" "$FQ/real.html" 2>&1); ! printf '%s' "$out" | grep -q testData; yes $? "check-ui leaves order numbers, labelled codes, acronyms and real names alone"
fi
