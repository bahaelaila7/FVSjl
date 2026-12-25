#!/usr/bin/env bash
# Regenerate golden.txt from the live strict oracle FVSop_up: FVS_Summary (all columns but CaseID/StandID) per case.
# Cases put an activity dated BEFORE the 2022 inventory year (stand 1285637183290487) — OPCYCL hands it to cycle 1 —
# plus a cycle-number control (thincyc1 = THINBBA cycle 1 must equal thin2015).
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
oracle=${ORACLE:-/workspace/.fvsup/oracles/FVSop_up}
ulimit -c 0
out="$here/golden.txt"; : > "$out"
for n in thin2015 thincyc1 plant2015 fire2015; do
  t=$(mktemp -d); cp "$here/stands.db" "$t/"; sed "s#^OUTDB\$#$n.db#" "$here/$n.key" > "$t/$n.key"
  (cd "$t" && "$oracle" --keywordfile=$n.key >/dev/null 2>&1 || true)
  python3 - "$n" "$t/$n.db" >> "$out" <<'PY'
import sqlite3,sys
n,db=sys.argv[1],sys.argv[2]
c=sqlite3.connect(db)
cur=c.execute('select * from FVS_Summary order by Year'); cols=[d[0] for d in cur.description]
for r in cur: print(n+"|"+"|".join(f"{k}={v}" for k,v in zip(cols,r) if k not in ("CaseID","StandID")))
PY
  rm -rf "$t"
done
