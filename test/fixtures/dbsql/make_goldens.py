#!/usr/bin/env python3
"""Regenerate the StandSQL / TreeSQL goldens from the strict FVS<v>_up oracles:  python3 make_goldens.py [/path/to/oracles]
Stands come from ../tiered/<v>/stands.db. Case families (key files are written here first), all two cycles:
    q_*    IE, what DBSIN options 11/12 do with a command: %token% substitution (dbsprs.f: SAVESTR is CHARACTER*1000, so nothing past
           character 1000 is replaced and a command with a token is cut there), tokens FVS does not know (RCDSET 2, DBSIN left),
           queries without rows, text after ';'
    cn_*   every variant: a TreeSQL on %Stand_CN%, which is the STAND_CN the StandSQL row has just set (dbsstandin.f:486-492)
    nos_*  every variant: a TreeSQL and no stand row, so the stand runs on STDINFO's location, the row's plot DESIGN and GRINIT's slope, aspect, elevation
    neg_*  a negative STDINFO slope (trnslo.f:22)
Writes <case>.key and tables.sha256 (`case table hash`, encoded as in ../plotdata: SHA-256 over every column but CaseID in rowid
order; FVS_Cases only its Stand_CN; `case rc status`).
Values that these corrections change come from the repaired reference (test/harness/sweep/reference; pass a folder with its programs as FVS<v>_up):
dbsprs_long_commands."""
import hashlib, os, shutil, sqlite3, struct, subprocess, sys, tempfile
from concurrent.futures import ThreadPoolExecutor
ORA = sys.argv[1] if len(sys.argv) > 1 else '/workspace/.fvsup/oracles'
here = os.path.dirname(os.path.abspath(__file__))
STAND = {'ak': '10709344010497', 'bc': 'YSM029-246', 'bm': '41136808010497', 'ca': '23742358010900', 'ci': '3257268010690', 'cr': '31673493010690',
         'cs': '65514610010661', 'ec': '1287295274290487', 'em': '196378260020004', 'ie': '3285544010690', 'kt': '196396140020004',
         'ls': '1536031362290487', 'nc': '7690091010901', 'ne': '66746760010538', 'oc': '24061836010900', 'on': '21769405010661', 'op': '30194263010497',
         'pn': '504512112126144', 'sn': '157577477010854', 'so': '449489561489998', 'tt': '2780339010690', 'ut': '2402179010690', 'wc': '214084313020004',
         'ws': '23762384010900'}
def kw(n, *f): return (n.ljust(10) + ''.join(str(x).rjust(10) for x in f)).rstrip()
S, T = 'FVS_STANDINIT_COND', 'FVS_TREEINIT_COND'
def q(t, tok="%StandID%"): return f"SELECT * FROM {t} WHERE STAND_CN = '{tok}'"
def late(t): return f"SELECT * FROM {t} WHERE 1 = 1\n{PAD}\nAND STAND_CN = '%StandID%'"
PAD = '\n'.join(['AND 1 = 1 /* ' + 'x' * 50 + ' */'] * 16)      # over 1000 characters
def key(sid, ssql, tsql, pre=()):
    return '\n'.join(['STDIDENT', sid, *pre, 'DATABASE', 'DSNOUT', 'out.db', 'DSNIN', 'stands.db'] + (['STANDSQL', ssql, 'ENDSQL'] if ssql else []) +
                     ['TREESQL', tsql, 'ENDSQL', 'END', kw('NUMCYCLE', 2), 'DATABASE', 'SUMMARY', 'TREELIDB', 'END', kw('TREELIST', 0), 'ECHOSUM',
                      'PROCESS', 'STOP']) + '\n'
def cases():
    i = STAND['ie']; s, t = q(S), q(T)
    for n, a in {'plain': (s, t), 'treelate': (s, late(T)), 'standlate': (late(S), t), 'treecut': (s, t + '\n' + PAD), 'standcut': (s + '\n' + PAD, t),
                 'treetok': (s, q(T, '%StandCN%')), 'standtok': (q(S, '%Stand_ID%'), t), 'variant': (s, t + " AND '%Variant%' = 'IE'"),
                 'mgmt': (s, t + " AND '%MgmtID%' = 'NONE'"), 'semi': (s, t + '; junk %StandID%'), 'lower': (s, q(T, '%standid%')),
                 'treenone': (s, q(T, 'NOPE')), 'standnone': (q(S, 'NOPE'), t), 'like': (s, t + " AND SPECIES LIKE '2%'"),
                 'like2': (s, f"SELECT * FROM {T} WHERE SPECIES LIKE '%0%' AND STAND_CN = '%StandID%'"),
                 'cncard': (s, q(T, '%Stand_CN%'), ('STANDCN', i))}.items(): yield f'q_ie_{n}', 'ie', key(i, *a)
    for v, c in STAND.items():
        d = sqlite3.connect(f'file:{here}/../tiered/{v}/stands.db?mode=ro', uri=True); d.row_factory = sqlite3.Row
        r = {k.upper(): x for k, x in dict(d.execute(f'select * from {S} where STAND_CN = ?', (c,)).fetchone()).items()}; d.close()
        yield f'cn_{v}', v, key(c, q(S), q(T, '%Stand_CN%'))
        yield f'nos_{v}', v, key(c, '', q(T), (kw('INVYEAR', r['INV_YEAR']), kw('STDINFO', r['LOCATION'] or ''),
                                          kw('DESIGN', *('' if r.get(k) is None else r[k] for k in
                                                         ('BASAL_AREA_FACTOR', 'INV_PLOT_SIZE', 'BRK_DBH', 'NUM_PLOTS')))))
    yield 'neg_ie', 'ie', key(i, '', t, (kw('INVYEAR', 2007), kw('STDINFO', 118, 570, 60, 180, -20.0, 40)))

def field(x): return 'N' if x is None else struct.pack('>d', x).hex() if isinstance(x, float) else str(x)
def run(case):
    name, v, txt = case; out = []
    open(f'{here}/{name}.key', 'w').write(txt)
    with tempfile.TemporaryDirectory() as td:
        open(f'{td}/s.key', 'w').write(txt); shutil.copy(f'{here}/../tiered/{v}/stands.db', td)
        r = subprocess.run(['bash', '-c', f'ulimit -c 0; exec timeout 60 {ORA}/FVS{v}_up --keywordfile=s.key'], cwd=td, stdin=subprocess.DEVNULL,
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode
        if r not in (0, 10, 20): return f'{name}: oracle rc {r}'
        c = sqlite3.connect(f'{td}/out.db')
        for (t,) in sorted(c.execute("select name from sqlite_master where type='table' and name like 'FVS_%'")):
            cols = ['Stand_CN'] if t == 'FVS_Cases' else [x[1] for x in c.execute(f'pragma table_info({t})') if x[1] != 'CaseID']
            h = hashlib.sha256()
            for row in c.execute(f"select {','.join(cols)} from {t} order by rowid"): h.update(('|'.join(map(field, row)) + '\n').encode())
            out.append(f'{name} {t} {h.hexdigest()}')
        c.close()
    return out + [f'{name} rc {r}']

if __name__ == '__main__':
    with ThreadPoolExecutor(3) as ex: res = list(ex.map(run, cases()))
    for r in res:
        if isinstance(r, str): print(r)
    lines = [l for r in res if isinstance(r, list) for l in r]
    open(f'{here}/tables.sha256', 'w').write('\n'.join(lines) + '\n'); print(len(res), 'cases', len(lines), 'lines')
