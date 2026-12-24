#!/usr/bin/env python3
"""Regenerate the CR/TT/UT stagnation (SDIMAX field 7 -> ISTAGF, DSTAG) goldens from the strict FVS<v>_up oracles.
    python3 make_goldens.py [/path/to/oracles]
stands.db = one tiered FIA stand per variant (test/fixtures/tiered/<v>/stands.db) copied with a species override on every
3rd / 4th record, so the DSTAG species are present: UT NC (749, sp 18) / BE (313, sp 22) — ut/dgf.f CASE(17:19,22) and
ut/htgf.f CASE(17:19,22); TT NC (749, sp 15) / OH (998, sp 18) — tt/dgf.f, tt/htgf.f CASE(15,18); CR keeps its species
(cr/gemdg.f applies DSTAG to every species). Each case = that stand + one SDIMAX card (fields 1 species, 2 SDI max,
7 ISTAGF). Writes <case>.key.in (@DB@/@OUT@), <case>.sum.save and tables.sha256 (SHA-256 over FVS_TreeList rows per
year, every column but CaseID; REAL big-endian IEEE-754 double hex, INTEGER decimal, TEXT verbatim, NULL 'N'; '|'-joined,
'\\n'-ended, ordered by TreeId,TreeIndex). test/integration/test_stagnation.jl hashes FVSjl alike."""
import hashlib, os, sqlite3, struct, subprocess, sys, tempfile, shutil
ORA = sys.argv[1] if len(sys.argv) > 1 else '/workspace/.fvsup/oracles'
here = os.path.dirname(os.path.abspath(__file__))
tiered = os.path.join(here, '..', 'tiered')

STANDS = {'ut': ('42642675010690', ('749', '313')), 'tt': ('335002534489998', ('749', '998')),
          'cr': ('31673493010690', None)}

def kw(n, *f):
    return n.ljust(10) + ''.join(str(x).rjust(10) for x in f) + '\n'

# (variant, SDIMAX card): all species SDI 250 + ISTAGF 1 (RELSDI > 0.7 ⇒ DSTAG < 1); the same SDI without the flag (the
# control: DSTAG computed, never applied); one species flagged with field 2 blank (field 7 without field 2).
CASES = {}
for v in STANDS:
    CASES[f'{v}_stag'] = (v, kw('SDIMAX', 0, 250, '', '', '', '', 1))
    CASES[f'{v}_nostag'] = (v, kw('SDIMAX', 0, 250))
# SDI 500: RELSDI lands inside (0.7, 0.85] at the LSTART calibration, where the IMC-7 dead records (PROB/(FINT/FINTM))
# in the QMD and SDICAL sums move DSTAG — and with it the NC/BE calibration COR (SDI 250 caps RELSDI at 0.85 either way).
CASES['ut_stag500'] = ('ut', kw('SDIMAX', 0, 500, '', '', '', '', 1))
CASES['ut_stagsp'] = ('ut', kw('SDIMAX', 0, 250) + kw('SDIMAX', 'NC', '', '', '', '', '', 1))
CASES['tt_stagsp'] = ('tt', kw('SDIMAX', 0, 250) + kw('SDIMAX', 'OH', '', '', '', '', '', 1))

def key_text(v, cards):
    return (f'STDIDENT\n{STANDS[v][0]}\nDATABASE\nDSNout\n@OUT@\nDSNin\n@DB@\nStandSQL\n'
            "SELECT * FROM FVS_STANDINIT_COND WHERE STAND_CN = '%StandID%'\nEndSQL\nTreeSQL\n"
            "SELECT * FROM FVS_TREEINIT_COND WHERE STAND_CN = '%StandID%'\nEndSQL\nEND\nNUMCYCLE         5.0\n" + cards +
            'DATABASE\nSUMMARY\nTREELIDB\nEND\n' + kw('TREELIST', 0) + 'ECHOSUM\nPROCESS\nSTOP\n')

def build_db(path):
    if os.path.exists(path): os.remove(path)
    out = sqlite3.connect(path)
    for v, (stand, sps) in STANDS.items():
        src = sqlite3.connect(os.path.join(tiered, v, 'stands.db'))
        for tab in ('FVS_STANDINIT_COND', 'FVS_TREEINIT_COND'):
            cols = [r[1] for r in src.execute(f'pragma table_info({tab})')]
            ddl = src.execute(f"select sql from sqlite_master where name='{tab}'").fetchone()[0]
            out.execute(ddl.replace('CREATE TABLE', 'CREATE TABLE IF NOT EXISTS'))
            rows = src.execute(f'select * from {tab} where Stand_CN=? order by rowid', (stand,)).fetchall()
            for k, r in enumerate(rows):
                r = list(r)
                if tab == 'FVS_TREEINIT_COND' and sps:
                    j = cols.index('SPECIES')
                    if k % 3 == 0: r[j] = sps[0]
                    elif k % 4 == 0: r[j] = sps[1]
                out.execute(f"insert into {tab} ({','.join(cols)}) values ({','.join('?' * len(cols))})", r)
    out.commit()

def field(x):
    if x is None: return 'N'
    if isinstance(x, float): return struct.pack('>d', x).hex()
    return str(x)

if __name__ == '__main__':
    db = os.path.join(here, 'stands.db')
    build_db(db)
    lines = []
    for case, (v, cards) in sorted(CASES.items()):
        txt = key_text(v, cards)
        open(os.path.join(here, f'{case}.key.in'), 'w').write(txt)
        with tempfile.TemporaryDirectory() as td:
            shutil.copy(db, td)
            open(os.path.join(td, 'k.key'), 'w').write(txt.replace('@DB@', 'stands.db').replace('@OUT@', 'o.db'))
            r = subprocess.run(f'ulimit -c 0; timeout 600 {ORA}/FVS{v}_up --keywordfile=k.key', shell=True, cwd=td,
                               stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            assert r.returncode in (0, 10, 20), f'{case}: oracle rc {r.returncode}'
            shutil.copy(os.path.join(td, 'k.sum'), os.path.join(here, f'{case}.sum.save'))
            c = sqlite3.connect(os.path.join(td, 'o.db'))
            cols = [r[1] for r in c.execute('pragma table_info(FVS_TreeList)') if r[1] != 'CaseID']
            for (y,) in c.execute('select distinct Year from FVS_TreeList order by Year').fetchall():
                h = hashlib.sha256()
                for row in c.execute(f"select {','.join(cols)} from FVS_TreeList where Year=? order by TreeId,TreeIndex", (y,)):
                    h.update(('|'.join(field(x) for x in row) + '\n').encode())
                lines.append(f'{case} {y} {h.hexdigest()}')
    open(os.path.join(here, 'tables.sha256'), 'w').write('\n'.join(lines) + '\n')
    print('\n'.join(lines))
