#!/usr/bin/env bash
# Regenerate golden.txt from the live strict oracle FVSop_up. Per case (cases.txt: name + stand DB, "tiered" =
# test/fixtures/tiered/op/stands.db, "wh" = wh_stands.db) the key's OUTDB placeholder becomes <name>.db. Golden lines:
#   <case>|S|<FVS_Summary row>                         one per year, every column but CaseID/StandID
#   <case>|T|<table>|<year>|<nrows>|<sha1>             FVS_TreeList / FVS_CutList, rows ordered by TreeId
# Values: integers/text as-is, REALs as the 16-hex-digit IEEE-754 double (bit-exact, formatting-independent).
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
oracle=${ORACLE:-/workspace/.fvsup/oracles/FVSop_up}
ulimit -c 0
out="$here/golden.txt"; : > "$out"
while read -r n db; do
  t=$(mktemp -d)
  if [ "$db" = tiered ]; then cp "$here/../tiered/op/stands.db" "$t/stands.db"; else cp "$here/wh_stands.db" "$t/stands.db"; fi
  sed "s#^OUTDB\$#$n.db#" "$here/keys/$n.key" > "$t/$n.key"
  (cd "$t" && "$oracle" --keywordfile=$n.key >/dev/null 2>&1 || true)
  python3 - "$n" "$t/$n.db" >> "$out" <<'PY'
import sqlite3,sys,struct,hashlib
n,db=sys.argv[1],sys.argv[2]
c=sqlite3.connect(db)
def enc(v):
    if isinstance(v,float): return struct.pack('>d',v).hex()
    return '' if v is None else str(v)
def rows(t,order):
    cur=c.execute(f'select * from {t} order by {order}'); cols=[d[0] for d in cur.description]
    keep=[i for i,k in enumerate(cols) if k not in ('CaseID','StandID')]
    return cols,keep,list(cur)
tabs=[r[0] for r in c.execute("select name from sqlite_master where type='table'")]
cols,keep,rs=rows('FVS_Summary','Year')
for r in rs: print(f"{n}|S|"+"|".join(enc(r[i]) for i in keep))
for t in ('FVS_TreeList','FVS_CutList'):
    if t not in tabs: continue
    cols,keep,rs=rows(t,'Year,TreeId')
    yi=cols.index('Year'); by={}
    for r in rs: by.setdefault(r[yi],[]).append("|".join(enc(r[i]) for i in keep))
    for y in sorted(by):
        print(f"{n}|T|{t}|{y}|{len(by[y])}|"+hashlib.sha1("\n".join(by[y]).encode()).hexdigest())
PY
  rm -rf "$t"
done < "$here/cases.txt"
