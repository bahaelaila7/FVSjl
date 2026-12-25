#!/usr/bin/env python3
"""Regenerate the western VOLUME / BFVOLUME merch-standard goldens from the strict FVS<v>_up oracles.
    python3 make_goldens.py [/path/to/oracles]
Each case = an FIA stand (test/fixtures/tiered/<v>/stands.db) + VOLUME / BFVOLUME cards that move the per-species merch
standards (DBHMIN/TOPD/STMP, BFMIND/BFTOPD/BFSTMP) away from the variant defaults, so every fvsvol.f NATCRS argument the
standards feed (CF call TOPD/STMP, separate BF call BFTOPD/BFSTMP, the DBHMIN/BFMIND gates, HT2TD), the ie/vols.f /
organon/vols.f / bc/vols.f board gate + BFMIND/BFTOPD >= 2 clamp, CFTOPK/BFTOPK and bc/cfvol.f is exercised:
  vb  VOLUME ALL 10/7/1.5 + BFVOLUME ALL 12/8/1.5 (BFTOPD != TOPD; separate board call)
  sp  VOLUME <sp1> 12/6/2 + BFVOLUME <sp2> 14/9/2.5 (species-specific cards; BFSTMP != STMP)
  v2  VOLUME ALL 5/3/0.5 (lowered: small trees become merchantable)
  b0  BFVOLUME ALL 1.0/1.5 (the >= 2.0 clamp; FVS_InvReference shows 2.0)
  def MCDEFECT DF / BFDEFECT PP (species-coded defect cards)
  ffe vb + FFE CARBREPT/SNAGSUM (FMSVOL NATCRS merch cubic ⇒ FVS_Carbon Aboveground_Merch_Live)
BC/ON (metric cards, cm): vb VOLUME 25/15/50 + BFVOLUME 30/20/40, b0 BFVOLUME 1/1.5.
Writes <case>.key.in (@DB@/@OUT@ placeholders), <case>.sum.save and tables.sha256 (SHA-256 over the FVS_Summary*,
FVS_TreeList*, FVS_InvReference, FVS_Carbon and FVS_SnagSum rows, every column but CaseID; REAL big-endian IEEE-754 double hex, INTEGER decimal,
TEXT verbatim, NULL 'N'; '|'-joined, '\\n'-ended). test/integration/test_westvol.jl hashes FVSjl alike."""
import hashlib, os, sqlite3, struct, subprocess, sys, tempfile, shutil
ORA = sys.argv[1] if len(sys.argv) > 1 else '/workspace/.fvsup/oracles'
here = os.path.dirname(os.path.abspath(__file__))

def kw(n, *f):
    return n.ljust(10) + ''.join(str(x).rjust(10) for x in f) + '\n'
ST = dict(kt='196396140020004', ie='11855985010690', em='684750664126144', ut='286785821489998', bm='22960873010497',
          ca='23742358010900', ec='450445010497', ci='3257268010690', so='15364795010497', tt='5397515010690',
          ws='850400255290487', nc='7690091010901', pn='22404062010497', wc='214084313020004', op='374608587489998',
          oc='645182389126144', ak='10706662010497', cr='31673493010690', bc='Fir.20', on='21047926010661')
SPC = dict(bm=('DF', 'PP'), ca=('DF', 'PP'), so=('DF', 'PP'), nc=('DF', 'PP'), wc=('DF', 'WH'), cr=('DF', 'PP'),
           ak=('WH', 'SS'), ie=('DF', 'PP'), kt=('DF', 'PP'), ws=('DF', 'PP'), ec=('DF', 'PP'), em=('DF', 'PP'),
           tt=('DF', 'LP'), ut=('DF', 'PP'), ci=('DF', 'PP'), pn=('DF', 'WH'), op=('DF', 'WH'), oc=('DF', 'PP'))
VB = kw('VOLUME', '', 'ALL', 10.0, 7.0, 1.5) + kw('BFVOLUME', '', 'ALL', 12.0, 8.0, 1.5)
V2 = kw('VOLUME', '', 'ALL', 5.0, 3.0, 0.5)
B0 = kw('BFVOLUME', '', 'ALL', 1.0, 1.5)
MVB = kw('VOLUME', '', 'ALL', 25.0, 15.0, 50.0) + kw('BFVOLUME', '', 'ALL', 30.0, 20.0, 40.0)
CASES = {}
for v, (a, b) in SPC.items():
    CASES[f'{v}_vb'] = (v, VB)
    CASES[f'{v}_sp'] = (v, kw('VOLUME', '', a, 12.0, 6.0, 2.0) + kw('BFVOLUME', '', b, 14.0, 9.0, 2.5))
for v in ('bm', 'ca', 'nc', 'oc', 'ak', 'cr'):
    CASES[f'{v}_v2'] = (v, V2)
for v in ('ak', 'ie', 'wc', 'so'):
    CASES[f'{v}_b0'] = (v, B0)
# FFE (fmsvol.f FMSVOL/FMSVL2 → NATCRS on the same standards): FVS_Carbon Aboveground_Merch_Live takes the CF call's MCF
FFE = 'FMIn\nCARBREPT\nSNAGSUM\nEnd\nDATABASE\nCARBREDB\nSNAGSUDB\nEND\n'
for v in ('ie', 'bm', 'em', 'kt', 'ca', 'ec', 'so', 'nc', 'ws', 'oc', 'op', 'cr', 'ut', 'tt'):
    CASES[f'{v}_ffe'] = (v, VB + FFE)
