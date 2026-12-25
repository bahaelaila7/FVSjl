#!/usr/bin/env python3
"""Regenerate the errgro_fatal goldens (fatal ERRGRO(.FALSE.,n) stops the run) from the strict live oracles (FVS<v>_up)
— or, for the PRIVATE cases below, the patched private oracles.
Run from this directory:  python3 make_goldens.py [/path/to/oracle/dir]
Each case <name>.key.in (variant = the name's prefix) runs with its <name>.tre when present and the directory's
<v>_stands.db input databases (DSNin); @OUT@ is the output database. Writes, per case:
  <case>.sum.save   the oracle's .sum (empty when the run wrote none: a fatal in the first stand),
and tables.sha256, one line per case x item:
  <case> TABLES <names>             the '|'-joined sorted names of every table in the output database,
  <case> FVS_Cases.StandID <ids>    the '|'-joined StandIDs of FVS_Cases in rowid order (which stands got a case),
  <case> <table> <sha256>           every other table (FVS_Error included): SHA-256 over the rows ordered by every column
                                    (CaseID excluded) — FVS_Error in its INSERT (rowid) order; REAL as big-endian
                                    IEEE-754 double hex, INTEGER decimal, TEXT verbatim, NULL 'N'; '|'-joined, '\\n'-ended.
test/integration/test_errgro_fatal.jl hashes FVSjl the same way. Oracle exit codes 0/10/20/30 (STOP 10*ICCODE) are kept.
Live core dumps are suppressed (ulimit -c 0)."""
import hashlib, os, re, sqlite3, struct, subprocess, sys, tempfile, shutil
ODIR = sys.argv[1] if len(sys.argv) > 1 else '/workspace/.fvsup/oracles'
# Cases whose stock oracle hangs or crashes run on the PRIVATE patched oracle (docs/FVS_SOURCE_BUGS.md, 2026-12-24; built by
# /workspace/.fvsup/tmp/fvsbug1224/build.sh <v> from docs/patches/livecrash_{rdin_orin_eof,dgdriv_csnxx0,sdical_maxplt}.patch):
#   ie_eofrdin / oc_eoforg  EOF inside an RDIN / ORGANON block: stock loops forever (rd/rdin.f:267, vorganon/orin.f:78)
#   sn_p500                 17 identical SO growth-sample trees ⇒ CSNXX = 0: stock SIGFPE at sn/dgdriv.f:504
#   sn_ipt495 / sn_t2999i500  DESIGN IPTINV 495 / 500: stock overruns BAXPSP/XMAXPT (vbase/sdical.f:113/183) ⇒ SIGSEGV
PDIR = os.environ.get('FVSBUG1224_DIR', '/workspace/.fvsup/tmp/fvsbug1224')
PRIVATE = {'ie_eofrdin': 'FVSie_fb1224', 'oc_eoforg': 'FVSoc_fb1224', 'sn_p500': 'FVSsn_fb1224',
           'sn_ipt495': 'FVSsn_fb1224', 'sn_t2999i500': 'FVSsn_fb1224'}
here = os.path.dirname(os.path.abspath(__file__))
CASES = sorted(f[:-7] for f in os.listdir(here) if f.endswith('.key.in'))

nodate = lambda t: re.sub(r'\d\d-\d\d-\d{4} \d\d:\d\d:\d\d', '', t)

def field(v):
    if v is None: return 'N'
    if isinstance(v, float): return struct.pack('>d', v).hex()
    return str(v)

def table_hash(c, table):
    cols = [r[1] for r in c.execute(f"pragma table_info({table})") if r[1] != 'CaseID']
    h = hashlib.sha256()
    order = 'rowid' if table == 'FVS_Error' else ','.join(cols)
    for row in c.execute(f"select {','.join(cols)} from {table} order by {order}"):
        h.update(('|'.join(field(v) for v in row) + '\n').encode())
    return h.hexdigest()

lines = []
with tempfile.TemporaryDirectory() as td:
    for case in CASES:
        v = case.split('_')[0]
        cd = os.path.join(td, case); os.mkdir(cd)
        key = open(os.path.join(here, f'{case}.key.in')).read().replace('@OUT@', f'{case}.out.db')
        open(os.path.join(cd, f'{case}.key'), 'w').write(key)
        tre = os.path.join(here, f'{case}.tre')
        os.path.exists(tre) and shutil.copy(tre, cd)
        for f in os.listdir(here):                   # DSNin input databases
            f.endswith('_stands.db') and shutil.copy(os.path.join(here, f), cd)
        exe = f'{PDIR}/{PRIVATE[case]}' if case in PRIVATE else f'{ODIR}/FVS{v}_up'
        r = subprocess.run(f'ulimit -c 0; {exe} --keywordfile={case}.key', shell=True, cwd=cd,
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=600)
        assert r.returncode in (0, 10, 20, 30), f'{case}: oracle rc {r.returncode}'
        sf, dst = os.path.join(cd, f'{case}.sum'), os.path.join(here, f'{case}.sum.save')
        new = open(sf).read() if os.path.exists(sf) else ''
        if not (os.path.exists(dst) and nodate(open(dst).read()) == nodate(new)):   # keep a save that differs only in its run stamp
            open(dst, 'w').write(new)
        c = sqlite3.connect(os.path.join(cd, f'{case}.out.db'))
        tabs = sorted(r[0] for r in c.execute("select name from sqlite_master where type='table'"))
        lines.append(f"{case} TABLES {'|'.join(tabs)}")
        lines.append(f"{case} FVS_Cases.StandID {'|'.join(r[0] for r in c.execute('select StandID from FVS_Cases order by rowid'))}")
        for t in tabs:
            t == 'FVS_Cases' or lines.append(f'{case} {t} {table_hash(c, t)}')
        c.close()
open(os.path.join(here, 'tables.sha256'), 'w').write('\n'.join(lines) + '\n')
print('\n'.join(lines))
