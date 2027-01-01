#!/usr/bin/env python3
"""Regenerate the R9 DVEE (Gevorkiantz '90xDVEE', NVEL r9vol.f R9VOL) volume goldens from the strict FVS<v>_up oracles.
    python3 make_goldens.py [/path/to/oracles]
Each case = an FIA stand (test/fixtures/tiered/<v>/stands.db, or the per-case DB listed in dbsrc.txt) + VOLUME/BFVOLUME field-7 METHC/METHB cards (5 = DVEE,
9 = Int'l ¼" board) and optional STDINFO forest override (reaching every board table A-F / VOLEQ 900-906). Writes
<case>.key.in (@DB@/@OUT@ placeholders), <case>.sum.save and tables.sha256 (SHA-256 over FVS_TreeList and FVS_InvReference
rows, every column but CaseID — plus every other output table for the deprecated-method and FFE (OCFVOL/TWIGCF) cases; REAL big-endian IEEE-754 double hex, INTEGER decimal, TEXT verbatim, NULL 'N'; '|'-joined,
'\\n'-ended). test/integration/test_dvee.jl hashes FVSjl alike.
Values of runs with a fire or snags come from the repaired reference (test/harness/sweep/reference; pass a folder with its programs as FVS<v>_up): fmsadd_broken_top_mean_height.
"""
import hashlib, os, sqlite3, struct, subprocess, sys, tempfile, shutil
ORA = sys.argv[1] if len(sys.argv) > 1 else '/workspace/.fvsup/oracles'
here = os.path.dirname(os.path.abspath(__file__))

def kw(n, *f):
    return n.ljust(10) + ''.join(str(x).rjust(10) for x in f) + '\n'
V5 = kw('VOLUME', 0, 'ALL', '', '', '', '', 5)            # METHC 5: cubic VEQNNC '900DVEE'
B5 = kw('BFVOLUME', 0, 'ALL', '', '', '', '', 5)          # METHB 5: board VEQNNB '90tDVEE'
B9 = kw('BFVOLUME', 0, 'ALL', '', '', '', '', 9)          # METHB 9: Clark board, BBFV=TVOL(10)
M8 = kw('VOLUME', 0, 'ALL', '', '', '', '', 8)            # deprecated ⇒ FVS48, METHC 6
B8 = kw('BFVOLUME', 0, 'ALL', '', '', '', '', 8)          # deprecated ⇒ FVS47, METHB 6
FFE = ('FMIn\n' + kw('SIMFIRE', 2.0, 10.00, 1, 50.0) + 'BURNREPT\nMORTREPT\nCARBREPT\nPOTFIRE\nFUELOUT\nSNAGSUM\nDWDVLOUT\n'
       'End\nDATABASE\nBURNREDB\nMORTREDB\nCARBREDB\nPOTFIRDB\nFUELSOUT\nSNAGSUDB\nDWDVLDB\nEND\n')
