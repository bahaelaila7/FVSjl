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
test/integration/test_legacyvol.jl hashes FVSjl alike.
The values are those of the repaired reference (test/harness/sweep/reference; pass a folder with its programs as FVS<v>_up): nvel_honer_species_row
changes the DVE equations of CS, LS and NE, unapplied_cwcalc_knobcone the crown widths of CA, PN and WC."""
import fnmatch, hashlib, os, re, sqlite3, struct, subprocess, sys, tempfile, shutil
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
        'wc_eb10': ('wc', 'wc603ra', BFV('10.0'), '/workspace/.fvsup/tmp/volbf1225/FVSwc_vol'),
        # a legacy cubic leaves VEQNNC blank ⇒ NATCRS's board section runs its own call (BFPFLG 0), whose logs ECVOL prices
        'sn_ec0': ('sn', 'sn', VOL('0.0'), None), 'ne_ec0': ('ne', 'ne', VOL('0.0'), None)}
# METHB 9: TVOL(10) board feet, but ECVOL still prices the Scribner LOGVOL(1,.) of the board call (fvsvol.f:499)
ECON.update({f'{v}_eb9': (v, v, BFV('9.0'), None) for v in ('ie', 'bm', 'nc', 'so', 'sn', 'ne')})
ECON['ak_eb9'] = ('ak', 'ak713ra', BFV('9.0'), None)
# METHC 10: ECVOL prices NVBC's logs (blank ECOREG ⇒ the nvbeqdef.f guard)
ECON.update({f'{v}_ec10': (v, v, VOL('10.0'), f'/workspace/.fvsup/tmp/volbf1225/FVS{v}_vol') for v in ('ie', 'sn', 'ne')})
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
# AK Bruce & DeMars (fvsbrucedemars.f); stock FVSak dies in fvsoldgro.f on it (docs/patches/livecrash_ak_fvsoldgro_underflow.patch)
FFE['ak_f5'] = ('ak', STANDS['ak'], VOL('5.0'))
# ak_f5x: the same trees re-sized (D 2-39", H 41-190 ft, every 4th tree 8-17 ft) with an 8" top: FSTGRO's zero floor on short
# fat trees, PROF1's on the profile's negative stretch, and up to 10 steps of the height search
FFE['ak_f5x'] = ('ak', STANDS['ak'], VOL('5.0') + kw('VOLUME', '', 'ALL', '', '8.0'))
FFE_ORA = dict.fromkeys(('ak_f5', 'ak_f5x'), '/workspace/.fvsup/tmp/volbf1225/FVSak_vol')
FFE['cr_f5df'] = ('cr', '471654338489998', VOL('5.0'))
DERIVED_DB = {'ak_f5x': ('UPDATE FVS_TREEINIT_COND SET DIAMETER = 2 + (rowid * 7) % 38, '
                         'HT = CASE WHEN rowid % 4 = 0 THEN 8 + rowid % 10 WHEN (rowid * 7) % 38 < 7 THEN 20 + rowid % 20 ELSE 41 + (rowid * 13) % 150 END, HTTOPK = NULL, TREE_COUNT = 2',),
              'cr_f5df': ("UPDATE FVS_TREEINIT_COND SET SPECIES = CASE WHEN TREE_ID % 2 = 0 THEN '202' ELSE '122' END",)}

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

# ---- VOLEQNUM (vbase/initre.f option 130: VEQNNC = field 2, VEQNNB = field 3) ----------------------------------------
# One synthetic stand per case (vq_db): every species of the case carries 10 trees (VQ_SZ, the last one top-killed at 70 %
# of its height) and one VOLEQNUM card. Equation numbers come from the VOLEQDEF lists of src/engine/nvel_voleq_valid.jl
# (every number valid for the forest's region that has an FVSjl kernel). voleqnum_cases.txt (written here, read by
# test_legacyvol.jl, which builds the same DB and key) has one case per line, tab-separated:
#   case, variant, LOCATION, cycles, species, cards before DATABASE, cards, cards after TREELIST[, SET list of the stand row]
# with cards joined by ';' and their 10-column fields by '|' (a card without '|' is verbatim).
#   <v>_<loc>_<k>x  chunk k: cubic equation k, a DIFFERENT board equation (odd k: 1" merch DBH, 3"/5" tops)
#   <v>_<loc>_<k>a  the same equation in both fields (regions 8/9: BFPFLG = 1, fvsvol.f:245-251)
#   <v>_<loc>_0c/0b cubic only / board only;  <v>_<loc>_y*  keyword semantics (VQ_Y)
#   <v>_<loc>_n*    no volume card (NOCARD, nocard_cases)
#   <v>_<loc>_m*    VOLUME METHC 10 (VEQNNC = NVBEQDEF, sitset.f): every species of the variant over M10's ecoregions and states
# Oracles: VQ_ORA[v] is a private strict build whose guards act only where the stock program traps
# (docs/patches/livecrash_nvel_{r10hts_rh_cap,r10tapo_ff_underflow,r1allen_dtrunc,r10hts_cedar_search,hahn_top,r8clark_old,
# r8vol1_table,r2oldv_aspen_top}.patch and livecrash_nvbeqdef_raw_ecoreg.patch). SN's main program traps no underflow (the 8g8CLKE taper powers
# underflow near the tip).
VQ_SZ = [(23, 14), (46, 28), (64, 33), (87, 52), (118, 61), (153, 88), (214, 97), (296, 131), (417, 163), (132, 70)]
VQ_SZON = [(51, 5), (99, 8), (122, 10), (158, 13), (201, 15), (262, 19), (343, 23), (455, 27), (648, 33), (305, 20)]     # cm / m
VQ_P = '/workspace/.fvsup/tmp/volbf1225'
VQ_ORA = {v: f'{VQ_P}/FVS{v}_vol' for v in ('ak', 'ec', 'wc', 'ie', 'em', 'kt', 'sn', 'cs', 'ls', 'ne', 'pn', 'cr', 'ca', 'on')}
VQ_ORA['ak'] = '/workspace/.fvsup/tmp/volrest1225/FVSak_vol'
# ... and with the JB2 and Honer maple repairs (livecrash_nvel_jb2_dib_unset.patch, livecrash_nvel_honer_maples.patch): build_vol.sh there.
# ie, em, kt and ci: that patch as it is now, with the grand fir's coefficients for 100JB2W019
VQ_ORA.update({v: f'/workspace/.fvsup/tmp/rep1228/FVS{v}_vol' for v in ('ie', 'em', 'kt', 'ci', 'cs', 'ls', 'ne', 'sn')})
VQ_ORA.update({v: f'/workspace/.fvsup/tmp/ins1228/FVS{v}_vol' for v in ('ie', 'em', 'kt', 'ci')})
# VQ_REF=<folder with FVS<v>_up>: all cases from it instead of the private builds. Since 0.4.4 the values are those of the repaired reference
# (test/harness/sweep/reference), which has the guards named above, too.
if os.environ.get('VQ_REF'):
    VQ_ORA = {v: f"{os.environ['VQ_REF']}/FVS{v}_up" for v in 'ak bc bm ca ci cr cs ec em ie kt ls nc ne oc on op pn sn so tt ut wc ws'.split()}
if os.environ.get('VQ_REF') or len(sys.argv) > 1:       # a folder given is the one used, also for the cases with a program of their own
    ECON = {k: x[:3] + (None,) for k, x in ECON.items()}; FFE_ORA = {}
# stock regent.f traps on the unrealistic sizes of these species' synthetic trees
VQ_SKIP = {'ut': 'PI WJ GO PM RM UJ GB NC FC MC BI BE OH OS'.split(), 'tt': 'PM UJ RM BI MM NC MC OH OS'.split()}
# (variant, LOCATION, region, all chunks?)
VQ_CFG = [('ie', 113, 1, True), ('em', 108, 1, False), ('kt', 113, 1, False), ('cr', 206, 2, True), ('cr', 305, 3, True),
          ('ut', 407, 4, True), ('ci', 402, 4, False), ('tt', 403, 4, False), ('nc', 505, 5, True), ('ca', 506, 5, False),
          ('so', 509, 5, False), ('ws', 511, 5, False), ('pn', 609, 6, True), ('ie', 621, 6, False), ('ec', 608, 6, False),
          ('bm', 614, 6, False), ('wc', 603, 6, False), ('so', 601, 6, False), ('ca', 610, 6, False), ('oc', 611, 6, False),
          ('op', 609, 6, False), ('oc', 712, 7, True), ('op', 708, 7, False), ('sn', 80804, 8, True), ('sn', 80104, 8, False),
          ('cs', 905, 9, True), ('ls', 902, 9, False), ('ls', 924, 9, False), ('ne', 919, 9, True), ('ak', 1005, 10, True),
          ('ak', 1004, 10, False), ('ak', 703, 10, False)]

# Equation families ported after the chunk cases above were laid out: their own cases <v>_<loc>_f<family><k><m> (vq_ported keeps
# them out of the chunks, so those stay as they are), {region: equations}. m: x = cubic and another board equation, y = the same
# equations the other way round with 9"/8" (cubic) and 9"/8" (board) minima and tops, e = FFE.
FC1 = 'VOLUME||ALL||||1.0'
TRF6 = '202 122 263 242 019 011 094 098 108 264 073 211 351 746 747 998 015 081'.split()
DVE9 = ('925:012,095,129,105,261,318,375,531,541,802,833,746 907:316 908:833 911:746,129 912:129 921:541 101:375,999,129 102:746 '
        '105:129,541 106:746,129 200:746,823 201:746 202:823 210:746,823 300:746,314 301:800,999 A00:095,746 A01:094,920 A02:375 '
        'B00:129 B01:541 B02:131 C00:012,095,105,129,241,261,316,371,375,531,541,746,762,802,999 C01:316 I00:129,541 000:129 XYZ:541 '
        '500:541 CU0:129 801:131,802 805:129 812:541 817:837 822:621 827:110 832:318,970 833:541 880:541 800:129 806:972 809:261 '
        '813:095 830:830 819:999 825:833')
CLK8 = ('131:4 131:7 131:8 802:4 802:9 802:8 110:7 621:9 221:4 541:9 121:7 318:4 128:8 837:9 107:7 611:8 111:4 531:9 115:7 833:4 '
        '126:8 806:9 132:7 970:4 129:7 652:9 222:8 822:4 261:7 813:9 123:4 316:8 100:7 330:9 802:7 131:9 828:4 400:9 261:9 460:8 '
        '544:4 694:9 197:4 827:8 901:9 950:4 731:9 835:8')
VQ_FAM = {
    'beh': {1: ['632BEHW202', '632BEHW122', '632BEHW073', '632BEHW017'],
            6: ['632BEHW202', '628BEHW202', '632BEHW122', '628BEHW122', '632BEHW263', '628BEHW263', '632BEHW098', '628BEHW108'],
            7: ['632BEHW202', '632BEHW122', '632BEHW263', '632BEHW081']},
    'trf': {5: [f'5{l}TRFW{x}' for x in '202 122 117 015 021 081 108 060'.split() for l in (16, 32)] + ['616TRFW211'],
            6: [f'6{l}TRFW{x}' for x in TRF6 for l in (32, 16)]},
    'wo2': {5: [f'532WO2W{x}' for x in '202 122 117 015 020 081 116 108 211'.split()]},
    'sn2': {5: ['H00SN2W301', 'H00SN2W510', 'H00SN2W671', 'H01SN2W510']},
    'jb2': {1: [f'100JB2W{x}' for x in '202 108 122 119 073 017'.split()]},
    'hon': {9: ['C00DVEE318', 'C00DVEE315', 'C01DVEE318', 'C02DVEE315']},
    'cz': {2: ['200CZ2W202', '200CZ2W122', '200CZ2W093', '200CZ2W108', '203CZ2W122', '200CZ2W746', '200CZ2W019', '200CZ2W015',
               '200CZ3W202', '203CZ3W122']},
    'ak': {10: ['A00FW2W042', 'A00FW2W098', 'A00FW2W242', 'A00FW2W260', 'A02F32W042', 'A02F32W098', 'A02F32W242', 'A02F32W260',
                'A02F32W263', 'A02FW2W098', 'A02FW2W260', 'A16CURW260', 'A16DEMW042', 'A16DEMW098', 'A16DEMW242', 'A32CURW000',
                'A32DEMW042', 'A32DEMW098', 'A32DEMW242', 'A61DEMW042', 'A61DEMW098', 'A61DEMW242']},
    'dve': {9: [f'{a}DVEE{x}' for a, y in (l.split(':') for l in DVE9.split()) for x in y.split(',')]},
    'clk': {8: [f'8{i % 7 + 1}{q}CLKE{x}' for i, (x, q) in enumerate(l.split(':') for l in CLK8.split())]}}
VQ_FAM_FFE = {('cs', 'dve'), ('ls', 'dve'), ('sn', 'clk'), ('ie', 'beh'), ('wc', 'beh'), ('wc', 'trf'), ('ca', 'trf'), ('nc', 'wo2'), ('cr', 'cz'), ('ak', 'ak'), ('ie', 'jb2'), ('ls', 'hon')}

def fam_cases(spec):
    out = []
    for v, loc, reg, _ in VQ_CFG:
        for fam, regs in VQ_FAM.items():
            regs_ = [reg] + ([6, 5] if (v, reg) == ('oc', 7) else [])      # OC/BLM accepts the numbers of regions 6 and 5 too
            e = [x for r in regs_ for x in regs.get(r, ())]
            if not e: continue
            sp = spec(v, loc); n = len(e); m = min(len(sp), 24)
            for k in range((n + m - 1) // m):
                ch = [e[(k * m + i) % n] for i in range(m)]
                q = [e[(k * m + i + n // 2 + 1) % n] for i in range(m)]
                eq = lambda a, b: [VE(sp[i], a[i], b[i]) for i in range(m)]
                add = lambda t, cs, ffe=0: out.append((f'{v}_{loc}_f{fam}{k}{t}', v, loc, 3 if ffe else 1, ' '.join(sp[:m]), '', ';'.join(cs), VQ_FFE if ffe else '', ''))
                add('x', eq(ch, q))
                if k == 0: add('y', ['VOLUME||ALL|9.0|8.0', 'BFVOLUME||ALL|9.0|8.0'] + ([FC1] if fam == 'sn2' else []) + eq(q, ch))
                if k == 0 and (v, fam) in VQ_FAM_FFE: add('e', eq(ch, q), 1)
    return out

def vq_ported(e):
    m = e[3:6]
    if m in ('JB2', 'CZ2', 'CZ3', 'TRF', 'SN2') or e[:6] in ('628BEH', '632BEH', '532WO2'): return False
    if m == 'CLK' and e[0] == '8' and e[2] != '1': return False
    if e[0] == 'A' and (m == 'FW2' or e[:6] == 'A02F32' or e in ('A16CURW260', 'A32CURW000') or
                        (m == 'DEM' and e[:3] not in ('A01', 'A02'))): return False
    return True

def vq_equations():
    src = open(os.path.join(here, '..', '..', '..', 'src', 'engine', 'nvel_voleq_valid.jl')).read()
    t = {m.group(1): sorted(re.findall(r'"([^"]+)"', m.group(2)))
         for m in re.finditer(r'const _VOLEQ_R(\w+) = Set\{String\}\(\((.*?)\)\)', src, re.S)}
    r = {k: t[str(k)] + x for k, x in ((1, ['616BEHW202', 'B00BEHW202']), (2, []), (3, []), (4, []), (5, []),
                                      (6, ['616BEHW202']), (7, ['616BEHW202']), (10, []))}
    r[8] = [f'8{g}1CLKE{s}' for i, s in enumerate(t['8SP']) for g in (i % 7 + 1, (i + 3) % 7 + 1)]
    r[9] = ['900CLKE' + s for s in t['9SP']] + [f'90{i % 7}DVEE{s}' for i, s in enumerate(t['9SP'])]
    return {k: [e for e in x if vq_ported(e)] for k, x in r.items()}

VE = lambda sp, c='', b='': f'VOLEQNUM|{sp}|{c}|{b}'
VM = lambda m: f'VOLUME||ALL|||||{m}'
VB = lambda m: f'BFVOLUME||ALL|||||{m}'
VQ_FFE = 'FMIN;SNAGSUM;CARBREPT;END;DATABASE;SNAGSUDB;CARBREDB;END'
# keyword semantics: (variant, LOCATION, cards before DATABASE [KODFOR unknown], cards, FFE?)
CLKM = [VE('LP', '814CLKE131', '811CLKE131'), VE('WO', '811CLKE802', '819CLKE802'), VE('RM', '814CLKE316', '811CLKE316'),
        VE('SP', '', '818CLKE110'), VE('SM', '818CLKE318'), VE('YP', '819CLKE621', '814CLKE621')]
VQ_Y = {
    # TOTHT (r8vol2.f:889-893) sets VOLS's H to 47.49 on trees thinner than the 7- or 9-inch class top, 47.5-57 ft tall, whose form
    # class is low: such trees whole and top-killed, board standard 5 in. WO both numbers, SK cubic only, BO board only, CO and SO
    # legacy board, PO softwood top, HI top-killed under DBHMIN (FMSVOL's floor)
    'sn_80804_y_thin': ('sn', 80804, [], [VE('WO', '819CLKE813', '819CLKE813'), VE('SK', '819CLKE813'), VE('BO', '', '819CLKE813'), VE('CO', '819CLKE541'),
                                          VE('PO', '817CLKE541', '819CLKE813'), VE('HI', '819CLKE541'), 'VOLUME||HI|9', 'BFVOLUME||ALL|5|5', 'BFVOLUME||CO|5|5|||1'], 1,
                        'WO^ SK^ BO^ WO+ WO+^ SK+ SK+^ BO+ BO+^ CO+ CO+^ PO+ PO+^ HI+ HI+^'),
    'cs_905_y_thin': ('cs', 905, [], [VE('WO', '801DVEE813', '801DVEE813'), VE('SK', '801DVEE813'), VE('BO', '', '801DVEE813'), VE('SO', '801DVEE541'),
                                      'BFVOLUME||ALL|5|5', 'BFVOLUME||SO|5|5|||1'], 0, 'WO^ SK^ BO^ WO SK WO+ WO+^ SK+ SK+^ BO+ BO+^ SO+ SO+^'),
    'cs_905_y_thinv': ('cs', 905, [], ['FIAVBC', VE('WO', '', '801DVEE813'), VE('SK', '', '801DVEE541'), 'BFVOLUME||ALL|5|5'], 1, 'WO^ SK^ WO SK WO+ WO+^ SK+ SK+^'),
    'ie_113_y_all': ('ie', 113, [], [VE('', '101DVEW202', '102DVEW202')], 0),
    'ie_113_y_allc': ('ie', 113, [], [VE('0', '102DVEW122')], 0),
    'ie_113_y_grp': ('ie', 113, [], ['SPGROUP|MYGRP', 'DF WL PP', VE('MYGRP', '101DVEW119', '102DVEW122')], 0),
    'ie_113_y_inv': ('ie', 113, [], [VE('DF', 'XXXFW2W202', '102DVEW202'), VE('WL', '101DVEW073', 'F05FW2W202'),
                                     VE('PP', '203FW2W122', '203FW2W122'), VE('ZZ', '101DVEW202', '101DVEW202')], 0),
    'ie_113_y_ovr': ('ie', 113, [], [VE('', '101DVEW202', '102DVEW202'), VE('DF', 'XXXFW2W202'), VE('WL', '102DVEW073'),
                                     VE('PP', '', '101DVEW122')], 0),
    'ie_113_y_pre': ('ie', 113, [VE('DF', 'F05FW2W202', '102DVEW202'), VE('WL', '101DVEW073', 'F05FW2W202'),
                                 VE('PP', '203FW2W122', 'F05FW2W202'), VE('GF', 'I00FW2W260', 'F05FW2W242')], [], 0),
    'ie_113_y_leg': ('ie', 113, [], [VM('0.0'), VE('DF', '101DVEW202', '102DVEW202'), VE('WL', '', '102DVEW073'),
                                     VE('PP', '101DVEW122')], 0),
    'ie_113_y_legb': ('ie', 113, [], [VB('10.0'), VE('DF', '101DVEW202', '102DVEW202'), VE('WL', '', '102DVEW073'),
                                      VE('PP', '101DVEW122')], 0),
    'ie_113_y_leg2': ('ie', 113, [], [VM('0.0'), VB('5.0'), VE('DF', '101DVEW202', '102DVEW202')], 0),
    'ie_113_y_ffe': ('ie', 113, [], [VE('DF', '102DVEW202', '102DVEW202'), VE('WL', '101DVEW073'), VE('PP', '', '101DVEW122')], 1),
    'ie_113_y_then': ('ie', 113, [], ['IF', 'YEAR GT 0', 'THEN', VE('DF', '101DVEW202', '102DVEW202'), 'ENDIF'], 0),
    # JB2: a 1" board top, where the squared diameter near the tip is negative (r1tap.f:252); METHB 9; the default region 1 with a forest of
    # another region read later (mrules.f takes the log rules from the forest's region); CI's one forest of region 1
    'ie_113_y_jb2t': ('ie', 113, [], ['BFVOLUME||ALL|1.0|1.0', VE('', '100JB2W108', '100JB2W202')], 0),
    'ie_113_y_jb29': ('ie', 113, [], [VB('9.0'), VE('', '100JB2W122', '100JB2W073')], 0),
    'ie_113_y_jb19': ('ie', 113, [], [VE('AF', '100JB2W019', '100JB2W019'), VE('DF', '100JB2W202', '100JB2W019')], 0),   # the grand fir's coefficients
    'em_108_y_jb19': ('em', 108, [], [VE('AF', '100JB2W019', '100JB2W019')], 0),
    'kt_113_y_jb19': ('kt', 113, [], [VE('AF', '100JB2W019', '100JB2W019')], 0),
    'ci_117_y_jb19': ('ci', 117, [], [VE('AF', '100JB2W019', '100JB2W019')], 0),
    'ie_621_y_jb2p': ('ie', 621, [VE('', '100JB2W119', '100JB2W108')], [], 0),
    'ci_117_y_jb2': ('ci', 117, [], [VE('DF', '100JB2W202', '100JB2W202'), VE('PP', '100JB2W122', '100JB2W108'), VE('LP', '100JB2W108')], 1),
    'cr_206_y_pre': ('cr', 206, [VE('DF', '300DVEW202', '200FW2W202'), VE('PP', '200FW2W122', '300DVEW122'),
                                 VE('ES', '407FW2W093', '300DVEW093')], [], 0),
    'cr_206_y_ffe': ('cr', 206, [], [VE('DF', '200DVEW202', '200DVEW202'), VE('PP', '', '203DVEW122'), VE('ES', '407FW2W093')], 1),
    'ca_610_y_pre': ('ca', 610, [VE('DF', 'F05FW2W202', '500DVEW202'), VE('PP', '500WO2W122', '616BEHW122'),
                                 VE('WF', 'F05FW2W242', 'F05FW2W242')], [], 0),
    'nc_505_y_pre': ('nc', 505, [VE('DF', 'F05FW2W202', '500DVEW202'), VE('SP', '500WO2W117', '616BEHW117')], [], 0),
    'so_601_y_pre': ('so', 601, [VE('DF', 'F05FW2W202', '500WO2W202'), VE('PP', '500WO2W122', '616BEHW122')], [], 0),
    'oc_712_y_pre': ('oc', 712, [VE('DF', 'B00BEHW202', 'F05FW2W202'), VE('PP', '500WO2W122', 'B00BEHW122'),
                                 VE('SP', '500WO2W117', '500WO2W117'), VE('IC', 'F05FW2W242', 'B00BEHW081')], [], 0),
    'op_708_y_pre': ('op', 708, [VE('DF', 'B00BEHW202', 'F05FW2W202'), VE('WH', 'F05FW2W242', 'B00BEHW242')], [], 0),
    'ak_1005_y_ffe': ('ak', 1005, [], [VE('SS', 'A00DVEW094', 'A01DEMW000'), VE('WH', 'A02DEMW000')], 1),
    'ak_1005_y_ffe5': ('ak', 1005, [], [VM('5.0')], 1),
    'ak_1004_y_ffe5': ('ak', 1004, [], ['VOLUME||ALL|6.0|5.0|0.5||5.0'], 1),
    'ak_1005_y_pre': ('ak', 1005, [VE('SS', 'A00DVEW094', 'A01DEMW000'), VE('WH', 'A02DEMW000')], [], 0),
    'wc_603_y_ffe': ('wc', 603, [], [VE('DF', '616BEHW202', '616BEHW202'), VE('WH', '', 'F03FW2W242'), VE('RC', 'F03FW2W242')], 1),
    'bm_614_y_leg': ('bm', 614, [], [VM('0.0'), VE('DF', '616BEHW202', '616BEHW202'), VE('PP', '616BEHW122')], 0),
    'nc_505_y_legb': ('nc', 505, [], [VB('5.0'), VE('DF', '500DVEW202', '500WO2W202'), VE('SP', '', '500WO2W117')], 0),
    'sn_80804_y_all': ('sn', 80804, [], [VE('', '811CLKE131')], 0),
    'sn_80804_y_allb': ('sn', 80804, [], [VE('', '', '821CLKE802')], 0),
    'sn_80804_y_inv': ('sn', 80804, [], [VE('LP', '899CLKE131', '831CLKE131'), VE('WO', '811CLKE802', '900CLKE802'), VE('RM', 'XXX')], 0),
    'sn_80804_y_pre': ('sn', 80804, [VE('LP', '811CLKE131', '831CLKE110'), VE('WO', '831CLKE802')], [], 0),
    'sn_80804_y_ffe': ('sn', 80804, [], [VE('LP', '811CLKE110', '831CLKE110'), VE('WO', '831CLKE300')], 1),
    'sn_80804_y_leg': ('sn', 80804, [], [VM('0.0'), VE('LP', '811CLKE110', '831CLKE110'), VE('WO', '831CLKE300')], 0),
    # the old Region-8 Clark top codes next to the default one, in one field or the other
    **{f'sn_{l}_y_clk{t}': ('sn', l, [], c + CLKM, e) for l, t, c, e in ((80804, 'm', [], 0), (80104, 'm', [], 0), (80104, 'b', [VB('9.0')], 0), (80804, 'e', [], 1))},
    'sn_905_y_dve': ('sn', 905, [], [VE('LP', '803DVEE131', '808DVEE131'), VE('SP', '900CLKE129', '814DVEE110'), VE('RM', '925DVEE316', '911DVEE316'),
                                     VE('WO', 'C00DVEE802', '912DVEE802'), VE('SM', 'I00DVEE318', '900CLKE318'), VE('YP', '801DVEE621', '801DVEE621')], 1),
    'ne_919_y_all': ('ne', 919, [], [VE('', '900CLKE129')], 0),
    'ne_919_y_allb': ('ne', 919, [], [VE('', '', '900CLKE833')], 0),
    'ne_919_y_dve': ('ne', 919, [], [VE('', '900DVEE129', '900CLKE129')], 0),
    'ne_919_y_pre': ('ne', 919, [VE('RM', '900CLKE129', '901DVEE318'), VE('WP', '901DVEE129', '900CLKE261')], [], 0),
    # a sawtimber top that leaves < 10 ft of product: FMSVOL (IT = -1) has no "10 ft of product" rule in the cubic call
    'sn_80804_y_ffe10': ('sn', 80804, [], ['VOLUME||ALL||||||9.0|8.5'], 1),
    'sn_80804_y_ffe10b': ('sn', 80804, [], ['VOLUME||ALL||||||9.0|8.5', 'BFVOLUME||ALL|9.0|8.5'], 1),
    'sn_80804_y_ffe10c': ('sn', 80804, [], ['VOLUME||ALL||||||9.0|7.0', 'BFVOLUME||ALL|9.0|9.0'], 1),   # ... the board call has
    # MSTEM (r2oldv.f:31, r4d2h.f:56): a form class of 1 is a single stem
    'cr_206_y_ms': ('cr', 206, [], [FC1] + [VE(x, f'200DVEW{e}') for x, e in zip(('SF', 'DF', 'GF', 'WF'), ('065', '069', '106', '475'))], 0),
    'ut_407_y_ms': ('ut', 407, [], [FC1] + [VE(x, f'400DVEW{e}') for x, e in zip(('WB', 'LM', 'DF', 'WF'), ('065', '069', '106', '475'))], 0),
    # ... and the default equations, FFE included (sixth element: the species)
    'cr_206_y_msd': ('cr', 206, [], [FC1], 1, 'PI UJ GO SO RM OJ PM DF'),
    'ut_407_y_msd': ('ut', 407, [], [FC1], 1, 'PI WJ GO PM RM UJ MC DF'), 'tt_403_y_msd': ('tt', 403, [], [FC1], 1, 'PM UJ RM MC DF'),
    'ci_402_y_msd': ('ci', 402, [], [FC1], 1, 'PY WJ MC CW DF'), 'ie_113_y_msd': ('ie', 113, [], [FC1], 1, 'PM RM AS CO MM PB OH DF'),
    'em_108_y_msd': ('em', 108, [], [FC1], 1, 'RM GA AS CW BA PW NC PB OH DF'),
    # VOL(10) of the BLM and NSVB default equations; R8's 10-ft rule zeroes TVOL(2), not TVOL(10)
    **{f'{v}_{l}_y_b9': (v, l, [], [VB('9.0')], 0) for v, l in (('cr', 305), ('oc', 712), ('op', 708))},
    'sn_80804_y_b910': ('sn', 80804, [], [VB('9.0'), 'VOLUME||ALL||||||9.0|8.5'], 0),
    'sn_80804_y_b910b': ('sn', 80804, [], [VB('9.0'), 'VOLUME||ALL||||||9.0|8.5', 'BFVOLUME||ALL|9.0|8.5'], 0),
    'sn_80804_y_b910c': ('sn', 80804, [], [VB('9.0'), 'VOLUME||ALL||||||9.0|8.5', 'BFVOLUME||ALL|9.0|8.4'], 0),
    'so_701_y_r5': ('so', 701, ['STDINFO|701', VE('DF', '500DVEW060', '500WO2W117'), VE('PP', '500WO2W202')], [], 0),   # initre.f IRDUM = 5
    # GETFCLASS (r6vol.f:205-250): the decade steps of the form class; R1KEMP's KLASS (dead, dead LP, board call);
    # R1ALLENB's 6" minimum for LP and its 8" top; R2OLDV's 8" top
    'em_108_y_fc': ('em', 108, [], [VE('DF', '616BEHW202', '616BEHW202')], 0, 'DF DF DF DF DF DF DF'),
    'ie_113_y_kemp': ('ie', 113, [], ['BFVOLUME||ALL|1.0|1.0'] + [VE(x, f'102DVEW{e}', f'102DVEW{e}') for x, e in (('LP', 108), ('DF', 202), ('PP', 122))], 0,
                      'LP* LP^ DF* DF^ PP* PP^'),
    **{f'ie_113_y_allen{t}': ('ie', 113, [], [f'BFVOLUME||ALL|1.0|{t}.0'] + [VE(x, f'101DVEW{e}', f'101DVEW{e}') for x, e in (('LP', 108), ('DF', 202), ('PP', 122))], 0,
                              'LP LP^ DF DF^ PP PP^') for t in (5, 8)},
    'cr_206_y_r2t8': ('cr', 206, [], ['BFVOLUME||ALL|1.0|8.0'] + [VE(x, f'200DVEW{e}', f'200DVEW{e}') for x, e in (('LP', 108), ('DF', 202), ('PP', 122))], 0,
                      'LP LP^ DF DF^ PP PP^'),
    'sn_905_y_ffe': ('sn', 905, [], [], 1),                    # SN on a region-9 forest: FMSVOL's R9CLARK
    'ne_919_y_ffe': ('ne', 919, [], [VE('RM', '900CLKE129', '901DVEE318'), VE('WP', '901DVEE129', '900CLKE261')], 1),
    'ne_919_y_leg': ('ne', 919, [], [VM('0.0'), VE('RM', '900CLKE129', '901DVEE318'), VE('WP', '901DVEE129')], 0),
    'ne_919_y_m5': ('ne', 919, [], [VM('5.0'), VB('5.0'), VE('RM', '900CLKE129', '901DVEE318'), VE('WP', '901DVEE129')], 0),
    'ls_924_y_grp': ('ls', 924, [], ['SPGROUP|MYGRP', 'RN SM QA', VE('MYGRP', '900CLKE094', '905DVEE094')], 0),
    'cs_905_y_all': ('cs', 905, [], [VE('', '900CLKE802', '900CLKE833')], 0),
    'cs_905_y_ffe': ('cs', 905, [], [VE('WO', '901DVEE802', '900CLKE802'), VE('RO', '', '901DVEE833')], 1)}

# METHC 10 stands: (variant, LOCATION, [(ECOREGION, STATE, STDORGCD), ...]) — species chunk k takes entry k (cycling), odd
# chunks with 1"/3" merch standards. A raw ECOREGION such as 231I or a blank one needs the nvbeqdef.f guard (VQ_ORA).
M10 = [('ie', 113, [('M332Ba', 30, 0), ('M333', 16, 0)]), ('em', 108, [('M332', 30, 0), ('0331', 38, 0)]),
       ('kt', 113, [('M333A', 30, 0), ('M332', 16, 0)]), ('cr', 305, [('313Ar', 4, 0), ('M313', 35, 0), ('', 8, 0), ('331F', 56, 0)]),
       ('cr', 206, [('M331', 8, 0), ('315E', 35, 0)]), ('ut', 407, [('M341', 49, 0), ('0341', 4, 0)]),
       ('ci', 402, [('M332', 16, 0), ('0342', 41, 0)]), ('tt', 403, [('M331', 56, 0), ('0342', 16, 0)]),
       ('nc', 505, [('M261', 6, 0), ('0263', 41, 0)]), ('ca', 506, [('262A', 6, 0), ('M261', 41, 0), ('261A', 6, 0)]),
       ('so', 601, [('M242', 41, 0), ('0342', 6, 0)]), ('ws', 511, [('M261', 6, 0), ('0341', 32, 0)]),
       ('pn', 609, [('242A', 53, 0), ('M242', 41, 0)]), ('ec', 608, [('M242', 53, 0), ('0342', 41, 0)]),
       ('bm', 614, [('M332', 41, 0), ('0342', 53, 0)]), ('wc', 603, [('M242', 41, 0), ('0242', 53, 0)]),
       ('oc', 712, [('M261', 41, 0), ('0261', 6, 0)]), ('op', 708, [('M242', 53, 0), ('0242', 53, 0)]),
       ('ak', 1005, [('M241', 2, 0), ('0133', 2, 0)]),
       ('sn', 80804, [('231I', 45, 0), ('M221', 37, 0), ('', 13, 0), ('0230', 1, 1), ('411A', 12, 0)]),
       ('sn', 905, [('223A', 29, 0)]), ('cs', 905, [('223A', 29, 0), ('251C', 17, 0), ('M220', 18, 0), ('', 17, 0)]),
       ('ls', 902, [('212T', 27, 0), ('222M', 26, 0), ('', 55, 0), ('M210', 38, 0)]),
       ('ne', 919, [('211E', 23, 0), ('M221', 54, 0), ('221D', 42, 0), ('', 36, 0), ('232A', 24, 0)])]
MS = 'VOLUME||ALL|1.0|3.0|||10.0'
E10 = {'ie': 'M332', 'cr': '313A', 'sn': '231I', 'ne': '211E', 'ls': '212T', 'cs': '223A', 'ak': 'M241', 'nc': 'M261', 'oc': 'M261',
       'pn': '242A', 'so': 'M242', 'ci': 'M332', 'bm': 'M332', 'ca': '262A'}
# (cards, FFE?) on the first 24 species, ECOREGION E10
M10_Y = {
    **{f'{v}_{l}_mf': (v, l, [VM('10.0')], 1) for v, l in (('ie', 113), ('cr', 305), ('sn', 80804), ('sn', 905), ('ne', 919), ('ls', 902),
                                                          ('cs', 905), ('ak', 1005), ('nc', 505), ('oc', 712), ('pn', 609), ('so', 601))},
    # VOLEQNUM's equation survives METHC 10 only in ak, bm, ca, ci and ls
    'ie_113_mq': ('ie', 113, [VM('10.0'), VE('DF', '101DVEW202', '102DVEW202'), VE('WL', '101DVEW073')], 0),
    'ci_402_mq': ('ci', 402, [VM('10.0'), VE('DF', '400MATW202', '400MATW202'), VE('PP', '400MATW122')], 0),
    'bm_614_mq': ('bm', 614, [VM('10.0'), VE('DF', '616BEHW202', '616BEHW202'), VE('PP', '616BEHW122')], 0),
    'ca_506_mq': ('ca', 506, [VM('10.0'), VE('DF', '500DVEW202', '500WO2W202'), VE('PP', '500WO2W122')], 0),
    'ak_1005_mq': ('ak', 1005, [VM('10.0'), VE('SS', 'A00DVEW094', 'A01DEMW000'), VE('WH', 'A02DEMW000')], 0),
    'so_601_mq': ('so', 601, [VM('10.0'), VE('DF', 'F05FW2W202', 'F05FW2W202')], 0),
    'ls_902_mq': ('ls', 902, [VM('10.0'), VE('RN', '900CLKE125', '901DVEE125'), VE('SM', '900DVEE318')], 0),
    'ne_919_mq': ('ne', 919, [VM('10.0'), VE('RM', '900CLKE129', '901DVEE318'), VE('WP', '901DVEE129')], 0),
    'sn_80804_mq': ('sn', 80804, [VM('10.0'), VE('LP', '811CLKE110', '831CLKE110'), VE('WO', '831CLKE300')], 0),
    'ie_113_mb9': ('ie', 113, [VM('10.0'), VB('9.0')], 0), 'ie_113_mb10': ('ie', 113, [VM('10.0'), VB('10.0')], 0),
    'sn_80804_mb9': ('sn', 80804, [VM('10.0'), VB('9.0')], 0), 'sn_80804_mb10': ('sn', 80804, [VM('10.0'), VB('10.0')], 0),
    'ne_919_mb9': ('ne', 919, [VM('10.0'), VB('9.0')], 0), 'ne_919_mb5': ('ne', 919, [VM('10.0'), VB('5.0')], 0),
    'ne_919_mb10': ('ne', 919, [VM('10.0'), VB('10.0')], 0),
    'sn_80804_m10': ('sn', 80804, [VM('10.0'), 'VOLUME||ALL|4.0|9.0||||9.0|8.5'], 0),   # a pulp top above the sawtimber one
    'ie_113_msp': ('ie', 113, [VM('10.0').replace('ALL', 'DF')], 0), 'sn_80804_msp': ('sn', 80804, [VM('10.0').replace('ALL', 'LP')], 0)}

# Ontario (canada/on/vols.f): its own dispatch of methods 1, 5, 6, 9 and the CFVOLEQU / BFVOLEQU regressions. The stock
# program dies on METHC 5/6 and METHB 6/9 (docs/patches/livecrash_on_nvel_call_args.patch: the VQ_ORA['on'] build).
ON_SP = [('PJ PS RN PW SW SN BF SB TA CE HE SO CR AB AR CW MV MR CB EW ES ER BY BD MH MB BE AW OW OP OB OC OR BO PN HB').split(),
         ('HP HU PG PT PB BW CH BT WB IW LB NC MM MS MT BB CA BH DF HT ML GB SY CP CC PL WI SS AM').split()]
ON_CF = 'CFVOLEQU||{}|0.0|9.0;       5.0      -1.1     0.005     0.002       0.0       0.0       0.0;       1.0       0.2       0.0    0.0021     0.001       1.5       0.7'
ON_BF = 'BFVOLEQU||{}|1.0|4000.0;     -10.0       0.1     0.001     0.012       0.0       0.0       0.0;     -20.0       0.2       0.0    0.0121     0.001       1.5       0.7'
ON_CF, ON_BF = (x.replace('||', '|') for x in (ON_CF, ON_BF))
ONS = ['VOLUME||ALL|8.0|7.0', 'BFVOLUME||ALL|14.0|11.0|45.0']
ONT = ['VOLUME||ALL|8.0|20.0', 'BFVOLUME||ALL|14.0|9.0']
ONB = ['VOLUME||ALL|25.0|10.0', 'BFVOLUME||ALL|14.0|12.0']           # sawtimber minimum below the pulpwood one
ON_VE = [VE('PJ', '900CLKE105', '900CLKE802'), VE('MH', '900DVEE318', '900CLKE318'), VE('BF', '', '901DVEE012'), VE('OW', '900CLKE802'),
         VE('SW', 'XXX', '900CLKE094'), VE('PW', '901DVEE129', '901DVEE129')]
ON_VD = [VE('PJ', '101DVEE105', '925DVEE802'), VE('MH', '911DVEE318', '911DVEE318'), VE('BF', '925DVEE012', '906DVEE012'),
         VE('SW', '912DVEE094', '921DVEE094'), VE('PW', '801DVEE129', 'C00DVEE129'), VE('OW', 'A00DVEE802', '912DVEE802')]
# Region-8 numbers: R8PREP under method 6, R8VOL under 5. A different cubic and board number passes the merch heights on.
ON_V8 = [VE('PJ', '811DVEE105', '811DVEE105'), VE('MH', '831DVEE316', '851DVEE318'), VE('BF', '811DVEE132', '900CLKE012'),
         VE('SW', '871DVEE131', '841DVEE129'), VE('PW', '900CLKE129', '821DVEE129'), VE('OW', '881DVEE802', '811DVEE802')]
ON_Y = {'q5r': [VM('5.0'), VB('6.0')] + ON_V8, 'q6r': [VM('6.0'), VB('6.0')] + ON_V8, 'q6rs': ONS + [VM('6.0'), VB('6.0')] + ON_V8, 'q5d': [VM('5.0'), VB('6.0')] + ON_VD, 'q6d': [VM('6.0'), VB('6.0')] + ON_VD, 'c0': [VM('0.0')], 'c5': [VM('5.0')], 'c6': [VM('6.0')], 'c9': [VM('9.0')], 'c10': [VM('10.0')], 'b6': [VB('6.0')], 'b9': [VB('9.0')],
        'b5': [VB('5.0')], 'b10': [VB('10.0')], 'c1': [VM('1.0'), ON_CF.format('ALL')], 'b1': [VB('1.0'), ON_BF.format('ALL')],
        'c6b6': [VM('6.0'), VB('6.0')], 'c5b6': [VM('5.0'), VB('6.0')], 'c5b5': [VM('5.0'), VB('5.0')],
        'c6b1': [VM('6.0'), VB('1.0'), ON_BF.format('ALL')], 'c1b9': [VM('1.0'), ON_CF.format('ALL'), VB('9.0')],
        'c5b1': [VM('5.0'), VB('1.0'), ON_BF.format('ALL')], 'c1b1': [VM('1.0'), ON_CF.format('ALL'), VB('1.0'), ON_BF.format('ALL')],
        'b5e': [VB('5.0'), ON_BF.format('ALL')],                      # ls/bfvol.f: a log rule gives 0 whatever the coefficients
        # a pulpwood top above the sawtimber one; a regression above 0 at height 0
        'c5t': ONT + [VM('5.0')], 'c1t': ONT + [VM('1.0'), ON_CF.format('ALL')], 'c1p': [ONS[0], 'BFVOLUME||ALL|14.0|14.0', VM('1.0'), ON_CF.format('ALL').replace('-1.1', ' 1.1')],
        # merch heights over 17.3 ft from one profile in another, slimmer one (r9clark.f DIB17)
        'q6h': ONS + [VM('6.0'), VB('6.0'), VE('PJ', '900CLKE129', '900CLKE833'), VE('SW', '900CLKE071', '900CLKE972')],
        'c5v': [VM('5.0'), 'BFVOLUME||ALL|40.0|25.0', 'BFVOLUME||PJ|60.0|25.0'],
        'q6': [VM('6.0'), VB('6.0')] + ON_VE, 'q5': [VM('5.0'), VB('6.0')] + ON_VE, 'q8': [VB('6.0')] + ON_VE,
        'eqsp': [VM('1.0'), VB('1.0'), 'SPGROUP|MYGRP', 'BF SB BW', ON_CF.format('PJ'), ON_BF.format('MYGRP'), ON_CF.format('MYGRP'),
                 ON_BF.format('ZZ'), ON_BF.format('PT').replace('|1.0|4000.0', '')]}

# No volume card at all (<v>_<loc>_n*): (variant, LOCATION, cycles, FFE?, species). n0-n2 = VQ_NC's species mixes over every variant;
# the others each hold a divergence that the volume cases ran into: PN SS/SP saplings (vwc/smhgdg.f:250 ATAVH) and COMCUP (grincr.f:391),
# OC OH/RW mortality (oc/morts.f:512), CR Gambel oak crown biomass (fmcroww.f:1002, 1014), AK species without an FIA code in FORTYP
# (stkval.f:628) and D > 36 in PROFILE (profile.f:225), and ties of the FFE cover type (PN/WC fmcba.f RDPSRT).
NOCARD = {
    # FFE forest types that test ATAVH and the stocking class (fmsnft.f:75-85, fmcsft.f:70-80): shortleaf pine, post oak and blackjack oak
    **{f'{v}_{l}_nf{k}': (v, l, 3, 1, x) for v, l, k, x in (('sn', 80804, 0, 'SP SP SP SP'), ('sn', 80804, 1, 'PO BJ PO BJ'), ('cs', 905, 0, 'SP SP SP SP'),
                                                            ('cs', 905, 1, 'PO BJ PO BJ'))},
    'wc_603_nall': ('wc', 603, 3, 1, 'SF AF NF YC ES LP JP SP WP PP DF RW RC WH MH BM RA WA PB SF AF YC WP DF'),
    'wc_606_nall': ('wc', 606, 3, 1, 'WH RA PP GF WF RC DF'),
    'pn_609_nall': ('pn', 609, 3, 1, 'SF WF GF AF RF SS NF YC IC ES LP JP SP WP PP DF RW RC WH MH BM RA WA PB'),
    'pn_609_nsap': ('pn', 609, 2, 0, 'SF WF GF AF RF SS NF YC IC ES LP JP SP WP PP DF RW RC WH MH BM RA WA PB'),
    'pn_609_nss': ('pn', 609, 3, 0, 'SS'), 'pn_609_nsp': ('pn', 609, 3, 0, 'SP'),
    'oc_712_nor': ('oc', 712, 3, 0, 'OH RW'), 'oc_712_nro': ('oc', 712, 1, 0, 'RW OH'),
    'cr_206_nwd': ('cr', 206, 3, 1, 'PI UJ GO EM BK SO AJ RM OJ ER PM PD DF'), 'cr_206_ngo': ('cr', 206, 3, 1, 'PI GO EM BK SO'), 'cr_206_ngw': ('cr', 206, 3, 1, ' '.join(['GO'] * 11)),
    **{f'{v}_{l}_nt{k}': (v, l, 2, 1, ' '.join((x.split() * 14)[:14])) for v, l, k, x in (
        ('ak', 1005, 0, 'LS LP MH RA BA WI SF TA BE RC OS PB AS SU'), ('pn', 609, 0, 'SS IC JP PP RC BM PB CW LL PY CH SF AF NF'),
        ('wc', 603, 0, 'SF AF YC LP WP RW MH WA AS WJ KP HT OT GF'), ('oc', 712, 0, 'PC GF DF WB CP SP MP BR OS BL BO BM MA FL'),
        ('ca', 506, 0, 'PC WF DF WB CP SP MP BR OS BL BO BM MA FL'))}}

def nocard_cases(spec):
    out = [(c, v, l, n, sp, '', '', VQ_FFE if ffe else '', '') for c, (v, l, n, ffe, sp) in NOCARD.items()]
    first = {}
    for v, l, _, _ in VQ_CFG: first.setdefault(v, l)
    for v, l in first.items():                                     # 14 species per mix, 12 if the variant has fewer
        sp = spec(v, l); n = len(sp); st = 3 if n % 3 else 2
        for k in range(3):
            ch = list(dict.fromkeys(sp[(k * 5 + st * i) % n] for i in range(min(n, 14)))); m = len(ch)
            ch += [ch[i % m] for i in range(max(12 - m, 0))]
            out.append((f'{v}_{l}_n{k}', v, l, 3, ' '.join(ch), '', '', VQ_FFE, ''))
    # LP and WJ with the same trees, so the same basal area: wc/fmcba.f:432 takes the cover type from RDPSRT's unstable order (WJ)
    out.append(('wc_603_ntie', 'wc', 603, 3, ' '.join(['LP'] * 11 + ['WJ'] * 11), '', '', VQ_FFE, ''))
    # COMPRESS in cycle 2: COMCUP's DENSE moves AVH, BA and RELDEN off the values grincr.f:326-333 saved (ATAVH, ATBA, SDIAC) for REGENT, CROWN
    out += [(f'{v}_{l}_ncp', v, l, 3, ' '.join((list(dict.fromkeys(spec(v, l))) * 12)[:12]), '', 'COMPRESS|2|60|50', '', '') for v, l in first.items()]
    # the same with 10-year cycles: OP's REGENT weights ATAVH by (FINT-5)/FINT (op/regent.f, vwc/smhgdg.f:250)
    out.append(('op_609_ncpt', 'op', 609, 3, ' '.join((list(dict.fromkeys(spec('op', 609))) * 12)[:12]), '', 'TIMEINT|0|10;COMPRESS|2|60|50', '', ''))
    # 120 records to 4 with a Reineke DBH limit of 8 in: the SDI saved before COMPRESS (grincr.f:333) goes to CROWN
    out.append(('wc_603_ncps', 'wc', 603, 3, ' '.join(['DF', 'WH', 'LP'] * 4), '', 'SDIMAX|0|120;SDICALC|8|8;COMPRESS|2|4|50', '', ''))
    # large RW and GS alone: the floor of 0.0001 under their background mortality rate (oc/morts.f:512)
    out.append(('oc_611_nrw', 'oc', 611, 3, 'RW RW GS GS RW GS', '', '', '', ''))
    return out

def on_cases():
    out = []
    for loc in (909, 903):
        for m, cs in ON_Y.items():
            for k in range(2):
                if loc == 903 and (k or m not in ('c5', 'c6b6', 'c1b1', 'c5b6')): continue
                for t, pre in (('', []), ('s', ONS), ('b', ONB)):
                    if t and (m in ('b5e', 'c5t', 'c1t', 'c1p', 'q6h', 'c5v', 'c0', 'c9', 'c10', 'b5', 'b10', 'eqsp', 'q5d', 'q6d', 'q5r', 'q6r', 'q6rs') or k != (t == 'b')): continue
                    out.append((f'on_{loc}_{m}{t}_{k}', 'on', loc, 2, ' '.join(ON_SP[k]), '', ';'.join(pre + cs), '', ''))
    for m in ('c5', 'c6', 'c1', 'q6', 'c0'):
        out.append((f'on_909_{m}_ffe', 'on', 909, 3, ' '.join(ON_SP[0][:24]), '', ';'.join(ON_Y[m]), VQ_FFE, ''))
    out.append(('on_909_def', 'on', 909, 2, ' '.join(ON_SP[0]), '', '', '', ''))
    out.append(('on_909_defb', 'on', 909, 2, ' '.join(ON_SP[0]), '', ';'.join(ONB), '', ''))
    return out

def vq_text(cards):
    return ''.join((kw(*c.split('|')) if '|' in c else c + '\n') for c in cards.split(';')) if cards else ''

def vq_key(case, stand, ncyc, pre, cards, tail):
    return (f'STDIDENT\n{stand}\n' + vq_text(pre) + 'DATABASE\nDSNout\n@OUT@\nDSNin\n@DB@\nStandSQL\n'
            "SELECT * FROM FVS_STANDINIT_COND WHERE STAND_CN = '%StandID%'\nEndSQL\nTreeSQL\n"
            "SELECT * FROM FVS_TREEINIT_COND WHERE STAND_CN = '%StandID%'\nEndSQL\nEND\n" + kw('NUMCYCLE', f'{ncyc}.0') +
            vq_text(cards) + 'DATABASE\nSUMMARY\nTREELIDB\nEND\n' + kw('TREELIST', 0) + vq_text(tail) + 'ECHOSUM\nPROCESS\nSTOP\n')

def vq_db(out, v, loc, species, setl=''):
    """The case's one-stand DB: the tiered stand at LOCATION `loc` (else the first) on one 1-acre plot, 10 trees per species."""
    c = sqlite3.connect(out)
    c.execute(f"ATTACH 'file:{os.path.join(here, '..', 'tiered', v, 'stands.db')}?mode=ro' AS src")
    r = (c.execute('SELECT STAND_CN FROM src.FVS_STANDINIT_COND WHERE LOCATION = ? ORDER BY STAND_CN', (loc,)).fetchone() or
         c.execute('SELECT STAND_CN FROM src.FVS_STANDINIT_COND ORDER BY STAND_CN').fetchone())
    for t in ('FVS_STANDINIT_COND', 'FVS_TREEINIT_COND'):
        sql = c.execute('SELECT sql FROM src.sqlite_master WHERE name = ?', (t,)).fetchone()[0]
        c.execute(sql.replace(t, f'main.{t}', 1))
    c.execute('INSERT INTO main.FVS_STANDINIT_COND SELECT * FROM src.FVS_STANDINIT_COND WHERE STAND_CN = ?', r)
    c.execute('UPDATE main.FVS_STANDINIT_COND SET LOCATION = ?, NUM_PLOTS = 1, INV_PLOT_SIZE = 1, BASAL_AREA_FACTOR = 0, BRK_DBH = 999', (loc,))
    if setl: c.execute('UPDATE main.FVS_STANDINIT_COND SET ' + setl)
    sid = c.execute('SELECT STAND_ID FROM main.FVS_STANDINIT_COND').fetchone()[0]
    sz = VQ_SZON if v == 'on' else VQ_SZ[3:] if v in VQ_SKIP else VQ_SZ
    n = 0
    for i, sp in enumerate(species):            # 'LP*' = dead trees, 'LP^' = every tree top-killed, 'WO+' / 'WO+^' = heights x 1.5
        for k, (d10, h) in enumerate(sz):
            n += 1
            ht = (h * (1000 + 17 * (i % 7)) * (3 if '+' in sp else 2) + 1000) // 2000
            c.execute('INSERT INTO main.FVS_TREEINIT_COND (STAND_CN,STAND_ID,PLOT_ID,TREE_ID,TREE_COUNT,HISTORY,SPECIES,DIAMETER,HT,HTTOPK,CRRATIO) '
                      'VALUES (?,?,1,?,0.3,?,?,?,?,?,45)', (r[0], sid, n, 6 if sp[-1] == '*' else 1, sp.rstrip('*^+'), ((d10 * (1000 + 13 * (i % 11)) + 500) // 1000) / 10.0, ht,
                                                            (ht * 7 + 5) // 10 if k == len(sz) - 1 or sp[-1] == '^' else None))
    c.commit(); c.execute('DETACH src'); c.close()
    return r[0]

def vq_run(case, v, loc, ncyc, species, pre, cards, tail, setl, td):
    cn = vq_db(os.path.join(td, 'stands.db'), v, loc, species, setl)
    open(os.path.join(td, f'{case}.key'), 'w').write(
        vq_key(case, cn, ncyc, pre, cards, tail).replace('@DB@', 'stands.db').replace('@OUT@', f'{case}.out.db'))
    cmd = f'{VQ_ORA.get(v) or os.path.join(ORA, f"FVS{v}_up")} --keywordfile={case}.key'
    r = subprocess.run('ulimit -c 0; timeout 600 ' + cmd, shell=True, cwd=td, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    if v == 'sn' and r.returncode == 136 and os.environ.get('VQ_REF'):      # the powers of the 8g8CLKE taper underflow near the tip: again without this trap
        open(td + '/nu.c', 'w').write('#define _GNU_SOURCE\n#include <dlfcn.h>\nvoid _gfortran_set_fpe(int e) { ((void (*)(int)) dlsym(RTLD_NEXT, "_gfortran_set_fpe"))(e & ~18); }\n')
        subprocess.run(['gcc-16', '-shared', '-fPIC', '-o', 'nu.so', 'nu.c', '-ldl'], cwd=td, check=True); os.remove(os.path.join(td, f'{case}.out.db')); print('no underflow trap:', case)
        r = subprocess.run(f'ulimit -c 0; LD_PRELOAD={td}/nu.so timeout 600 ' + cmd, shell=True, cwd=td, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    return r.returncode, sqlite3.connect(os.path.join(td, f'{case}.out.db'))

def vq_species(v, loc):
    """The variant's species codes (FVS_InvReference of a bare run on one tree of the first tiered stand's species)."""
    with tempfile.TemporaryDirectory() as td:
        _, c = vq_run('sp', v, loc, 1, ['OT' if v in ('kt', 'ie', 'em') else 'DF' if v not in ('sn', 'cs', 'ls', 'ne', 'ak') else 'WH' if v == 'ak' else 'RM'],
                      '', '', '', '', td)
        return [r[0] for r in c.execute('SELECT SpeciesFVS FROM FVS_InvReference ORDER BY rowid') if r[0] not in VQ_SKIP.get(v, ())]

def vq_cases():
    eq = vq_equations(); sps = {}; out = []
    spec = lambda v, loc: sps.get(v) or sps.setdefault(v, vq_species(v, loc))
    small = ['VOLUME||ALL|1.0|3.0', 'BFVOLUME||ALL|1.0|5.0']
    for v, loc, reg, full in VQ_CFG:
        sp = spec(v, loc); e = eq[reg]; n = len(e)
        for q in range(0, n if full else min(n, len(sp)), len(sp)):
            k = q // len(sp); ch = e[q:q + len(sp)]
            add = lambda m, pre, cs: out.append((f'{v}_{loc}_{k}{m}', v, loc, 1, ' '.join(sp[:len(ch)]), '',
                                                 ';'.join(pre + [VE(sp[i], *x) for i, x in enumerate(cs)]), '', ''))
            add('x', small if k % 2 else [], [(a, e[(7 * (q + i) + 3) % n]) for i, a in enumerate(ch)])
            if reg in (8, 9): add('a', [], [(a, a) for a in ch])
            if k == 0 and full:
                add('c', [], [(a, '') for a in ch]); add('b', [], [('', a) for a in ch])
    for case, (v, loc, pre, cards, ffe, *own) in VQ_Y.items():
        out.append((case, v, loc, 3 if ffe else 1, own[0] if own else ' '.join(spec(v, loc)[:24]), ';'.join(pre), ';'.join(cards), VQ_FFE if ffe else '', ''))
    st = lambda e, s, o: f"ECOREGION='{e}',STATE={s},STDORGCD={o}"
    for v, loc, sites in M10:
        sp = spec(v, loc); ch = [sp[q:q + 24] for q in range(0, len(sp), 24)]
        if len(ch[-1]) < 3: ch[-1] += sp[:6]          # the two-species ORGANON stand alone: NOCARD oc_712_nor
        for k in range(max(len(ch), len(sites))):
            out.append((f'{v}_{loc}_m{k}', v, loc, 1, ' '.join(ch[k % len(ch)]), '', MS if k % 2 else VM('10.0'), '', st(*sites[k % len(sites)])))
    for e in ('0230', '', '231I'):                                    # nvbeqdef.f's managed plantation suffix 'P'
        out.append((f'sn_80804_mp{e}', 'sn', 80804, 1, 'LP SA LL SP', '', VM('10.0'), '', st(e, 1, 1)))
    for case, (v, loc, cards, ffe) in M10_Y.items():                  # PN's SS and SP: NOCARD pn_609_n*
        out.append((case, v, loc, 3 if ffe else 1, ' '.join(x for x in spec(v, loc)[:24] if (v, x) not in (('pn', 'SS'), ('pn', 'SP'))), '', ';'.join(cards), VQ_FFE if ffe else '', f"ECOREGION='{E10[v]}'"))
    return sorted(out + nocard_cases(spec) + fam_cases(spec) + on_cases())

def vq_main(only):
    """voleqnum_cases.txt (the full case list) and voleqnum.sha256: per case the oracle's exit status, the SHA-256 of the .sum
    rows and of FVS_TreeList / FVS_InvReference (+ FVS_Carbon / FVS_SnagSum for the FFE cases)."""
    cf, hf = os.path.join(here, 'voleqnum_cases.txt'), os.path.join(here, 'voleqnum.sha256')
    cases = vq_cases()
    open(cf, 'w').write(''.join('\t'.join(map(str, c if c[8] else c[:8])) + '\n' for c in cases))
    old = {l.split()[0]: l.strip() for l in open(hf)} if os.path.exists(hf) else {}
    res = {}
    for c in cases:
        if only and not any(fnmatch.fnmatch(c[0], p + '*') for p in only.split(',')): continue
        with tempfile.TemporaryDirectory() as td:
            rc, db = vq_run(c[0], c[1], c[2], c[3], c[4].split(), *c[5:], td)
            if not os.path.exists(os.path.join(td, f'{c[0]}.sum')): print('STOPPED', c[0], rc); res[c[0]] = f'{c[0]} {rc} stopped'; continue
            rows = [l for l in open(os.path.join(td, f'{c[0]}.sum')).read().split('\n') if re.match(r'(19|20)\d\d ', l)]
            mt = lambda t: {'FVS_TreeList': 'FVS_TreeList_East_Metric', 'FVS_InvReference': 'FVS_InvReference'}.get(t, t + '_Metric') if c[1] == 'on' else t
            tabs = [(mt(t), 'Year,TreeIndex' if t == 'FVS_TreeList' else 'rowid')
                    for t in ('FVS_TreeList', 'FVS_InvReference') + (('FVS_Carbon', 'FVS_SnagSum') if c[7] else ())]
            res[c[0]] = ' '.join([c[0], str(rc), hashlib.sha256(('\n'.join(rows) + '\n').encode()).hexdigest()] + [table_hash(db, *t) for t in tabs])
            if rc not in (0, 10, 20) or len(rows) != c[3] + 1: print('BAD RUN', c[0], rc, len(rows))
            if os.environ.get('KEEP'): shutil.copytree(td, os.path.join(os.environ['KEEP'], c[0]), dirs_exist_ok=True)
        if c[0] in old and old[c[0]] != res[c[0]]: print('CHANGED', c[0])
    keep = {c[0] for c in cases}
    open(hf, 'w').write(''.join((res.get(k) or old[k]) + '\n' for k in sorted(keep) if k in res or k in old))
    print(len(res), 'VOLEQNUM cases')

# SET=kernel: nvel_driver.f (VOLINITNVB alone) over a DBH x height grid that includes the equations' own class limits and top
# diameters; one hash per equation prefix and forest. nvel_kernel.sha256: family region forest prefix last-3-digits rows hash.
# Columns VOL(1), (2), (4), (7), (10), HT1PRD, HT2PRD as hex words (the board feet only where BFPFLG = 1).
KDRV = os.environ.get('KDRV', '/workspace/.fvsup/tmp/rep1228/kd/kdrv1')      # built from nvel_driver.f and the guarded NVEL
KD10 = [9, 10, 23, 36, 40, 41, 47, 50, 51, 59, 60, 61, 69, 70, 76, 83, 90, 91, 96, 104, 110, 118, 130, 149, 160, 177, 200, 210, 211, 236,
        265, 297, 330, 360, 361, 409, 410, 452]
KDVE = ('925 907 908 911 912 921 101 102 105 106 200 201 202 210 300 301 A00 A01 A02 B00 B01 B02 C00 I00 811 821 831 841 851 861 871 '
        '801 835 822 827').split()
KXTRA = {'925': ['299', '834', '998'], 'C00': ['089', '540', '740', '747', '751', '990']}      # table rows VOLEQDEF lets no card reach
def kern_groups():
    src = open(os.path.join(here, '..', '..', '..', 'src', 'engine', 'nvel_voleq_valid.jl')).read()
    sps = lambda n: sorted(re.findall(r'"([^"]+)"', re.search(n + r' = Set\{String\}\(\((.*?)\)\)', src, re.S).group(1)))
    g = []
    for f in ('05', '24', '19'):
        g += [('dve', 9, f, p + 'DVEE', sps('_VOLEQ_R9SP') + KXTRA.get(p, [])) for p in KDVE if f == '05' or p[0] == '8']
    g += [(f'dfc{fc}', 9, '05', 'I00DVEE', ['129']) for fc in (9, 10)]          # the Johnson equation with a form class below / at 10
    for f in ('04', '08'):
        g += [('clk', 8, f, f'8{a}{q}CLKE', sps('_VOLEQ_R8SP')) for a in '1234567' for q in '4789']
    g += [('jb2', 1, f, '100JB2W', ['108', '119', '073', '202', '017', '122']) for f in ('02', '03', '04', '08', '10', '14', '16', '17', '19', '20', '99')]
    g += [('jb2', 6, '21', '100JB2W', ['108', '202'])]
    for fam, reg, f in (('beh', 6, '03'), ('trf', 6, '03'), ('trf', 5, '05'), ('wo2', 5, '05'), ('cz', 2, '06'), ('ak', 10, '04'), ('ak', 10, '05')):
        pre = {}
        for e in VQ_FAM[fam].get(reg, []): pre.setdefault(e[:7], set()).add(e[7:])
        g += [(fam, reg, f, p, sorted(x)) for p, x in sorted(pre.items()) if 'CZ3' not in p]
    return g

big = lambda fam: fam in ('dve', 'clk') or fam[:3] == 'dfc'
def kern_rows(fam, i):                        # the large families take every 4th diameter, from a start that moves with the species
    for d in KD10[i % 4::4] if big(fam) else KD10:
        for h in [17] * (d <= 70) + [8 + d * k // 100 for k in (13,) * (fam == 'jb2') + (26, 36, 47)] + [8 + d * 9 // 10] * (fam == 'clk' and d <= 90):
            if big(fam):
                s = 0.5 if fam == 'clk' else 1.0
                for prod, top, bf, sp, st in (('02', 4.0, 0, 0, s), ('01', 7.6 if d < 90 else 9.0, 1, 1, 1.0), ('01', 9.0, 1, 0, 1.0), ('01', 6.0, 0, 1, 1.0), ('01', 0.0, 1, 1, 1.0)):   # top 0: the equation's own default
                    yield d, h, top, st, prod, bf, sp
            else:
                yield d, h, 4.5, 1.0, '02', 0, 0
                yield d, h, 6.0, 1.0, '01', 1, 0

# Single trees at the kernels' limits, where the grid does not reach: found by comparing each line of the kernels with a changed one.
# Family forest equation DBH height MTOPP MTOPS formclass product BFPFLG SPFLG stump; nvel_points.tsv adds the seven result words.
KPOINTS = [
    ('dve', '05', '101DVEE108', 6.0, 45.0, 0.0, 4.0, 78, '01', 1, 1, 1.0),            # merch cubic below 0 without a top
    ('dve', '05', '101DVEE119', 7.0, 45.0, 0.0, 4.0, 78, '01', 1, 1, 1.0),
    ('dve', '05', '101DVEE119', 7.0, 45.0, 1.0, 4.0, 78, '01', 1, 1, 1.0),            # a top of 1 in
    ('dve', '05', '925DVEE012', 1.0, 1.0, 0.1, 0.0, 78, '01', 1, 1, 1.0),             # Hahn: tops of 0 and 0.1 in
    ('dve', '05', '925DVEE012', 5.0, 1.0, 0.0, 0.1, 78, '01', 1, 1, 1.0),
    ('dve', '05', '925DVEE012', 5.0, 40.0, 4.0, 5.00005, 78, '01', 1, 1, 1.0),        # TOP/D = 1.00001
    ('dve', '05', '925DVEE012', 5.0, 40.0, 5.00005, 4.0, 78, '01', 1, 1, 1.0),
    ('dve', '05', '925DVEE012', 12.0, 1.3574017, 12.0, 12.0, 78, '01', 1, 1, 1.0),     # merch height of 0.1 and 0.101 ft
    ('dve', '05', '925DVEE012', 12.0, 1.3709757, 12.0, 4.0, 78, '01', 1, 1, 1.0),
    ('dve', '05', '925DVEE012', 6.0, 0.99, 4.0, 4.0, 78, '01', 1, 1, 1.0),            # below 1 ft (volinit.f:785)
    ('dve', '05', 'C00DVEE012', 6.0, 30.0, 4.0, 0.5, 78, '01', 1, 1, 1.0),            # Honer: a top of 0.5 in, a height of 1 ft
    ('dve', '05', 'C00DVEE012', 6.0, 1.0, 4.0, 4.0, 78, '01', 1, 1, 1.0),
    ('dve', '05', 'I00DVEE129', 6.0, 17.2, 4.0, 4.0, 9, '01', 1, 1, 1.0),             # Johnson: form class 9, form class 80
    ('dve', '05', 'I00DVEE129', 5.0, 40.0, 4.0, 4.0, 80, '01', 1, 1, 1.0),
    ('clk', '08', '814CLKE100', 4.8223643, 45.10894, 4.0, 4.0, 78, '02', 1, 1, 0.5),  # Clark: heights at 17.3, 27.5 and 32.5 ft
    ('clk', '08', '814CLKE107', 14.86601, 27.451408, 4.0, 4.0, 78, '02', 1, 1, 0.5),
    ('clk', '08', '814CLKE100', 6.353008, 43.360035, 4.0, 4.0, 78, '01', 1, 1, 0.5),
    ('clk', '08', '814CLKE100', 6.353008, 51.419567, 4.0, 4.0, 78, '01', 1, 1, 0.5),
    ('clk', '08', '814CLKE460', 5.045581, 107.38481, 4.0, 4.0, 78, '02', 1, 1, 0.5),
    ('clk', '08', '819CLKE316', 11.656297, 54.6034, 4.0, 4.0, 78, '02', 1, 1, 0.5),   # ... and 17.4747 ft
    ('clk', '08', '817CLKE132', 11.325022, 25.754408, 4.0, 4.0, 78, '01', 1, 1, 0.5),
    ('clk', '08', '817CLKE111', 7.743726, 78.470116, 4.0, 4.0, 78, '01', 1, 1, 0.5),
    ('clk', '08', '818CLKE132', 7.5, 22.6, 0.0, 4.0, 78, '02', 0, 0, 0.5)]

def kern_points():
    inp = ''.join(f"{8 if fam == 'clk' else 9} '{f}' '{e} ' {top} {tops} {st} {d} {h} {fc} 0.9 0.9 '{prod}' {bf} {sp} 'F' 1 {e[7:]} 0\n"
                  for fam, f, e, d, h, top, tops, fc, prod, bf, sp, st in KPOINTS)
    o = subprocess.run(['timeout', '60', KDRV], input=inp, capture_output=True, text=True, check=True).stdout.splitlines()
    assert len(o) == len(KPOINTS)
    with open(os.path.join(here, 'nvel_points.tsv'), 'w') as f:
        for q, l in zip(KPOINTS, o):
            v = l.split()
            if not q[9]: v[1] = v[4] = '00000000'
            f.write('\t'.join(map(str, q)) + '\t' + ' '.join('00000000' if w == '80000000' else w for w in v) + '\n')

def kern_main():
    kern_points()
    out = []
    for fam, reg, f, p, xs in kern_groups():
        rows = [(x, *q) for i, x in enumerate(xs) for q in kern_rows(fam, i)]
        fc = 80 if fam == 'beh' else int(fam[3:]) if fam[:3] == 'dfc' else 78
        inp = ''.join(f"{reg} '{f}' '{p + x} ' {top} {top if not big(fam) or top == 0 else 4.0} {st} {d / 10} {h}. {fc} 0.9 0.9 '{prod}' {bf} {sp} 'F' 1 {x} 0\n"
                      for x, d, h, top, st, prod, bf, sp in rows)
        r = subprocess.run(['timeout', '300', KDRV], input=inp, capture_output=True, text=True)
        o = [l.split() for l in r.stdout.splitlines()]
        assert len(o) == len(rows), (p, len(o), len(rows), r.stderr[:300])
        z = hashlib.sha256()
        for q, v in zip(rows, o):
            if not q[6]: v[1] = v[4] = '00000000'
            z.update((' '.join('00000000' if w == '80000000' else w for w in v) + '\n').encode())
        if os.environ.get('KEEP'): open(os.path.join(os.environ['KEEP'], f'{fam}_{reg}_{f}_{p}.txt'), 'w').write(''.join(f"{' '.join(map(str, q))} {' '.join(v)}\n" for q, v in zip(rows, o)))
        out.append(f"{fam} {reg} {f} {p} {','.join(xs)} {len(rows)} {z.hexdigest()}\n")
    open(os.path.join(here, 'nvel_kernel.sha256'), 'w').write(''.join(out)); print(len(out), 'kernel groups', sum(int(l.split()[5]) for l in out), 'rows')

# SET=fortyp: fortyp_driver.f (vbase/fortyp.f alone) on generated stocking arrays, one hash of the forest types per block of stands
FT_SRC = os.environ.get('FT_SRC', '/workspace/.fvsup/tmp/strict/fvs')
FT_VAL = (0.4, 1.0, 2.5, 3.0, 5.0, 7.3, 10.0, 10.1, 12.3, 20.0, 25.0, 33.3, 50.0, 61.7)

# blocks 30-39: equal stockings on every softwood and hardwood range of SFTWDS and HRDWDS; 40-49: the oak-hickory groups against the
# elm-ash-cottonwood ones, 0.001 less (fortyp.f:827 takes the largest of the four totals less 0.001)
FT_SOFT = (range(1, 59), (60,), range(62, 80), (161, 162)); FT_HARD = (range(81, 154), range(156, 161), range(201, 211), (180,))
FT_OAK = (81, 82, 83, 84, 86, 88, 89, 92, 93, 101, 106, 113, 120, 125, 201, 202, 203, 204, 206, 207)
FT_ELM = (91, 97, 100, 104, 115, 116, 118, 123, 129, 130, 131, 135, 137, 208)

def ft_stands(block, n=5000):
    x = 7919 * (block + 1)
    def r(m):
        nonlocal x
        x = (x * 1103515245 + 12345) % 2**31
        return (x >> 12) % m
    for _ in range(n):
        g = r(210); k = 1 + r(8); near = r(3)               # near: 0 = groups anywhere, else within 8 of the first one
        S = [((g if i == 0 else r(210) if near == 0 else (g + r(17) - 8) % 210) + 1, FT_VAL[r(14)]) for i in range(k)]
        if block >= 20:                                     # the same stockings on softwood and on hardwood groups: SFTWDS.GE.HRDWDS on the rounding
            q = [round(0.1 * (1 + r(400)), 1) for _ in range(3 + r(6))]
            S = [(1 + r(58), v) for v in q] + [(81 + r(73), v) for v in reversed(q)]
        if block >= 30:
            q = [1 + r(400) for _ in range(3 + r(6))]; S = []
            f = lambda v, e=0: round(0.1 * v - 0.001 * e, 3)
            for side, qq in enumerate((q, q[::-1])):
                for i, v in enumerate(qq):
                    if block < 40: g = (FT_SOFT, FT_HARD)[side][r(4)]
                    else: g = (FT_OAK, FT_ELM)[side]
                    S.append((g[r(len(g))], f(v, block >= 40 and side == 1 and i == 0)))
        yield (0, 118, 505, 60505, 5050101, 80104)[r(6)], (1, 6, 53)[r(3)], (0, 15, 7)[r(3)], (0.0, 40.0, 35.0, 43.0)[r(4)], (0.0, 124.0, 120.0, 126.0)[r(4)], S

def ft_main():
    out = []
    with tempfile.TemporaryDirectory() as td:
        for v, var in (('sn', 'SN'), ('ie', 'IE')):         # the two sides of fortyp.f:149 and :841
            subprocess.run(['gfortran-16', '-std=legacy', '-w', f'-I{FT_SRC}/{v}/common', f'-I{FT_SRC}/common', '-o', os.path.join(td, v),
                            os.path.join(here, 'fortyp_driver.f'), f'{FT_SRC}/vbase/fortyp.f'], cwd=td, check=True)
            for b in (*range(24), 30, 31, 40):
                inp = ''.join(' '.join(map(str, (*q[:5], len(q[5]), *(z for t in q[5] for z in t)))) + '\n' for q in ft_stands(b))
                r = subprocess.run(['timeout', '60', os.path.join(td, v), var], input=inp, capture_output=True, text=True, check=True)
                o = r.stdout.split(); assert len(o) == 5000
                if os.environ.get('KEEP'): open(os.path.join(os.environ['KEEP'], f'{var}_{b}.txt'), 'w').write(r.stdout)
                out.append(f"{var} {b} {len(set(o))} {hashlib.sha256((' '.join(o)).encode()).hexdigest()}\n")
    open(os.path.join(here, 'fortyp.sha256'), 'w').write(''.join(out)); print(len(out), 'forest type blocks')

# SET=fmcroww: fmcroww_driver.f (FMCROWW alone), one hash per species group (no ISPMAP produces group 2)
CW_D = (0.1, 0.4, 0.5, 0.7, 1.0, 1.3, 1.9, 2.0, 2.4, 3.0, 3.6, 4.0, 4.7, 5.0, 5.3, 6.1, 7.7, 8.2, 9.9, 11.6, 13.4, 16.8, 20.1, 24.7, 31.3, 39.9, 40.0, 46.5)

def crw_rows(g):
    for i, d in enumerate(CW_D):
        for h in (5 + i, 9 + 2 * i, 17 + 3 * i, 26 + 4 * i, 150):
            for ic in (5, 23, 48, 95):
                for hp in (31.0, 60.0, 87.5):
                    yield g, d, h, ic, hp, 0.0175
    if g == 22:                                 # Gambel oak: volume from D2H, times SG
        for i in range(70):
            for h in range(6, 63, 4):
                for sg in (0.01996, 0.0231, 0.0175): yield g, round(3 + 0.1 * i, 1), h, 48, 60.0, sg

def crw_main():
    out = []
    with tempfile.TemporaryDirectory() as td:
        subprocess.run(['gfortran-16', '-std=legacy', '-w', '-o', 'crw', os.path.join(here, 'fmcroww_driver.f'), f'{FT_SRC}/fire/base/fmcroww.f',
                        f'{FT_SRC}/base/algslp.f'], cwd=td, check=True)
        for g in [1] + list(range(3, 26)):
            rows = list(crw_rows(g))
            r = subprocess.run(['timeout', '60', os.path.join(td, 'crw')], input=''.join(' '.join(map(str, q)) + '\n' for q in rows),
                               capture_output=True, text=True, check=True)
            o = r.stdout.replace('80000000', '00000000').split(); assert len(o) == 6 * len(rows)
            out.append(f"{g} {len(rows)} {hashlib.sha256(' '.join(o).encode()).hexdigest()}\n")
    open(os.path.join(here, 'fmcroww.sha256'), 'w').write(''.join(out)); print(len(out), 'crown weight groups')

if __name__ == '__main__':
    if os.environ.get('SET') == 'fmcroww': crw_main(); sys.exit()
    if os.environ.get('SET') == 'fortyp': ft_main(); sys.exit()
    if os.environ.get('SET') == 'points': kern_points(); sys.exit()
    if os.environ.get('SET') == 'kernel': kern_main(); sys.exit()
    only = os.environ.get('ONLY')
    if os.environ.get('SET', 'voleqnum') == 'voleqnum': vq_main(only)       # SET=voleqnum / SET=methods: one of the two sets
    if os.environ.get('SET') == 'voleqnum': sys.exit()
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
            r = subprocess.run(f'ulimit -c 0; timeout 600 {FFE_ORA.get(case) or os.path.join(ORA, f"FVS{v}_up")} --keywordfile={case}.key',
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
