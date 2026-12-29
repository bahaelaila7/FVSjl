#!/usr/bin/env python3
"""make_evnames.py <Fortran source> <output>: data/restart/evnames.txt, the names of the event monitor with their codes (the DATA statements of base/algkey.f)."""
import re, sys
SRC, OUT = sys.argv[1:3]
text = ''
for l in open(SRC + '/base/algkey.f', encoding='latin1').read().replace('\r', '').split('\n'):
    if l[:1] in ('C', 'c', '*', '!') or not l.strip(): continue
    text += l[6:72] if len(l) > 5 and l[:5] == '     ' and l[5] not in ' 0' else '\n' + l[:72]
data = '\n'.join(s for s in text.split('\n') if re.match(r'\s+DATA\s+CTAB', s))
with open(OUT, 'w') as f:
    print('# The names the event monitor knows and their codes (base/algkey.f).', file=f)
    for i in range(1, 9):
        names = re.findall(r"'([^']*)'", re.search(rf"CTAB{i}\s*/((?:'[^']*'|[^/'])*)/", data).group(1))
        codes = [int(x) for x in re.search(rf'IOPT{i}\s*/([^/]*)/', data).group(1).split(',')]
        assert len(names) == len(codes), (i, len(names), len(codes))
        for n, c in zip(names, codes): print(n.strip(), c, file=f)
