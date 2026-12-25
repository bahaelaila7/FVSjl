#!/usr/bin/env python3
"""Regenerate the regeneration-report / Summary2 DBS goldens from the strict FVS<v>_up oracles. Run from anywhere:
    python3 make_goldens.py [/path/to/oracles]
Tables (DATABASE REGREPTS ⇒ IREG1..IREG4, SUMMARY 2 ⇒ ISUMARY=2):
  FVS_Regen_SitePrep            DBSSITEPREP  estb/estab.f:1541, ak/estab.f:2370, metric/strp/estab.f (NTALLY 1 only)
  FVS_Regen_HabType             DBSPLOTHAB   estb/estab.f:1561, ak/estab.f:2390 (NTALLY 1 only)
  FVS_Regen_Tally[_Metric]      DBSTALLY     strp/estab.f:760-790, estb/estab.f:1575-1600, ls/estab.f, ak/estab.f:2400-2428,
                                             metric/strp/estab.f:780-815 (one row per species with TOTTPA|BESTPA|PASTPA > 0,
                                             then ALL)
  FVS_Regen_Sprouts[_Metric]    DBSSPRT      strp|estb|metric/strp esuckr.f:350-379 (ESNUTR, LSPRUT)
  FVS_Summary2[_Metric|_East_Metric]  DBSSUMRY2  disply.f:427 (cycle rows + RmvCode 1/2 rows of a cut cycle + final row)
Each case = a tiered FIA stand (test/fixtures/tiered/<v>/stands.db) with the cards below (ONLY=<case,...> regenerates
just those keyfiles and prints their hashes without rewriting tables.sha256). Writes <case>.key.in
(@DB@/@OUT@ placeholders) and tables.sha256: per case, one line per FVS_Regen_* / FVS_Summary2* table the oracle wrote
(`<case> <table> <sha256>`; SHA-256 over the rows in insertion (rowid) order, every column but CaseID; REAL big-endian
IEEE-754 double hex, INTEGER decimal, TEXT verbatim, NULL 'N'; '|'-joined, '\\n'-ended), or `<case> - none` when it wrote
none. test/integration/test_regdb.jl hashes FVSjl's output alike and requires the same table set."""
import hashlib, os, sqlite3, struct, subprocess, sys, tempfile, shutil
ORA = sys.argv[1] if len(sys.argv) > 1 else '/workspace/.fvsup/oracles'
here = os.path.dirname(os.path.abspath(__file__))

def kw(n, *f):
    return n.ljust(10) + ''.join(str(x).rjust(10) for x in f) + '\n'

