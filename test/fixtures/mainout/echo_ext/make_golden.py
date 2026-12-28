# make_golden.py <keyfile dir k/> <live report dir>: pack gen.py's keyfiles and the section OPTIONS SELECTED BY INPUT that live FVS wrote
# for them into <v>.golden (version, date and time masked).
#   python3 gen.py                       (writes k/)
#   FVS<v>_up --keywordfile=x.key        in a directory of its own, with k/<v>_<name>.aux as x.aux; x.out goes to <live report dir>/<v>_<name>.live
# Stock FVS<v>_up has no blister rust or insect model. For ie_br*, so_br1, ie_df1, ie_mp* and em_bw* the program is a build of the same
# sources with wpbr/ (and the dfb/, lpmpb/, wsbwe/ sources of FVS's last builds with them) linked instead of base/exbrus.f, exdfb.f, exmpb.f,
# exbudl.f; for wc_un1 it is FVSwc_S of test/fixtures/insects_repaired/build_reference.sh. For *_cf1 it is a build with the CFIM library (fire/base/fmcfim.f) of the Canadian versions.
# For on_fm2 it is FVSon_up with docs/patches/on_plantation_fire.patch: SNAGBRK for all species prints the value of the last one, 72.
# BWEKRD reads 80 columns into a record of 130 (bwekrd.f): FVS prints what the memory held in columns 81-130, blank here.
import os, re, sys
K, L = sys.argv[1:3]
def section(t):
    z = [re.sub(rb'\d\d-\d\d-\d{4}', b'@', re.sub(rb'\d\d:\d\d:\d\d', b'@', re.sub(rb'(VERSION |VERSION ON \() *[0-9a-f]{8}', rb'\1@', l))).rstrip() for l in t.split(b'\n')]
    d = next((i for i in range(len(z) - 2) if z[i].startswith(b'-' * 130) and b'OPTIONS SELECTED BY DEFAULT' in z[i+1] + z[i+2]), len(z))
    return z[:d]
out = {}
for f in sorted(os.listdir(K)):
    if not f.endswith('.key'): continue
    v, g = f[:-4].split('_')
    kw = section(open('%s/%s_%s.live' % (L, v, g), 'rb').read())
    if g == 'bw1': kw = [l[:92] + b' ' * 50 + b"'" if l.startswith(b"      COL 11 TO 130 ='") else l for l in kw]
    o = out.setdefault(v, [])
    o += [b'@@KEY ' + g.encode(), open(K + '/' + f, 'rb').read().rstrip(b'\n')]
    a = K + '/' + f[:-4] + '.aux'
    if os.path.exists(a): o += [b'@@AUX', open(a, 'rb').read().rstrip(b'\n')]
    o += [b'@@KW'] + kw
for v, o in out.items(): open(v + '.golden', 'wb').write(b'\n'.join(o) + b'\n')
