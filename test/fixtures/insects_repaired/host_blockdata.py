#!/usr/bin/env python3
"""host_blockdata.py <fvs source dir>[:<another>] <v> <maxsp> <out dir>: the insect models' block data for a variant that has none, from data/insect_hosts.csv.
Each file is the one FVS wrote for NI (dfblkd.f, tminit.f, mpblkd.f, bwebk.f, bwebms.f, brblkd.f) with the species table replaced; nothing else in
those files depends on the variant. Prints the paths written, one per line: <model>/<file>."""
import os, re, sys
src, v, n, out = sys.argv[1].split(':'), sys.argv[2], int(sys.argv[3]), sys.argv[4]
here = os.path.dirname(os.path.abspath(__file__))
rows = [l.rstrip('\n').split(',') for l in open(f'{here}/../../../data/insect_hosts.csv')]
head, rows = rows[0], [r for r in rows if r[0] == v.upper()]

def table(name, default):
    k = head.index(name)
    if all(r[k] == '.' for r in rows): return None
    x = [default] * n
    for r in rows: x[int(r[1]) - 1] = r[k]
    return x
def data(name, x):
    s = [f'{a:>3}' for a in x]; b = [','.join(s[i:i+15]) for i in range(0, len(s), 15)]
    return f'      DATA {name} /\n     & ' + ',\n     & '.join(b) + ' /'
def write(model, base, new, subs):
    t = open(next(p for p in (f'{s}/{model}/{base}' for s in src) if os.path.exists(p)), encoding='latin-1').read().replace('\r', '')
    for a, b in subs:
        t, k = re.subn(a, lambda m: b, t, flags=re.M | re.S); assert k == 1, (base, a, k)
    os.makedirs(f'{out}/{model}', exist_ok=True); open(f'{out}/{model}/{new}', 'w', encoding='latin-1').write(t); print(f'{model}/{new}')

x = table('dfb', '30')
if x: write('dfb', 'dfblkd.f', f'dfblkd{v}.f', [(r'^      DATA IFVSSP.*?/[^/]*/', data('IFVSSP', x)), (r'^      DATA IDFSPC / 3 /', f"      DATA IDFSPC / {next(int(r[1]) for r in rows if r[3] == '202')} /")])
x = table('dftm', '0')
if x: write('dftm', 'tminit.f', f'tminit{v}.f', [(r'^      IDFCOD = 3', f"      IDFCOD = {x.index('1') + 1 if '1' in x else 0}"), (r'^      IGFCOD = 4', f"      IGFCOD = {x.index('2') + 1}")])
x = table('mpb', 'D')
if x:
    lp = x.index('H') + 1                                # IDXWP, IDXWL, IDXDF and IDXPP are only tags for MPBSPM; IDXLP is the species. Tags apart from it:
    tag = dict(zip('WLDP', (91, 92, 93, 94))) | {'H': lp}
    write('lpmpb', 'mpblkd.f', f'mpblkd{v}.f', [(r'^      DATA IDXWP,IDXWL,IDXDF,IDXLP,IDXPP/1,2,3,7,10/', f'      DATA IDXWP,IDXWL,IDXDF,IDXLP,IDXPP/91,92,93,{lp},94/'),
                                                (r'^      DATA MPBSPM /[^/]*/', data('MPBSPM', [tag[a] for a in x]))])
x = table('wsbw', '7')
if x:
    write('wsbwe', 'bwebk.f', f'bwebk{v}.f', [(r'^      DATA IBWSPM/[^/]*/', data('IBWSPM', x))])
    write('wsbwe', 'bwebms.f', f'bwebms{v}.f', [(r'^      DATA IBIOMP /[^/]*/', data('IBIOMP', table('biomass', '11')))])
x = table('brust', '0')
if x:
    c = [next((r[2] for r in rows if r[head.index('brust')] == h), d) for h, d in (('1', 'WP'), ('2', 'SP'))]
    write('wpbr', 'brblkd.f', f'brblkd{v}.f', [(r'^      DATA BRSPM/[^/]*/', data('BRSPM', x)), (r"^      DATA BRSPC/[^/]*/", "      DATA BRSPC/'%-4s','%-4s'/" % tuple(c))])
