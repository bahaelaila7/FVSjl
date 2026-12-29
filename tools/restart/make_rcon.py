#!/usr/bin/env python3
"""make_rcon.py <Fortran source> <output>: data/restart/rcon.txt, the constants of the site (rcon.f: DGCONS, HTCONS, CRCONS, MORCON, REGCON).

FVS computes them once and keeps them in COMMON; FVSjl computes them where they are used, so a restart file for FVS needs them computed. The
statements of these ENTRYs and their DATA are taken from the source and written in Julia's syntax, one section per variant and routine; restart_rcon.jl
evaluates them. Only what leads to a variable of the restart file is kept.
"""
import os, re, sys
SRC, OUT = sys.argv[1:3]
HERE = os.path.dirname(os.path.abspath(__file__)); DATA = os.path.join(HERE, '..', '..', 'data', 'restart')
DIRS = {'bc': 'canada/bc', 'on': 'canada/on'}
VARIANTS = "ak bc bm ca ci cr cs ec em ie kt ls nc ne oc on op pn sn so tt ut wc ws".split()
ENTRIES = ('DGCONS', 'HTCONS', 'CRCONS', 'MORCON', 'REGCON')

stored = set()
for l in open(os.path.join(DATA, 'layout.txt')):
    m = re.match(r'[ILRC] ([A-Z_0-9%]+)', l)
    if m: stored.add(m.group(1))

def which(v, name):
    """The file that has routine `name` in the program of variant v, by its list of sources."""
    sl = os.path.join(SRC, 'bin', f'FVS{v}_sourceList.txt')
    for p in open(sl, encoding='latin1').read().replace('\r', '').split('\n'):
        p = p.strip().strip('"')
        if p.lower().endswith('.f'):
            f = os.path.normpath(os.path.join(SRC, 'bin', p))
            if not os.path.exists(f): continue
            t = cache.setdefault(f, open(f, encoding='latin1').read().replace('\r', ''))
            if re.search(rf'^\s+ENTRY\s+{name}\b', t, re.I | re.M): return f, t
    return None, None
cache = {}

def statements(t):
    """Fortran statements (label, text), continuation lines joined, comments dropped, upper case outside strings."""
    out = []
    for l in t.split('\n'):
        if l[:1] in ('C', 'c', '*', '!', '#') or not l.strip(): continue
        l = l.expandtabs(8)
        s = l[:72]
        if '!' in s and "'" not in s: s = s[:s.index('!')]
        if not s.strip(): continue
        if len(s) > 5 and s[5] not in ' 0' and not s[:5].strip():
            out[-1][1] += s[6:]
        else: out.append([s[:5].strip(), s[6:]])
    return [(a, b.strip().upper()) for a, b in out]

def split(s, sep=','):
    r, d, q = [''], 0, False
    for ch in s:
        if ch == "'": q = not q
        d += (ch == '(') - (ch == ')')
        if ch == sep and d == 0 and not q: r.append('')
        else: r[-1] += ch
    return [x.strip() for x in r]

FUN = {'ALOG': 'log', 'LOG': 'log', 'EXP': 'exp', 'SIN': 'sin', 'COS': 'cos', 'SQRT': 'sqrt', 'INT': 'int', 'IFIX': 'int', 'FLOAT': 'float', 'REAL': 'float',
       'MAX': 'max', 'AMAX1': 'max', 'MAX0': 'max', 'MIN': 'min', 'AMIN1': 'min', 'MIN0': 'min', 'ABS': 'abs', 'NINT': 'nint', 'MOD': 'mod', 'TAN': 'tan', 'TRIM': 'trim'}
