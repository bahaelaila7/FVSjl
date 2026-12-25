#!/usr/bin/env python3
"""Exit-status (main.f90 STOP 10*ICCODE, RCDSET/ERRGRO) goldens from the strict FVS<v>_up, for warning paths that only raise
the exit code or that sit next to one:
  ie_fert_*     base/ffert.f:99-133 — ok (habitat 520, DF/GF stand, 10-yr effect), then each warning alone: habitat 510,
                5-yr cycles (IFLEN 5), a stand without DF/GF
  ie_estab_then ESTAB with a date inside THEN…ENDIF (esin.f:67-72, RCDSET 10)
  ie_estab_nest ESTAB inside an ESTAB block (esin.f option 28 → :1000/:1080): dated, and blank (keeps IDSDAT)
  *_plant100    100 PLANT requests in one cycle: >99 per plot are cancelled (strp/estab.f:427 BM; estb/estab.f:979 IE)
  ie_sql*/ie_tree*/ie_stand*  DBS SQL failures (RCDSET 2); ie_*label*  label-set warnings (RCDSET 1); ie_photo_bad  an
                unknown FIA PHOTO_CODE (RCDSET 2); ie_cover_badhab  COVER SHRUBS habitat 999 (RCDSET 10); ie_clim_*  CLIMDATA
                with no rows for the stand / a missing file (RCDSET 2)
Run from this directory:  python3 make_goldens.py [/path/to/oracle/dir]
Extracts the FIA stands READ-ONLY from /workspace/fia_restore/FIADB_FVS.db into stands.db, runs one stand per oracle run,
and writes <case>.key.in, <case>.sum.save, tables.sha256 (test_fiavbc.jl row-hash scheme) and rc.txt (oracle exit status)."""
import hashlib, os, re, sqlite3, struct, subprocess, sys, tempfile, shutil
ODIR = sys.argv[1] if len(sys.argv) > 1 else '/workspace/.fvsup/oracles'
FIA = '/workspace/fia_restore/FIADB_FVS.db'
here = os.path.dirname(os.path.abspath(__file__))

def kw(name, *f):
    return name.ljust(10) + ''.join(str(x).rjust(10) for x in f) + '\n'