# case: (variant, stand, pre-ESTAB cards, ESTAB block cards or None (no ESTAB block), DATABASE cards)
S2 = kw('SUMMARY', 2) + 'REGREPTS\n'
CASES = {
    # --- estb (IE/EM/KT/CI): AUTOES + dated tallies, SUMPRB/SUMPRE/IHABT, excess chunks + naturals + plants
    'ie_tally':   ('ie', '11855985010690', kw('THINBTA', 2016, 5.0),
                   kw('TALLYONE', 2016, 2016) + kw('MECHPREP', 2016, 40.0) + kw('BURNPREP', 2016, 30.0) +
                   kw('PLANT', 2016, 'DF', 300), S2),
    'ie_auto':    ('ie', '11855985010690', kw('THINBTA', 2016, 5.0), '', S2),
    # STOCKADJ 0: no stocking model (estab.f STOADJ<0.0001 branch: plots counted, ProbStock 0)
    'ie_nostock': ('ie', '11855985010690', kw('THINBTA', 2016, 30.0),
                   kw('TALLYONE', 2016, 2016) + kw('STOCKADJ', 2016, 0.0) + kw('MECHPREP', 2016, 40.0) +
                   kw('PLANT', 2016, 'LP', 200) + kw('NATURAL', 2016, 'DF', 150), S2),
    # ESTAB OUTPUT 0 (esin.f option 6, IPRINT=0): estab.f:1509 / esuckr.f:350 skip the reports
    'ie_noout':   ('ie', '11855985010690', kw('THINBTA', 2016, 5.0),
                   kw('OUTPUT', 0) + kw('TALLYONE', 2016, 2016) + kw('PLANT', 2016, 'DF', 300), S2),
    'em_tally2':  ('em', '196378260020004', kw('THINBTA', 2, 20.0),
                   kw('TALLYONE', 2, 2) + kw('MECHPREP', 2, 50.0) + kw('PLANT', 2, 'DF', 200) + kw('TALLYTWO', 3, 2), S2),
    'kt_tally':   ('kt', '196396140020004', kw('THINBTA', 2, 15.0),
                   kw('TALLYONE', 2, 2) + kw('BURNPREP', 2, 40.0) + kw('PLANT', 2, 'WP', 150) + kw('NATURAL', 2, 'WL', 100), S2),
    'ci_tally':   ('ci', '3257268010690', kw('THINBTA', 2, 20.0),
                   kw('TALLYONE', 2, 2) + kw('STOCKADJ', 2, 0.7) + kw('PLANT', 2, 'PP', 250), S2),
    # --- AK (ak/estab.f): IHAB 16, its own accumulators
    'ak_tally':   ('ak', '10709344010497', kw('THINBTA', 2, 20.0),
                   kw('TALLYONE', 2, 2) + kw('PLANT', 2, 'WS', 200) + kw('MECHPREP', 2, 30.0), S2),
    'ak_plant':   ('ak', '10706662010497', kw('THINBTA', 2, 10.0), kw('PLANT', 2, 'WS', 300) + kw('NATURAL', 2, 'WH', 100), S2),
    # --- strp (no SitePrep/HabType; ProbStock passed 1.1 ⇒ no column)
    'tt_tally':   ('tt', '2750433010690', '',
                   kw('PLANT', 2, 'DF', 300) + kw('PLANT', 2, 'PP', 200, 95, '', '', 0) + kw('NATURAL', 2, 'AF', 150) +
                   kw('PLANT', 4, 'DF', 250), S2),
    'ut_tally':   ('ut', '2390216010690', kw('THINBTA', 2, 20.0),
                   kw('PLANT', 2, 'DF', 300) + kw('NATURAL', 2, 'AF', 200) + kw('MECHPREP', 2, 40.0), S2),
    'sn_tally':   ('sn', '156207237010854', kw('THINBBA', 2, 50.0),
                   kw('PLANT', 2, 'LP', 400) + kw('NATURAL', 2, 'SU', 150) + kw('BURNPREP', 2, 30.0), S2),
    # --- ls family (LS/NE/CS)
    'ls_tally':   ('ls', '103337570010661', '', kw('PLANT', 2, 'JP', 300) + kw('NATURAL', 2, 'RM', 200), S2),
    'ne_tally':   ('ne', '259381087489998', kw('THINBTA', 2, 30.0), kw('PLANT', 2, 'RM', 250) + kw('NATURAL', 2, 'WP', 150), S2),
    'cs_tally':   ('cs', '1229648290290487', '', kw('PLANT', 2, 'WO', 300) + kw('NATURAL', 3, 'RM', 200), S2),
    # --- metric/strp (BC/ON): FVS_Regen_SitePrep + _Metric tally (TPH, metres), no HabType
    'bc_tally':   ('bc', 'SkyRanch-Control', '', kw('PLANT', 2, 'FD', 300) + kw('MECHPREP', 2, 40.0), S2),
    'on_tally':   ('on', '21047926010661', kw('THINBTA', 2, 40.0),
                   kw('PLANT', 2, 'SW', 600) + kw('NATURAL', 2, 'BF', 300) + kw('BURNPREP', 2, 30.0), S2),
    # --- stump/root sprouts (ESUCKR) after a thin
    'tt_sprout':  ('tt', '2750433010690', kw('THINBTA', 2, 10.0), '', S2),
    'sn_sprout':  ('sn', '238813815010854', kw('THINBTA', 2, 10.0), '', S2),
    'em_sprout':  ('em', '2999215010690', kw('THINBTA', 2, 10.0), '', S2),
    'on_sprout':  ('on', '92320368010661', kw('THINBTA', 2, 10.0), '', S2),
    'ak_sprout':  ('ak', '10709344010497', kw('THINBTA', 2, 20.0), kw('TALLYONE', 2, 2) + kw('PLANT', 2, 'WS', 200), S2),
    # --- FVS_Summary2 alone, plain and thinned (imperial, BC metric, ON east metric)
    's2_ie_thin': ('ie', '11855985010690', kw('THINBTA', 2016, 60.0), None, kw('SUMMARY', 2)),
    's2_tt':      ('tt', '2750433010690', '', None, kw('SUMMARY', 2)),
    's2_sn_thin': ('sn', '156207237010854', kw('THINBBA', 2, 50.0), None, kw('SUMMARY', 2)),
    's2_bc_thin': ('bc', 'SkyRanch-Control', kw('THINBTA', 2, 30.0), None, kw('SUMMARY', 2)),
    's2_bc':      ('bc', 'SkyRanch-Control', '', None, kw('SUMMARY', 2)),
    's2_on_thin': ('on', '21047926010661', kw('THINBTA', 2, 40.0), None, kw('SUMMARY', 2)),
    's2_ls':      ('ls', '103337570010661', '', None, kw('SUMMARY', 2)),
}

