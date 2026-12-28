#!/usr/bin/env python3
"""Regenerate data/restart/layout.txt and data/restart/dims.txt, the description of FVS's restart file that src/api/restart_layout.jl reads.
    python3 tools/restart/make_layout.py /path/to/fvs            (the source tree the programs are built from)
    python3 tools/restart/make_layout.py /path/to/fvs --check    also makes the layout from the reading routines (GETSTD ...) and prints how they differ

layout.txt: the statements of PUTSTD, CHPUT and the routines they call, in order. After `@NAME variants` (none: all), one a line:
    I|L|R|C name(subscripts) count      integer, logical, real words or characters from the element on (a string without its first subscript: from its start)
    do var=from:to ... end              if condition ... end              call NAME
dims.txt: PARAMETERs and the declared shape of every array, one a line: `variants|name|dims` (a lower bound that is not 1 as lo:hi; strings have their length first)."""
import os, re, sys
ROOT = sys.argv[1]; HERE = os.path.dirname(os.path.abspath(__file__)); OUT = os.path.normpath(HERE + '/../../data/restart')
VARS = sorted(f[3:5] for f in os.listdir(f'{ROOT}/bin') if f.endswith('_sourceList.txt'))

def sources(v): return [os.path.normpath(f'{ROOT}/bin/{l.strip()}') for l in open(f'{ROOT}/bin/FVS{v}_sourceList.txt') if l.strip()]
def statements(path):
    """The statements of a fixed-form file: comments off, continuation lines joined."""
    out = []; cond = []
    for l in open(path, encoding='latin1').read().replace('\r', '').split('\n'):
        if not l.strip() or l[0] in 'Cc*!' : continue
        if l[0] == '#':
            if l.startswith('#if'): cond.append('CMPgcc' in l and not l.startswith('#ifndef'))
            elif l.startswith('#else'): cond[-1] = not cond[-1]
            elif l.startswith('#endif'): cond.pop()
            continue
        if cond and not all(cond): continue
        q = None                                                    # a ! outside a string starts a comment
        for i, ch in enumerate(l):
            if q: q = None if ch == q else q
            elif ch in '\'"': q = ch
            elif ch == '!' and i != 5: l = l[:i]; break
        l = l.expandtabs(8)
        if not l.strip(): continue
        if out and len(l) > 5 and l[:5].strip() == '' and l[5] not in ' 0': out[-1] = out[-1].rstrip().rstrip('&') + l[6:]
        else: out.append(l.rstrip())
    return out
def split(s):
    """At the commas outside parentheses."""
    r = ['']; d = 0
    for ch in s:
        d += (ch == '(') - (ch == ')')
        if ch == ',' and d == 0: r.append('')
        else: r[-1] += ch
    return [x.strip() for x in r]

