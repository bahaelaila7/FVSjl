#!/usr/bin/env python3
"""Goldens for test/integration/test_fm140.jl — the scorch-height singularity 63/(140-T) (fmburn.f / fmpofl.f) and the
FMKILL sprout age (fmkill.f:60-64), live from the strict oracles (FVS{ie,bc}_up) or, at T = 140 F where stock traps, from the
private guarded oracles FVS{ie,bc}_fm140 (docs/patches/livecrash_fmburn_scorch140.patch; FVSbc_fm140 also carries
docs/patches/livecrash_bc_htgf_sproutage.patch, the V3HTG-underflow / small-tree-HTGRL-overflow guards that the FMKILL
PBURNYR = -1 sprouts trip on BC; build.sh beside them).

Every oracle runs with `ulimit -c 0`. Writes <case>.key.in (@DB@/@OUT@ placeholders), <case>.sum.save and tables.sha256
(sha256 over every output table but FVS_Cases, CaseID dropped, rows by rowid; floats as big-endian IEEE-754 doubles).
Usage: python3 make_goldens.py [oracle_dir] [fix_dir]
Since 0.4.4 all of them come from the program with the corrections of docs/patches (docs/testing/FINAL_SWEEP.md), which has these guards, too; the sprout ages are
those of docs/patches/fmkill_sprout_age.patch. LOG50=<program> replaces the third one.
The values that fmkill_sprout_age changes are those of the repaired reference (test/harness/sweep/reference)."""
import hashlib, os, shutil, sqlite3, struct, subprocess, sys, tempfile

ORA = sys.argv[1] if len(sys.argv) > 1 else '/workspace/.fvsup/oracles'
LOG50 = os.environ.get('LOG50', '/workspace/.fvsup/tmp/rep1228/bc/FVSbc_log50')    # FVSbc_fm140 + docs/patches/divergence_bc_log_over50.patch (build.sh beside it)
FIX = sys.argv[2] if len(sys.argv) > 2 else '/workspace/.fvsup/tmp/fm140'
here = os.path.dirname(os.path.abspath(__file__))
STANDS = {'ie': '3356357010690', 'bc': 'YSM029-265'}

def kw(n, *f):
    return n.ljust(10) + ''.join(str(x).rjust(10) for x in f) + '\n'

def sim(t):   return kw('SIMFIRE', 2, '', '', t)          # cycle 2, default wind/moisture, temperature t (F; C for BC)
def pot(t):   return kw('POTFTEMP', t, t)                 # severe + moderate potential-fire temperature
PBS = kw('SNAGPBN', '', '', '', '', 1000)                 # PBSCOR 1000 ft: the fire's SCH never exceeds it
PILE = kw('PILEBURN', 2, 1, 1, 1, 1, 0)                   # same-cycle pile burn (TRMORT 0) => PBURNYR = cycle year
W60 = kw('POTFWIND', 60, 60)                              # severe potential fire goes ACTIVE (crowns) in 2022 => fmpofl.f:190

# case -> (variant, FMIN cards, oracle 'up'|'fix', tables NOT hashed[, write a TreeList])
CASES = {
    # 140 F singularity. SIMFIRE truncates (ATEMP = INT(PRMS(3))); stock traps at exactly 140.
    'ie_s139': ('ie', sim(139), 'up', ()),
    'ie_s140': ('ie', sim(140), 'fix', ()),               # stock: SIGFPE fire/vbase/fmburn.f:472
    'ie_s141': ('ie', sim(141), 'up', ()),                # SCH < 0: BURNYR not set => FMKILL sprout age from PBURNYR = -1
    'ie_p139': ('ie', pot(139), 'up', ()),
    'ie_p140': ('ie', pot(140), 'fix', ()),               # stock: SIGFPE fire/vbase/fmpofl.f:163
    'ie_p141': ('ie', pot(141), 'up', ()),
    'bc_s599': ('bc', sim(59.9), 'up', ()),               # 139.82 F => ATEMP 139
    'bc_s600': ('bc', sim(60), 'fix', ()),                # 140.0 F; stock SIGFPE canada/fire/bc/fmburn.f:491
    'bc_s601': ('bc', sim(60.1), 'fix', ()),              # 140.18 F => ATEMP 140: also traps stock
    'bc_p599': ('bc', pot(59.9), 'up', ()),               # POTFTEMP is metric-converted (metric fmin.f) and NOT truncated
    'bc_p600': ('bc', pot(60), 'fix', ()),                # 140.0 F; stock SIGFPE metric/fire/vbase/fmpofl.f
    'bc_p601': ('bc', pot(60.1), 'up', ()),               # 140.18 F: near-singular, runs stock
    # FMKILL sprout age (ISHAG): a fire with SCH <= PBSCOR leaves BURNYR => IY(ICYC+1) - PBURNYR
    'ie_pbs': ('ie', PBS + kw('SIMFIRE', 2), 'up', ()),
    'ie_pbspile': ('ie', PBS + kw('SIMFIRE', 2) + PILE, 'up', ()),
    'bc_pbspile': ('bc', PBS + kw('SIMFIRE', 2) + PILE, 'up', ()),   # (without the pile burn FVSbc_up traps: bc_pbs)
    # BC downstream of the fallback: ~1000 ft AT sprouts. Stock SIGFPE canada/bc/htgf.f:2106 (V3HTG underflow), then (htgf
    # guarded) regent.f:1401 (HTGRL overflow); the 2048 volumes are of trees of 81-89 logs, more than canada/bc/log.f's VLOG and TDL
    # hold: golden from the build with larger arrays. The TreeList pins the HtG = 0 of the V3HTG guard and the per-tree volumes.
    'bc_pbs': ('bc', PBS + kw('SIMFIRE', 2), 'log50', (), True),
    'bc_tall': ('bc', '', 'log50', (), True),             # inventory trees on both sides of 50 logs (heights times 20, no fire)
    'bc_s606': ('bc', sim(60.6), 'log50', ()),              # 141.08 F => ATEMP 141 => SCH < 0: same fallback, same traps
    # the crown-fire scorch site (fmpofl.f:190 / metric :233) needs CRBURN > 0
    'ie_p139w60': ('ie', W60 + pot(139), 'up', ()),
    'ie_p140w60': ('ie', W60 + pot(140), 'fix', ()),      # stock: SIGFPE fire/vbase/fmpofl.f:163 (then :190)
    # the all-user FLAMEADJ branch (fmburn.f:414): user SCH 5 ft vs PBSCOR 10. FVS_Summary: open 1-ULP 2022 QMD after a
    # FLAMEADJ fire (pre-existing, unrelated); the .sum rows still pin the sprout age.
    'ie_fadj': ('ie', kw('SNAGPBN', '', '', '', '', 10) + kw('SIMFIRE', 2) + kw('FLAMEADJ', 2, 1.0, 4.0, 0, 5.0), 'up',
                ('FVS_Summary',)),
}