HEAD = """STDIDENT
{sid}
DATABASE
DSNout
@OUT@
DSNin
stands.db
StandSQL
SELECT * FROM FVS_STANDINIT_COND WHERE STAND_CN = '%StandID%'
EndSQL
TreeSQL
SELECT * FROM FVS_TREEINIT_COND WHERE STAND_CN = '%StandID%'
EndSQL
END
"""
STAND_TAIL = """DATABASE
SUMMARY
TREELIDB
END
ECHOSUM
PROCESS
"""
DFGF, NODF, BM = '12278959010690', '11802509010690', '1127530848290487'   # IE 2007 (all DF/GF), IE 2006 (no DF/GF), BM 2021
# a CLIMDATA header + one row for stand JUNK (test/fixtures/climate/clim_iet.key:40-41)
_ck = open(os.path.join(here, '..', 'climate', 'clim_iet.key')).read().splitlines()
CLIMHDR, CLIMROW = _ck[39], _ck[40]
assert CLIMHDR.startswith('Stand_ID,') and CLIMROW.startswith('JUNK,')
PHOTO = 'PHOTOBAD1'   # a copy of DFGF with PHOTO_REF 1, PHOTO_CODE 'ZZZZ' (written below)
FRACWT = 'FRACWT1'    # a copy of DFGF with SAM_WT 6.0185 (FVS_Cases.SamplingWt goes through list-directed text, dbscase.f:268-275)
BIG = 'BIG3100'       # DFGF's 50 tree rows 62 times: INTREE stops at MAXTRE = 3000 with the fatal FVS13 (intree.f:136)
hab520 = kw('STDINFO', '', '520.0')
_THIN = 'THINBBA           0.0      10.0       1.0\n'
_if = lambda last: 'IF\n' + 'BBA GT 1.0'.ljust(225) + '&\n' + (' ' * 225 + '&\n') * 7 + last + '\nTHEN\n' + _THIN + 'ENDIF\n'
_parms = lambda n: 'THINBBA         2007PARMS(10.0 + &\n' + (' ' * 79 + '&\n') * n + '0, 1.0, 0., 999., 0., 999.)\n'
plant100 = lambda y, sp: kw('ESTAB', y) + kw('MINPLOTS', '1.0') + kw('PLANT', y, sp, '10.0', '90.0') * 100 + 'END\n'
CASES = {
    'ie_fert_ok':    (DFGF, 2, hab520 + kw('FERTILIZ', '2007.0')),
    'ie_fert_hab':   (DFGF, 2, kw('FERTILIZ', '2007.0')),
    'ie_fert_len':   (DFGF, 3, hab520 + kw('TIMEINT', '0.0', '5.0') + kw('FERTILIZ', '2007.0')),
    'ie_fert_sp':    (NODF, 2, hab520 + kw('FERTILIZ', '2006.0')),
    'ie_estab_then': (DFGF, 3, 'IF\nCYCLE EQ 1\nTHEN\n' + kw('ESTAB', '2010.0') + kw('PLANT', '2010.0', 'DF', '300.0', '90.0')
                      + 'END\nENDIF\n'),
    'ie_estab_nest': (DFGF, 4, kw('ESTAB', '2007.0') + kw('PLANT', '2007.0', 'DF', '300.0', '90.0') + kw('ESTAB', '2017.0')
                      + kw('PLANT', '2017.0', 'PP', '200.0', '90.0') + 'END\n'),
    'ie_estab_nestb': (DFGF, 4, kw('ESTAB', '2007.0') + kw('PLANT', '2007.0', 'DF', '300.0', '90.0') + kw('ESTAB')
                       + kw('PLANT', '2017.0', 'PP', '200.0', '90.0') + 'END\n'),
    'ie_plant100':   (DFGF, 2, plant100('2007.0', 'DF')),
    'bm_plant100':   (BM, 2, plant100('2021.0', 'PP')),
    # DBS: SQLIN that fails to prepare / SQLOUT with an unknown %token% (dbsexecsql.f:96-111); TreeSQL / StandSQL the
    # database rejects (dbsin.f:357-368, dbsstandin.f:199-206); STANDIN (its column list always ends in ';', so the prepare
    # fails); a command reaching 5000 characters (dbsin.f:936-941: the rest of the block is read as keywords)
    'ie_sqlin_bad':   (DFGF, 1, 'DATABASE\nSQLIN\nSELECT NoSuchCol FROM NoSuchTable\nEndSQL\nEND\n'),
    'ie_sqlout_parse': (DFGF, 1, 'DATABASE\nSQLOUT\nSELECT %NOSUCHTOK% AS X\nEndSQL\nEND\n'),
    'ie_treesql_bad': (DFGF, 1, 'DATABASE\nTreeSQL\nSELECT * FROM NoSuchTable WHERE STAND_CN = \'%StandID%\'\nEndSQL\nEND\n'),
    'ie_standsql_bad': (DFGF, 1, 'DATABASE\nStandSQL\nSELECT * FROM NoSuchTable WHERE STAND_CN = \'%StandID%\'\nEndSQL\nEND\n'),
    'ie_standin':     (DFGF, 1, 'DATABASE\nSTANDIN\nELEVFT ASPECT\nEndSQL\nEND\n'),
    'ie_sqllong':     (DFGF, 1, 'DATABASE\nSQLOUT\n' + ('SELECT 1 AS ' + 'A' * 70 + '\n') * 59 + 'B' * 120 + '\nEndSQL\nEND\n'),
    # label sets (lbsplr.f / lbaglr.f): a stand set over 250 characters is cut (RCDSET 1); AGPLABEL outside IF…ENDIF (RCDSET 1)
    'ie_splabel_long': (DFGF, 1, 'SPLABEL\n' + ', &\n'.join(', '.join(f'LABEL{i:03d}XX' for i in range(j, j + 10))
                                                           for j in (0, 10, 20)) + '\n'),
    'ie_agplabel_out': (DFGF, 1, 'AGPLABEL\nMYGROUP\n'),
    # FVS_StandInit PHOTO_REF 1 with a PHOTO_CODE reference 1 lacks: FMPHOTOCODE warning, RCDSET 2 (fmphotocode.f:647-651)
    'ie_photo_bad':   (PHOTO, 1, 'FMIN\nEND\n'),
    # Climate-FVS CLIMDATA (clin.f): rows only for another stand ⇒ "NO CLIMATE DATA FOR THIS STAND" (:190-203); a file that
    # does not open (:298-301); both RCDSET 2, climate stays off
    'ie_clim_nostand': (DFGF, 2, 'CLIMATE\nClimData\nCGCM3_A2\n*\n' + CLIMHDR + '\n' + CLIMROW + '\n-999\nEND\n'),
    'ie_clim_nofile': (DFGF, 2, 'CLIMATE\nClimData\nCGCM3_A2\nno_such_climate_file.csv\nEND\n'),
    # COVER SHRUBS on a habitat cvbrow.f's 34-code list lacks: shrubs off, RCDSET 10 (cvbrow.f:446-454)
    'ie_cover_badhab': (DFGF, 2, 'COVER\nSHRUBS           0.0     999.0\nEND\n'),
    # three stands from the FIA DB: the second has 3100 tree rows ⇒ FVS13 (fatal ERRGRO, exit 20): stand 1 complete, stand 2
    # only FVS_Cases + FVS_Error, stand 3 never runs (fia_database.jl INTREE return, run_keyfile break)
    'ie_fvs13db':    ((FRACWT, BIG, DFGF), 1, ''),
    # MXEXPR = 2000 (OPCOM.F77). IF (evcomp.f:41-66): each record is READ into RECORD*250 and copied to CEXPRS(I..MIN(I+249,
    # MXEXPR)), a trailing '&' at column J starting the next record at I = J+1 — eight 226-column records ending in '&' put
    # the ninth at I = 1801, so only its first 200 columns fit; non-blank text past them is dropped with "nn CHARS IGNORED" +
    # RCDSET 2 and the condition compiles without it (if_trunc thins: "AND BBA GT 9999" is cut). PARMS (opnewc.f:84-97):
    # continuation records (RECORD*80) past MXEXPR ⇒ ERRGRO(.TRUE.,4), no activity, the rest read as keywords (FVS01).
    'ie_if_trunc':   (DFGF, 2, _if(' ' * 178 + 'AND BBA GT 2  AND BBA GT 9999')),
    'ie_if_blank':   (DFGF, 2, _if(' ' * 178 + 'AND BBA GT 2' + ' ' * 40)),
    'ie_if_short':   (DFGF, 2, _if(' ' * 178 + 'AND BBA GT 2')),
    'ie_if_bad':     (DFGF, 2, _if(' ' * 178 + 'AND BBA GT    2.0')),
    'ie_parms_long': (DFGF, 2, _parms(30)),
    'ie_parms_ok':   (DFGF, 2, _parms(3)),
    # THEN's branch-weight multiplier (evtact.f:121-251, a PPE weight): its PARMS '&' continuation records are consumed
    # (then_cont thins), past MXEXPR ⇒ FVS04 and the rest read as keywords (FVS01); a THEN outside IF ⇒ FVS16
    'ie_then_cont':  (DFGF, 2, 'IF\nBBA GT 1.0\nTHEN      PARMS(BBA/ &\n100)\n' + _THIN + 'ENDIF\n'),
    'ie_then_long':  (DFGF, 2, 'IF\nBBA GT 1.0\nTHEN      PARMS(BBA/100 + &\n' + (' ' * 79 + '&\n') * 30 + '0)\n' + _THIN +
                      'ENDIF\n'),
    'ie_then_stray': (DFGF, 2, 'THEN\n' + _THIN),
    # OPEXPN (fvs.f:155, opexpn.f:50-100): a base activity dated 0 (a non-blank 0.0 date) is copied into EVERY cycle —
    # THINDBH, FERTILIZ, SIMFIRE, FMORTMLT, PLANT ("DONE IN" 2007, 2017, 2027); BAIMULT (MULTS) the control
    'ie_date0_thin':  (DFGF, 3, kw('THINDBH', '0.0', '0.0', '8.0', '1.0')),
    'ie_date0_fert':  (DFGF, 3, hab520 + kw('FERTILIZ', '0.0')),
    'ie_date0_fire':  (DFGF, 3, 'FMIN\n' + kw('SIMFIRE', '0.0', '10.0', '1', '70.0', '1', '50.0') + 'END\n'),
    'ie_date0_fmort': (DFGF, 3, 'FMIN\n' + kw('SIMFIRE', '2017.0', '10.0', '1', '70.0', '1', '50.0') +
                       kw('FMORTMLT', '0.0', '0.2', '0', '0.0', '999.0') + 'END\n'),
    'ie_date0_plant': (DFGF, 3, kw('ESTAB', '2007.0') + kw('PLANT', '0.0', 'PP', '300.0', '90.0') + 'END\n'),
    'ie_date0_bai':   (DFGF, 3, kw('BAIMULT', '0.0', '0', '1.5')),
    # OPSORT order of the every-cycle copies (ISEQ after the originals): a date-0 card BEFORE a dated one of the same kind
    # in the same cycle still runs LAST — FUELMODL (the last one sets the fuel model; each card reads a supplemental record,
    # fmin.f:1731) and FMORTMLT (the last multiplier)
    'ie_date0_ffeord': (DFGF, 3, 'FMIN\n' + kw('FUELMODL', '0.0', '4', '1.0') + '\n' + kw('FUELMODL', '2017.0', '8', '1.0') + '\n' +
                        kw('SIMFIRE', '2017.0', '10.0', '1', '70.0', '1', '50.0') + 'END\n'),
    'ie_date0_fmord': (DFGF, 3, 'FMIN\n' + kw('SIMFIRE', '2017.0', '10.0', '1', '70.0', '1', '50.0') +
                       kw('FMORTMLT', '0.0', '0.2', '0', '0.0', '999.0') + kw('FMORTMLT', '2017.0', '3.0', '0', '0.0', '999.0') +
                       'END\n'),
    # STOCKADJ dated 0 is copied into every cycle and sorted after that cycle's dated STOCKADJ, so 0.3 still wins in
    # 2017 and STOADJ (persistent) stays 0.3 (live 2037 TPA 295; jl kept the dated 0.9 ⇒ 328 before the fix)
    'ie_date0_stockadj': (DFGF, 3, 'ESTAB\n' + kw('STOCKADJ', '0.0', '0.3') + kw('STOCKADJ', '2017.0', '0.9') + 'END\n'),
    # TALLY with a disturbance (2000) before the inventory (2007): ESB1 = ESTOCK at TIME = IY(1)-IDSDAT = 7 (estab.f:512-521);
    # dated 2007, and dated 0 (a copy per cycle: 2007 done, 2017/2027 stale (> 20 yr) and deleted)
    'ie_tally_predist': (DFGF, 3, 'ESTAB\n' + kw('TALLY', '2007.0', '2000.0') + 'END\n' + kw('TREELIST', '0.0')),
    'ie_date0_tally':   (DFGF, 3, 'ESTAB\n' + kw('TALLY', '0.0', '2000.0') + 'END\n' + kw('TREELIST', '0.0')),
    # the opexpn_estab! codes (TALLY 427, TALLYONE 428, TALLYTWO 429, SPECMULT 95, HTADJ 442) where a later cycle's copy changes the
    # stand (an uncopied date-0 card would act in cycle 1 only): disturbance 2010 is within 20 years of the 2016 and 2026 tallies; the
    # 2017 copy of SPECMULT/HTADJ overrides the 2017 card before the 2017 TALLY. Two STOCKADJ dated <= 0: (date, input) order
    'ie_date0_tally2':  (DFGF, 3, 'ESTAB\n' + kw('TALLY', '-1.0', '2010.0') + 'END\n' + kw('TREELIST', '0.0')),
    'ie_date0_tallyone': (DFGF, 3, 'ESTAB\n' + kw('TALLYONE', '0.0', '2010.0') + 'END\n' + kw('TREELIST', '0.0')),
    'ie_date0_tallytwo': (DFGF, 3, 'ESTAB\n' + kw('TALLYTWO', '0.0', '2010.0') + 'END\n' + kw('TREELIST', '0.0')),
    'ie_date0_specmult': (DFGF, 3, 'ESTAB\n' + kw('SPECMULT', '0.0', 'DF', '0.1') + kw('SPECMULT', '2017.0', 'DF', '5.0') + kw('TALLY', '2017.0', '2010.0') + 'END\n' + kw('TREELIST', '0.0')),
    'ie_date0_htadj':    (DFGF, 3, 'ESTAB\n' + kw('HTADJ', '0.0', 'ALL', '2.0') + kw('HTADJ', '2017.0', 'ALL', '0.5') + kw('TALLY', '2017.0', '2010.0') + 'END\n' + kw('TREELIST', '0.0')),
    'ie_date0_stockneg': (DFGF, 3, 'ESTAB\n' + kw('STOCKADJ', '0.0', '0.3') + kw('STOCKADJ', '-1.0', '0.9') + 'END\n' + kw('TREELIST', '0.0')),
    # THEN's PARMS continuation reaching the end of the keyword file (evtact.f:160-205 read → FVS02, fatal); @EOF@ cuts the file
    'ie_then_eof':   (DFGF, 2, 'IF\nBBA GT 1.0\nTHEN      PARMS(BBA/ &\n@EOF@'),
}

