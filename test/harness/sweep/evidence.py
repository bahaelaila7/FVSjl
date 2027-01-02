#!/usr/bin/env python3
"""evidence.py: has an extension ACTED in a run? evidence(folder) reads what the corrected FVS wrote, never FVSjl, and returns {extension: value}, only where the value shows an effect. A heading in the report is none: the
tables of beetle and moth are printed with "NO" in every line. with_evidence(key, variant) adds the cards that make it visible."""
import collections, os, re, sqlite3
TABLES='SUMMARY COMPUTDB CUTLIDB ATRTLIDB CARBREDB FUELSOUT BURNREDB MORTREDB SNAGSUDB STRCLSDB POTFIRDB CLIMREDB MISRPTS ECONRPTS RDSUM RDDETAIL RDBBMORT REGREPTS'.split()
def with_evidence(key,variant):
    """The cards that make the evidence visible, before each PROCESS. The fire reports only where the case has the fire model already: they would switch it on."""
    out=[]; block=[]
    for l in key.split('\n'):
        if l.strip()=='PROCESS':
            t='\n'.join(block).upper(); add=['DATABASE']+TABLES+['END']
            if re.search(r'^FMIN',t,re.M): add=['FMIN','BURNREPT','MORTREPT','FUELREPT','CARBREPT','SNAGSUM','END']+add
            if re.search(r'^MISTOE',t,re.M) or variant not in('CS','LS','NE','SN','ON'): add=['MISTOE','MISTPRT','END']+add
            if re.search(r'^CLIMATE',t,re.M): add=['CLIMATE','CLIMREPT','END']+add
            out+=add; block=[]
        block.append(l); out.append(l)
    return '\n'.join(out)
FAILED=collections.Counter()      # queries that a table refused: a fault of this script, never 'nothing happened'
def evidence(d):
    e={}; p=d+'/out.db'; q=lambda s:[]
    if os.path.exists(p):
        c=sqlite3.connect(f'file:{p}?mode=ro',uri=True); have={r[0] for r in c.execute("select name from sqlite_master where type='table'")}
        def q(t,sel,where='1'):
            for n in (t,t+'_East',t+'_Metric',t+'_East_Metric'):
                if n in have:
                    m=(lambda z: z.replace('TPA','TPH').replace('Tpa','Tph')) if n.endswith('_Metric') else (lambda z: z); s=m(sel); where=m(where)
                    try: return c.execute(f'select {s} from {n} where {where}').fetchall()
                    except sqlite3.OperationalError as x: FAILED[f'{n}: {x}']+=1; return []
            return []
        x=lambda t,s,w='1': (q(t,s,w) or [(None,)])[0][0] or 0
        for name,val in dict(cut=x('FVS_CutList','count(*)','TPA>0') or x('FVS_Summary','sum(RTpa)'),
            fire=x('FVS_Mortality','sum(Killed_class1+Killed_class2+Killed_class3+Killed_class4+Killed_class5+Killed_class6+Killed_class7)') if x('FVS_BurnReport','count(*)') else 0,
            crown_fire=x('FVS_BurnReport','count(*)',"Fire_Type like '%ACTIVE%' or Fire_Type like '%PASSIVE%' or Fire_Type like '%COND%'"),
            root_mortality=x('FVS_RD_Sum','max(Mort_TPA)'), root_new=x('FVS_RD_Sum','max(New_Inf_Prp_Tot)'), root_spread=max(0,x('FVS_RD_Sum','max(RD_Area)')-x('FVS_RD_Sum','min(RD_Area)')),
            root_beetle=x('FVS_RD_Beetle','max(In_Inf_Mort+In_UnInf_Mort)'), mistletoe_infected=x('FVS_DM_Stnd_Sum','max(Inf_TPA)'), mistletoe_mortality=x('FVS_DM_Stnd_Sum','max(Mort_TPA)'),
            econ=x('FVS_EconSummary','count(*)','coalesce(Discounted_Cost,0)!=0 or coalesce(Discounted_Revenue,0)!=0'), econ_harvest=x('FVS_EconHarvestValue','count(*)','coalesce(Total_Value,0)!=0'),
            climate_mortality=x('FVS_Climate','max(ViabMort+dClimMort)'), climate_growth=x('FVS_Climate','count(*)','TPA>0 and abs(GrowthMult-1)>0.001'),
            regeneration=x('FVS_Regen_Tally','sum(TpaAll)'), sprouts=x('FVS_Regen_Sprouts','sum(SprtTpa)'), ingrowth=x('FVS_Regen_Ingrow','sum(IngrowthTpa)'),
            snags=x('FVS_SnagSum','max(Hard_soft_snags_total)'), harvest_carbon=x('FVS_Hrv_Carbon','max(Products)'), compute=x('FVS_Compute','count(*)'), structure=x('FVS_StrClass','count(*)','Stratum_1_Nom_Ht>0'),
            biomass=x('FVS_FIAVBC_Summary','count(*)','AbvGrdBio>0')).items():
            if val: e[name]=round(float(val),3)
        c.close()
    t=open(d+'/s.out',errors='replace').read() if os.path.exists(d+'/s.out') else ''
    done=collections.Counter(m[2].strip() for m in re.finditer(r'(?m)^ +([A-Z]{2,6}) +([A-Z][A-Z0-9 ]{1,9}?) +\d+ +DONE IN',t)); e['done']=dict(done)
    z=sum(int(v) for m in re.finditer(r'(?m)^ +COVER((?: +\d+){8,})',t) for v in m[1].split())
    if z: e['cover']=z
    last=lambda p: [x for x in re.findall(p,t) if float(x)]
    for n,x in dict(dfb=last(r'PROJECTED MORTALITY \(TREES/\w+\) : +([\d.]+)'), mpb=re.findall(r'(?m)^ +\d+ +\d{4} - \d{4} +[\d.]+ +YES',t), dftm=re.findall('SIMULATED TUSSOCK MOTH OUTBREAK IS YEAR',t),
                    wsbw=[1]*(done['DEFOL']+done['GENDEFOL']), rust=re.findall(r'(?m)^A\.C/T All(?= .*[1-9])',t)).items():
        if x: e[n]=len(x)
    if any(f.endswith('.svs') or f=='s_index.svs' for f in os.listdir(d)) or os.path.isdir(d+'/s'): e['pictures']=1
    return e
ALSO=dict(climate_mortality=('climate_growth',),mistletoe_infected=('mistletoe_mortality',),regeneration=('sprouts','ingrowth','done:PLANT','done:NATURAL'))      # shows the same: planted trees are in no table unless a tally follows
def acted(e,want):
    """Has the extension that a case wants acted? e: evidence(folder)"""
    return any(e['done'].get(w[5:]) if w.startswith('done:') else e.get(w) for w in (want,*ALSO.get(want,())))