TREE_COLS = ('Stand_CN Stand_ID StandPlot_CN StandPlot_ID Plot_ID Tree_ID Tree_Count History Species DBH DG Ht HTG HtTopK CrRatio Damage1 '
             'Severity1 Damage2 Severity2 Damage3 Severity3 TreeValue Prescription Age').split()

def key_text(v, cards, tl=False, tall=False):
    cols = ',\n'.join('Ht*20 AS Ht' if tall and x == 'Ht' else x for x in TREE_COLS) if tall else '*'
    return (f'STDIDENT\n{STANDS[v]}\nDATABASE\nDSNout\n@OUT@\nDSNin\n@DB@\nStandSQL\n'
            "SELECT * FROM FVS_STANDINIT_COND WHERE STAND_CN = '%StandID%'\nEndSQL\nTreeSQL\n"
            f"SELECT {cols} FROM FVS_TREEINIT_COND WHERE STAND_CN = '%StandID%'\nEndSQL\nEND\n" + kw('NUMCYCLE', '3.0') +
            'FMIN\n' + cards + 'END\nDATABASE\nSUMMARY\nBURNREDB\nMORTREDB\nPOTFIRDB\n' + ('TREELIDB\n' if tl else '') +
            'END\nECHOSUM\n' + (kw('TREELIST', '0.0') if tl else '') + 'PROCESS\nSTOP\n')

def field(v):
    if v is None: return 'N'
    if isinstance(v, float): return struct.pack('>d', v).hex()
    return str(v)

def table_hashes(path, skip):
    c = sqlite3.connect(path); out = []
    for (t,) in c.execute("select name from sqlite_master where type='table' and name <> 'FVS_Cases' order by name"):
        if t.split('_Metric')[0] in skip or t in skip: continue
        cols = [r[1] for r in c.execute(f'pragma table_info({t})') if r[1] != 'CaseID']
        h = hashlib.sha256()
        for row in c.execute(f"select {','.join(cols)} from {t} order by rowid"):
            h.update(('|'.join(field(x) for x in row) + '\n').encode())
        out.append((t, h.hexdigest()))
    return out

if __name__ == '__main__':
    lines = []
    for case, (v, cards, ora, skip, *tl) in sorted(CASES.items()):
        txt = key_text(v, cards, bool(tl and tl[0]), case == 'bc_tall')
        open(os.path.join(here, f'{case}.key.in'), 'w').write(txt)
        exe = os.path.join(FIX, f'FVS{v}_fm140') if ora == 'fix' else LOG50 if ora == 'log50' else os.path.join(ORA, f'FVS{v}_up')
        with tempfile.TemporaryDirectory() as td:
            shutil.copy(os.path.join(here, '..', 'tiered', v, 'stands.db'), os.path.join(td, 'stands.db'))
            open(os.path.join(td, f'{case}.key'), 'w').write(txt.replace('@DB@', 'stands.db').replace('@OUT@', f'{case}.out.db'))
            r = subprocess.run(f'ulimit -c 0; {exe} --keywordfile={case}.key', shell=True, cwd=td,
                               stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            assert r.returncode in (0, 20), (case, r.returncode)
            shutil.copy(os.path.join(td, f'{case}.sum'), os.path.join(here, f'{case}.sum.save'))
            for t, h in table_hashes(os.path.join(td, f'{case}.out.db'), skip):
                lines.append(f'{case} {t} {h}')
    open(os.path.join(here, 'tables.sha256'), 'w').write('\n'.join(lines) + '\n')
    print('\n'.join(lines))
