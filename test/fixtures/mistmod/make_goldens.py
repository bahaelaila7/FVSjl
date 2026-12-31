#!/usr/bin/env python3
"""Regenerate the MISTGMOD / MISTHMOD / MISTMORT goldens (mistoe/misin.f options 7/2/5 → misdgf.f / mishgf.f / mismrt.f)
from the strict FVS<v>_up oracles (BC included: FVSbc_up writes the metric DB tables). Run from anywhere:
    python3 make_goldens.py [/path/to/oracles]
Each case = a tiered FIA stand (test/fixtures/tiered/<v>/stands.db) with MISTOE + MISTPINF (forced infection, all hosts,
DMR 3) plus the keyword cards below. Writes <case>.key.in (@DB@/@OUT@ placeholders), <case>.sum.save and tables.sha256:
one line per case x table, SHA-256 over the rows (every column but CaseID; REAL big-endian IEEE-754 double hex, INTEGER
decimal, TEXT verbatim, NULL 'N'; '|'-joined, '\\n'-terminated) in the ORDER below. test/integration/test_mistmod.jl
hashes FVSjl alike.
Values that these corrections change come from the repaired reference (test/harness/sweep/reference; pass a folder with its programs as FVS<v>_up):
metric_dbsmis_begin."""
import hashlib, os, sqlite3, struct, subprocess, sys, tempfile, shutil
ORA = sys.argv[1] if len(sys.argv) > 1 else '/workspace/.fvsup/oracles'
here = os.path.dirname(os.path.abspath(__file__))
TABLES = [('FVS_TreeList', 'Year,TreeIndex'), ('FVS_DM_Stnd_Sum', 'Year'), ('FVS_DM_Spp_Sum', 'Year,SpeciesFVS')]
# BC (metric tables; canada/newmist misin.f opts 2/5/7 schedule the same 2004/2003/2005 activities, base mis*gf/mismrt fold
# them). FVS_TreeList_Metric is left out: BC's projected per-tree values carry a 1-ULP drift with or without mistletoe
# (open, unrelated to these keywords); the .sum and the DM tables are exact.
TABLES_BC = [('FVS_TreeList_Metric', 'Year,TreeIndex'), ('FVS_DM_Stnd_Sum_Metric', 'Year'), ('FVS_DM_Spp_Sum_Metric', 'Year,SpeciesFVS')]
# <v>_zero: a MISTGMOD proportion <= 0 (clamped to 0) zeroes DG, and stock AK/CI/IE/KT htgf.f trap on ALOG(0) (FVS bug,
# docs/FVS_SOURCE_BUGS.md "htgf.f ALOG(DG)"). Goldens from the private guarded builds (docs/patches/livecrash_htgf_alog_dg.patch;
# /workspace/.fvsup/tmp/htgfdg/build.sh), which are byte-identical to stock on all 442 AK/CI/IE/KT tiered keyfiles.
HTGFIX = '/workspace/.fvsup/tmp/htgfdg/FVS{v}_htgfix'

def kw(n, *f):
    return n.ljust(10) + ''.join(str(x).rjust(10) for x in f) + '\n'
ALL3 = (kw('MISTGMOD', 1, 0) + '0.5 0.4 0.3 0.2 0.1 0.05\n' + kw('MISTHMOD', 1, 0) + '0.6 0.5 0.4 0.3 0.2 0.1\n' +
        kw('MISTMORT', 1, 0, 2.0))
STANDS = {'ak': '10706662010497', 'bm': '1127619588290487', 'em': '196378260020004', 'ie': '11855985010690',
          'kt': '1627650292290487', 'nc': '15303130010497', 'op': '12973618010497', 'so': '15184869010497',
          'tt': '1589567497290487', 'ws': '1123894228290487', 'ca': '374401353489998', 'ci': '3369538010690',
          'cr': '5278473010690', 'ec': '850598965290487', 'oc': '645142535126144', 'pn': '1166897755290487',
          'ut': '2900815010690', 'wc': '25075210010900', 'bc': 'YSM029-265'}
