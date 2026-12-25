#!/usr/bin/env bash
# golden.txt from the live strict oracle FVSsn_up for the two SN FIA stands that used to SIGFPE in R9 Clark r9ht
# (docs/FVS_SOURCE_BUGS.md D38; trees with total height <= ~17.4 ft). Per stand: every FVS_Summary row, plus a
# per-year row count + SHA-1 of FVS_TreeList ordered by TreeId. REALs are written as 16-hex-digit IEEE-754 doubles.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
oracle=${ORACLE:-/workspace/.fvsup/oracles/FVSsn_up}
ulimit -c 0
out="$here/golden.txt"; : > "$out"
for s in 1152014964290487 1224249623290487; do
  t=$(mktemp -d); cp "$here/stands.db" "$t/"
  sed -e "s/^STANDID\$/$s/" -e "s/^OUTDB\$/o.db/" "$here/case.key" > "$t/c.key"
  (cd "$t" && "$oracle" --keywordfile=c.key >/dev/null 2>&1 || true)
  python3 - "$s" "$t/o.db" >> "$out" <<'PY'
import sqlite3,sys,struct,hashlib
s,db=sys.argv[1],sys.argv[2]; c=sqlite3.connect(db)
enc=lambda v: struct.pack('>d',v).hex() if isinstance(v,float) else ('' if v is None else str(v))
def rows(t,o):
    cur=c.execute(f'select * from {t} order by {o}'); cols=[d[0] for d in cur.description]
    return cols,[i for i,k in enumerate(cols) if k not in ('CaseID','StandID')],list(cur)
cols,keep,rs=rows('FVS_Summary','Year')
for r in rs: print(f"{s}|S|"+"|".join(enc(r[i]) for i in keep))
cols,keep,rs=rows('FVS_TreeList','Year,TreeId'); yi=cols.index('Year'); by={}
for r in rs: by.setdefault(r[yi],[]).append("|".join(enc(r[i]) for i in keep))
for y in sorted(by): print(f"{s}|T|{y}|{len(by[y])}|"+hashlib.sha1("\n".join(by[y]).encode()).hexdigest())
PY
  rm -rf "$t"
done
