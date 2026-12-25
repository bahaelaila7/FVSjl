#!/usr/bin/env bash
# Regenerate golden.txt from the live strict oracle (FVScr_up). Each case runs in its own temp dir; the per-case
# output DB is <case>.db, or FVSOut.db when an earlier error opened the DBS case (DSNOUT refused, FVS16).
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
oracle=${ORACLE:-/workspace/.fvsup/oracles/FVScr_up}
ulimit -c 0
out="$here/golden.txt"; : > "$out"
for n in ok blank badstat kcp close unbound; do
  t=$(mktemp -d); cp "$here/$n.key" "$here/trees_x.tre" "$t/"
  case $n in blank|badstat|unbound) cp "$here/trees_x.tre" "$t/$n.tre";; esac
  (cd "$t" && "$oracle" --keywordfile=$n.key >/dev/null 2>&1 || true)
  db="$t/$n.db"; [ -f "$db" ] || db="$t/FVSOut.db"
  python3 - "$n" "$db" >> "$out" <<'PY'
import sqlite3,sys
n,db=sys.argv[1],sys.argv[2]
c=sqlite3.connect(db)
for (m,) in c.execute('select Message from FVS_Error order by rowid'): print(f"{n}|E|{m.rstrip()}")
for r in c.execute('select Year,Tpa,BA,SDI,TCuFt,MCuFt,BdFt,Acc,Mort from FVS_Summary order by rowid'):
    print(f"{n}|S|"+"|".join(str(x) for x in r))
PY
  rm -rf "$t"
done