# case -> (variant, cards inside the MISTOE block, extra text before PROCESS (event monitor))
CASES = {f'{v}_all3': (v, ALL3, '') for v in STANDS}
CASES.update({
    # species-specific, a later cycle, alpha codes, a non-host card (→ 1.0), values > 1 (MISDGF/MISHGF clamp to 1),
    # a blank MISTMORT multiplier (→ 1.0) and a calendar-year MISTMORT that overrides it for every species
    'ie_sp': ('ie', kw('MISTGMOD', 2, 'DF') + '0.3 0.3 0.2 0.2 0.1 0.1\n' + kw('MISTHMOD', 1, 'WP') + '0.2 0.2 0.2 0.2 0.2 0.2\n' +
              kw('MISTHMOD', 1, 'LP') + '1.5 1.5 0.5 0.5 0.5 0.5\n' + kw('MISTMORT', 1, 'DF') + kw('MISTMORT', 2010, 0, 3.0), ''),
    # last card of a cycle wins, a later card overrides, the arrays persist; negative MISTMORT ⇒ 1.0; species 99 ⇒ ERRGRO
    'ie_seq': ('ie', kw('MISTGMOD', 1, 0) + '0.9 0.9 0.9 0.9 0.9 0.9\n' + kw('MISTGMOD', 1, 0) + '0.2 0.2 0.2 0.2 0.2 0.2\n' +
               kw('MISTGMOD', 3, 0) + '1.0 1.0 0.7 0.7 0.7 0.7\n' + kw('MISTMORT', 1, 0, -2.0) + kw('MISTMORT', 2, 'DF', 4.0) +
               kw('MISTGMOD', 1, 99) + '0.1 0.1 0.1 0.1 0.1 0.1\n', ''),
    # event-monitor scheduled cards (redated to the cycle the condition first holds)
    'ie_ev': ('ie', '', 'IF\nCYCLE GE 3\nTHEN\nMISTOE\n' + kw('MISTGMOD', 0, 0) + '0.1 0.1 0.1 0.1 0.1 0.1\n' +
              kw('MISTHMOD', 0, 0) + '0.1 0.1 0.1 0.1 0.1 0.1\n' + kw('MISTMORT', 0, 0, 5.0) + 'END\nENDIF\n'),
    'em_sp': ('em', kw('MISTGMOD', 1, 'LP') + '0.3 0.3 0.2 0.2 0.1 0.1\n' + kw('MISTHMOD', 2, 'DF') + '0.3 0.3 0.2 0.2 0.1 0.1\n' +
              kw('MISTMORT', 3, 'LP', 0.5), ''),
    'bc_sp': ('bc', kw('MISTHMOD', 2, 'PL') + '0.9 0.8 0.7 0.6 0.5 0.4\n' + kw('MISTGMOD', 1, 'PL') + '0.5 0.5 0.4 0.4 0.3 0.3\n' +
              kw('MISTMORT', 3, 'PL', 0.5), ''),
    # non-host records with a DM damage code (misdam.f:63-79 loads IMIST for ANY species; AF/ES are non-hosts in IE):
    # a species-0 card leaves their DGPDMR/HGPDMR at 1.0 and DMMMLT at 0 (MISFIT). stands = ie_nonhost.db.
    'ie_nonhost': ('ie', ALL3, ''),
    # values above 1: MISDGF/MISHGF clamp to 1 (misdgf.f:157-161, mishgf.f). (A proportion <= 0 makes DG = 0 and the
    # AK/CI/IE/KT htgf.f ALOG(DG) traps live — FVS bug, see docs/FVS_SOURCE_BUGS.md — so the lower clamp is not here.)
    'ie_gt1': ('ie', kw('MISTGMOD', 1, 0) + '1.5 1.5 1.2 2.0 0.6 0.5\n' + kw('MISTHMOD', 1, 0) + '2.0 2.0 1.3 1.1 0.5 0.5\n', ''),
    **{f'{v}_zero': (v, kw('MISTGMOD', 1, 0) + '0.0 0.0 -0.5 -0.5 0.0 0.0\n', '') for v in ('ak', 'ci', 'ie', 'kt')},
    # date 0 = every cycle (opexpn.f:50-100): the copies are sequenced after the cycle's dated cards (the cycle-3 MISTGMOD
    # and cycle-2 MISTMORT do not override them), done date-0 cards recur, and a date-0 MISTPINF re-infects every cycle
    'ie_date0': ('ie', kw('MISTGMOD', 0, 0) + '0.3 0.3 0.3 0.2 0.2 0.2\n' + kw('MISTGMOD', 3, 0) + '0.9 0.9 0.9 0.9 0.9 0.9\n' +
                 kw('MISTMORT', 0, 0, 3.0) + kw('MISTMORT', 2, 0, 0.5) + kw('MISTPINF', 0, 'DF', 0.2, 2.0), ''),
    'cr_sp': ('cr', kw('MISTGMOD', 2, 0) + '0.3 0.3 0.2 0.2 0.1 0.1\n' + kw('MISTMORT', 1, 0, 3.0), ''),
})

def key_text(v, cards, extra):
    return (f'STDIDENT\n{STANDS[v]}\nDATABASE\nDSNout\n@OUT@\nDSNin\n@DB@\nStandSQL\n'
            "SELECT * FROM FVS_STANDINIT_COND WHERE STAND_CN = '%StandID%'\nEndSQL\nTreeSQL\n"
            "SELECT * FROM FVS_TREEINIT_COND WHERE STAND_CN = '%StandID%'\nEndSQL\nEND\nNUMCYCLE         5.0\n"
            f'MISTOE\n{cards}' + kw('MISTPINF', 1, 0, 1.0, 3.0) + 'END\n' + extra +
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

lines = []
for case, (v, cards, extra) in sorted(CASES.items()):
    txt = key_text(v, cards, extra)
    open(os.path.join(here, f'{case}.key.in'), 'w').write(txt)
    with tempfile.TemporaryDirectory() as td:
        own = os.path.join(here, f'{case}.db')     # a case-specific stands DB (copied as stands.db), else the tiered one
        shutil.copy(own if os.path.exists(own) else os.path.join(here, '..', 'tiered', v, 'stands.db'), os.path.join(td, 'stands.db'))
        open(os.path.join(td, f'{case}.key'), 'w').write(txt.replace('@DB@', 'stands.db').replace('@OUT@', f'{case}.out.db'))
        exe = HTGFIX.format(v=v) if case.endswith('_zero') else os.path.join(ORA, f"FVS{v}_up")
        subprocess.run(f'ulimit -c 0; {exe} --keywordfile={case}.key', shell=True, cwd=td,
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        shutil.copy(os.path.join(td, f'{case}.sum'), os.path.join(here, f'{case}.sum.save'))
        c = sqlite3.connect(os.path.join(td, f'{case}.out.db'))
        for t, order in (TABLES_BC if v == 'bc' else TABLES):
            lines.append(f'{case} {t} {table_hash(c, t, order)}')
open(os.path.join(here, 'tables.sha256'), 'w').write('\n'.join(lines) + '\n')
print('\n'.join(lines))