def expr(s):
    """A Fortran expression in Julia's syntax: numbers get f0, arrays brackets."""
    s = re.sub(r"\.(AND|OR|NOT|EQ|NE|GT|GE|LT|LE|TRUE|FALSE)\.", lambda m: {'AND': '&&', 'OR': '||', 'NOT': '!', 'EQ': '==', 'NE': '!=', 'GT': '>', 'GE': '>=',
               'LT': '<', 'LE': '<=', 'TRUE': 'true', 'FALSE': 'false'}[m.group(1)], s)
    s = s.replace('/=', '!=')
    out, i, st = '', 0, []
    tok = re.compile(r"'[^']*'|(?:\d+\.\d*|\.\d+|\d+(?=E[+-]?\d))(?:E[+-]?\d+)?|\d+|[A-Z][A-Z_0-9%]*|\*\*|==|!=|>=|<=|&&|\|\||true|false|\S")
    for m in tok.finditer(s):
        x = m.group(0)
        if x[0] == "'": out += '"' + x[1:-1] + '"'
        elif x in ('true', 'false'): out += x
        elif re.match(r'[\d.]', x) and not x.isdigit():
            a, _, b = x.partition('E'); a = '0' + a if a[0] == '.' else a; a = a + '0' if a[-1] == '.' else a
            out += a + 'f' + (str(int(b)) if b else '0')
        elif x == '**': out += '^'
        elif re.match(r'[A-Z]', x):
            nxt = s[m.end():].lstrip()[:1]
            x = x.replace('%', '_')
            if nxt == '(' and x in FUN: out += FUN[x]; st.append(')')
            elif nxt == '(': out += x; st.append(']')
            else: out += x
        elif x == '(':
            if st and st[-1] in ')]' and re.search(r'[A-Za-z_0-9]$', out): st[-1] = st[-1].lower() + '!'; out += '(' if st[-1][0] == ')' else '['
            else: st.append(')!'); out += '('
        elif x == ')': out += st.pop()[0]
        else: out += f' {x} ' if x in ('&&', '||', '==', '!=', '>=', '<=', '<', '>') else x
    return out

def dims(st):
    d = {}
    for _, s in st:
        m = re.match(r'(REAL|INTEGER|LOGICAL|DIMENSION|DOUBLE PRECISION|CHARACTER(?:\*\d+|\*\(\*\))?)\s*(?:\*\d+)?\s*(?:::)?\s*(.*)', s)
        if m and not re.match(r'.*FUNCTION', s):
            for x in split(m.group(2)):
                k = re.match(r'([A-Z][A-Z_0-9]*)\s*\((.*)\)', x)
                if k: d[k.group(1)] = k.group(2)
                elif re.fullmatch(r'[A-Z][A-Z_0-9]*', x): d.setdefault(x, '')
    return d

def number(x, par):
    x = x.strip()
    if x in par: return str(par[x])
    return expr(x)
def data(st, par):
    """DATA statements: name -> list of values as text with n*x runs, or (name, subscripts) for parts of arrays."""
    r = []
    for _, s in st:
        m = re.match(r'DATA\s*(.*)', s)
        if not m or not re.match(r'DATA(\s|[A-Z(])', s) or re.match(r'DATA\w*\s*[=(].*=', s) and '/' not in s: continue
        p = m.group(1)
        parts = p.split('/')
        for i in range(0, len(parts) - 1, 2):
            names, vals = parts[i].strip(' ,'), parts[i+1]
            r.append((names, [v for v in split(vals)]))
    return r