DEF = kw('MCDEFECT', '', 'DF', 0.1, 0.2, 0.3, 0.4, 0.5) + kw('BFDEFECT', '', 'PP', 0.15, 0.25, 0.35, 0.45, 0.55)
for v in ('ie', 'ca', 'bm'):
    CASES[f'{v}_def'] = (v, DEF)                      # MCDEFECT/BFDEFECT species-coded cards (sdefet.f SPDECD)
# VOLUME fields 8-10 (SCFMIND/SCFTOPD/SCFSTMP) are read by initre.f only for CS/LS/NE/SN: western InvReference keeps defaults
V10 = kw('VOLUME', '', 'ALL', 10.0, 7.0, 1.5, '', '', 8.0, 6.0, 1.0)
for v in ('ie', 'ca'):
    CASES[f'{v}_v10'] = (v, V10)
for v in ('bc', 'on'):
    CASES[f'{v}_vb'] = (v, MVB)
    CASES[f'{v}_b0'] = (v, B0)
# VOLUME/BFVOLUME field 6 = FRMCLS (initre.f:1842/2012 …) ⇒ formcl.f FC (fvsvol.f:82 IFC=IFIX(FC)) for the Behre/BLM
# equations: bm/ca/ec/pn/so/wc/oc/op formcl.f use it when > 0. Stands = the tiered stands where live FVS{v}_up moves.
FC = kw('VOLUME', '', 'ALL', '', '', '', 60.0) + kw('BFVOLUME', '', 'ALL', '', '', '', 60.0)
for v, st in (('bm', '41136808010497'), ('ca', '22960323010497'), ('ec', '1287295274290487'), ('oc', '24061836010900'),
              ('op', '24164991010900'), ('pn', '645179405126144'), ('so', '374286168489998'), ('wc', '30192973010497')):
    CASES[f'{v}_fc'] = (v, FC, st)
# BLM forests (STDINFO 710 Roseburg / 709 Eugene) route OC/OP through BLMVOL, whose FC is oc|op formcl's FRMCLS override;
# VOLUME alone sets FRMCLS too, and 60.6 ⇒ IFIX 60 (MEASURED FVSca_up: 60.6 ≡ 60, 61 moves 257 TreeList rows).
CASES['oc_fcblm'] = ('oc', kw('STDINFO', 710.0) + FC, '645182389126144')
CASES['op_fcblm'] = ('op', kw('STDINFO', 709.0) + FC, '374608587489998')
CASES['ca_fcv'] = ('ca', kw('VOLUME', '', 'ALL', '', '', '', 60.6), '22960323010497')
# OC on a Region-5 forest (STDINFO 505 Klamath): VOLEQDEF IREGN=5 → R5_EQN for the live .sum AND for FMSVOL's NATCRS (FFE
# snag/carbon volumes) — fmsvol.f calls the same NATCRS on the stand's VEQNNC.
CASES['oc_ffer5'] = ('oc', kw('STDINFO', 505.0) + VB + FFE, '645182389126144')
CASES['ca_fcsp'] = ('ca', kw('VOLUME', '', 'DF', '', '', '', 72.7) + kw('BFVOLUME', '', 'PP', '', '', '', 66.2), '22960323010497')

def key_text(st, cards):
    return (f'STDIDENT\n{st}\nDATABASE\nDSNout\n@OUT@\nDSNin\n@DB@\nStandSQL\n'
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

def order(t):
    return 'Year,TreeIndex' if t.startswith('FVS_TreeList') else 'SpeciesNum' if t == 'FVS_InvReference' else 'Year'

if __name__ == '__main__':
    lines = []
    for case, spec in sorted(CASES.items()):
        v, cards = spec[0], spec[1]
        txt = key_text(spec[2] if len(spec) > 2 else ST[v], cards)
        open(os.path.join(here, f'{case}.key.in'), 'w').write(txt)
        with tempfile.TemporaryDirectory() as td:
            shutil.copy(os.path.join(here, '..', 'tiered', v, 'stands.db'), os.path.join(td, 'stands.db'))
            open(os.path.join(td, f'{case}.key'), 'w').write(txt.replace('@DB@', 'stands.db').replace('@OUT@', f'{case}.out.db'))
            subprocess.run(f'ulimit -c 0; {os.path.join(ORA, "FVS" + v + "_up")} --keywordfile={case}.key', shell=True,
                           cwd=td, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            shutil.copy(os.path.join(td, f'{case}.sum'), os.path.join(here, f'{case}.sum.save'))
            c = sqlite3.connect(os.path.join(td, f'{case}.out.db'))
            for (t,) in c.execute("select name from sqlite_master where type='table' order by name"):
                if t.startswith(('FVS_Summary', 'FVS_TreeList')) or t in ('FVS_InvReference', 'FVS_Carbon', 'FVS_SnagSum'):
                    lines.append(f'{case} {t} {table_hash(c, t, order(t))}')
    open(os.path.join(here, 'tables.sha256'), 'w').write('\n'.join(lines) + '\n')
    print('\n'.join(lines))
