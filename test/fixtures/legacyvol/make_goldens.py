#!/usr/bin/env python3
"""Regenerate the legacy volume-method goldens (VOLUME/BFVOLUME field 7 = METHC/METHB off NVEL) from the strict
FVS<v>_up oracles. Run from anywhere:
    python3 make_goldens.py [/path/to/oracles]          (ONLY=<pat>[,<pat>] = fnmatch patterns/prefixes: runs a subset and merges its
hashes into tables.sha256; KEEP=<dir> keeps the runs)
ie/vols.f:184-197 (organon/vols.f:322-332) sends METHC 6/10 (CS/LS/NE also 5) to NATCRS and every other value to CFVOL,
whose volumes VOLS never reads (TCF/MCF stay 0); ie/vols.f:371-390 sends METHB 6/9 (CS/LS/NE also 5) to NATCRS and the
rest to BFVOL (<v>/bfvol.f: METHB 5 = the <v>/logs.f log rule, else the CUBRDS regression with the Allen-Adams-Prausa
top). vbase/initre.f:1800-1809/1970-1980 remap 1,2,3,4,7,8 to 6 (FVS48/FVS47), so the RXDIBS/SCALEF log rules are not
reachable from a keyword. Each case = one tiered FIA stand (test/fixtures/tiered/<v>/stands.db, the stand the TREESZCP
goldens use) projected 3 cycles with one VOLUME/BFVOLUME card on all species (field 7 only):
    <v>_c0    VOLUME 0      legacy cubic, blank VEQNNC          <v>_c9    VOLUME 9   legacy cubic, VEQNNC kept
    <v>_b10   BFVOLUME 10   BFVOL regression                    <v>_b5    BFVOLUME 5 BFVOL LOGS (CS/LS/NE: NVEL DVEE)
    <v>_c0b10 both legacy
plus ie_c2/ie_c3/ie_b3/ie_b4 (the remapped Region-6 log rules: FVS48/FVS47, NVEL volumes) and ie_dfb10 (one species),
and the ECON cases (ECON dict below: <v>_e*, 10 cycles, FVS_EconSummary/FVS_EconHarvestValue hashed by rowid).
Writes <case>.key.in (@DB@/@OUT@ placeholders), <case>.sum.save, <case>.rc (the oracle's exit status) and tables.sha256
(SHA-256 per table, every column but CaseID; REAL big-endian IEEE-754 double hex, INTEGER decimal, TEXT verbatim, NULL
'N'; '|'-joined, '\\n'-ended): FVS_TreeList ordered by Year,TreeIndex and FVS_InvReference by rowid.
test/integration/test_legacyvol.jl hashes FVSjl alike."""
import fnmatch, hashlib, os, sqlite3, struct, subprocess, sys, tempfile, shutil
ORA = sys.argv[1] if len(sys.argv) > 1 else '/workspace/.fvsup/oracles'
here = os.path.dirname(os.path.abspath(__file__))

def kw(n, *f):
    return n.ljust(10) + ''.join(str(x).rjust(10) for x in f) + '\n'
STANDS = {
    'ak': '10709344010497', 'bm': '22960873010497', 'ca': '22960323010497', 'ci': '3257268010690',
    'cr': '46279527020004', 'cs': '1813567613290487', 'ec': '248652369489998', 'em': '196378260020004',
    'ie': '3356357010690', 'kt': '196396140020004', 'ls': '68756497010661', 'nc': '7690091010901',
    'ne': '66746760010538', 'oc': '645182389126144', 'op': '374608587489998', 'pn': '720634155290487',
    'sn': '200267456010854', 'so': '15364795010497', 'tt': '2750433010690', 'ut': '42642675010690',
    'wc': '214084313020004', 'ws': '7689398010901'}
VOL = lambda m, sp='ALL': kw('VOLUME', '', sp, '', '', '', '', m)
BFV = lambda m, sp='ALL': kw('BFVOLUME', '', sp, '', '', '', '', m)
CASES = {}
for v, st in STANDS.items():
    CASES[f'{v}_c0'] = (v, st, VOL('0.0'))
    CASES[f'{v}_c9'] = (v, st, VOL('9.0'))
    CASES[f'{v}_b10'] = (v, st, BFV('10.0'))
    CASES[f'{v}_b5'] = (v, st, BFV('5.0'))
    CASES[f'{v}_c0b10'] = (v, st, VOL('0.0') + BFV('10.0'))
