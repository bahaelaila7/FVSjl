# make_golden.py <keyfile dir k/> <live report dir live/>: pack gen.py's keyfiles and the live echo text (FVS<v>_up on JOSTND) into
# <v>.golden. Only the sections OPTIONS SELECTED BY INPUT / BY DEFAULT are kept; version, date and time are masked. A default section
# equal to one already in the file is stored as "=<group>". BC prints an uninitialized equation number (a rejected VOLEQNUM board equation, bc_vol2) as bytes of memory: blank here.
#   python3 gen.py                       (writes k/)
#   FVS<v>_up --keywordfile=s.key        in a directory of its own with test/fixtures/tiered/<v>/stands.db, add.kcp and add2.kcp
#                                        (contents: test/unit/test_report_echo_base.jl); s.out goes to live/<v>_<group>.out
import os, re, sys
K, L = sys.argv[1:3]
H = b'-' * 130
EXT = [f[3:-4] for f in os.listdir(K) if f.startswith('ie_x')]
def sections(t):
    z = [re.sub(rb'\d\d-\d\d-\d{4}', b'@', re.sub(rb'\d\d:\d\d:\d\d', b'@', re.sub(rb'(VERSION |VERSION ON \() *[0-9a-f]{8}', rb'\1@', l))).rstrip() for l in t.split(b'\n')]
    d = next((i for i in range(len(z) - 2) if z[i].startswith(H) and b'OPTIONS SELECTED BY DEFAULT' in z[i+1] + z[i+2]), len(z))
    x = next((i for i in range(d, len(z)) if b'INVENTORY POINT CROSS' in z[i]), len(z))
    e = next((i for i in range(x, len(z)) if z[i].startswith(H)), len(z))
    return z[:d], z[d:e+1]
out = {}
for f in sorted(os.listdir(K)):
    v, g = f[:-4].split('_')
    if g in EXT: continue                      # extension blocks: test_report_echo_ext.jl's
    kw, df = sections(open('%s/%s_%s.out' % (L, v, g), 'rb').read().replace(b'\x7f\0\0\x01' + b'\0' * 6, b' ' * 10))
    o, seen = out.setdefault(v, ([], {}))
    o += [b'@@KEY ' + g.encode(), open(K + '/' + f, 'rb').read().rstrip(b'\n'), b'@@KW'] + kw + [b'@@DFLT']
    t = b'\n'.join(df)
    if t in seen: o.append(b'=' + seen[t])
    else: seen[t] = g.encode(); o += df
for v, (o, _) in out.items(): open(v + '.golden', 'wb').write(b'\n'.join(o) + b'\n')
