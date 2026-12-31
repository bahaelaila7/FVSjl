#!/usr/bin/env python3
"""Goldens for the stands that still differed from live, or that live cannot finish, when every problem stand of the earlier
FIA sweeps was rerun (2026-12-25). Run from anywhere: python3 make_goldens.py [/path/to/oracles]
Stands: stands.db here (one row set per STAND_CN), or test/fixtures/tiered/<v>/stands.db. Oracles: strict FVS<v>_up; cases in
CRASH stop there with SIGFPE and use the same binary with its FP traps off (notrap.c, docs/FVS_SOURCE_BUGS.md "traps off").
Writes <case>.key.in, <case>.sum.save and tables.sha256 (every output table, rows in the order written; columns but CaseID)."""
import hashlib, os, shutil, sqlite3, struct, subprocess, sys, tempfile
ORA = sys.argv[1] if len(sys.argv) > 1 else '/workspace/.fvsup/oracles'
here = os.path.dirname(os.path.abspath(__file__)); TIER = os.path.join(here, '..', 'tiered')
kw = lambda n, *f: n.ljust(10) + ''.join(str(x).rjust(10) for x in f) + '\n'
FIRE = 'FMIN\n' + kw('SIMFIRE', '1.0', '10.00', 1, '50.0') + 'POTFIRE\nBURNREPT\nFUELOUT\nMORTREPT\nFUELREPT\nEND\n'
FDB = 'BURNREDB\nMORTREDB\nPOTFIRDB\nFUELSOUT\n'
DM = 'MISTOE\n' + kw('MISTPINF', 1, 0, 1.0, 3.0) + 'END\n'
T8 = kw('NUMCYCLE', 3) + kw('TIMEINT', 1, 8)
# case -> (variant, stand, extra DATABASE cards, cards)
C = {
    'bm_cvr10': ('bm', '15123184010497', FDB, FIRE),              # bm/fmcfmd.f WK6=CRWDTH: the stored width, not a new one
    'bm_cvr10b': ('bm', '24867868010900', FDB, FIRE),
    'so_wb_crown': ('so', '177486341020004', '', ''),             # so/htgf.f:309 crown class 2 takes the class-1 coefficients
    'so_wb_crown2': ('so', '504501722126144', '', ''),
    'ie_co_break': ('ie', '504531706126144', '', ''),             # ie/dgdriv.f:436-437 cutoff 1.0 in for species 19 and 22
    'sn_ptbaa': ('sn', '158217065010854', '', ''),                # ptbal.f sum in CRATET's IND order
    'sn_short_vol': ('sn', '216863908010854', FDB, FIRE),         # r9clark.f:227 cfVol*shrtHt/17.3 left to right
    'ak_estab_exp': ('ak', '767177691290487', '', kw('THINBBA', 2.0, 40.0)),
    'ls_balmod_exp': ('ls', '1695990359290487', '', kw('THINBBA', 2.0, 40.0)),
    'ne_varmrt_pow': ('ne', '1735150624290487', '', 'ESTAB\n' + kw('PLANT', 2033, 3, 400) + 'END\n'),
    'nc_morts_exp': ('nc', '25150242010900', '', ''),
    'pn_morts_ta0': ('pn', '177526611020004', FDB, FIRE),
    'pn_morts_ta0b': ('pn', '15465500010497', FDB, FIRE),
    'sn_no_redcedar': ('sn', '533872172126144', FDB, FIRE),
    # GROWTH measurement periods and cycle lengths other than the model's own; inventory-dead records at PROB x FINT/FINTM
    'bm_growth6': ('bm', '1127619588290487', 'MISRPTS\n', T8 + kw('GROWTH', '', 6) + DM),
    'ca_growth11': ('ca', '23742358010900', 'MISRPTS\n', T8 + kw('GROWTH', '', 11) + DM),
    'ci_growth7': ('ci', '3257268010690', 'MISRPTS\n', T8 + kw('GROWTH', '', 7) + DM),
    'em_growth13': ('em', '196378260020004', 'MISRPTS\n', T8 + kw('GROWTH', '', 13) + DM),
    'cs_growth11': ('cs', '1813567613290487', '', T8 + kw('GROWTH', '', 11)),
    'ne_growth6': ('ne', '17955726010661', '', T8 + kw('GROWTH', '', 6)),
    'sn_growth6': ('sn', '157577477010854', '', T8 + kw('GROWTH', '', 6)),
    'ls_time13': ('ls', '1536031362290487', '', kw('TIMEINT', 0, 13)),
    'nc_time3': ('nc', '44777283020004', '', kw('TIMEINT', 0, 3)),
    # THINCC reads CRWDTH as the last CWIDTH call left it: with FIXCW in force the thin sees the changed widths
    'bm_thincc_fixcw': ('bm', '1127619588290487', '', kw('FIXCW', 1, 0, 1.5) + kw('THINCC', 2, 25)),
    'sn_thincc_fixcw': ('sn', '157577477010854', '', kw('FIXCW', 1, 0, 1.5) + kw('THINCC', 2, 25)),
}
# With traps off alone, sn/fmcfmd.f:181 carries 0/0 on as a fuel-model weight (FVS_PotFire_East wrong). CS has the guard; SN gets it in this
# private build (docs/patches/livecrash_comb1225.patch).
PATCHED = {'sn_no_redcedar': '/workspace/.fvsup/tmp/comb1225/sn/FVSsn_g'}
CRASH = {'ak_estab_exp', 'ls_balmod_exp', 'ne_varmrt_pow', 'nc_morts_exp', 'pn_morts_ta0', 'pn_morts_ta0b', 'sn_no_redcedar'}