# ---- the shapes
class Decl:
    def __init__(self): self.par = {}; self.dim = {}; self.typ = {}; self.clen = {}
    def ev(self, e):
        e = re.sub(r'[A-Za-z_]\w*', lambda m: 'int' if m[0].upper() == 'INT' else str(self.par[m[0].upper()]), e); return int(eval(e.replace('/', '//')))
    def bounds(self, dims):
        r = []
        for d in split(dims):
            for e in d.split(':'): self.ev(e)                       # an error where a name is not known
            r.append(re.sub(r'\s|^1:', '', d))
        return r
    def read(self, path):
        for s in statements(path):
            t = s[6:].strip() if len(s) > 6 else s.strip(); u = t.upper()
            m = re.match(r'PARAMETER *\((.*)\)$', u)
            if m:
                for a in split(m[1]):
                    k, v = a.split('=', 1)
                    try: self.par[k.strip()] = self.ev(v)
                    except Exception: pass
                continue
            m = re.match(r'COMMON */ *\w* */(.*)$', u)
            if m: self.names(m[1], None, None, None); continue
            m = re.match(r'(INTEGER|REAL|LOGICAL|CHARACTER|DOUBLE PRECISION|DIMENSION)(\*\d+)?(.*)$', u)
            if not m: continue
            ty, star, rest = m[1], m[2], m[3]; ln = star[1:] if star else None
            if ty == 'CHARACTER' and rest.lstrip().startswith('('):
                j = rest.index(')'); ln = rest[rest.index('(') + 1:j].replace('LEN', '').replace('=', '').strip(); rest = rest[j + 1:]
            attr = None
            if '::' in rest:
                a, rest = rest.split('::', 1)
                if 'PARAMETER' in a:
                    for x in split(rest):
                        k, v = x.split('=', 1)
                        try: self.par[k.strip()] = self.ev(v)
                        except Exception: pass
                    continue
                d = re.search(r'DIMENSION *\((.*)\)', a)
                if d:
                    try: attr = self.bounds(d[1])
                    except Exception: pass
            elif re.match(r' *(FUNCTION|\()', rest): continue
            self.names(rest, None if ty == 'DIMENSION' else ty, ln, attr)
    def names(self, lst, ty, ln, attr):
        for x in split(lst):
            m = re.match(r'(\w+) *(?:\((.*?)\))?(?:\*(\d+))? *(?:/.*/)?$', x)
            if not m: continue
            n = m[1]
            try: dm = self.bounds(m[2]) if m[2] else attr
            except Exception: dm = None
            if dm: self.dim[n] = dm
            if ty: self.typ[n] = ty
            if ty == 'CHARACTER':
                try: self.clen[n] = self.ev(m[3] or ln or '1')
                except Exception: pass