def translate(t, name):
    st = statements(t)
    # the program unit with the ENTRY
    a = b = None; u0 = 0
    for i, (lab, s) in enumerate(st):
        if re.match(rf'ENTRY\s*{name}\b', s): a = i
        if re.fullmatch(r'END(\s*(SUBROUTINE|FUNCTION).*)?', s):
            if a is not None: b = i; break
            u0 = i + 1
    unit = st[u0:b]; body = st[a+1:b]
    par = {}
    for _, s in unit:
        m = re.match(r'PARAMETER\s*\((.*)\)', s)
        if m:
            for x in split(m.group(1)): k, v = x.split('=', 1); par[k.strip()] = v.strip()
    d = dims(unit); out = []
    # executable statements; GOTO only as given by the pattern below
    ends = []
    def assign(s): 
        k = 0; dep = 0
        for i, ch in enumerate(s):
            dep += (ch == '(') - (ch == ')')
            if ch == '=' and dep == 0: k = i; break
        return f'{expr(s[:k])} = {expr(s[k+1:])}'
    def simple(s):
        if s == 'RETURN': return 'return'
        if re.match(r'(CONTINUE|WRITE|CALL DBCHK|FORMAT)', s): return ''
        if s.startswith('CALL'): return 'call ' + s[4:].strip()
        m = re.match(r'GO\s*TO\s*(\d+)', s)
        if m: return f'goto {m.group(1)}'
        if s.startswith('GO TO') or s.startswith('GOTO'): return 'goto? ' + s
        return assign(s)
    for lab, s in body:
        if re.match(r'(DATA[\s/(]|DATA[A-Z]|FORMAT|SAVE|REAL|INTEGER|LOGICAL|DIMENSION|PARAMETER)', s) and not re.match(r'DATA\w*\s*=', s) and '=' not in s.split('/')[0]: continue
        if lab: out.append(f'label {lab}')
        m = re.match(r'DO\s*(\d+)?\s*,?\s*([A-Z]\w*)\s*=\s*(.*)', s)
        if m and ',' in m.group(3):
            r = [expr(x) for x in split(m.group(3))]
            out.append(f'for {m.group(2)} = {r[0]}:{r[1]}' if len(r) == 2 else f'for {m.group(2)} = {r[0]}:{r[2]}:{r[1]}'); ends.append(m.group(1))
        elif re.match(r'SELECT\s*CASE', s): out.append('select ' + expr(s[s.index('('):])); 
        elif re.match(r'CASE\s*DEFAULT', s): out.append('case default')
        elif re.match(r'CASE\s*\(', s): out.append('case ' + s[s.index('(')+1:-1])
        elif re.match(r'END\s*SELECT', s): out.append('endselect')
        elif re.match(r'IF\s*\(', s):
            i = s.index('('); dep = 0
            for j in range(i, len(s)):
                dep += (s[j] == '(') - (s[j] == ')')
                if dep == 0: break
            cond, rest = expr(s[i+1:j]), s[j+1:].strip()
            if rest == 'THEN': out.append(f'if {cond}')
            else:
                x = simple(rest)
                if x: out += [f'if {cond}', x, 'end']
        elif re.match(r'ELSE\s*IF', s): out.append('elseif ' + expr(s[s.index('(')+1:s.rindex(')')]))
        elif s == 'ELSE': out.append('else')
        elif re.fullmatch(r'END\s*IF', s) or re.fullmatch(r'END\s*DO', s): out.append('end'); (re.fullmatch(r'END\s*DO', s) and ends.pop())
        else:
            x = simple(s)
            if x: out.append(x)
        while lab and ends and ends[-1] == lab: out.append('end'); ends.pop()
    return out, data(unit, par), d, par

# ── from lines to a tree ─────────────────────────────────────────────────────
def tree(lines):
    pos = 0
    def block(stop):
        nonlocal pos
        r = []
        while pos < len(lines):
            l = lines[pos]
            if any(l == x or l.startswith(x + ' ') for x in stop): return r
            pos += 1
            if l.startswith('for '):
                m = re.match(r'for (\w+) = (.*)', l); b = block(['end']); pos += 1; r.append(['for', m.group(1), m.group(2), b])
            elif l.startswith('if '):
                arms = [[l[3:], block(['elseif', 'else', 'end'])]]
                while not lines[pos] == 'end':
                    c = lines[pos]; pos += 1
                    arms.append([c[7:] if c.startswith('elseif') else 'true', block(['elseif', 'else', 'end'])])
                pos += 1; r.append(['if', arms])
            elif l.startswith('select '):
                x = l[7:]; arms = []; block(['case', 'endselect'])
                while lines[pos] != 'endselect':
                    c = lines[pos][5:]; pos += 1; cs = []
                    for y in split(c):
                        ab = y.split(':') if "'" not in y else [y]
                        cs.append(f'{x} == {expr(y)}' if len(ab) == 1 else f'{x} >= {ab[0]} && {x} <= {ab[1]}')
                    arms.append(['true' if c == 'default' else ' || '.join(f'({y})' for y in cs), block(['case', 'endselect'])])
                pos += 1; arms.sort(key=lambda a: a[0] == 'true'); r.append(['if', arms])
            elif l == 'return': r.append(['return'])
            elif l.startswith(('goto', 'label', 'call')): r.append(l.split(' ', 1))
            else: a, b = l.split(' = ', 1); r.append(['=', a, b])
        return r
    return block([])

