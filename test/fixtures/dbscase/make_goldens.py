"""Regenerate the FVS_Cases / FVS_Error row goldens (dbscase.f, dbserror.f, initre.f) from the strict FVS<v>_up oracles, for BC from the corrected FVS.
    FVS_REPAIRED=<folder of FVS<v>> python3 make_goldens.py [/path/to/oracles]
A case row forced during the keyword read (here the FVS03 an out-of-range STDINFO forest raises before STDIDENT: errgro.f:9000
-> dbserror.f:28 DBSCASE(1)) is INSERTed with NPLT/MGMID/ITITLE/SAMWT/SLSET as they are then (dbscase.f:266-279). The US INITRE
then rewrites StandID/SamplingWt/Groups only (vbase/initre.f:342 DBSCASE(2)) -- unless the FVS38 fatal (:330) stopped it. BC and
ON have no FVS38 check, and FVS has lost the DBSCASE(2) call there (docs/patches/bc_on_update_case_row.patch). Each FVS_Error row carries
NPLT when it was raised (dbserror.f:31). *_late: a valid forest, no early case: the row is written with the final values.
Writes <case>.key and golden.txt: per case 'rc', the table list, then FVS_Cases (all but CaseID/Version/RV/RunDateTime) and
FVS_Error (StandID, Message) rows in rowid order, '|'-joined, REAL as big-endian IEEE-754 double hex.
Tree files: ../rdin_kw/big.tre (IE), ../rdin_kw/bcrd.tre (BC). test/integration/test_dbscase.jl compares FVSjl alike."""
import os, sqlite3, struct, subprocess, sys, tempfile, shutil
ORA = sys.argv[1] if len(sys.argv) > 1 else '/workspace/.fvsup/oracles'; REF = os.environ.get('FVS_REPAIRED', '/workspace/.postswap/sweep-final/refQ')
here = os.path.dirname(os.path.abspath(__file__))
TRE = {'ie': os.path.join(here, '..', 'rdin_kw', 'big.tre'), 'bc': os.path.join(here, '..', 'rdin_kw', 'bcrd.tre')}
FMT = {'ie': '(I4,I6,F8.3,I1,A3,F6.1,F5.2,F6.1,F6.1,F5.1,I3,6I2,2I1,5I1,F4.0)',
       'bc': '(T24,I4,T1,I4,T31,F2.0,I1,A3,F3.1,F2.1,T45,F3.0,T63,F3.0,T60,F3.1,T48,I1,\nT52,I2,T66,5I1,T54,7I1,T75,F3.0)'}
LOC = {'ie': ('99999', '118', '118'), 'bc': ('80106', '80106', '80106')}   # IE [0] out of range (FVS03 before STDIDENT), [1] valid
# BC accepts any forest number, so its early case is an unknown keyword (FNDKEY ⇒ FVS01) after STDINFO, ahead of STDIDENT.
# *_first: the same record FIRST in the file — before the run's first DBSINIT (initre.f:196) CASEID is the uninitialised
# COMMON (dbsblkd.f), DBSCASE(1) bails and DBSERROR writes to IoutDBref -1: no row, no early case.
BAD = 'NOSUCHKW\n'
# design: 'plots' = DESIGN field 4 (7 plots: IE FVS38 fatal, BC FVS09 warning); 'ok' = field 5 (7 nonstockable: FVS09 both)
DESIGN = {'plots': 'DESIGN                                       7.0       1.0',
          'ok':    'DESIGN                                                  7.0'}
CASES = {'ie_early_plots': ('ie', 0, 'plots'), 'ie_early': ('ie', 0, 'ok'), 'ie_late': ('ie', 1, 'ok'),
         'bc_early_plots': ('bc', 0, 'plots'), 'bc_early': ('bc', 0, 'ok'), 'bc_late': ('bc', 1, 'ok'),
         'ie_first': ('ie', 2, 'ok'), 'bc_first': ('bc', 2, 'ok')}
# bc_late: no early ERRGRO, but INITRE's FVS09 (canada/bc/initre.f:338) writes the row BEFORE SAMWT = IPTINV (:341)

def key_text(v, late, loc, design):
    hab = '570' if v == 'ie' else ''
    return ((BAD if late == 2 else '') + f'{"STDINFO":<10}{loc:>10}{hab:>10}\n' + (BAD if (v, late) == ('bc', 0) else '') + f'MGMTID\nABCD\nSTDIDENT\nPROBE1    a probe title\n{DESIGN[design]}\nINVYEAR         2002\n'
            f'NUMCYCLE           1\nSPLABEL\ngrpA, grpB\nTREEFMT\n{FMT[v]}\nTREEDATA\nPROCESS\nSTOP\n')

def field(x):
    return struct.pack('>d', x).hex() if isinstance(x, float) else 'N' if x is None else str(x)

def dump(case, dbpath, rc):
    out = [f'{case}|rc|{rc}']
    if not os.path.exists(dbpath):
        return out + [f'{case}|tables|']
    c = sqlite3.connect(dbpath)
    out.append(f'{case}|tables|' + ','.join(sorted(r[0] for r in c.execute("select name from sqlite_master where type='table'"))))
    cols = [r[1] for r in c.execute('pragma table_info(FVS_Cases)') if r[1] not in ('CaseID', 'Version', 'RV', 'RunDateTime')]
    for row in c.execute(f"select {','.join(cols)} from FVS_Cases order by rowid"):
        out.append(f'{case}|FVS_Cases|' + '|'.join(field(x) for x in row))
    if c.execute("select count(*) from sqlite_master where name='FVS_Error'").fetchone()[0]:
        for row in c.execute('select StandID, Message from FVS_Error order by rowid'):
            out.append(f'{case}|FVS_Error|' + '|'.join(field(x) for x in row))
    c.close()
    return out

if __name__ == '__main__':
    lines = []
    for case, (v, late, design) in sorted(CASES.items()):
        txt = key_text(v, late, LOC[v][late], design)
        open(os.path.join(here, f'{case}.key'), 'w').write(txt)
        with tempfile.TemporaryDirectory() as td:
            open(os.path.join(td, f'{case}.key'), 'w').write(txt)
            shutil.copy(TRE[v], os.path.join(td, f'{case}.tre'))
            exe = f'{REF}/FVSbc' if v == 'bc' else f'{ORA}/FVS{v}_up'
            r = subprocess.run(f'ulimit -c 0; timeout 300 {exe} --keywordfile={case}.key', shell=True, cwd=td,
                               stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            lines += dump(case, os.path.join(td, 'FVSOut.db'), r.returncode)
    open(os.path.join(here, 'golden.txt'), 'w').write('\n'.join(lines) + '\n')
    print('\n'.join(lines))