# ---- the statements
READ = {'IFREAD': 'I', 'LFREAD': 'L', 'BFREAD': 'R', 'CHREAD': 'C'}
WRITE = {'IFWRIT': 'I', 'LFWRIT': 'L', 'BFWRIT': 'R', 'CHWRIT': 'C'}
def routine(path, name, put=True):
    """[line] of the routine, the layout lines of its reads or writes."""
    IO = WRITE if put else READ
    on = False; out = []; sub = {}; scal = {}; labels = []; pend = {}; alias = {}; blocks = []; tail = []
    def sb(e):
        e = re.sub(r'\bLEN\((\w+)\)', r'LEN_\1', e.replace(' ', ''))
        return re.sub(r'\b[A-Z_]\w*\b', lambda m: sub.get(m[0], m[0]), e)
    for s in statements(path):
        lab = s[:5].strip(); t = s[6:].strip(); u = t.upper()
        if re.match(r'(SUBROUTINE|ENTRY)', u):
            on = re.match(r'(?:SUBROUTINE|ENTRY) +(\w+)', u)[1] == name; continue
        if not on: continue
        if u == 'END': break
        if re.match(r'IF *\(.*\) *(GO *TO|RETURN|CALL FVSGET)', u) or u in ('RETURN', 'CONTINUE') and not lab: pass
        m = re.match(r'IF *\((.*)\) *THEN$', u)
        m1 = re.match(r'IF *\((.*?)\) *(CALL (?:CV|MS|RD|FM)\w+.*)$', u)
        mr = re.match(r'IF *\( *\.NOT\. *(\w+) *\) *RETURN$', u)
        if mr: out.append('if ' + {'LCLIMATE': 'LCLM'}[mr[1]]); tail = ['end']; continue
        cond = None; ms = re.match(r'IF *\((\w+)[^()]*\) *INTS *\( *(\d+) *\) *= *1$', u)
        if ms: scal[int(ms[2])] = ms[1]                             # INTS(22)=0, then IF (LAESTB) INTS(22)=1
        if m1: cond = sb(m1[1]); u = m1[2]; out.append('if ' + cond)
        md = re.match(r'DO +(?:(\d+) +)?(\w+) *= *([^,]+), *(.+)$', u)
        if m: blocks.append('if'); out.append('if ' + sb(m[1]))
        elif u == 'DO': blocks.append('')
        elif re.match(r'END *(IF|DO)$', u): blocks.pop() and out.append('end')
        elif md:
            sub.pop(md[2], None); out.append(f'do {md[2]}={sb(md[3])}:{sb(md[4])}')
            if md[1]: labels.append(md[1])
            else: blocks.append('do')
        elif u.startswith('CALL '):
            m = re.match(r'CALL +(\w+) *(?:\((.*)\))?$', u); f = m[1]; a = split(m[2]) if m[2] else []
            if f in IO:
                if IO[f] == 'C':
                    ref = alias.get(a[3], a[3]).replace(' ', ''); out.append(f'C {ref} 1')
                    if not put and a[3] in alias: pass
                else:
                    ref = a[3].replace(' ', ''); n = sb(a[4])
                    if ref in ('INTS', 'LOGICS', 'REALS', 'INTS2'):
                        if put:
                            for k in range(1, max(scal) + 1): out.append(f'{IO[f]} {scal[k]} 1')
                        else: out.append(('scalars', IO[f], n)); scal = {}
                        scal = {} if put else scal
                    else:
                        ref = re.sub(r'\((.*)\)', lambda m: '(' + sb(m[1]) + ')', ref)
                        out.append(f'{IO[f]} {alias.get(ref, ref)} {n}')
                        if not put: last = len(out) - 1; lastref = ref
            elif re.match(r'(VARPUT|CVPUT|MSPPPT|RDPPPT|FMPPPUT|ECNPUT|DBSPPPUT|CLPUT|CHPUT|DBSCHPUT|VARCHPUT|MSCHPUT)$', f): out.append('call ' + f)
            elif re.match(r'(VARGET|CVGET|MSPPGT|RDPPGT|FMPPGET|ECNGET|DBSPPGET|CLGET|CHGET|DBSCHGET|VARCHGET|MSCHGET)$', f):
                out.append('call ' + {'MSPPGT': 'MSPPPT', 'RDPPGT': 'RDPPPT', 'FMPPGET': 'FMPPPUT', 'DBSPPGET': 'DBSPPPUT'}.get(f, f.replace('GET', 'PUT')))
            elif f in ('GETNRPTS', 'SETNRPTS'): alias['__I'] = 'NRPTS'
        elif '=' in u and not u.startswith('PARAMETER') and re.match(r'[A-Z_]\w*(%\w+)? *(\(.*?\))? *=', u):
            l, r = [x.strip() for x in u.split('=', 1)]
            q = re.match(r'(INTS2?|LOGICS|REALS) *\( *(\d+) *\)$', l)
            if q and put:
                r = r.replace(' ', '')
                scal[int(q[2])] = 'NRPTS' if r == 'I' else {'0': '0', '1': scal.get(int(q[2]), '0')}.get(r, re.sub(r'\W', '_', r).strip('_') if not re.match(r'\w+$', r) else r)
            elif put and l in ('LC', 'RC', 'CT'): alias[l] = r.replace(' ', '')
            elif not put:
                q = re.match(r'(INTS2?|LOGICS|REALS) *\( *(\d+) *\)(\.EQ\.1)?$', r)
                if q: scal[int(q[2])] = l.replace(' ', '')
                elif r in ('LC', 'RC', 'CT'): out[last if r != 'CT' else -1] = out[last if r != 'CT' else -1].replace(' ' + r + ' ', ' ' + l.replace(' ', '') + ' ')
            elif re.match(r'\w+$', l) and l not in IO: sub[l] = '(' + sb(r) + ')' if re.search(r'\W', r) else sb(r)
            if not put and re.match(r'\w+$', l) and l != 'IP1' and not re.search(r'INTS|LOGICS|REALS', r) and r not in ('LC', 'RC', 'CT'): sub[l] = '(' + sb(r) + ')'
        while labels and lab == labels[-1]: labels.pop(); out.append('end')
        if cond: out.append('end')
        # a block of scalars that is read before it is taken apart
        if not put and scal and any(isinstance(x, tuple) for x in out):
            i = max(i for i, x in enumerate(out) if isinstance(x, tuple)); out[i] = (out[i][0], out[i][1], out[i][2], scal)
    r = []
    for x in out + tail:
        if isinstance(x, tuple): r += [f'{x[1]} {x[3].get(k, "?") if len(x) > 3 else "?"} 1' for k in range(1, 1 + max(x[3] if len(x) > 3 else [0]))]
        else: r.append(x)
    return tidy(r)
