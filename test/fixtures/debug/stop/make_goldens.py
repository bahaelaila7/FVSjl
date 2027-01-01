#!/usr/bin/env python3
"""make_goldens.py [case]: DEBUG text of runs that stop at a stop point and go on from the restart file, from FVS{v}_up.

<case>.key is the keyword file (DEBUG for all routines, a thinning in the second cycle, IE also a fire); the stand is one of test/fixtures/tiered/<v>.
<case><p>.a.gz: the report when the program has stopped at point p; <case><p>.s.gz: the report when the second program has ended.
ORACLES=<folder> takes other programs. The values of ie_thin are those of the repaired reference (test/harness/sweep/reference): fmsadd_broken_top_mean_height."""
import glob,gzip,os,re,shutil,subprocess,sys,tempfile
H=os.path.dirname(os.path.abspath(__file__)); O=os.environ.get('ORACLES','/workspace/.fvsup/oracles')+'/FVS%s_up'
for k in sorted(glob.glob(H+'/*.key')):
    c=os.path.basename(k)[:-4]; v=c[:2]
    if sys.argv[1:] and c not in sys.argv[1:]: continue
    t=open(k).read(); year=re.search(r'^THINBTA +(\d+)',t,re.M).group(1)
    for p in range(1,7):
        with tempfile.TemporaryDirectory() as d:
            shutil.copy(k,d+'/s.key'); shutil.copy(f'{H}/../../tiered/{v}/stands.db',d+'/stands.db'); rc=[]
            for f,a in (('a',f'--keywordfile=s.key --stoppoint={p},{year},st.fvs'),('s','--restart=st.fvs')):
                rc.append(subprocess.run(f'ulimit -c 0; ulimit -f 200000; timeout 90 {O%v} {a}',shell=True,cwd=d,capture_output=True).returncode)
                with open(f'{H}/{c}{p}.{f}.gz','wb') as g: g.write(gzip.compress(open(d+'/s.out','rb').read(),9,mtime=0))
            open(f'{H}/{c}{p}.rc','w').write('%d %d\n'%tuple(rc)); print(c,p,rc)