def key(cn, db, cards):
    q = "SELECT * FROM {} WHERE STAND_CN = '%StandID%'\nEndSQL\n"
    return (f'STDIDENT\n{cn}\nDATABASE\nDSNout\n@OUT@\nSUMMARY\nTREELIDB\n{db}DSNin\n@DB@\nStandSQL\n' + q.format('FVS_STANDINIT_COND') +
            'TreeSQL\n' + q.format('FVS_TREEINIT_COND') + 'END\n' + kw('TREELIST', 0) + ('' if 'NUMCYCLE' in cards else kw('NUMCYCLE', 5)) +
            cards + 'ECHOSUM\nPROCESS\nSTOP\n')
def field(v): return 'N' if v is None else struct.pack('>d', v).hex() if isinstance(v, float) else str(v)

with tempfile.TemporaryDirectory() as td:
    nt = os.path.join(td, 'notrap.so')
    subprocess.run(['gcc', '-shared', '-fPIC', '-o', nt, os.path.join(here, 'notrap.c')], check=True)
    out = []
    for case, (v, cn, db, cards) in sorted(C.items()):
        txt = key(cn, db, cards); open(os.path.join(here, case + '.key.in'), 'w').write(txt)
        own = os.path.join(here, 'stands.db'); w = os.path.join(td, case); os.mkdir(w)
        has = sqlite3.connect(own).execute('select 1 from FVS_STANDINIT_COND where STAND_CN=?', (cn,)).fetchone()
        shutil.copy(own if has else os.path.join(TIER, v, 'stands.db'), os.path.join(w, 'stands.db'))
        open(os.path.join(w, 'c.key'), 'w').write(txt.replace('@DB@', 'stands.db').replace('@OUT@', 'out.db'))
        run = lambda e, x=None: subprocess.run(f'ulimit -c 0; timeout 60 {x or f"{ORA}/FVS{v}_up"} --keywordfile=c.key', shell=True, cwd=w, env={**os.environ, **e},
                                       stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, text=True).stderr
        crashed = 'SIGFPE' in run({})
        assert case in CRASH if crashed else case not in CRASH or ORA != '/workspace/.fvsup/oracles', (case, crashed)     # the repaired reference does not stop
        if crashed:
            if os.path.exists(w + '/out.db'): os.remove(w + '/out.db')
            run({'LD_PRELOAD': nt}, PATCHED.get(case))
        shutil.copy(w + '/c.sum', os.path.join(here, case + '.sum.save'))
        c = sqlite3.connect(w + '/out.db')
        for (t,) in c.execute("select name from sqlite_master where type='table' and name not in ('FVS_Cases','FVS_Error') order by name").fetchall():
            cols = [r[1] for r in c.execute(f'pragma table_info({t})') if r[1] != 'CaseID']; h = hashlib.sha256(); n = 0
            for r in c.execute(f"select {','.join(cols)} from {t} order by rowid"): h.update(('|'.join(map(field, r)) + '\n').encode()); n += 1
            out.append(f'{case} {t} {n} {h.hexdigest()}')
open(os.path.join(here, 'tables.sha256'), 'w').write('\n'.join(out) + '\n'); print(len(C), 'cases', len(out), 'tables')