# BFVOLUME 9: NVEL with BBFV = TVOL(10), International 1/4" board feet (vvolume/fvsvol.f:512-521), at the default standards
# (_b9) and at BFMIND 1" / BFTOPD 4" (_b9s: a separate BF call in every region, small logs, the R5HARV/R2OLDV/R10D2H tops).
for v, st in STANDS.items():
    CASES[f'{v}_b9'] = (v, st, BFV('9.0'))
    CASES[f'{v}_b9s'] = (v, st, kw('BFVOLUME', '', 'ALL', '1.0', '4.0', '', '', '9.0'))
ie = STANDS['ie']
CASES.update({'ie_c2': ('ie', ie, VOL('2.0')), 'ie_c3': ('ie', ie, VOL('3.0')),
              'ie_b3': ('ie', ie, BFV('3.0')), 'ie_b4': ('ie', ie, BFV('4.0')),
              'ie_dfb10': ('ie', ie, BFV('10.0', 'DF'))})
# small board standards (BFMIND 1", BFTOPD 4" — NC 6": nc/logs.f SF(IDU,N) leaves its array below a 5.5" small end) so
# trees just past the board gate reach the BFVOL floor forms: Allen IE, regression TT (floor always), CR/WC (floor
# unless 0), SN (ls/bfvol.f, all-zero CUBRDS ⇒ 0), and the LOGS rules at a small top
SBFV = lambda m, top='4.0': kw('BFVOLUME', '', 'ALL', '1.0', top, '', '', m)
CASES.update({f'{v}_b10s': (v, STANDS[v], SBFV('10.0')) for v in ('ie', 'tt', 'cr', 'wc', 'sn')})
CASES.update({'ie_b5s': ('ie', ie, SBFV('5.0')), 'nc_b5s': ('nc', STANDS['nc'], SBFV('5.0', '6.0'))})

# ECON per-log pricing (HRVRVN unit 4) under a legacy method, 10 cycles: the test/fixtures/econ_logs stands with the card
# inserted before ECON. A legacy board method fills no ECVOL logs (ie/vols.f:135-138, BFLDIA cleared, no NATCRS board call)
# and a legacy cubic method has MCFV 0 (no cubic ECVOL). (wc603ra needs the R10HTS-patched oracle, as in econ_logs.)
ECON = {'ie_eb10': ('ie', 'ie', BFV('10.0'), None), 'ie_ec0': ('ie', 'ie', VOL('0.0'), None),
        'bm_eb10': ('bm', 'bm', BFV('10.0'), None), 'nc_eb5': ('nc', 'nc', BFV('5.0'), None),
        'so_eb5': ('so', 'so', BFV('5.0'), None), 'ak_eb10': ('ak', 'ak713ra', BFV('10.0'), None),
        'wc_eb10': ('wc', 'wc603ra', BFV('10.0'), '/workspace/.fvsup/tmp/r10hts_uf/FVSwc_r10fix'),
        # a legacy cubic leaves VEQNNC blank ⇒ NATCRS's board section runs its own call (BFPFLG 0), whose logs ECVOL prices
        'sn_ec0': ('sn', 'sn', VOL('0.0'), None), 'ne_ec0': ('ne', 'ne', VOL('0.0'), None)}
# METHB 9: TVOL(10) board feet, but ECVOL still prices the Scribner LOGVOL(1,.) of the board call (fvsvol.f:499)
ECON.update({f'{v}_eb9': (v, v, BFV('9.0'), None) for v in ('ie', 'bm', 'nc', 'so', 'sn', 'ne')})
ECON['ak_eb9'] = ('ak', 'ak713ra', BFV('9.0'), None)
ECON_DIR = os.path.join(here, '..', 'econ_logs')

