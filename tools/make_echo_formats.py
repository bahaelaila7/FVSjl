"""The FORMAT statements of INITRE for src/io/echo_formats.jl:  python3 tools/make_echo_formats.py <ForestVegetationSimulator> > src/io/echo_formats.jl"""
import re,sys
def formats(path):
    out={}; cur=None
    def flush():
        nonlocal cur
        if cur:
            m=re.match(r'\s*(\d+)\s+FORMAT\s*(\(.*)$',cur,re.I|re.S)
            if m: out[int(m[1])]=m[2].rstrip()
        cur=None
    def instr(t):
        q=None
        for c in t:
            if q: 
                if c==q: q=None
            elif c in "'\"": q=c
        return q
    for l in open(path,encoding='latin1').read().split('\n'):
        l=l.rstrip('\r')
        if not l.strip() or l[0] in 'Cc*!' or l.lstrip()[0:1]=='!' : continue
        if len(l)>5 and l[5] not in ' 0' and l[:5].strip()=='' :
            if cur is not None:
                if instr(cur): cur=cur.ljust(cl+0) if False else cur
                body=l[6:72]
                if instr(cur): cur=cur+' '*pad+body
                else: cur=cur.rstrip()+body
                pad=max(0,72-len(l)) if instr(cur) else 0
        else:
            flush()
            cur=l[:72]; pad=max(0,72-len(l)) if instr(cur) else 0
    flush()
    return out
R=sys.argv[1].rstrip('/')+'/'
b=formats(R+'vbase/initre.f'); m=formats(R+'metric/vbase/initre.f'); c=formats(R+'canada/bc/initre.f')
import re
used={}
for k,f in (('b','vbase/initre.f'),('m','metric/vbase/initre.f'),('c','canada/bc/initre.f')):
    t='\n'.join(l for l in open(R+f,encoding='latin1').read().split('\n') if l[:1] not in 'Cc*!')
    used[k]=set(int(x) for x in re.findall(r'WRITE\s*\(\s*(?:JOSTND|IOUT)\s*,\s*(\d+)',t,re.I))|set(int(x) for x in re.findall(r'^\s+(?:&|>|\S)?\s*WRITE\s*\(JOSTND,(\d+)',t,re.M))
def squeeze(x):                       # blanks between edit descriptors
    out='';q=None
    for c in x:
        if q:
            out+=c
            if c==q: q=None
        elif c in "'\"": q=c; out+=c
        elif c!=' ': out+=c
    return out
def lit(x): return '"'+x.replace('\\','\\\\').replace('"','\\"').replace('$','\\$')+'"'
print("""# =============================================================================
# echo_formats.jl - the FORMAT statements of INITRE by statement label: vbase/initre.f, then what metric/vbase/initre.f (ON)
# and canada/bc/initre.f (BC) write differently. Made from the Fortran with tools/make_echo_formats.py.
# =============================================================================
""")
def tab(n,d):
    print(f"const {n} = Dict{{Int,String}}(")
    for k in sorted(d): print(f"    {k} => {lit(squeeze(d[k]))},")
    print(")\n")
B={k:v for k,v in b.items() if k in used['b']}
tab('_INITRE_FMT',B)
tab('_INITRE_FMT_ON',{k:v for k,v in m.items() if k in used['m'] and B.get(k)!=v})
tab('_INITRE_FMT_BC',{k:v for k,v in c.items() if k in used['c'] and B.get(k)!=v})

# FORKOD: JFOR, the grinit IFOR, the messages of each reservation code (with its IFOR; SN: its KODFOR) and of each IFOR mapped to another
def statements(p):
    out=[]
    for l in open(p,encoding='latin1').read().split('\n'):
        l=l.rstrip('\r')
        if not l.strip() or l[0] in 'Cc*!' or l.lstrip()[0]=='!': continue
        if len(l)>5 and l[5] not in ' 0' and l[:5].strip()=='' and '\t' not in l[:6]: out[-1]+=l[6:72]
        else: out.append(l[:72])
    return out
print("# {v}/forkod.f by linked source: JFOR; IFOR (grinit); reservation codes => (IFOR or, SN, KODFOR; message); IFOR => (IFOR, message);")
print("# the message for an unknown code (first entry only where a source has several)")
print("const _FORKOD_MSG = Dict{String,@NamedTuple{jfor::Vector{Int},ifor0::Int,code::Dict{Int,Tuple{Int,String}},ifor::Dict{Int,Tuple{Int,String}},miss::String}}(")
for v in ['ak','bm','ca','ci','cr','cs','ec','em','ie','kt','ls','nc','ne','pn','sn','so','tt','ut','wc','ws','on']:
    d=R+('canada/on' if v=='on' else v)
    st=statements(d+'/forkod.f'); F=formats(d+'/forkod.f')
    jf=re.search(r'JFOR\s*/([^/]*)/',' '.join(st).replace(' ',''))[1]
    jfor=[]
    for t in jf.split(','):
        if '*' in t: n,x=t.split('*'); jfor+=[int(x)]*int(n)
        else: jfor.append(int(t))
    ifor0=int(re.search(r'^\s+IFOR *= *(\d+)','\n'.join(statements(d+'/grinit.f')),re.M)[1])
    sel=case=None; code={}; ifo={}; miss=None; fmt=None
    for x in st:
        y=x[6:].strip()
        m=re.match(r'SELECT CASE\s*\((.*)\)$',y)
        if m: sel=m[1]; case=None; continue
        m=re.match(r'CASE\s*\((.*)\)$',y)
        if m: case=m[1]; fmt=None; continue
        if y=='CASE DEFAULT': case=None; continue
        m=re.match(r'WRITE\(JOSTND,(\d+)\)(.*)',y)
        if m:
            f=squeeze(F[int(m[1])])
            if m[2]=='' and case: fmt=f
            elif 'JFOR(IFOR)' in m[2] and miss is None: miss=f
            continue
        m=re.match(r'(IFOR|KODFOR)\s*=\s*(\d+)$',y)
        if m and case and fmt and re.match(r'[\d,]+$',case):
            for c in case.split(','): (ifo if sel=='IFOR' else code).setdefault(int(c),(int(m[2]),fmt))
    for x in st:                                     # SN sets KODFOR before the WRITE
        pass
    if v=='sn':
        sel=case=None; kod=None
        for x in st:
            y=x[6:].strip()
            m=re.match(r'CASE\s*\((.*)\)$',y)
            if m: case=m[1]; kod=None; fmt=None
            m=re.match(r'KODFOR\s*=\s*(\d+)$',y)
            if m: kod=int(m[1])
            m=re.match(r'WRITE\(JOSTND,(\d+)\)$',y)
            if m: fmt=squeeze(F[int(m[1])])
            if case and kod and fmt and re.match(r'[\d,]+$',case):
                for c in case.split(','): code[int(c)]=(kod,fmt)
    print(f'    "{v}" => (jfor={jfor}, ifor0={ifor0},')
    for n,dd in (('code',code),('ifor',ifo)):
        print(f'        {n}=Dict{{Int,Tuple{{Int,String}}}}('+(','.join(f'\n            {k} => ({a}, {lit(f)})' for k,(a,f) in sorted(dd.items())))+'),')
    print(f'        miss={lit(miss)}),')
print(')')
