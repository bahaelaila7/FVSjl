#!/usr/bin/env python3
"""Regenerate the BC NEWSPRED (NISI) dwarf-mistletoe goldens: the base NEWSPRED run on four tiered BC stands and the
tuning keywords of metric/newmist/misin.f options 13-30 (DMCRTHRD DMSED DMOPAQ DMKTUNE DMSTUNE DMITUNE DMETUNE DMLIGHT
DMDEATH DMCAP DMCLUMP DMAUTO DMOPQMLT DMFLOWER DMBCI). Run from anywhere:
    python3 make_goldens.py [/path/to/oracles or /path/to/the repaired reference]
Each case = a stand of test/fixtures/tiered/bc/stands.db with MISTOE + NEWSPRED + the cards below. Writes <case>.key.in
(@DB@/@OUT@ placeholders), <case>.sum.save and tables.sha256: one line per case x table, SHA-256 over the rows (every
column but CaseID; REAL big-endian IEEE-754 double hex, INTEGER decimal, TEXT verbatim, NULL 'N'; '|'-joined,
'\\n'-terminated) in the ORDER below. test/integration/test_bc_dmtune.jl hashes FVSjl alike.

Oracle: the strict FVSbc_up (it reads the stands DB; the older private FVSbc_dbfix gives the same DM tables but carries a
growth ULP drift that flips a rounded .sum volume on opqmlt/flower/autoyr/lightpl, and it lacks FVS_InvReference).
cap0 and bci come from the private FVSbc_dmfix (/workspace/.fvsup/tmp/bcdm/fix/build.sh; docs/patches/
livecrash_bc_dmcap_dmbci.patch): stock FVSbc traps on DMCAP 0 (-1/0 at dmcycl.f:510) and dies on any valid DMBCI
(misin.f:1361 echo WRITE has no item for its I2 edit). FVSbc_dmfix = FVSbc_up on every other case (checked).
The goldens in the repository come from the repaired reference (FVSbc of test/harness/sweep/reference): FVS_DM_Stnd_Sum_Metric
has the unit and the rows that metric_dbsmis_begin.patch corrects. The strict program, or the reference without that patch, gives the older hashes of this table alone.
FVS_TreeList_Metric is not hashed (BC per-tree projected values carry an open 1-ULP drift)."""
import hashlib, os, sqlite3, struct, subprocess, sys, tempfile, shutil
ORA = sys.argv[1] if len(sys.argv) > 1 else '/workspace/.fvsup/oracles'
FIX = '/workspace/.fvsup/tmp/bcdm/fix2/FVSbc_dmfix'
REF = os.path.join(ORA, 'FVSbc')
here = os.path.dirname(os.path.abspath(__file__))
TABLES = [('FVS_DM_Stnd_Sum_Metric', 'Year'), ('FVS_DM_Spp_Sum_Metric', 'Year,SpeciesFVS'), ('FVS_Error', 'rowid')]

def kw(n, *f):
    return n.ljust(10) + ''.join(str(x).rjust(10) for x in f) + '\n'
def raw(*f):                        # a FORMAT(nF10.0)/(nI10) supplemental record (no keyword columns)
    return ''.join(str(x).rjust(10) for x in f) + '\n'
def lraw(*f):                       # the same, left-justified: column 1 is not blank, so a record the reader failed to
    return ''.join(str(x).ljust(10) for x in f) + '\n'   # consume would surface as an invalid keyword (FVS01)
