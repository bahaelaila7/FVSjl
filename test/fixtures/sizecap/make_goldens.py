#!/usr/bin/env python3
"""Regenerate the TREESZCP and MORTMSB goldens. The height cap (initre.f option 123 -> SIZCAP(ISPC,4); every variant's large/small-tree
htgf.f / regent.f: IF(HT+HTG > SIZCAP(ISPC,4)) HTG = max(SIZCAP-HT, 0.1), applied to each record and to its tripled
copies) from the strict FVS<v>_up oracles. Run from anywhere:
    python3 make_goldens.py [/path/to/oracles]
Each case = one tiered FIA stand (test/fixtures/tiered/<v>/stands.db) projected 5 cycles with a TREESZCP card whose
height cap sits below many of the stand's trees: <v>_cap (default tripling), <v>_capnt (NOTRIPLE) and <v>_capthin
(a thin from above at the second tripling cycle, so the copies' future slots hold stale tall records), plus the
keyword-form cases below. Writes <case>.key.in (@DB@/@OUT@ placeholders), <case>.sum.save and tables.sha256 (SHA-256
over FVS_TreeList rows (BC and ON: their metric tables), every column but CaseID; REAL big-endian IEEE-754 double hex, INTEGER decimal, TEXT verbatim,
NULL 'N'; '|'-joined, '\\n'-ended, ordered by Year,TreeIndex). test/integration/test_sizecap.jl hashes FVSjl alike.
Values that these corrections change come from the repaired reference (test/harness/sweep/reference; pass a folder with its programs as FVS<v>_up):
htgf_size_cap_copies."""
import hashlib, os, sqlite3, struct, subprocess, sys, tempfile, shutil
ORA = sys.argv[1] if len(sys.argv) > 1 else '/workspace/.fvsup/oracles'
here = os.path.dirname(os.path.abspath(__file__))

def kw(n, *f):
    return n.ljust(10) + ''.join(str(x).rjust(10) for x in f) + '\n'
# (stand, height cap) per variant: the tiered stand with the most tree records; the cap ~0.8 x its mean height
# (metres for the metric BC/ON variants)
STANDS = {
    'ak': ('10709344010497', 30.0), 'bc': ('Fir.20', 5.0), 'bm': ('22960873010497', 50.0), 'ca': ('22960323010497', 52.0),
    'ci': ('3257268010690', 40.0), 'cr': ('46279527020004', 32.0), 'cs': ('1813567613290487', 44.0),
    'ec': ('248652369489998', 50.0), 'em': ('196378260020004', 40.0), 'ie': ('3356357010690', 64.0),
    'kt': ('196396140020004', 46.0), 'ls': ('68756497010661', 30.0), 'nc': ('7690091010901', 69.0),
    'ne': ('66746760010538', 39.0), 'oc': ('645182389126144', 61.0), 'on': ('64767919010661', 13.0),
    'op': ('374608587489998', 66.0), 'pn': ('720634155290487', 35.0), 'sn': ('200267456010854', 47.0),
    'so': ('15364795010497', 46.0), 'tt': ('2750433010690', 42.0), 'ut': ('42642675010690', 31.0),
    'wc': ('214084313020004', 60.0), 'ws': ('7689398010901', 48.0)}
CASES = {}
for v, (st, cap) in STANDS.items():
    CASES[f'{v}_cap'] = (v, st, kw('TREESZCP', 0, '', '', '', cap))
    CASES[f'{v}_capnt'] = (v, st, kw('TREESZCP', 0, '', '', '', cap) + 'NOTRIPLE\n')
def _cycle2(v):
    # (start year of cycle 2, its TPA) from the <v>_cap golden's second .sum row
    rows = [l.split() for l in open(os.path.join(here, f'{v}_cap.sum.save')) if l[:2] in ('19', '20') and l[4:5] == ' ']
    return int(rows[1][0]), int(rows[1][2])
