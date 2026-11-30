#!/bin/bash
# route, check, keep the best board: score = errors + unconnected (0 = done)
PY="$LOCALAPPDATA/Programs/KiCad/10.0/bin/python.exe"; K="$LOCALAPPDATA/Programs/KiCad/10.0/bin/kicad-cli.exe"
best=9999
for k in 1 2 3 4 5 6 7 8; do
  "$PY" gen.py > /dev/null
  out=$("$PY" route.py 2>&1)
  "$K" pcb drc --refill-zones --save-board --severity-error --output drc.rpt iotbox.kicad_pcb > /dev/null
  score=$(grep -cE '^\[(unconnected_items|clearance|shorting_items|hole_clearance|courtyards_overlap|solder_mask_bridge)' drc.rpt)
  echo "run $k: $(echo "$out" | grep -E 'routed' | tr '\n' ' ') | drc score $score: $(grep -oE '^\[[a-z_]+\]' drc.rpt | sort | uniq -c | tr '\n' ' ')"
  if [ "$score" -lt "$best" ]; then best=$score; cp iotbox.kicad_pcb best.kicad_pcb; cp drc.rpt best-drc.rpt; fi
  [ "$best" -eq 0 ] && break
done
echo "best score $best"