N = kw('NEWSPRED')
S = 'YSM029-265'
AGENT = kw('DMBCI', 1, 'PL') + lraw('50.', '50.', '50.', '50.') + lraw('50.', '50.', '50.', '50.') + lraw('5.', '5.', '5.', '5.')
# case -> (stand, cards inside the MISTOE block after NEWSPRED, oracle[, keywords after the MISTOE block])
CASES = {
    'ns': (S, '', 'up'),                                     # base NEWSPRED
    'ns_246': ('YSM029-246', '', 'up'),                      # two infected species
    'ns_250': ('YSM029-250', '', 'up'),
    'ns_sky': ('SkyRanch-0.3m', '', 'up'),                   # infection dies out: NEWMOD keeps the DM report going
    # opt 13: all of each DMR in the top third / an invalid row (sum != DMR) -> ERRGRO 4, table unchanged
    'crthrd': (S, kw('DMCRTHRD') + raw(0, 0, 1) + raw(0, 0, 2) + raw(0, 0, 3) + raw(0, 0, 4) + raw(0, 0, 5), 'up'),
    'crthrdbad': (S, kw('DMCRTHRD') + raw(1, 1, 0) + raw(0, 0, 2) + raw(0, 0, 3) + raw(0, 0, 4) + raw(0, 0, 5), 'up'),
    'sed': (S, kw('DMSED', 12345), 'up'),                    # opt 14
    'opaq': (S, kw('DMOPAQ', 0, 0.5), 'up'),                 # opt 15
    'opaqpl': (S, kw('DMOPAQ', 'PL', 3.0), 'up'),
    'opaqbad': (S, kw('DMOPAQ', 'XX', 0.5), 'up'),           # SPDECD -999 -> ERRGRO 4
    'ktune': (S, kw('DMKTUNE', 0, 3), 'up'),                 # opt 16
    'stune': (S, kw('DMSTUNE', 0, 3.0), 'up'),               # opt 17
    'itune': (S, kw('DMITUNE', 0, 1000.0), 'up'),            # opt 18 (x3 changes pools but no DMR class in 5 cycles)
    'etune': (S, kw('DMETUNE', 0, 3.0), 'up'),               # opt 19
    # opt 20: '-999' ends the point list; 'lightend': a blank line is skipped (KEYRDR) so MISTOE's END ends the list and
    # the DATABASE block is read by MISIN (FVS01 x4, no DM tables) until its END closes MISTOE
    'light': (S, kw('DMLIGHT', 0) + kw('', 0.0, 0.0, 0.0, 0.0) + kw('', 1.0, 0.2, 1.0, 0.9) + '-999\n', 'up'),
    'lightpl': (S, kw('DMLIGHT', 'PL') + kw('', 0.0, 0.1, 0.0, 0.6) + kw('', 0.5, 0.3, 1.0, 0.5) + kw('', 1.0, 0.4) + '-999\n', 'up'),
    'lightend': (S, kw('DMLIGHT', 0) + kw('', 0.0, 0.0, 0.0, 0.0) + kw('', 1.0, 0.2, 1.0, 0.9) + '\n', 'up'),
    'death': (S, kw('DMDEATH', 0, 0.5), 'up'),               # opt 21
    'cap6': (S, kw('DMCAP', 0, 6.0), 'up'),                  # opt 22
    'cap2pl': (S, kw('DMCAP', 'PL', 2.0), 'up'),
    'cap0': (S, kw('DMCAP', 0, 0.0), 'fix'),
    'cap01': (S, kw('DMCAP', 0, 0.01), 'fix'),               # below 2 stock stops: a loading above the cap grows without end
    'cap05': ('YSM029-246', kw('DMCAP', 0, 0.5), 'fix'),
    'cap1': (S, kw('DMCAP', 0, 1.0), 'fix'),
    'cap15': ('YSM029-250', kw('DMCAP', 0, 1.5), 'fix'),
    'cap19': ('YSM029-250', kw('DMCAP', 0, 1.9), 'up'),      # the loading grows, but stock ends first
    'clump': (S, kw('DMCLUMP', 0, 3.0), 'up'),               # opt 23: date 0 = every cycle (OPEXPN)
    'clump2': (S, kw('DMCLUMP', 2, 0.5), 'up'),              #   cycle 2
    'auto': (S, kw('DMAUTO', 0, -2.0, -0.2), 'up'),          # opt 24
    'autoyr': (S, kw('DMAUTO', 2038, -1.0), 'up'),           #   calendar year, blank beta kept
    'opqmlt': (S, kw('DMOPQMLT', 1.0), 'up'),                # opt 27
    'flower': (S, kw('DMFLOWER', 0, 1), 'up'),               # opt 28
    'bci': (S, kw('DMBCI', 1, 'PL') + lraw('50.', '50.', '50.', '50.') + lraw('50.', '50.', '50.', '50.') +
            lraw('5.', '5.', '5.', '5.'), 'fix'),                                                          # opt 29
    # opt 30 (misin_dmbca_schedule.patch: only the repaired reference applies an agent): one year; every cycle with the defaults of the blank
    # fields; two agents with their own tables, years in and between cycles, heights; values outside the limits; an agent of another species
    'bca': (S, AGENT + kw('DMBCA', 2030, 1, 1.0, 10.0), 'ref'),
    'bcadef': (S, AGENT + kw('DMBCA', 0), 'ref'),
    'bca2': ('YSM029-246', AGENT + kw('DMBCI', 3, 'FD') + lraw('10.', '20.', '30.', '40.') + lraw('0.', '5.', '60.', '90.') + lraw('1.', '2.', '8.', '20.') +
             kw('DMBCA', 2024, 1, 0.5, 4.0) + kw('DMBCA', 2024, 3, 2.0, 15.0) + kw('DMBCA', 2041, 3, 1.0, 25.0), 'ref'),
    'bcalim': (S, AGENT + kw('DMBCA', 2030, 9, 99.0, 999.0) + kw('DMBCA', 2035, 1, 99.0, 999.0) + kw('DMBCA', 2040, 0, -1.0, -5.0), 'ref'),
    'bcasp': (S, kw('DMBCI', 2, 'FD') + lraw('50.', '50.', '50.', '50.') * 2 + lraw('5.', '5.', '5.', '5.') + kw('DMBCA', 2030, 2), 'ref'),
    # base-model seams: a whole-record thin (TREDEL moves zero the moved records' DM pools, TREMOV MISGET/MISPUT; DMSHAP's
    # stand TPA = MAX(TPROB, OLDTPA) with OLDTPA the pre-thin TPROB), a BA thin, and a SIMFIRE cycle (the fire-cycle
    # MISMRT runs only IF(DMFLAG), which NEWSI leaves .FALSE. without MISTPINF)
    'thin': (S, '', 'up', kw('THINDBH', 2, 0.0, 12.0, 1.0, 0, 0.0)),
    'thinba': (S, '', 'up', kw('THINBBA', 2, 10.0, 1.0)),
    'fire': (S, '', 'up', 'FMIN\n' + kw('SIMFIRE', 2038) + 'END\n'),
    # A heavy cycle-2 thin: the summary driver's CUTS runs ahead of the growth cycle, so OLDTPA must latch BEFORE it
    # (bc/grincr.f:288) — live cycle-2 DMSHAP TPROB 60.70 vs OLDTPA 284.16.
    'thinta': (S, '', 'up', kw('THINBTA', 2, 150.0, 1.0)),
    # SIMFIRE with FFE mortality off (field 5 = 0): no FIRKIL, so the fire-cycle WK2 is exposed. Live == ns ⇒ no DM
    # mortality is added on the fire cycle (mistoe.f:548 MISMRT IF(DMFLAG), DMFLAG .FALSE. under NEWSI).
    'firenm': (S, '', 'up', 'FMIN\n' + kw('SIMFIRE', 2038, 5, 4, 21, 0, 100, 1) + 'END\n'),
    # A fire in a TRIPLING cycle (cycle 2) burning 5% of the stand: the fire seam runs MISTOE before the burn and the
    # FIRKIL stays below the PL MISMRT rate, so a DM kill added there would show (live adds none: DMFLAG .FALSE.).
    'fire28p5': (S, '', 'up', 'FMIN\n' + kw('SIMFIRE', 2028, '', '', '', '', 5) + 'END\n'),
}