def si(f): return kw('STDINFO', f)
CS1, CS2, CS3, CS912 = '66519757010661', '1813567613290487', '65514610010661', '231708010020004'
LS9, LS2 = '68756497010661', '64155949010661'
NE22, NE30, NE21 = '17955726010661', '9740818010661', '66746760010538'
CASES = {
    # CS (both equations '900DVEE' ⇒ BFPFLG=1 board from the cubic call, TABLE B on forest 905/912)
    'cs_m5':     ('cs', CS1, V5),                          # DVEE cubic + Clark board (separate BF call, BFPFLG=0)
    'cs_b5':     ('cs', CS1, V5 + B5),
    'cs_bo5':    ('cs', CS1, B5),                          # Clark cubic + DVEE board call
    'cs_top_b5': ('cs', CS2, V5 + B5),                     # 11 top-killed records (CFTOPK/BFTOPK on the DVEE volumes)
    'cs_sepbf':  ('cs', CS2, V5 + kw('BFVOLUME', 0, 'ALL', 9.0, 8.0, 1.0, '', 5)),   # BFTOPD≠SCFTOPD ⇒ separate DVEE BF call
    'cs_mtop0':  ('cs', CS2, kw('VOLUME', 0, 'ALL', '', '', '', '', 5, 9.0, 0.0) + B5),  # SCFTOPD 0 ⇒ R9_MHTS MTOPP<0.1 default
    'cs_m5b9':   ('cs', CS2, V5 + B9),
    'cs_b9':     ('cs', CS2, B9),
    'cs_defect': ('cs', CS2, V5 + B5 + kw('MCDEFECT', 0, 'ALL', 5, 10, 15, 20, 25) + kw('BFDEFECT', 0, 'ALL', 10, 15, 20, 25, 30)),
    'cs_thin':   ('cs', CS3, V5 + B5 + kw('THINBTA', 2012, 60.0)),
    'cs_912':    ('cs', CS912, V5 + B5),
    # LS (VEQNNB '901DVEE' / '902DVEE' on KFORST 4|24 ≠ VEQNNC ⇒ always the separate BF call)
    'ls_9_b5':   ('ls', LS9, V5 + B5),                     # TABLE A
    'ls_9_bo5':  ('ls', LS9, B5),
    'ls_9_b9':   ('ls', LS9, B9),
    'ls_2_b5':   ('ls', LS2, V5 + B5),
    'ls_24_b5':  ('ls', LS9, si(924) + V5 + B5),           # '902' ⇒ TABLE B
    # NE (board 902 on 911/914, 903 on 919, 904 on 920/922/930, 906|905 on 921 by ISPC)
    'ne_22_b5':  ('ne', NE22, V5 + B5),
    'ne_30_bo5': ('ne', NE30, B5),
    'ne_19_b5':  ('ne', NE22, si(919) + V5 + B5),          # TABLE C
    'ne_14_b5':  ('ne', NE22, si(914) + V5 + B5),          # TABLE B
    'ne_21_b5':  ('ne', NE21, V5 + B5),                    # TABLES F (ISPC≤25 softwood) / E
    'ne_8218_b5': ('ne', NE22, si(8218) + V5 + B5),       # STDINFO reservation code ⇒ forkod CASE IFOR 7 ⇒ 4 (920, TABLE D)
    # Deprecated methods (vbase/initre.f:1800-1809 FVS48 / :1970-1980 FVS47): 8 ⇒ 6, OCFVOL/OBFVOL never reached
    'cs_c8':     ('cs', CS2, M8),
    'ls_b8':     ('ls', '1536031362290487', B8),
    'ne_c8b8':   ('ne', '259381087489998', M8 + B8),
    'ne_c8b5':   ('ne', '259381087489998', M8 + B5),
    # FFE under METHC 5: fmsvol.f:137 OCFVOL → TWIGCF with IT=0, IMC(0) = IDTREE(MAXTRE) = first-read dead record's id
    'ff_cs_imc0':  ('cs', CS912, V5 + FFE),                                    # no dead records ⇒ IMC(0)=0
    'ff_cs_imc1':  ('cs', '152156768010661', V5 + FFE, 'east_sweep/cs_152156768010661@plant.db'),   # CSA coefs + VM
    'ff_cs_imc2':  ('cs', '146320246010661', V5 + FFE, 'east_sweep/cs_146320246010661.db'),   # CSC coefs, VM=0
    'ff_cs_imc6':  ('cs', CS3, V5 + FFE),                                      # IMC(0)≥3 ⇒ VN=VM=0
    'ff_ls_imc0':  ('ls', '1536031362290487', V5 + FFE),
    'ff_ls_imc1':  ('ls', '224810617010661', V5 + FFE, 'east_sweep/ls_224810617010661.db'),
    # a record with PROB ≥ 9999.9995 hits vbase/prtrls.f FORMAT 20 (TREELIST text) ⇒ stock runtime error; golden from the
    # private /workspace/.fvsup/tmp/prtrls20 oracle (docs/patches/livecrash_prtrls_format20.patch: .trl text only)
    'ff_ls_trl20': ('ls', '176140322010661', V5 + FFE, 'east_sweep/ls_176140322010661.db',
                    '/workspace/.fvsup/tmp/prtrls20/FVSls_prtrls20'),
    'ff_ls_imc2':  ('ls', '100191223010661', V5 + FFE, 'east_sweep/ls_100191223010661.db'),   # LSC1·VN
    'ff_ls_imc10': ('ls', LS9, V5 + FFE),
    'ff_ne_imc0':  ('ne', '68474457010538', V5 + FFE),
    'ff_ne_imc1':  ('ne', '259381087489998', V5 + FFE, 'dvee/ne_imc1.db'),     # constructed: first dead id 4→1 ⇒ SH/VM
    'ff_ne_imc4':  ('ne', '259381087489998', V5 + FFE),
    'ff_ne_big':   ('ne', NE22, V5 + FFE),                                     # first dead id 40026
}

def key_text(st, cards):
    return (f'STDIDENT\n{st}\nDATABASE\nDSNout\n@OUT@\nDSNin\n@DB@\nStandSQL\n'
            "SELECT * FROM FVS_STANDINIT_COND WHERE STAND_CN = '%StandID%'\nEndSQL\nTreeSQL\n"
            "SELECT * FROM FVS_TREEINIT_COND WHERE STAND_CN = '%StandID%'\nEndSQL\nEND\nNUMCYCLE         4.0\n" + cards +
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
    lines = []; dbs = []
    for case, spec in sorted(CASES.items()):
        v, st, cards = spec[:3]
        dbrel = spec[3] if len(spec) > 3 else f'tiered/{v}/stands.db'
        dbs.append(f'{case} {dbrel}')
        txt = key_text(st, cards)
        open(os.path.join(here, f'{case}.key.in'), 'w').write(txt)
        with tempfile.TemporaryDirectory() as td:
            shutil.copy(os.path.join(here, '..', dbrel), os.path.join(td, 'stands.db'))
            open(os.path.join(td, f'{case}.key'), 'w').write(txt.replace('@DB@', 'stands.db').replace('@OUT@', f'{case}.out.db'))
            exe = spec[4] if len(spec) > 4 else os.path.join(ORA, f'FVS{v}_up')
            subprocess.run(f'ulimit -c 0; {exe} --keywordfile={case}.key', shell=True, cwd=td,
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            shutil.copy(os.path.join(td, f'{case}.sum'), os.path.join(here, f'{case}.sum.save'))
            c = sqlite3.connect(os.path.join(td, f'{case}.out.db'))
            lines.append(f'{case} FVS_TreeList {table_hash(c, "FVS_TreeList", "Year,TreeIndex")}')
            lines.append(f'{case} FVS_InvReference {table_hash(c, "FVS_InvReference", "SpeciesNum")}')
            if len(spec) > 3 or case.startswith(('ff_', 'cs_c8', 'ls_b8', 'ne_c8')):   # every other table, all-column order
                for (t,) in c.execute("select name from sqlite_master where type='table' order by name"):
                    if t in ('FVS_Cases', 'FVS_TreeList', 'FVS_InvReference'): continue
                    cols = [r[1] for r in c.execute(f'pragma table_info({t})') if r[1] != 'CaseID']
                    lines.append(f'{case} {t} {table_hash(c, t, ",".join(cols))}')
    open(os.path.join(here, 'tables.sha256'), 'w').write('\n'.join(lines) + '\n')
    open(os.path.join(here, 'dbsrc.txt'), 'w').write('\n'.join(dbs) + '\n')
    print('\n'.join(lines))
