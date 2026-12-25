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

# ---- VOLEQNUM (vbase/initre.f option 130: VEQNNC = field 2, VEQNNB = field 3) ----------------------------------------
# One synthetic stand per case (vq_db): every species of the case carries 10 trees (VQ_SZ, the last one top-killed at 70 %
# of its height) and one VOLEQNUM card. Equation numbers come from the VOLEQDEF lists of src/engine/nvel_voleq_valid.jl
# (every number valid for the forest's region that has an FVSjl kernel). voleqnum_cases.txt (written here, read by
# test_legacyvol.jl, which builds the same DB and key) has one case per line, tab-separated:
#   case, variant, LOCATION, cycles, species, cards before DATABASE, cards, cards after TREELIST
# with cards joined by ';' and their 10-column fields by '|' (a card without '|' is verbatim).
#   <v>_<loc>_<k>x  chunk k: cubic equation k, a DIFFERENT board equation (odd k: 1" merch DBH, 3"/5" tops)
#   <v>_<loc>_<k>a  the same equation in both fields (regions 8/9: BFPFLG = 1, fvsvol.f:245-251)
#   <v>_<loc>_0c/0b cubic only / board only;  <v>_<loc>_y*  keyword semantics (VQ_Y)
# Oracles: VQ_ORA[v] is a private strict build whose guards act only where the stock program traps
# (docs/patches/livecrash_nvel_{r10hts_rh_cap,r10tapo_ff_underflow,r1allen_dtrunc}.patch).
VQ_SZ = [(23, 14), (46, 28), (64, 33), (87, 52), (118, 61), (153, 88), (214, 97), (296, 131), (417, 163), (132, 70)]
VQ_P = '/workspace/.fvsup/tmp/volbf1225'
VQ_ORA = {v: f'{VQ_P}/FVS{v}_vol' for v in ('ak', 'ec', 'wc', 'ie', 'em', 'kt')}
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
VQ_Y = {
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
    'ne_919_y_all': ('ne', 919, [], [VE('', '900CLKE129')], 0),
    'ne_919_y_allb': ('ne', 919, [], [VE('', '', '900CLKE833')], 0),
    'ne_919_y_dve': ('ne', 919, [], [VE('', '900DVEE129', '900CLKE129')], 0),
    'ne_919_y_pre': ('ne', 919, [VE('RM', '900CLKE129', '901DVEE318'), VE('WP', '901DVEE129', '900CLKE261')], [], 0),
    'ne_919_y_ffe': ('ne', 919, [], [VE('RM', '900CLKE129', '901DVEE318'), VE('WP', '901DVEE129', '900CLKE261')], 1),
    'ne_919_y_leg': ('ne', 919, [], [VM('0.0'), VE('RM', '900CLKE129', '901DVEE318'), VE('WP', '901DVEE129')], 0),
    'ne_919_y_m5': ('ne', 919, [], [VM('5.0'), VB('5.0'), VE('RM', '900CLKE129', '901DVEE318'), VE('WP', '901DVEE129')], 0),
    'ls_924_y_grp': ('ls', 924, [], ['SPGROUP|MYGRP', 'RN SM QA', VE('MYGRP', '900CLKE094', '905DVEE094')], 0),
    'cs_905_y_all': ('cs', 905, [], [VE('', '900CLKE802', '900CLKE833')], 0),
    'cs_905_y_ffe': ('cs', 905, [], [VE('WO', '901DVEE802', '900CLKE802'), VE('RO', '', '901DVEE833')], 1)}

def vq_text(cards):
    return ''.join((kw(*c.split('|')) if '|' in c else c + '\n') for c in cards.split(';')) if cards else ''

def vq_key(case, stand, ncyc, pre, cards, tail):
    return (f'STDIDENT\n{stand}\n' + vq_text(pre) + 'DATABASE\nDSNout\n@OUT@\nDSNin\n@DB@\nStandSQL\n'
            "SELECT * FROM FVS_STANDINIT_COND WHERE STAND_CN = '%StandID%'\nEndSQL\nTreeSQL\n"
            "SELECT * FROM FVS_TREEINIT_COND WHERE STAND_CN = '%StandID%'\nEndSQL\nEND\n" + kw('NUMCYCLE', f'{ncyc}.0') +
            vq_text(cards) + 'DATABASE\nSUMMARY\nTREELIDB\nEND\n' + kw('TREELIST', 0) + vq_text(tail) + 'ECHOSUM\nPROCESS\nSTOP\n')

