#!/usr/bin/env python3
"""make_goldens.py [cases]: the reference reports (<case>.ref) of the landscape cases.

EC cases: FVSppe, the East Cascades program of 2014 (last source with PPE, parent of commit bc6e2377), built privately with three
repairs: EVALSO gets LKECHO (evtact.f), PPAUSE writes what PPEGET reads (ppause.f), fmpphv.f is back. v_<variant>_* : the programs of the
other variants, FVSpp<variant>, from the same tree. q8b restores the run that q8 pauses, so it runs in the same directory.
PPE_PROGRAMS=<folder>: other programs, with the same names; the goldens are those of the programs with the corrections of docs/patches that concern landscape runs
(opexpn_iseqdn, htcalc_douglas_fir_exponent, evtact_branch_weight, ppevmi_growth_period, unapplied_ppevmi_option_pointers; for s4 and s10 opnewc_short_parms_lists), test/harness/sweep/landscape.py, and with SDICAL adding the trees in the order of today's FVS (vbase/sdical.f, IND1), which changes one digit in x.
c1 has CHEAPO and CALBSTAT cards, c1.f13 is their file; c2 has them on unit 17 (their program also has unapplied_ecvols_label). q6 and q7 are the same key file; q7 also has the program that sends activities back (tools2).
"""
import glob,os,shutil,subprocess,sys
H=os.path.dirname(os.path.abspath(__file__)); W=os.environ.get('PPEGOLD','/workspace/.postswap/ppe1227/gold'); P=os.environ.get('PPE_PROGRAMS','/workspace/.fvsup/tmp/ppe1227')
cases=sys.argv[1:] or sorted(os.path.basename(f)[:-4] for f in glob.glob(H+'/*.key'))
for c in cases:
    w=f'{W}/{c}'; v=c.split('_')[1] if c.startswith('v_') else ''
    exe=f'{P}/v/FVSpp{v}' if v else f'{P}/FVSppe_rd' if c in ('r1','s19') else f'{P}/FVSppe'
    extra=[f'{W}/q8/f94',f'{W}/q8/f95'] if c=='q8b' else []
    for x in glob.glob(f'{H}/{c}@*'): shutil.copy(x,os.environ.get('TMPDIR','/tmp')+'/'+x.split('@')[1]); extra.append(os.environ.get('TMPDIR','/tmp')+'/'+x.split('@')[1])
    env=dict(os.environ,PBIN=H+'/tools'+(':'+H+'/tools2' if c=='q7' else ''))
    print(c,subprocess.run([sys.executable,H+'/run_reference.py',exe,f'{H}/{c}.key',H+(f'/{v}pp.tre' if v else '/ecpp.tre'),w]+extra,env=env,capture_output=True,text=True).stdout.split(' {')[0])
    t=open(w+'/e.out',errors='replace').read().replace('\r','').split('\n')
    open(f'{H}/{c}.ref','w').write('\n'.join(l.rstrip() for l in t))
    for x in sorted(glob.glob(w+'/sel_*.txt')+glob.glob(w+'/act_*.txt')+glob.glob(w+'/PPE_MoreActivities.txt')):
        shutil.copy(x,f'{H}/{c}.{os.path.basename(x)}')
    if c=='q11':                                                                  # copies without headings, labels and weights
        for u in ('21','22','23'): shutil.copy(f'{w}/u{u}.txt',f'{H}/{c}.u{u}')
    if c=='p12':                                                                  # the headings of the tree lists: records, cycle, year, stand, weight, number
        open(f'{H}/p12.lists','w').write('\n'.join(' '.join((lambda f:f[1:5]+[f[11],f[13]])(l.split())) for l in open(w+'/e.tls') if l.startswith('-999'))+'\n')
    if c=='c1': open(f'{H}/c1.f13','w').write('\n'.join(l.rstrip() for l in open(w+'/NULL').read().split('\n')))      # CHEAPO's file has the last name of the list