def field(v):
    if v is None: return 'N'
    if isinstance(v, float): return struct.pack('>d', v).hex()
    return str(v)

def table_hash(c, table):
    cols = [r[1] for r in c.execute(f"pragma table_info({table})") if r[1] != 'CaseID']
    if not cols: return 'absent'
    h = hashlib.sha256()
    order = 'rowid' if table == 'FVS_Error' else ','.join(cols)
    for row in c.execute(f"select {','.join(cols)} from {table} order by {order}"):
        h.update(('|'.join(field(v) for v in row) + '\n').encode())
    return h.hexdigest()

# FVS_Cases without the build/run metadata (CaseID, Version, RV, RunDateTime), in rowid (stand) order
def cases_hash(c):
    cols = [r[1] for r in c.execute("pragma table_info(FVS_Cases)") if r[1] not in ('CaseID', 'Version', 'RV', 'RunDateTime')]
    h = hashlib.sha256()
    for row in c.execute(f"select {','.join(cols)} from FVS_Cases order by rowid"):
        h.update(('|'.join(field(v) for v in row) + '\n').encode())
    return h.hexdigest()

dst = os.path.join(here, 'stands.db')
os.path.exists(dst) and os.remove(dst)
out = sqlite3.connect(dst)
out.execute(f"ATTACH 'file:{FIA}?mode=ro' AS src")
for t in ('FVS_STANDINIT_COND', 'FVS_TREEINIT_COND'):
    ddl = out.execute("select sql from src.sqlite_master where type='table' and name=?", (t,)).fetchone()[0]
    out.execute(ddl.replace(f'CREATE TABLE {t}', f'CREATE TABLE main.{t}', 1).replace(f'CREATE TABLE "{t}"', f'CREATE TABLE main."{t}"', 1))
    for sid in sorted({x for c in CASES.values() for x in (c[0] if isinstance(c[0], tuple) else (c[0],))} - {PHOTO, FRACWT, BIG}):
        out.execute(f'INSERT INTO main.{t} SELECT * FROM src.{t} WHERE STAND_CN = ?', (sid,))
