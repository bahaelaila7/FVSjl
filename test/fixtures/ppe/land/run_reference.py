#!/usr/bin/env python3
"""ref.py <exe> <key> <tre> <outdir> : run a PPE reference program; private work dir."""
import sys,os,shutil,subprocess
exe,key,tre,w=sys.argv[1:5]
os.makedirs(w,exist_ok=True)
for f in os.listdir(w): os.remove(os.path.join(w,f))
open(w+'/e.key','w').write(open(key).read().replace('\r',''))
if tre!='-': open(w+'/e.tre','w').write(open(tre).read().replace('\r',''))
else: open(w+'/e.tre','w').write('')
for x in sys.argv[5:]: shutil.copy(x,w)
rsp='\n'.join(['f95','f94','f14','e.key','e.tre','e.out','e.tls','e.sum','NULL'])+'\n'
env=dict(os.environ,PATH=os.environ.get('PBIN','/workspace/.fvsup/tmp/ppefire/bin')+':'+os.environ['PATH'])
r=subprocess.run('ulimit -c 0; ulimit -f 200000; timeout 100 '+exe,shell=True,cwd=w,input=rsp,text=True,capture_output=True,env=env)
open(w+'/stdout','w').write(r.stdout); open(w+'/stderr','w').write(r.stderr)
print('rc',r.returncode,{f:os.path.getsize(w+'/'+f) for f in sorted(os.listdir(w))}); print(r.stderr[-400:])
