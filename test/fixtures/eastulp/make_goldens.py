#!/usr/bin/env python3
"""Regenerate the eastern 1-ULP goldens (ESSPRT association + REGENT powf) from the strict FVS<v>_up oracles:  python3 make_goldens.py [/path/to/oracles]
vstrp/essprt.f writes the CS ISSP 52 (:205) and NE ISSP 81 (:472) sprout survival as `PREM = PREM * 1. / (1. + EXP(...))`,
which Fortran evaluates left to right — (PREM*1.)/(1.+EXP) — not PREM*(1./(1.+EXP)) (1 ULP apart); cases cut or burn those
species so stump sprouts (esuckr.f:284 PROB=PREM*SMULT) carry the value. cs/regent.f:366 + ne/regent.f:365
`SQRT((D*BARK)**2.0+DDS)`: a REAL exponent at -O0 is a powf call (regent.o), not D*D — *_regent_powf cases (also
tt/regent.f:1046, the TT UTVAR/CIVAR small-tree DG). Writes <case>.key.in (@DB@/@OUT@), <case>.sum.save
and tables.sha256 (SHA-256 of every output table but FVS_Cases, all columns but CaseID, ordered by every column; REAL as
big-endian IEEE-754 double hex, INTEGER decimal, TEXT verbatim, NULL 'N'; '|'-joined, '\\n'-ended). dbsrc.txt: stand DBs."""
import hashlib, os, sqlite3, struct, subprocess, sys, tempfile, shutil
ORA = sys.argv[1] if len(sys.argv) > 1 else '/workspace/.fvsup/oracles'
here = os.path.dirname(os.path.abspath(__file__))
def kw(n, *f): return n.ljust(10) + ''.join(str(x).rjust(10) for x in f) + '\n'
FFE = ('FMIn\n' + kw('SIMFIRE', 2.0, 10.00, 1, 50.0) + 'BURNREPT\nMORTREPT\nCARBREPT\nSNAGSUM\nEnd\n'
       'DATABASE\nBURNREDB\nMORTREDB\nCARBREDB\nSNAGSUDB\nEND\n')
CASES = {   # name: (variant, stand, cards, stand DB relative to test/fixtures[, NUMCYCLE (default 4)])
    'cs_bj52_fire': ('cs', '1229648290290487', FFE, 'tiered/cs/stands.db'),            # fire-killed BJ ⇒ ISSP 52 sprouts
    'cs_regent_powf': ('cs', '286469543489998', kw('THINDBH', 1, 0.0, 999.0, 1.0, 'BJ', 0.0, 0.0), 'east_sweep/cs_286469543489998.db'),
    'ne_regent_powf': ('ne', '194047629020004', '', 'eastulp/ne_rp.db', 10),   # FIA DB copy; RG 2054 was 1 ULP
    'ne_mg81_thin': ('ne', '9554201010661', kw('THINDBH', 1, 0.0, 999.0, 1.0, 'MG', 0.0, 0.0), 'eastulp/ne_mg.db'),  # FIA DB copy
    # tt/regent.f:1046 UTVAR/CIVAR SQRT((D*BARK)**2.0+DDS) = powf (jl had (D*BARK)*(D*BARK)): planted PM/PP/BI/MM/NC/OH
    'tt_regent_powf': ('tt', '2825368010690', 'ESTAB\n' + ''.join(kw('PLANT', 2.0, s, 900) for s in (13, 15, 18, 4, 10, 14))
                       + 'End\n', 'tiered/tt/stands.db', 8),
}
def key_text(st, cards, ncyc=4):
    return (f'STDIDENT\n{st}\nDATABASE\nDSNout\n@OUT@\nDSNin\n@DB@\nStandSQL\n'
            "SELECT * FROM FVS_STANDINIT_COND WHERE STAND_CN = '%StandID%'\nEndSQL\nTreeSQL\n"
            "SELECT * FROM FVS_TREEINIT_COND WHERE STAND_CN = '%StandID%'\nEndSQL\nEND\n" + f'NUMCYCLE{float(ncyc):>12}\n' + cards +
            'DATABASE\nSUMMARY\nTREELIDB\nEND\n' + kw('TREELIST', 0) + 'ECHOSUM\nPROCESS\nSTOP\n')
def field(x):
    if x is None: return 'N'
    if isinstance(x, float): return struct.pack('>d', x).hex()
    return str(x)
def table_hash(c, t):
    cols = [r[1] for r in c.execute(f'pragma table_info({t})') if r[1] != 'CaseID']
    h = hashlib.sha256()
    for row in c.execute(f"select {','.join(cols)} from {t} order by {','.join(cols)}"):
        h.update(('|'.join(field(x) for x in row) + '\n').encode())
    return h.hexdigest()
if __name__ == '__main__':
    lines = []; dbs = []
    for case, (v, st, cards, dbrel, *nc) in sorted(CASES.items()):
        dbs.append(f'{case} {dbrel}')
        txt = key_text(st, cards, *nc); open(os.path.join(here, f'{case}.key.in'), 'w').write(txt)
        with tempfile.TemporaryDirectory() as td:
            shutil.copy(os.path.join(here, '..', dbrel), os.path.join(td, 'stands.db'))
            open(os.path.join(td, 'c.key'), 'w').write(txt.replace('@DB@', 'stands.db').replace('@OUT@', 'o.db'))
            subprocess.run(f'ulimit -c 0; {os.path.join(ORA, f"FVS{v}_up")} --keywordfile=c.key', shell=True, cwd=td,
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            shutil.copy(os.path.join(td, 'c.sum'), os.path.join(here, f'{case}.sum.save'))
            c = sqlite3.connect(os.path.join(td, 'o.db'))
            for (t,) in c.execute("select name from sqlite_master where type='table' and name != 'FVS_Cases' order by name"):
                lines.append(f'{case} {t} {table_hash(c, t)}')
    open(os.path.join(here, 'tables.sha256'), 'w').write('\n'.join(lines) + '\n')
    open(os.path.join(here, 'dbsrc.txt'), 'w').write('\n'.join(dbs) + '\n')
    print('\n'.join(lines))
