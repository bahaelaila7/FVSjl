#!/usr/bin/env python3
"""features.py: one row for each stand of the inventory in features.db (table S), from the stand and the tree table (read-only). Trees: records, live and dead, trees per acre, basal area, quadratic mean diameter,
largest and smallest diameter, number of species, the share of the basal area of the eight largest species (text: SPP:share), share of records without height or crown, topkilled, damage codes, seedlings only."""
import sqlite3,sys,time,json,math
F,O=sys.argv[1],sys.argv[2]+'/features.db'      # the inventory database, the folder of the order
m=sqlite3.connect(f'file:{F}?mode=ro',uri=True); m.execute('pragma temp_store=2'); t0=time.time(); T={}
q="select STAND_CN,SPECIES,HISTORY,DIAMETER,TREE_COUNT,HT,CRRATIO,HTTOPK,DAMAGE1,DAMAGE2,DAMAGE3,CULL,TREEVALUE,DG,PLOT_ID from FVS_TREEINIT_COND"
fl=lambda x: float(x) if x not in (None,'') else 0.0
n=0; cur=None; a=None
for cn,sp,h,d,tc,ht,cr,tk,d1,d2,d3,cu,tv,dg,pl in m.execute(q):
    n+=1
    if cn!=cur: a=T.get(cn); cur=cn
    if a is None: a=T[cn]=[0,0,0.0,0.0,0.0,99.0,0,0,0,0,{},set(),0,0,set()]
    d=fl(d); tc=fl(tc) or 1.0
    try: dead=int(float(h or 0)) in (6,7,8,9)
    except ValueError: dead=False
    if dead: a[1]+=1
    else:
        b=0.005454154*d*d*tc; a[0]+=1; a[2]+=tc; a[3]+=b
        if d>a[4]: a[4]=d
        if d<a[5]: a[5]=d
        a[10][sp]=a[10].get(sp,0.0)+(b or 0.001*tc)
        if d<1: a[12]+=1
    if not ht: a[6]+=1
    if not cr: a[7]+=1
    if tk: a[8]+=1
    if dg: a[9]+=1
    for x in (d1,d2,d3):
        if x not in (None,'',0,'0'): a[11].add(str(x))
    if cu: a[13]+=1
    a[14].add(pl)
print(n,'tree rows',len(T),'stands with trees',round(time.time()-t0),'s',flush=True)
o=sqlite3.connect(O); o.execute('pragma journal_mode=off'); o.execute('pragma synchronous=off'); o.execute('drop table if exists S')
S='STAND_CN VARIANT INV_YEAR LATITUDE LONGITUDE LOCATION STATE ECOREGION PV_CODE PV_REF_CODE PV_FIA_HABTYPCD1 AGE ASPECT SLOPE ELEVFT BASAL_AREA_FACTOR INV_PLOT_SIZE BRK_DBH NUM_PLOTS SITE_SPECIES SITE_INDEX PHYSIO_REGION FOREST_TYPE_FIA FUEL_MODEL FUEL_LITTER RSCD'.split()
X='live dead tpa ba qmd dmax dmin noht nocr top dg spp mix damage seedl cull points'.split()
o.execute(f"create table S ({','.join(S)},{','.join(X)})"); z=[0,0,0.0,0.0,0.0,0.0,0,0,0,0,{},set(),0,0,set()]; buf=[]
for r in m.execute(f"select {','.join(S)} from FVS_STANDINIT_COND"):
    a=T.get(r[0],z); tot=sum(a[10].values()) or 1.0; top=sorted(a[10].items(),key=lambda x:-x[1])[:8]
    buf.append((*r,a[0],a[1],round(a[2],2),round(a[3],2),round(math.sqrt(a[3]/a[2]/0.005454154),2) if a[2] else 0,a[4],a[5] if a[0] else 0,a[6],a[7],a[8],a[9],len(a[10]),' '.join(f'{k}:{v/tot:.3f}' for k,v in top),' '.join(sorted(a[11])),a[12],a[13],len(a[14])))
    if len(buf)>50000: o.executemany(f"insert into S values ({','.join('?'*(len(S)+len(X)))})",buf); buf=[]
o.executemany(f"insert into S values ({','.join('?'*(len(S)+len(X)))})",buf); o.execute('create index iv on S(VARIANT)'); o.commit()
print('done',round(time.time()-t0),'s',o.execute('select count(*) from S').fetchone(),flush=True)