def tidy(r):
    """`do I=1:10 / C X(J)(I:I) 1 / end` is one string; blocks with nothing in them go."""
    ch = True
    while ch:
        ch = False
        for i in range(len(r) - 1):
            if r[i].startswith(('do ', 'if ')) and r[i + 1] == 'end': r[i:i + 2] = []; ch = True; break
            if i + 2 < len(r) and r[i].startswith('do ') and r[i + 2] == 'end' and r[i + 1].startswith('C '):
                v, a, b = re.match(r'do (\w+)=(.*):(.*)$', r[i]).groups(); m = re.match(rf'C (.*)\({v}:{v}\) 1$', r[i + 1])
                if m and a == '1': r[i:i + 3] = [f'C {m[1]} {b}']; ch = True; break
    r = [re.sub(r'^C (\w+)\((\w+)\)\((\w+):\3\) 1$', r'C \1(\3,\2) 1', x) for x in r]
    r = [re.sub(r'\.(GT|GE|LT|LE|NE|EQ)\.', lambda m: {'GT': '>', 'GE': '>=', 'LT': '<', 'LE': '<=', 'NE': '!=', 'EQ': '=='}[m[1]], x) for x in r]
    return [re.sub(r'\((\w+)\)(?=$|:|\+|-)', r'\1', x) if x.startswith('do ') or re.match(r'\w \S+ \(', x) else x for x in r]

PUTS = {'PUTSTD': 'putstd.f', 'VARPUT': 'varput.f', 'CVPUT': 'cvput.f', 'MSPPPT': 'mspppt.f', 'RDPPPT': 'rdpppt.f', 'FMPPPUT': 'fmppput.f', 'ECNPUT': 'ecnput.f', 'DBSPPPUT': 'dbsppput.f',
        'CLPUT': 'clputget.f', 'CHPUT': 'chput.f', 'DBSCHPUT': 'dbsppput.f', 'VARCHPUT': 'varput.f', 'MSCHPUT': 'mspppt.f'}
GETS = {'PUTSTD': ('GETSTD', 'getstd.f'), 'VARPUT': ('VARGET', 'varget.f'), 'CVPUT': ('CVGET', 'cvget.f'), 'MSPPPT': ('MSPPGT', 'msppgt.f'), 'RDPPPT': ('RDPPGT', 'rdppgt.f'),
        'FMPPPUT': ('FMPPGET', 'fmppget.f'), 'ECNPUT': ('ECNGET', 'ecnget.f'), 'DBSPPPUT': ('DBSPPGET', 'dbsppget.f'), 'CLPUT': ('CLGET', 'clputget.f'), 'CHPUT': ('CHGET', 'chget.f'),
        'DBSCHPUT': ('DBSCHGET', 'dbsppget.f'), 'VARCHPUT': ('VARCHGET', 'varget.f'), 'MSCHPUT': ('MSCHGET', 'msppgt.f')}
def words(lines):
    """Names used in layout lines."""
    return {w for l in lines for w in re.findall(r'[A-Z_]\w*(?:%\w+)?', l.split(' ', 1)[1] if ' ' in l else '')}

def includes(path):
    return [m[1].upper() for m in re.finditer(r"^ +INCLUDE +['\"](\S+?)['\"]", open(path, encoding='latin1').read().replace('\r', ''), re.M | re.I)]
# names that PUTSTD and the others give to parts of COMMON, and those of derived types
OTHER = {**{n: 'R 2' for n in ('RSEED', 'ESSEED', 'SEED0', 'SEED1', 'SVSED0', 'SVSED1')}, **{n: 'L' for n in ('LCLM', 'LCVGO', 'LFM', 'LMORED', 'LWRD')},
         **{n: 'I' for n in ('NRPTS', 'IDRDOUT_1', 'IDRDOUT_2', 'IDRDOUT_3', 'IP1')}, 'RDTREE': 'R MAXTRE', 'ROSUM': 'R 20 MAXCY1', 'CDMB': 'C 1',
         **{'BEC%' + n: f'C {k}' for n, k in (('REGION', 3), ('ZONE', 4), ('SUBZONE', 3), ('SERIES', 5), ('FULLNAME', 7), ('PRETTYNAME', 15))}}
