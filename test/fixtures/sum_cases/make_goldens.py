#!/usr/bin/env python3
"""make_goldens.py: <case>.sum = the summary of FVS<v>_up for <case>.key (v = the first two letters).
*_pvref*: STDINFO names a habitat code and the reference code of its list (fields 2 and 7) on a Region 6 forest, which PVREF6 turns into the
variant's own plant association. ie_no_trees: a stand without trees and one that is planted, with a forest type for the whole run."""
import glob,os,shutil,subprocess,tempfile
H=os.path.dirname(os.path.abspath(__file__))
for k in sorted(glob.glob(H+'/*.key')):
    c=os.path.basename(k)[:-4]
    with tempfile.TemporaryDirectory() as w:
        for x in('key','tre'): os.path.exists(f'{H}/{c}.{x}') and shutil.copy(f'{H}/{c}.{x}',f'{w}/{c}.{x}')
        subprocess.run(f'ulimit -c 0; ulimit -f 200000; timeout 60 /workspace/.fvsup/oracles/FVS{c[:2]}_up --keywordfile={c}.key',shell=True,cwd=w,capture_output=True)
        open(f'{H}/{c}.sum','w').write(open(f'{w}/{c}.sum').read().replace('\r',''))
    print(c,len(open(f'{H}/{c}.sum').readlines()))
