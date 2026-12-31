# check-ui.sh between phone and desktop: the widths it renders, text that collides or is squeezed, sideways scroll
UW="$TMP/ui-widths"; mkdir -p "$UW"; CUW="$REPO/.claude/skills/build-design-system/scripts/check-ui.sh"
uw_page() { # uw_page <file> <css> <body html>
  printf '<!doctype html><html><head><meta name="viewport" content="width=device-width"><style>body{margin:0;background:#fff;color:#111;font:16px/1.5 sans-serif}%s</style></head><body>%s</body></html>\n' "$2" "$3" > "$1"
}
uw() { out=$(bash "$CUW" "$1" 2>&1); c=$?; }
uw_has() { printf '%s' "$out" | grep -q "$1"; }
# A bill list between two fixed columns: fine at 1440, squeezed on a laptop, the name under the amount on a tablet.
BILLS='<div class="cols"><section>Lesson</section><ul><li><span>Dec 11</span><span>Second payment for the after-school program this fall</span><span>$240.00</span></li></ul><section>Goals</section></div>'
BILLS_CSS='ul{margin:0;padding:0;list-style:none}li{display:grid;grid-template-columns:72px minmax(0,1fr) auto;gap:12px}@media(min-width:1000px){.cols{display:grid;grid-template-columns:%s;gap:64px;padding:0 64px 0 332px}}'
uw_page "$UW/bills.html" "$(printf "$BILLS_CSS" '272px minmax(0,1fr) 272px')" "$BILLS"
uw "$UW/bills.html"
if [ $c -eq 3 ]; then yes 0 "check-ui widths: skipped, no renderer on this machine"; else
  [ $c -eq 1 ] && uw_has '^WARN	1280px	squeezedText	'; yes $? "check-ui finds text squeezed on a laptop although 1440 is fine"
  uw_has '^WARN	1024px	textOverlap	'; yes $? "check-ui finds text on top of other text on a small laptop"
  uw_has '^WARN	1024px	squeezedText	'; yes $? "check-ui sees the text of a column squeezed to no width at all"
  ! uw_has '^WARN	1440px	'; yes $? "check-ui says nothing about the width that is fine"
  uw_page "$UW/bills-ok.html" "$(printf "$BILLS_CSS" 'minmax(0,1fr)')" "$BILLS"
  uw "$UW/bills-ok.html"; [ $c -eq 0 ] && uw_has '1440, 1280, 1024, 768, 390'; yes $? "check-ui passes the repaired page and names every width it rendered"

  uw_page "$UW/display.html" "p{font-size:44px;line-height:1.15;margin:16px;max-width:300px}" '<p>On Thursday, Electric. On Saturday, Money to Mama. Then nothing until December</p>'
  uw "$UW/display.html"; [ $c -eq 0 ]; yes $? "check-ui leaves large display text on several lines alone"

  uw_page "$UW/wide.html" "" '<p>Orders</p><div style="width:900px;height:20px;background:#eef">Everything</div>'
  uw "$UW/wide.html"; uw_has '^WARN	768px	sidewaysScroll	' && uw_has '^WARN	390px	sidewaysScroll	' && ! uw_has '^WARN	1024px	'; yes $? "check-ui finds a page that scrolls sideways on tablet and phone"

  # Things that look like an overlap and are not one: a sticky bar, an open dialog, clipped text, hidden text, tight headings.
  uw_page "$UW/fine.html" '.bar{position:sticky;top:0;background:#fff}h1{font-size:48px;line-height:1;margin:0;max-width:9ch}.cut{width:90px;overflow:hidden;white-space:nowrap;text-overflow:ellipsis;float:left}.sr{position:absolute;width:1px;height:1px;overflow:hidden;clip:rect(0,0,0,0)}dialog{position:fixed;top:60px}' \
    '<div class="bar">Orders</div><h1>Nothing due <span>until Thursday</span></h1><p><span class="cut">Marie-Claire Vandenberghe</span><span>$12.00</span><span class="sr">Paid on the first of the month</span></p><p>Rent</p><p>Phone</p><dialog open style="background:#fff"><p>Delete this order?</p></dialog><label><input type="checkbox"> Remind me</label><label><input type="radio" name="r"> Monthly</label>'
  uw "$UW/fine.html"; [ $c -eq 0 ]; yes $? "check-ui leaves dialogs, sticky bars, cut-off and hidden text, tight headings and checkboxes alone"

  uw_page "$UW/input.html" "input{font-size:14px}" '<label>Name <input type="text"></label>'
  uw "$UW/input.html"; [ $c -eq 1 ] && uw_has '^WARN	390px	inputZoom	1	text 14px'; yes $? "check-ui still reports a small text field, at the real phone width"

  printf '<!doctype html><html><body style="background:#fff;color:#111"><p id="p">Orders</p><script>if (new URLSearchParams(location.search).get("theme") === "faint") document.getElementById("p").style.color = "#ccc"</script></body></html>\n' > "$UW/theme.html"
  uw "$UW/theme.html"; a=$c; uw "$UW/theme.html?theme=faint"; [ $a -eq 0 ] && [ $c -eq 1 ] && uw_has contrastLow; yes $? "check-ui opens a local mockup with ?theme= or another option"
  uw "$UW/none.html?theme=dark"; [ $c -eq 2 ]; yes $? "check-ui still refuses a missing file with an option behind it"
  [ -z "$(ls -A "$UW" | grep check-ui)" ]; yes $? "check-ui leaves no temporary page behind"
fi