for v, (st, cap) in STANDS.items():
    # thin from above at the start of the second (still tripling, grincr.f:77 ICL4=2) cycle: TREDEL leaves the cut
    # (tall) records in the slots the cycle's tripled copies are about to fill, so htgf.f's copy cap tests HT(ITFN)
    # against a stale height instead of 0
    yr, tpa = _cycle2(v)
    CASES[f'{v}_capthin'] = (v, st, kw('TREESZCP', 0, '', '', '', cap) + kw('THINATA', yr, round(0.7 * tpa)))
CASES.update({
    # UT woodland: ut/htgf.f gives the woodland species (11-16, 24; JU/GO here) HTG=0 and still reaches the SIZCAP test
    # (:740-743), so a woodland tree already above the cap grows 0.1, which REGENT then blends (2390216010690: JU+GO,
    # 5-26 ft); 286789233489998: a curlleaf mountain-mahogany stand (8-23 ft, the MC MCBI model)
    'ut_capwd': ('ut', '2390216010690', kw('TREESZCP', 0, '', '', '', 14.0)),
    'ut_capmc': ('ut', '286789233489998', kw('TREESZCP', 0, '', '', '', 14.0)),
    # EM RM juniper (em/htgf.f:231 GO TO 30): no HTG, no SIZCAP — a juniper above the cap keeps growing via REGENT, its
    # tripled copies take their slots' stale HTG; DF beside it is capped (196420598020004: DF 13-50 ft + 2 RM 13-21 ft)
    'em_caprm': ('em', '196420598020004', kw('TREESZCP', 0, '', '', '', 12.0)),
    # a cap just above the regeneration in nc/regent.f's XWT window (DF/TO 2.4-2.9" at 20-22 ft): the central's HTGF
    # value is capped, its tripled copies' TEMHTG (capped against their empty slots) is not, and the label-18 loop blends
    # each copy with its own HTG(K) before REGENT's own cap
    'nc_caplow': ('nc', STANDS['nc'][0], kw('TREESZCP', 0, '', '', '', 23.0)),
    # the same for CR (AF 1.9" at 12 ft, XWT 0.93)
    'cr_caplow': ('cr', STANDS['cr'][0], kw('TREESZCP', 0, '', '', '', 13.0)),
    # a 0 height cap is a real cap (only a negative value is an error): every tree grows 0.1 ft a cycle
    'ie_cap0': ('ie', STANDS['ie'][0], kw('TREESZCP', 0, '', '', '', 0.0)),
    # alpha species code (SPDECD) + a later all-species card; an invalid card (proportion > 1) = KEYDMP + FVS04, ignored
    'ie_capsp': ('ie', STANDS['ie'][0], kw('TREESZCP', 'DF', '', '', '', 40.0) + kw('TREESZCP', 'LP', 30.0, 0.5, '', 50.0) +
                 kw('TREESZCP', 0, '', 2.0, '', 10.0)),
})

# The DBH cap (fields 2-4 -> SIZCAP(ISPC,1..3)): dgbnd.f holds the diameter growth at the cap and morts.f kills at least
# P*SIZCAP(2)*FINT/YR of the trees that reach it (flag 1: no such kill). <v>_dcap: about 0.6 x the largest DBH, which many
# trees reach (cm for BC and ON). <v>_dlow: 2 in, flag 0, 7-year cycles, so REGENT's DGBND call acts too.
DCAP = {
    'ak': 12.0, 'bc': 8.0, 'bm': 7.0, 'ca': 31.0, 'ci': 20.0, 'cr': 9.0, 'cs': 13.0, 'ec': 8.0, 'em': 10.0,
    'ie': 12.0, 'kt': 18.0, 'ls': 9.0, 'nc': 31.0, 'ne': 11.0, 'oc': 28.0, 'on': 21.0, 'op': 33.0, 'pn': 18.0,
    'sn': 9.0, 'so': 25.0, 'tt': 8.0, 'ut': 12.0, 'wc': 29.0, 'ws': 31.0}