out.commit(); out.execute('DETACH src')
for t in ('FVS_STANDINIT_COND', 'FVS_TREEINIT_COND'):
    cols = [r[1] for r in out.execute(f'pragma table_info({t})')]
    sel = ','.join('?' if c == 'STAND_CN' else c for c in cols)
    out.execute(f'INSERT INTO {t} ({",".join(cols)}) SELECT {sel} FROM {t} WHERE STAND_CN = ?', (PHOTO, DFGF))
out.execute("UPDATE FVS_STANDINIT_COND SET PHOTO_REF = 1, PHOTO_CODE = 'ZZZZ' WHERE STAND_CN = ?", (PHOTO,))
for t in ('FVS_STANDINIT_COND', 'FVS_TREEINIT_COND'):
    cols = [r[1] for r in out.execute(f'pragma table_info({t})')]
    sel = ','.join('?' if c == 'STAND_CN' else c for c in cols)
    for sid, n in ((FRACWT, 1), (BIG, 62 if t == 'FVS_TREEINIT_COND' else 1)):
        for _ in range(n):
            out.execute(f'INSERT INTO {t} ({",".join(cols)}) SELECT {sel} FROM {t} WHERE STAND_CN = ?', (sid, DFGF))
out.execute("UPDATE FVS_STANDINIT_COND SET SAM_WT = 6.0185 WHERE STAND_CN = ?", (FRACWT,))
out.commit(); out.close()