NAME = re.compile(r'(?<![\w.])[A-Z][A-Z_0-9]*')
def names(x): return set(NAME.findall(re.sub(r'"[^"]*"', '', x)))
def base(l): m = NAME.match(l); return m.group(0) if m else l
def need(tr, w):
    """The variables needed when those of `w` are."""
    while True:
        n = len(w)
        def walk(b, ctx):
            hit = False
            for x in b:
                if x[0] == '=':
                    if base(x[1]) in w: hit = True; w.update(names(x[1]) | names(x[2]))
                elif x[0] == 'for':
                    if walk(x[3], ctx): hit = True; w.update(names(x[2])); 
                elif x[0] == 'if':
                    if any([walk(a[1], ctx) for a in x[1]]): hit = True; [w.update(names(a[0])) for a in x[1]]
                elif x[0] == 'goto': hit = True
            return hit
        walk(tr, None)
        if len(w) == n: return w
def prune(b, w):
    r = []
    for x in b:
        if x[0] == '=' and base(x[1]) in w: r.append(x)
        elif x[0] == 'for':
            y = prune(x[3], w)
            if any(z[0] not in ('goto', 'label') for z in y): r.append(['for', x[1], x[2], y])
        elif x[0] == 'if':
            y = [[a[0], prune(a[1], w)] for a in x[1]]
            if any(a[1] for a in y): r.append(['if', y])
        elif x[0] in ('goto', 'label'): r.append(x)
        elif x[0] == 'call': print('   call dropped:', x[1])
    return r
def gotos(b, out=None):
    """GO TO a later label of the same or an outer block: what lies between is under the opposite condition."""
    for x in b:
        if x[0] == 'for': x[3] = gotos(x[3])
    r = []
    for i, x in enumerate(b):
        if x[0] == 'if' and len(x[1]) == 1 and len(x[1][0][1]) >= 1 and x[1][0][1][-1][0] == 'goto':
            lab = x[1][0][1][-1][1]; j = next((k for k in range(i + 1, len(b)) if b[k] == ['label', lab]), None)
            if j is None: print('   goto', lab, 'not resolved'); r.append(x); continue
            return r + [['if', [[x[1][0][0], x[1][0][1][:-1]], ['true', gotos(b[i+1:j])]]]] + gotos(b[j:])
        if x[0] == 'goto': print('   goto', x[1], 'left')
        elif x[0] != 'label': r.append(x)
    return r
def show(b, k=0):
    p = ' ' * k; r = []
    for x in b:
        if x[0] == '=': r.append(f'{p}{x[1]} = {x[2]}')
        elif x[0] == 'for': r += [f'{p}for {x[1]} = {x[2]}'] + show(x[3], k + 1) + [p + 'end']
        elif x[0] == 'if':
            for n, a in enumerate(x[1]):
                if n and a[0] == 'true' and not a[1]: continue
                r += [p + ('if ' + a[0] if n == 0 else 'else' if a[0] == 'true' else 'elseif ' + a[0])] + show(a[1], k + 1)
            r.append(p + 'end')
    return r

# ── DATA ─────────────────────────────────────────────────────────────────────
def variant_par(v):
    p = {}
    for l in open(os.path.join(DATA, 'dims.txt')):
        vs, n, d = l.strip().split('|')
        if (not vs or v in vs.split()) and d.isdigit(): p[n] = int(d)
    return p
def ival(x, env):
    x = re.sub(r'[A-Z]\w*', lambda m: str(env[m.group(0)]), x.replace('/', '//')); return int(eval(x))