# FFE (fire/base/fmsvol.f:132-141): FMSVOL dispatches METHC itself and USES what CFVOL/OCFVOL return — the snag boles,
# down-wood falls and FVS_Carbon live/merch stems. <v>_f0 = VOLUME 0 (CFVOL: <v>/cubrds.f regression + Behre merch; ls/cfvol
# zero for CS/LS/NE/SN), cr_f5/nc_f5/ie_f5 = VOLUME 5 (OCFVOL: FVSHANNBARE / FVSSIERRALOG / CASE DEFAULT 0), 4 cycles,
# FMIN SNAGSUM/CARBREPT; FVS_Carbon/FVS_SnagSum/FVS_Hrv_Carbon hashed by rowid.
FFE = {f'{v}_f0': (v, st, VOL('0.0')) for v, st in STANDS.items()}
FFE.update({f'{v}_f5': (v, STANDS[v], VOL('5.0')) for v in ('cr', 'nc', 'ie')})
# CR Hann-Bare by forest (fvshannbare.f IEQMAP(IFOR-12,ISPC) for IFOR >= IGFOR 13): Lincoln 308 (IFOR 20) and
# Sitgreaves 311 (IFOR 28 — row 16 of the 11-row IEQMAP, i.e. the flat element IEQMAP(5,ISPC+1))
FFE.update({'cr_f5sw': ('cr', '471654338489998', VOL('5.0')), 'cr_f5fa': ('cr', '742164474290487', VOL('5.0'))})
# Those two stands carry only IEQMAP −1 species (one-seed juniper, other) — so cr_f5df re-species the Lincoln stand's
# trees to Douglas-fir / ponderosa pine (ISPC 3: IEQMAP(8,3)=6 vs (3,3)=7; ISPC 13), written to cr_f5df.db (a
# derived one-stand copy of the tiered CR stands.db: the test reads <case>.db when present).
FFE['cr_f5df'] = ('cr', '471654338489998', VOL('5.0'))
DERIVED_DB = {'cr_f5df': ("UPDATE FVS_TREEINIT_COND SET SPECIES = CASE WHEN TREE_ID % 2 = 0 THEN '202' ELSE '122' END",)}

def derived_db(case, v, stand):
    out = os.path.join(here, f'{case}.db')
    if os.path.exists(out): os.remove(out)
    c = sqlite3.connect(out)
    c.execute(f"ATTACH 'file:{os.path.join(here, '..', 'tiered', v, 'stands.db')}?mode=ro' AS src")
    for t in ('FVS_STANDINIT_COND', 'FVS_TREEINIT_COND'):
        sql = c.execute("SELECT sql FROM src.sqlite_master WHERE name = ?", (t,)).fetchone()[0]
        c.execute(sql.replace(t, f'main.{t}', 1))
        c.execute(f"INSERT INTO main.{t} SELECT * FROM src.{t} WHERE STAND_CN = ?", (stand,))
    for q in DERIVED_DB[case]:
        c.execute(q.replace('FVS_TREEINIT_COND', 'main.FVS_TREEINIT_COND'))
    c.commit(); c.execute('DETACH src'); c.execute('VACUUM'); c.close()
    return out
FFE_TABLES = ('FVS_Carbon', 'FVS_SnagSum', 'FVS_Hrv_Carbon')

def ffe_key_text(stand, cards):
    return (f'STDIDENT\n{stand}\nDATABASE\nDSNout\n@OUT@\nDSNin\n@DB@\nStandSQL\n'
            "SELECT * FROM FVS_STANDINIT_COND WHERE STAND_CN = '%StandID%'\nEndSQL\nTreeSQL\n"
            "SELECT * FROM FVS_TREEINIT_COND WHERE STAND_CN = '%StandID%'\nEndSQL\nEND\nNUMCYCLE         4.0\n" + cards +
            'FMIN\nSNAGSUM\nCARBREPT\nEND\nDATABASE\nSUMMARY\nSNAGSUDB\nCARBREDB\nEND\nECHOSUM\nPROCESS\nSTOP\n')

def econ_key(case, base, card):
    txt = open(os.path.join(ECON_DIR, f'{base}.key')).read()
    i = txt.lower().index('\necon')
    return (txt[:i + 1] + card + txt[i + 1:]).replace(f'{base}.db', f'{case}.db')

def key_text(stand, cards):
    return (f'STDIDENT\n{stand}\nDATABASE\nDSNout\n@OUT@\nDSNin\n@DB@\nStandSQL\n'
            "SELECT * FROM FVS_STANDINIT_COND WHERE STAND_CN = '%StandID%'\nEndSQL\nTreeSQL\n"
            "SELECT * FROM FVS_TREEINIT_COND WHERE STAND_CN = '%StandID%'\nEndSQL\nEND\nNUMCYCLE         3.0\n" + cards +
            'DATABASE\nSUMMARY\nTREELIDB\nEND\n' + kw('TREELIST', 0) + 'ECHOSUM\nPROCESS\nSTOP\n')

def field(x):
    if x is None: return 'N'
    if isinstance(x, float): return struct.pack('>d', x).hex()
    return str(x)