lines, rcs = [], []
with tempfile.TemporaryDirectory() as td:
    shutil.copy(dst, td)
    for case, (sid, ncyc, act) in sorted(CASES.items()):
        v = case.split('_')[0]
        key = ''.join(HEAD.format(sid=x) + kw('NUMCYCLE', f'{ncyc}.0') + act + STAND_TAIL
                      for x in (sid if isinstance(sid, tuple) else (sid,))) + 'STOP\n'
        '@EOF@' in key and (key := key[:key.index('@EOF@')])
        open(os.path.join(here, f'{case}.key.in'), 'w').write(key)
        open(os.path.join(td, f'{case}.key'), 'w').write(key.replace('@OUT@', f'{case}.out.db'))
        r = subprocess.run(f'ulimit -c 0; timeout 600 {ODIR}/FVS{v}_up --keywordfile={case}.key', shell=True, cwd=td,
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        assert r.returncode in (0, 10, 20, 30), f'{case}: oracle rc {r.returncode}'
        rcs.append(f'{case} {r.returncode}')
        rows = lambda t: [l for l in t.splitlines() if re.match(r'^(19|20)\d\d ', l)]
        sp = os.path.join(td, f'{case}.sum')
        new = open(sp).read() if os.path.exists(sp) else ''   # a fatal keyword-read error (then_eof) writes no .sum
        sv = os.path.join(here, f'{case}.sum.save')
        if not (os.path.exists(sv) and rows(open(sv).read()) == rows(new)):
            open(sv, 'w').write(new)
        c = sqlite3.connect(os.path.join(td, f'{case}.out.db'))
        tabs = {r[0] for r in c.execute("select name from sqlite_master where type='table'")} - {'FVS_Cases'}
        for t in sorted(tabs | {'FVS_Error'}):
            lines.append(f'{case} {t} {table_hash(c, t)}')
        lines.append(f'{case} FVS_Cases {cases_hash(c)}')
        c.close()
        os.environ.get('EXIT_OUTDIR') and shutil.copy(os.path.join(td, f'{case}.out'), os.path.join(os.environ['EXIT_OUTDIR'], f'{case}.out'))
        print(case, r.returncode)
open(os.path.join(here, 'tables.sha256'), 'w').write('\n'.join(lines) + '\n')
open(os.path.join(here, 'rc.txt'), 'w').write('\n'.join(rcs) + '\n')