def vq_db(out, v, loc, species):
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
    sid = c.execute('SELECT STAND_ID FROM main.FVS_STANDINIT_COND').fetchone()[0]
    sz = VQ_SZ[3:] if v in VQ_SKIP else VQ_SZ
    n = 0
    for i, sp in enumerate(species):
        for k, (d10, h) in enumerate(sz):
            n += 1
            ht = (h * (1000 + 17 * (i % 7)) + 500) // 1000
            c.execute('INSERT INTO main.FVS_TREEINIT_COND (STAND_CN,STAND_ID,PLOT_ID,TREE_ID,TREE_COUNT,HISTORY,SPECIES,DIAMETER,HT,HTTOPK,CRRATIO) '
                      'VALUES (?,?,1,?,0.3,1,?,?,?,?,45)', (r[0], sid, n, sp, ((d10 * (1000 + 13 * (i % 11)) + 500) // 1000) / 10.0, ht,
                                                            (ht * 7 + 5) // 10 if k == len(sz) - 1 else None))
    c.commit(); c.execute('DETACH src'); c.close()
    return r[0]

def vq_run(case, v, loc, ncyc, species, pre, cards, tail, td):
    cn = vq_db(os.path.join(td, 'stands.db'), v, loc, species)
    open(os.path.join(td, f'{case}.key'), 'w').write(
        vq_key(case, cn, ncyc, pre, cards, tail).replace('@DB@', 'stands.db').replace('@OUT@', f'{case}.out.db'))
    r = subprocess.run(f'ulimit -c 0; timeout 600 {VQ_ORA.get(v) or os.path.join(ORA, f"FVS{v}_up")} --keywordfile={case}.key',
                       shell=True, cwd=td, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    return r.returncode, sqlite3.connect(os.path.join(td, f'{case}.out.db'))

def vq_species(v, loc):
    """The variant's species codes (FVS_InvReference of a bare run on one tree of the first tiered stand's species)."""
    with tempfile.TemporaryDirectory() as td:
        _, c = vq_run('sp', v, loc, 1, ['OT' if v in ('kt', 'ie', 'em') else 'DF' if v not in ('sn', 'cs', 'ls', 'ne', 'ak') else 'WH' if v == 'ak' else 'RM'],
                      '', '', '', td)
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
                                                 ';'.join(pre + [VE(sp[i], *x) for i, x in enumerate(cs)]), ''))
            add('x', small if k % 2 else [], [(a, e[(7 * (q + i) + 3) % n]) for i, a in enumerate(ch)])
            if reg in (8, 9): add('a', [], [(a, a) for a in ch])
            if k == 0 and full:
                add('c', [], [(a, '') for a in ch]); add('b', [], [('', a) for a in ch])
    for case, (v, loc, pre, cards, ffe) in VQ_Y.items():
        out.append((case, v, loc, 3 if ffe else 1, ' '.join(spec(v, loc)[:24]), ';'.join(pre), ';'.join(cards), VQ_FFE if ffe else ''))
    return sorted(out)

def vq_main(only):
    """voleqnum_cases.txt (the full case list) and voleqnum.sha256: per case the oracle's exit status, the SHA-256 of the .sum
    rows and of FVS_TreeList / FVS_InvReference (+ FVS_Carbon / FVS_SnagSum for the FFE cases)."""
    cf, hf = os.path.join(here, 'voleqnum_cases.txt'), os.path.join(here, 'voleqnum.sha256')
    cases = vq_cases()
    open(cf, 'w').write(''.join('\t'.join(map(str, c)) + '\n' for c in cases))
    old = {l.split()[0]: l.strip() for l in open(hf)} if os.path.exists(hf) else {}
    res = {}
    for c in cases:
        if only and not any(fnmatch.fnmatch(c[0], p + '*') for p in only.split(',')): continue
        with tempfile.TemporaryDirectory() as td:
            rc, db = vq_run(c[0], c[1], c[2], c[3], c[4].split(), *c[5:], td)
            rows = [l for l in open(os.path.join(td, f'{c[0]}.sum')).read().split('\n') if re.match(r'(19|20)\d\d ', l)]
            tabs = [('FVS_TreeList', 'Year,TreeIndex'), ('FVS_InvReference', 'rowid')] + ([('FVS_Carbon', 'rowid'), ('FVS_SnagSum', 'rowid')] if c[7] else [])
            res[c[0]] = ' '.join([c[0], str(rc), hashlib.sha256(('\n'.join(rows) + '\n').encode()).hexdigest()] + [table_hash(db, *t) for t in tabs])
            if rc not in (0, 10, 20) or len(rows) != c[3] + 1: print('BAD RUN', c[0], rc, len(rows))
            if os.environ.get('KEEP'): shutil.copytree(td, os.path.join(os.environ['KEEP'], c[0]), dirs_exist_ok=True)
        if c[0] in old and old[c[0]] != res[c[0]]: print('CHANGED', c[0])
    keep = {c[0] for c in cases}
    open(hf, 'w').write(''.join((res.get(k) or old[k]) + '\n' for k in sorted(keep) if k in res or k in old))
    print(len(res), 'VOLEQNUM cases')

if __name__ == '__main__':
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