def table_hash(c, table, order):
    cols = [r[1] for r in c.execute(f"pragma table_info({table})") if r[1] != 'CaseID']
    if not cols: return 'absent'
    h = hashlib.sha256()
    for row in c.execute(f"select {','.join(cols)} from {table} order by {order}"):
        h.update(('|'.join(field(x) for x in row) + '\n').encode())
    return h.hexdigest()

if __name__ == '__main__':
    only = os.environ.get('ONLY')
    skip = lambda case: only and not any(fnmatch.fnmatch(case, p + '*') for p in only.split(','))
    lines = []
    runs = [(c, v, st, key_text(st, cards), (('FVS_TreeList', 'Year,TreeIndex'), ('FVS_InvReference', 'rowid')))
            for c, (v, st, cards) in CASES.items()]
    runs += [(c, v, st, ffe_key_text(st, cards), tuple((t, 'rowid') for t in FFE_TABLES)) for c, (v, st, cards) in FFE.items()]
    for case, v, st, txt, tables in sorted(runs):
        if skip(case): continue
        open(os.path.join(here, f'{case}.key.in'), 'w').write(txt)
        with tempfile.TemporaryDirectory() as td:
            src = derived_db(case, v, st) if case in DERIVED_DB else os.path.join(here, '..', 'tiered', v, 'stands.db')
            shutil.copy(src, os.path.join(td, 'stands.db'))
            open(os.path.join(td, f'{case}.key'), 'w').write(txt.replace('@DB@', 'stands.db').replace('@OUT@', f'{case}.out.db'))
            r = subprocess.run(f'ulimit -c 0; timeout 600 {os.path.join(ORA, f"FVS{v}_up")} --keywordfile={case}.key',
                               shell=True, cwd=td, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            open(os.path.join(here, f'{case}.rc'), 'w').write(f'{r.returncode}\n')
            shutil.copy(os.path.join(td, f'{case}.sum'), os.path.join(here, f'{case}.sum.save'))
            if os.environ.get('KEEP'): shutil.copytree(td, os.path.join(os.environ['KEEP'], case), dirs_exist_ok=True)
            c = sqlite3.connect(os.path.join(td, f'{case}.out.db'))
            for tab, order in tables:
                lines.append(f'{case} {tab} {table_hash(c, tab, order)}')
    for case, (v, base, card, ora) in sorted(ECON.items()):
        if skip(case): continue
        txt = econ_key(case, base, card)
        open(os.path.join(here, f'{case}.key'), 'w').write(txt)
        with tempfile.TemporaryDirectory() as td:
            open(os.path.join(td, f'{case}.key'), 'w').write(txt)
            shutil.copy(os.path.join(ECON_DIR, f'{base}.tre'), os.path.join(td, f'{case}.tre'))
            exe = ora or os.path.join(ORA, f'FVS{v}_up')
            r = subprocess.run(f'ulimit -c 0; timeout 600 {exe} --keywordfile={case}.key', shell=True, cwd=td,
                               stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            open(os.path.join(here, f'{case}.rc'), 'w').write(f'{r.returncode}\n')
            shutil.copy(os.path.join(td, f'{case}.sum'), os.path.join(here, f'{case}.sum.save'))
            db = os.path.join(td, f'{case}.db')
            c = sqlite3.connect(db if os.path.exists(db) else os.path.join(td, 'FVSOut.db'))
            for tab in ('FVS_EconSummary', 'FVS_EconHarvestValue'):
                lines.append(f'{case} {tab} {table_hash(c, tab, "rowid")}')
    tabf = os.path.join(here, 'tables.sha256')
    if only:                                    # merge: this run's (case, table) rows replace/extend the committed ones
        old = dict((tuple(l.split()[:2]), l.strip()) for l in open(tabf) if l.strip())
        new = dict((tuple(l.split()[:2]), l) for l in lines)
        for k in sorted(set(old) & set(new)):
            if old[k] != new[k]: print('CHANGED', *k)
        ks = list(old) + sorted(k for k in new if k not in old)
        open(tabf, 'w').write('\n'.join(new.get(k, old.get(k)) for k in ks) + '\n')
    else:
        open(tabf, 'w').write('\n'.join(lines) + '\n')
    if not only:
        open(os.path.join(here, 'econ_cases.txt'), 'w').write(
            ''.join(f'{case} {v} {base}\n' for case, (v, base, _, _) in sorted(ECON.items())))
    print('\n'.join(lines))
