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
