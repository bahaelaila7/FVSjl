"""build.py <folder> <variants|all> <patch> ...: the reference of the sweep and of the goldens, FVS with the corrections that FVSjl has.

    python3 build.py <folder> all $(cat patches.txt) $PWD/as_live_cheapo_units $PWD/autoestb_echo $PWD/organon_quad_limit $PWD/bc_sthgzone_by_set

BASE is FVS (upstream 5fa2d247, with the guards of the shared programs FVS<v>_up) with the patches of base_patches.txt, in this order. patches.txt are the
patches of docs/patches added on top. as_live_cheapo_units takes out a correction of base_patches.txt for which more than one correction is possible: there
FVSjl follows FVS (docs/FVS_SOURCE_BUGS.md). bc_sthgzone_by_set.patch: BASE has the first version of livecrash_bc_sthgzone.patch. organon_quad_limit.patch: BASE has the guard of livecrash_organon_quad_underflow.patch with the limit -87. autoestb_echo.patch: BASE has unapplied_bc_on_keyword_echo.patch without its wider field of FORMAT 425 (one hunk "FAILED"). "Reversed (or previously applied)" says that BASE has the hunk already; any other message has to be looked at.
The patched files go to <folder>/f, the programs to <folder>/FVS<v>, the names of the patches with their SHA-256 to <folder>/patches.txt (sweep.py compares it with that of
the clean reference, clean.sh). insects.sh builds the same programs with the insect and blister rust models, and applies the patches of the list for these models, which are
passed over here. Only variants that compile a touched file are built (with 'all'); with 'none' only the files are written."""
import sys,os,re,subprocess,hashlib
from concurrent.futures import ThreadPoolExecutor
R=os.environ.get('BASE','/workspace/.fvsup/tmp/repaired1229'); T='/workspace/.fvsup/tmp/strict'; P=os.path.abspath(os.path.dirname(os.path.abspath(__file__))+'/../../../../docs/patches')+'/'
H,vs,ps=sys.argv[1],sys.argv[2],sys.argv[3:]
LIST={('on','fire/base/fmsvol.f'):'canada/on/fmsvol.f'}      # changes of bin/FVS<v>_sourceList.txt (livecrash_on_nvel_call_args.patch)
V='ak bc bm ca ci cr cs ec em ie kt ls nc ne oc on op pn sn so tt ut wc ws'.split()
os.makedirs(H+'/f',exist_ok=True); touched=set()
lst=''.join(f"{os.path.basename(p)} {hashlib.sha256(open(os.path.join(P,p)+'.patch','rb').read()).hexdigest()}\n" for p in ps); own=H+'/patches.txt'
if os.path.exists(own) and open(own).read()!=lst: sys.exit(f'{H} has programs with other patches: use a new folder')
open(own,'w').write(lst)
for p in ps:
    t=open(os.path.join(P,p)+'.patch',encoding='latin-1',newline='').read().replace('\r\n','\n')
    for part in re.split(r'(?m)^(?=diff --git |--- a/)',t):
        m=re.search(r'\+\+\+ b/(\S+)',part)
        if not m: continue
        f=m.group(1)
        if not os.path.exists(f'{R}/src/{f}'): continue
        d=f'{H}/f/{f}'; os.makedirs(os.path.dirname(d),exist_ok=True)
        if f not in touched: open(d,'w',encoding='latin-1',newline='').write(open(f'{R}/src/{f}',encoding='latin-1',newline='').read().replace('\r\n','\n'))
        touched.add(f)
        r=subprocess.run(['patch','-N','-s','--no-backup-if-mismatch','-r','-',d],input=part,capture_output=True,text=True,encoding='latin-1')
        if r.returncode: print('??',p,f,(r.stdout+r.stderr).strip().replace('\n',' | ')[:300])
if vs=='none': sys.exit()
def program(v):
    src=open(f'{T}/fvs/bin/FVS{v}_sourceList.txt').read().split(); a=[]
    for r in src:
        p=os.path.normpath('bin/'+r)
        q=LIST.get((v,p),p)
        if q in touched: a+=[p,f'{H}/f/{q}']
        elif q!=p: a+=[p,f'{R}/src/{q}']
    if not a:
        return v+' not touched'
    r=subprocess.run(['bash',os.path.dirname(os.path.abspath(__file__))+'/dbg.sh',v]+a,capture_output=True,text=True)
    if r.returncode: return f'{v} FAILED '+' '.join(l for l in (r.stdout+r.stderr).split('\n') if 'rror' in l or '.f:' in l)[:300]
    subprocess.run(['cp',f'{R}/dbg/FVS{v}',f'{H}/FVS{v}'],check=True); return f'{v} {len(a)//2} files'
with ThreadPoolExecutor(int(os.environ.get('JOBS','1'))) as e:                # JOBS: variants at a time
    for l in e.map(program,V if vs=='all' else vs.split(',')): print(l,flush=True)