def key_text(stand, cards, extra=''):
    return (f'STDIDENT\n{stand}\nDATABASE\nDSNout\n@OUT@\nDSNin\n@DB@\nStandSQL\n'
            "SELECT * FROM FVS_STANDINIT_COND WHERE STAND_CN = '%StandID%'\nEndSQL\nTreeSQL\n"
            "SELECT * FROM FVS_TREEINIT_COND WHERE STAND_CN = '%StandID%'\nEndSQL\nEND\nNUMCYCLE         5.0\n"
            f'MISTOE\n{N}{cards}' + 'END\n' + extra +
            'DATABASE\nSUMMARY\nMISRPTS\nTREELIDB\nEND\n' + kw('TREELIST', 0) + 'ECHOSUM\nPROCESS\nSTOP\n')

def field(v):
    if v is None: return 'N'
    if isinstance(v, float): return struct.pack('>d', v).hex()
    return str(v)

def table_hash(c, table, order):
    cols = [r[1] for r in c.execute(f"pragma table_info({table})") if r[1] != 'CaseID']
    if not cols: return 'absent'
    h = hashlib.sha256()
    for row in c.execute(f"select {','.join(cols)} from {table} order by {order}"):
        h.update(('|'.join(field(v) for v in row) + '\n').encode())
    return h.hexdigest()

if __name__ == '__main__':
    lines = []
    for case, (stand, cards, ora, *extra) in sorted(CASES.items()):
        txt = key_text(stand, cards, *extra)
        open(os.path.join(here, f'{case}.key.in'), 'w').write(txt)
        with tempfile.TemporaryDirectory() as td:
            shutil.copy(os.path.join(here, '..', 'tiered', 'bc', 'stands.db'), os.path.join(td, 'stands.db'))
            open(os.path.join(td, f'{case}.key'), 'w').write(txt.replace('@DB@', 'stands.db').replace('@OUT@', f'{case}.out.db'))
            exe = REF if os.path.exists(REF) else FIX if ora == 'fix' else os.path.join(ORA, 'FVSbc_up')
            subprocess.run(f'ulimit -c 0; {exe} --keywordfile={case}.key', shell=True, cwd=td,
                           stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            shutil.copy(os.path.join(td, f'{case}.sum'), os.path.join(here, f'{case}.sum.save'))
            c = sqlite3.connect(os.path.join(td, f'{case}.out.db'))
            for t, order in TABLES:
                lines.append(f'{case} {t} {table_hash(c, t, order)}')
    open(os.path.join(here, 'tables.sha256'), 'w').write('\n'.join(lines) + '\n')
    print('\n'.join(lines))