def fill(name, da, d, par, isint):
    """The initial values of an array, None when it has none."""
    shape = [ival(x, par) for x in split(d[name])] if d.get(name) else [1]
    n = 1
    for x in shape: n *= x
    a = [None] * n; found = False
    def lin(ix):
        k = 0; m = 1
        for i, s in zip(ix, shape): k += (i - 1) * m; m *= s
        return k
    def places(t, env):
        t = t.strip()
        if t[0] == '(':
            q = split(t[1:-1]); c = next(i for i, y in enumerate(q) if re.match(r'[A-Z]\w*\s*=', y))
            v, lo = [y.strip() for y in q[c].split('=')]; hi = q[c+1]; step = int(q[c+2]) if len(q) > c + 2 else 1; r = []
            for i in range(ival(lo, env), ival(hi, env) + 1, step):
                for y in q[:c]: r += places(y, {**env, v: i})
            return r
        m = re.match(r'([A-Z]\w*)\s*(?:\((.*)\))?$', t); k = m.group(1)
        if m.group(2): return [(k, lin([ival(y, env) for y in split(m.group(2))]))] if k == name else [(k, 0)]
        if k == name: return [(k, i) for i in range(n)]
        z = 1
        for y in (split(d[k]) if d.get(k) else []): z *= ival(y, par)
        return [(k, 0)] * z
    for ns, vals in da:
        if not re.search(rf'\b{name}\b', ns): continue
        found = True; pl = [y for t in split(ns) for y in places(t, par)]; vs = []
        for v in vals:
            if '*' in v and "'" not in v.split('*')[0]:
                c, x = v.split('*', 1); vs += [x.strip()] * ival(c.strip(), par)
            else: vs.append(v)
        if len(pl) != len(vs): print('   DATA', name, len(pl), 'places', len(vs), 'values')
        for (k, i), v in zip(pl, vs):
            if k == name: a[i] = v
    if not found: return None
    r = []
    for v in a:
        v = '0' if v is None else v.replace(' ', '')
        if v[0] == "'": r.append(v[1:-1].strip() or '_')
        else:
            v = str(par[v]) if v in par else {'.TRUE.': '1', '.FALSE.': '0'}.get(v, v)
            r.append(str(int(float(v))) if isint else repr(float(v)).rstrip('0').rstrip('.') if 'e' not in repr(float(v)) else repr(float(v)))
    runs = []
    for v in r:
        if runs and runs[-1][1] == v: runs[-1][0] += 1
        else: runs.append([1, v])
    return shape, ' '.join(v if k == 1 else f'{k}*{v}' for k, v in runs)

if __name__ == '__main__':
    texts = {}
    for v in VARIANTS:
        if v == 'bc': continue                                          # its constants are structures FVSjl keeps (_w_bc!)
        for e in ENTRIES:
            f, t = which(v, e)
            if f is None: continue
            texts.setdefault((e, f, variant_par(v)['MAXSP']), []).append(v)
    out = ['# The constants of the site: tools/restart/make_rcon.py makes this file from the Fortran source (ENTRY DGCONS, HTCONS, CRCONS, MORCON, REGCON).']
    KEPT = {'DGCON', 'ATTEN', 'SMCON', 'ZRAND', 'CEPMRT', 'SLPMRT', 'TPAMRT'}   # FVSjl keeps these (_RST_MAP)
    for (e, f, _), vs in texts.items():
        print(os.path.relpath(f, SRC), e, *vs)
        lines, da, d, par = translate(cache[f], e); par = {**par, **variant_par(vs[0])}
        par = {k: (int(x) if str(x).lstrip('-').isdigit() else x) for k, x in par.items()}
        t = gotos(tree(lines)); w = need(t, {x for x in stored if x not in KEPT and x not in ('ISPHAB',)} & {base(l.split(' = ')[0]) for l in lines if ' = ' in l and not l.startswith(('for', 'if', 'else', 'select'))})
        t = prune(t, w); body = show(t)
        if not body: continue
        used = set().union(*[names(l) for l in body]); lhs = set()
        def tgt(b):
            for x in b:
                if x[0] == '=': lhs.add(base(x[1]))
                elif x[0] == 'for': lhs.add(x[1]); tgt(x[3])
                elif x[0] == 'if': [tgt(a[1]) for a in x[1]]
        tgt(t)
        if not any(re.match(r'\s*[A-Z][^ ]* = ', l) for l in body): continue
        out.append(f'@{" ".join(vs)}')
        for n in sorted(used - set(par)):
            z = fill(n, da, d, par, n[0] in 'IJKLMN') if n in d or any(re.search(rf'\b{n}\b', q[0]) for q in da) else None
            if z and not (n in stored and n not in lhs and n in ('IFOR',)): out.append(f'data {n} {"I" if n[0] in "IJKLMN" else "R"} {" ".join(map(str, z[0]))} | {z[1]}')
            elif n in d and d[n] and n not in stored: out.append(f'data {n} {"I" if n[0] in "IJKLMN" else "R"} {" ".join(str(ival(q, par)) for q in split(d[n]))} |')
            elif n not in lhs and n not in stored and n not in par: print('   not known:', n)
        out += body
    open(OUT, 'w').write('\n'.join(out) + '\n'); print(len(out), 'lines')