# Plot-data site preps (esplt1.f:73 IPPREP=IPVARS(5), the tree rows' SITEPREP; esplt2.f:229 outside 1..4 ⇒ 1; esplt2.f:274
# LOAD=1): with no MECHPREP/BURNPREP the NTALLY=1 tally takes each point's code, replicated IDUP times (estab.f:338-352,
# strp :207-221, ak) — SUMPRE(2)+SUMPRE(4) is the report's PcntMech, IPREP drives ESTOCK/ESSUBH. FIA SITEPREP is NULL, so
# the TreeSQL substitutes a code per PLOT_ID (every other column as stored).
PREP = "CASE PLOT_ID WHEN 1 THEN 4 WHEN 2 THEN 2 WHEN 3 THEN 3 ELSE 9 END"
SITEPREP_CASES = {
    # NOINGROW: an AUTOES ingrowth call clears LOAD for good (estb/estab.f:246), so without it the plot preps never reach
    # the dated tally
    'ie_siteprep': ('ie', '11855985010690', kw('THINBTA', 2016, 5.0), kw('NOINGROW') +
                    kw('TALLYONE', 2016, 2016) + kw('PLANT', 2016, 'DF', 300) + kw('TALLYTWO', 2026, 2016), S2, PREP),
    'em_siteprep': ('em', '196378260020004', kw('THINBTA', 2, 20.0),
                    kw('NOINGROW') + kw('TALLYONE', 2, 2) + kw('PLANT', 2, 'DF', 200), S2, PREP),
    'tt_siteprep': ('tt', '2750433010690', '', kw('PLANT', 2, 'PP', 300) + kw('PLANT', 2, 'DF', 100), S2, PREP),
    'ak_siteprep': ('ak', '10709344010497', kw('THINBTA', 2, 20.0), kw('TALLYONE', 2, 2) + kw('PLANT', 2, 'WS', 200), S2, '3'),
    'on_siteprep': ('on', '21047926010661', kw('THINBTA', 2, 40.0), kw('PLANT', 2, 'SW', 600), S2, '4'),
}

def tree_sql(v, prep):
    if prep is None:
        return "SELECT * FROM FVS_TREEINIT_COND WHERE STAND_CN = '%StandID%'\n"
    c = sqlite3.connect(f"file:{os.path.join(here, '..', 'tiered', v, 'stands.db')}?mode=ro", uri=True)
    cols = [r[1] for r in c.execute('pragma table_info(FVS_TREEINIT_COND)') if r[1] != 'SITEPREP']
    c.close()
    lines, cur = [], 'SELECT'
    for col in cols:                                    # FVS keeps each SQL line; keep them short
        if len(cur) + len(col) > 70: lines.append(cur); cur = ''
        cur += ' ' + col + ','
    lines += [cur, f' {prep}', ' AS SITEPREP']               # FVS reads keyword-file records to column 80
    return '\n'.join(lines) + "\nFROM FVS_TREEINIT_COND WHERE STAND_CN = '%StandID%'\n"

def key_text(stand, pre, estab, dbx, v=None, prep=None):
    return (f'STDIDENT\n{stand}\nDATABASE\nDSNout\n@OUT@\nDSNin\n@DB@\nStandSQL\n'
            "SELECT * FROM FVS_STANDINIT_COND WHERE STAND_CN = '%StandID%'\nEndSQL\nTreeSQL\n" +
            tree_sql(v, prep) + "EndSQL\nEND\n" + pre + kw('NUMCYCLE', 5.0) +
            ('ESTAB\n' + estab + 'END\n' if estab is not None else '') + 'DATABASE\n' + dbx + 'END\nPROCESS\nSTOP\n')

def field(x):
    if x is None: return 'N'
    if isinstance(x, float): return struct.pack('>d', x).hex()
    return str(x)

def tables(c):
    return sorted(n for (n,) in c.execute("select name from sqlite_master where type='table'")
                  if n.startswith('FVS_Regen_') or n.startswith('FVS_Summary2'))

def table_hash(c, table):
    cols = [r[1] for r in c.execute(f"pragma table_info({table})") if r[1] != 'CaseID']
    h = hashlib.sha256()
    for row in c.execute(f"select {','.join(cols)} from {table} order by rowid"):
        h.update(('|'.join(field(x) for x in row) + '\n').encode())
    return h.hexdigest()

if __name__ == '__main__':
    lines = []
    ALL = {c: spec + (None,) for c, spec in CASES.items()}
    ALL.update(SITEPREP_CASES)
    only = os.environ.get('ONLY')
    for case, (v, stand, pre, estab, dbx, prep) in sorted(ALL.items()):
        if only and case not in only.split(','): continue
        txt = key_text(stand, pre, estab, dbx, v, prep)
        open(os.path.join(here, f'{case}.key.in'), 'w').write(txt)
        with tempfile.TemporaryDirectory(dir=os.environ.get('REGDB_TMP')) as td:
            shutil.copy(os.path.join(here, '..', 'tiered', v, 'stands.db'), os.path.join(td, 'stands.db'))
            open(os.path.join(td, f'{case}.key'), 'w').write(txt.replace('@DB@', 'stands.db').replace('@OUT@', 'out.db'))
            subprocess.run(f'ulimit -c 0; timeout 600 {os.path.join(ORA, f"FVS{v}_up")} --keywordfile={case}.key', shell=True,
                           cwd=td, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            c = sqlite3.connect(os.path.join(td, 'out.db'))
            ts = tables(c)
            lines += [f'{case} {t} {table_hash(c, t)}' for t in ts] or [f'{case} - none']
            c.close()
    if not only: open(os.path.join(here, 'tables.sha256'), 'w').write('\n'.join(lines) + '\n')
    print('\n'.join(lines))
