#!/usr/bin/env python3
"""Regenerate the NSVB (NVEL nsvb.f) coefficient CSVs in this directory from the NVEL include files.

Usage:  python3 make_nsvb_tables.py [NVEL_DIR]     (default: the strict oracle source tree's volume/NVEL)

tablesK.inc (K = 1..9) hold `SPcoef(TblKCnt,13)` (SPCD, DIVISION, STDORGCD, equation, a, a0, a1, b, b0, b1, b2, c, c1)
and `JKcoef(9,5)` (Jenkins SPGRPCD, equation, a, b, c) as Fortran DATA statements; wdbkwtdata.inc holds
`WDBKWT(2677,12)` (FIA SPCD, soft/hard, Jenkins SPGRPCD, wood dry wt, bark dry wt, wood MC, bark MC, bark %, green WF,
dry WF, sapling adj, carbon ratio). Rows are written in DATA order (SPEQCOEF's first-match scan and RefSpcData's
binary search both depend on it). Values are copied as the DATA text (the compiler's REAL conversion = Julia's
correctly-rounded parse(Float32, ·)).
"""
import os, re, sys

NVEL = sys.argv[1] if len(sys.argv) > 1 else '/workspace/.fvsup/tmp/strict/fvs/volume/NVEL'
here = os.path.dirname(os.path.abspath(__file__))
NAMES = {1: 's1_ib', 2: 's2_bk', 3: 's3_ob', 4: 's4_ratio_ob', 5: 's5_ratio', 6: 's6_wbk', 7: 's7_wbrch',
         8: 's8_agb', 9: 's9_wfo'}


def data_blocks(text, array):
    """Concatenated value lists of every `DATA ((ARRAY(...` statement, in file order."""
    vals = []
    lines = text.splitlines()
    i = 0
    while i < len(lines):
        ln = lines[i]
        if re.match(r'\s+DATA\s*\(\(' + array + r'\(', ln, re.I):
            body = ln.split('/', 1)[1]
            while True:
                if '/' in body:
                    vals += [v for v in body.split('/', 1)[0].replace(' ', '').split(',') if v]
                    break
                vals += [v for v in body.replace(' ', '').split(',') if v]
                i += 1
                body = re.sub(r'^\s{5}\S', '', lines[i])     # strip the continuation column
        i += 1
    return vals


def num(v):
    return v


for k, name in NAMES.items():
    txt = open(os.path.join(NVEL, f'tables{k}.inc')).read()
    cnt = int(re.search(rf'Tbl{k}Cnt/(\d+)/', txt).group(1))
    sp = data_blocks(txt, 'SPcoef')
    assert len(sp) == cnt * 13, (k, len(sp), cnt)
    with open(os.path.join(here, f'{name}.csv'), 'w') as f:
        f.write('spcd,division,stdorg,eqn,a,a0,a1,b,b0,b1,b2,c,c1\n')
        for r in range(cnt):
            f.write(','.join(sp[13 * r:13 * r + 13]) + '\n')
    jk = data_blocks(txt, 'JKcoef')
    assert len(jk) == 45, (k, len(jk))
    with open(os.path.join(here, f'{name}_jk.csv'), 'w') as f:
        f.write('spgrpcd,eqn,a,b,c\n')
        for r in range(9):
            f.write(','.join(jk[5 * r:5 * r + 5]) + '\n')

txt = open(os.path.join(NVEL, 'wdbkwtdata.inc')).read()
tot = int(re.search(r'TOTSPC/(\d+)/', txt).group(1))
cnt999 = int(re.search(r'CNT999/(\d+)/', txt).group(1))
w = data_blocks(txt, 'WDBKWT')
assert len(w) == tot * 12, (len(w), tot)
with open(os.path.join(here, 'wdbkwt.csv'), 'w') as f:
    f.write(f'# TOTSPC={tot} CNT999={cnt999}\n')
    f.write('spcd,sfthrd,spgrpcd,wdsg,bksg,wdmc,bkmc,bkpct,grnwf,drywf,saplingadj,cf\n')
    for r in range(tot):
        f.write(','.join(w[12 * r:12 * r + 12]) + '\n')
print('ok')

def bsearch(codes, x):
    """nsvb.f:1324-1338 as written."""
    first, last = 1, len(codes)
    while True:
        half = (last - first + 1) // 2 + first
        if codes[half - 1] == x: return half - 1
        if first == last: return None
        if codes[half - 1] < x: first = half
        else: last = half - 1


# dist_ecoprov.inc: NVB_EcoProv's district / forest / region tables (nsvb.f:1304-1376) -> ecoprov.csv, code RRFFDD, RFF or R
txt = open(os.path.join(NVEL, 'dist_ecoprov.inc')).read()
with open(os.path.join(here, 'ecoprov.csv'), 'w') as f:
    f.write('level,code,prov\n')
    for lev, arr, cnt in (('district', 'DistProv', 505), ('forest', 'ForstProv', 108), ('region', 'RegnProv', 9)):
        v = data_blocks(txt, arr)
        assert len(v) == 2 * cnt, (arr, len(v))
        codes = [int(x) for x in v[0::2]]
        for c in dict.fromkeys(codes):                     # the rows are not all in order: keep what the search finds
            k = codes.index(c) if lev == 'region' else bsearch(codes, c)
            if k is None: print('ecoprov:', arr, c, 'is in the table but not found by NVB_EcoProv')
            else: f.write(f'{lev},{c},{int(v[2 * k + 1])}\n')

# tables11.inc: the average crown ratio (%) by division, hardwood and softwood (NVB_AvgCR, nsvb.f:1252-1277) -> avgcr.csv
txt = open(os.path.join(NVEL, 'tables11.inc')).read()
h, sw = data_blocks(txt, 'DIVCRh'), data_blocks(txt, 'DIVCRs')
assert len(h) == len(sw) == 86 and [int(x) for x in h[0::2]] == [int(x) for x in sw[0::2]]
with open(os.path.join(here, 'avgcr.csv'), 'w') as f:
    f.write('division,hardwood,softwood\n')
    for d, a, b in zip(h[0::2], h[1::2], sw[1::2]):
        f.write(f'{int(d)},{a},{b}\n')