T = {'CHARACTER': 'C', 'LOGICAL': 'L', 'INTEGER': 'I', 'REAL': 'R'}

def main():
    os.makedirs(OUT, exist_ok=True); lay = {}; rows = {}; check = '--check' in sys.argv; home = {}; miss = set()
    for v in VARS:
        src = sources(v); by = {os.path.basename(p).lower(): p for p in src if p.lower().endswith('.f')}; inc = {os.path.basename(p).upper(): p for p in src if p.upper().endswith('.F77')}
        for r, f in PUTS.items():
            if f not in by: continue
            L = routine(by[f], r)
            if check and v in ('ie', 'cr', 'sn', 'bc', 'oc', 'ak', 'em', 'ci', 'kt'):
                g, gf = GETS[r]; G = routine(by[gf], g, put=False)
                if G != L:
                    import difflib
                    print(f'== {v} {r}'); print('\n'.join(x for x in difflib.unified_diff(L, G, lineterm='', n=0) if not x.startswith(('---', '+++'))))
            d = Decl(); where = {}
            for i in includes(by[f]):
                k = set(d.dim) | set(d.typ)
                if i in inc: d.read(inc[i])
                for n in (set(d.dim) | set(d.typ)) - k: where[n] = i
            used = words(L) - set(PUTS) - {'I', 'II', 'J', 'K', 'ISUB', 'JSUB', 'MAX'}
            if 'IP1' in used and r != 'CVPUT': used.discard('IP1')
            # two COMMONs may have variables of the same name: the later one gets the routine's name in front
            ren = {}
            for n in used:
                h = home.setdefault(n, where.get(n))
                if n in where and h is not None and h != where[n]: ren[n] = f'{r}%{n}'
            if ren: L = [' '.join([l.split(' ', 1)[0], re.sub(r'[A-Z_]\w*(?:%\w+)?', lambda m: ren.get(m[0], m[0]), l.split(' ', 1)[1])]) if ' ' in l else l for l in L]
            lay.setdefault(r, {}).setdefault('\n'.join(L), []).append(v)
            used |= {w for n in used for x in d.dim.get(n, []) for w in re.findall(r'[A-Z_]\w*', x)}
            for n in used:
                if n == 'LEN_DBCN': row = str(d.clen['DBCN'])
                elif n in OTHER: row = OTHER[n]
                elif '%' in n: row = 'C 15' if 'NAME' in n else 'L MAXSP' if n.endswith('FIT') else 'R MAXSP'
                elif n in d.par and n not in d.dim: row = str(d.par[n])
                elif n in d.dim or n in d.typ:
                    t = T[d.typ.get(n, 'REAL' if n[0] not in 'IJKLMN' else 'INTEGER')]
                    row = ' '.join([t] + ([str(d.clen.get(n, 1))] if t == 'C' else []) + d.dim.get(n, []))
                else: miss.add((r, n)); continue
                x = rows.setdefault((ren.get(n, n), row), [])
                if v not in x: x.append(v)
    with open(f'{OUT}/layout.txt', 'w') as o:
        o.write("# The record of a stand in FVS's restart file. Made by tools/restart/make_layout.py from pg/putstd.f and the routines it calls; do not edit.\n")
        for r in PUTS:
            for L, vs in lay.get(r, {}).items():
                if L: o.write(f'@{r}' + ('' if len(vs) == len(VARS) else ' ' + ' '.join(vs)) + '\n' + L + '\n')
    with open(f'{OUT}/dims.txt', 'w') as o:
        for (n, s), vs in sorted(rows.items()): o.write(f"{'' if len(vs) == len(VARS) else ' '.join(vs)}|{n}|{s}\n")
    print('no declaration:', sorted(miss)); print('renamed:', sorted({n for n, _ in rows if '%' in n and n.split('%')[0] in PUTS}))
main()