for v, dm in DCAP.items():
    CASES[f'{v}_dcap'] = (v, STANDS[v][0], kw('TREESZCP', 0, dm, 0.4))
    CASES[f'{v}_dlow'] = (v, STANDS[v][0], kw('TIMEINT', 0, 7) + kw('TREESZCP', 0, 5.0 if v in ('bc', 'on') else 2.0, 0.1))
for v in ('em', 'nc', 'sn'):
    CASES[f'{v}_dcapf'] = (v, STANDS[v][0], kw('TREESZCP', 0, DCAP[v], 0.4, 1.0))
# MORTMSB (option 137, morts.f MSBMRT): (QMDMSB, DHIMSB) with slope -4, efficiency 0.5, DLOMSB 1; _msb1 MFLMSB 1 (from
# above), _msb2 2 (from below), _msb3 3 (throughout). Only the variants whose morts.f calls MSBMRT.
MSB = {
    'bm': (1.4, 12.0), 'ca': (5.9, 18.0), 'cr': (2.6, 12.0), 'cs': (4.2, 13.0), 'ec': (0.8, 12.0), 'em': (2.8, 12.0),
    'ls': (2.5, 12.0), 'nc': (2.6, 12.0), 'ne': (2.3, 12.0), 'oc': (5.5, 17.0), 'on': (6.7, 21.0), 'sn': (4.2, 13.0),
    'so': (8.4, 26.0), 'tt': (3.9, 12.0), 'ut': (2.0, 12.0), 'ws': (5.4, 17.0)}
for v, (q, dhi) in MSB.items():
    for f in (1, 2, 3) if v in ('nc', 'on', 'sn', 'tt') else (1,):
        CASES[f'{v}_msb{f}'] = (v, STANDS[v][0], kw('MORTMSB', q, -4.0, 0.5, 1.0, dhi, float(f)))
TABLE = {'bc': 'FVS_TreeList_Metric', 'on': 'FVS_TreeList_East_Metric'}   # else FVS_TreeList

def key_text(stand, cards):
    return (f'STDIDENT\n{stand}\nDATABASE\nDSNout\n@OUT@\nDSNin\n@DB@\nStandSQL\n'
            "SELECT * FROM FVS_STANDINIT_COND WHERE STAND_CN = '%StandID%'\nEndSQL\nTreeSQL\n"
            "SELECT * FROM FVS_TREEINIT_COND WHERE STAND_CN = '%StandID%'\nEndSQL\nEND\nNUMCYCLE         5.0\n" + cards +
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
    lines = []
    for case, (v, st, cards) in sorted(CASES.items()):
        if only and not case.startswith(only): continue
        txt = key_text(st, cards)
        open(os.path.join(here, f'{case}.key.in'), 'w').write(txt)
        with tempfile.TemporaryDirectory(dir='/dev/shm') as td:
            shutil.copy(os.path.join(here, '..', 'tiered', v, 'stands.db'), os.path.join(td, 'stands.db'))
            open(os.path.join(td, f'{case}.key'), 'w').write(txt.replace('@DB@', 'stands.db').replace('@OUT@', f'{case}.out.db'))
            subprocess.run(f'ulimit -c 0; ulimit -f 200000; timeout 600 {os.path.join(ORA, f"FVS{v}_up")} --keywordfile={case}.key', shell=True,
                           cwd=td, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            shutil.copy(os.path.join(td, f'{case}.sum'), os.path.join(here, f'{case}.sum.save'))
            if os.environ.get('KEEP'): shutil.copytree(td, os.path.join(os.environ['KEEP'], case), dirs_exist_ok=True)
            c = sqlite3.connect(os.path.join(td, f'{case}.out.db'))
            t = TABLE.get(v, 'FVS_TreeList')
            lines.append(f'{case} {t} {table_hash(c, t, "Year,TreeIndex")}')
    if not only: open(os.path.join(here, 'tables.sha256'), 'w').write('\n'.join(lines) + '\n')
    print('\n'.join(lines))
