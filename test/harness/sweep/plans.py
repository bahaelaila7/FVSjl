#!/usr/bin/env python3
"""plans.py: what the cases of the sweep consist of (compose.py puts them together).
  PLANS    ordinary management plans with few cards, and how often each is taken
  EXT      recipes in which an extension acts: (function, variants that link it, evidence that it has acted: evidence.py)
  OPTIONS  further options of the cards: each has the cards that the trials did not use
A function gets a context c: V variant, y inventory year, ba basal area, sp the leading species (letters of the variant), sp2 another one, g the leading species or, in one case of ten, a group of both, r the random
generator of the case. All values are US units; compose.py converts every card for BC and ON with the table that FVSjl reads them with (src/engine/metric_cards.jl). Values are usual ones, none at an edge."""
import csv, json, os, re, sys
sys.dont_write_bytecode = True; HERE = os.path.dirname(os.path.abspath(__file__)); H = HERE
import cases as C
METRIC = {"BC", "ON"}


class Ctx:
    def __init__(s, V, cn, y, ba, sp, sp2, g, r, codes=(), mix={}): s.V, s.cn, s.y, s.ba, s.sp, s.sp2, s.g, s.r, s.codes, s.mix = V, cn, int(y), ba, sp, sp2, g, r, codes, mix; s.n = 40       # n: tree records (compose.py)
    def cut(s, *q):
        "a residual basal area as a forester writes it: one of the round numbers q, but at most three quarters of what stands (never below 20)"
        x = s.r.choice(q); return x if x <= .75 * s.ba else max(20, int(.075 * s.ba) * 10)


def k(w,*f):
    o=f'{w:<10}'
    for x in f: o+=' '*10 if x is None else f'{x:>10}' if isinstance(x,str) else f'{x:10.0f}' if float(x)==int(x) else f'{x:10.2f}' if round(x,2)==x else f'{x:10.3f}'
    return o.rstrip()
def plant(c,y,n=None,sp=None): return ['ESTAB',k('PLANT',y,sp or c.sp,(n or c.r.choice([200,300,435,600])),c.r.choice([80,90,100]))]
# ---------------------------------------------------------------- ordinary plans
def grow(c): return []
def thin_below(c): t=c.r.choice([60,80,100,120]) if c.V not in('SN',) else c.r.choice([60,70,80]); return [k('THINBBA',c.y+c.r.choice([0,5,10]),c.cut(t))]
def thin_twice(c): y=c.y+c.r.choice([5,10]); return [k('THINBBA',y,c.cut(80)),k('THINBBA',y+c.r.choice([15,20]),c.cut(80))]
def clearcut_plant(c): y=c.y+c.r.choice([0,10,20]); return [k('THINDBH',y,0,999,1,0,0,0),*plant(c,y+c.r.choice([1,2])),'END']
def rotation(c): y=c.y+c.r.choice([20,30]); return [k('THINBBA',c.y+5,c.cut(90)),k('THINDBH',y,0,999,.98,0,0,0),*plant(c,y+1),k('MECHPREP',y+1,c.r.choice([30,60])),'END',k('THINBTA',y+15,(c.r.choice([200,250])))]
def shelterwood(c): y=c.y+c.r.choice([5,10]); return [k('THINBBA',y,c.cut(30,40,50)),k('THINABA',y+c.r.choice([10,20]),(c.r.choice([0,10])),1,(8),999)]
def seed_tree(c): y=c.y+c.r.choice([5,10]); return [k('THINBTA',y,(c.r.choice([8,12,15])),1,(1),999),'ESTAB',k('NATURAL',y+2,c.sp,(c.r.choice([500,1000])),70),'END',k('THINDBH',y+10,(12),999,1,c.sp,0,0)]
def selection(c): return ['IF',f'MOD(CYCLE,2) EQ 0 AND BBA GT {(c.r.choice([90,110])):.0f}','THEN',k('THINQFA',0,(4),(c.r.choice([24,30])),0,c.r.choice([1.2,1.3,1.4]),(2),c.cut(60,75)),'0','ENDIF']
def density(c): return ['IF','BSDI GT %d'%c.r.choice([200,250,300]),'THEN',k('THINSDI',0,c.r.choice([120,150,180]),1,0,0,999,1),'ENDIF']
def diameter_limit(c): return [k('THINDBH',c.y+c.r.choice([0,10]),(c.r.choice([12,14,16])),999,c.r.choice([.9,1]),0,0,0)]
def favour_species(c): y=c.y+c.r.choice([5,10]); return [k('SPECPREF',y,c.g,-c.r.choice([50,100])),k('SPECPREF',y,c.sp2,c.r.choice([50,100])),k('THINBBA',y,c.cut(60,80,100))]
def leave_big(c): y=c.y+c.r.choice([5,10]); return [k('THINBBA',y,c.cut(20,30,50),1,0,(c.r.choice([16,20])))]
def precommercial(c): return [k('THINBTA',c.y+c.r.choice([0,5]),(c.r.choice([200,300,400])),.95,0,(5)),k('THINBBA',c.y+25,c.cut(90))]
def prescribed_fire(c): y=c.y+c.r.choice([1,2,5]); return ['FMIN',*[k('SIMFIRE',y+n*c.r.choice([5,10]),c.r.choice([5,8,10]) ,3,c.r.choice([60,70]) ,1,c.r.choice([70,100]),c.r.choice([1,4])) for n in range(3)],'POTFIRE','FUELOUT','END']
def fuel_treatment(c): y=c.y+c.r.choice([1,5]); return [k('THINBBA',y,c.cut(60,80),.9,0,(12)),'FMIN',k('PILEBURN',y+1,1,70,10,80,0),'POTFIRE','FUELOUT','END']
def wildfire_salvage(c): y=c.y+c.r.choice([5,10,15]); return ['FMIN',k('SIMFIRE',y,c.r.choice([20,25]) ,1,c.r.choice([80,90]) ,1,100,3),k('SALVAGE',y+1,(9),999,5,0,.8,.1),'BURNREPT','MORTREPT','SNAGSUM','END',*plant(c,y+2),'END']
def carbon(c): return [k('THINBBA',c.y+10,c.cut(80)),'FMIN','CARBREPT','CARBCUT','END']
def economics(c): y=c.y+c.r.choice([10,20]); cu='FT3_100_LOG'; return [k('THINBBA',c.y+5,c.cut(80)),k('THINDBH',y+10,0,999,1,0,0,0),'ECON',k('STRTECON',0,c.r.choice([3,4,6]),0,1),k('ANNUCST',c.r.choice([2,5])),k('HRVVRCST',c.r.choice([10,20]),1,0,999),k('HRVRVN',c.r.choice([20,50,80]),2,c.r.choice([5,9]),'ALL'),'END']
def local_growth(c): return [k('BAIMULT',0,c.g,c.r.choice([.9,1.1,1.2])),k('MORTMULT',0,c.g,c.r.choice([.8,1.2]),0,999),k('THINBBA',c.y+10,c.cut(90))]
def local_limits(c): return [k('SDIMAX',c.g,c.r.choice([350,450,550])),k('THINCC',c.y+10,c.r.choice([30,40,50]),1,0,0,999,1)]
def merchandising(c): return [k('VOLUME',0,c.g,(c.r.choice([5,6,7])),(c.r.choice([3,4])),(1)),k('THINDBH',c.y+10,(10),999,.9,0,0,0)]
def wildlife(c): return [k('STRCLASS',1),k('THINBBA',c.y+10,c.cut(60)),'FMIN','SNAGSUM','DWDCVOUT','END','COMPUTE   '+' '*9+'0','BIG = SPMCDBH(1,ALL,0,%s,999)'%20,'END']
def relative_density(c): return [k('THINRDEN',c.y+c.r.choice([0,5,10]),c.r.choice([25,35,45]),1,0,0,999,c.r.choice([0,1]))]
def height_class(c): return [k('THINHT',c.y+c.r.choice([5,10]),0,c.r.choice([20,30,40]),c.r.choice([.7,.9,1]),0,0,0)]
def after_harvest(c):                                                                                 # treatments that an event orders when it sees the cut of its own cycle (EVMON(2)), at once or some years later
    y=c.y+c.r.choice([0,5,10]); d=lambda: c.r.choice([0,0,1,5]); do=[lambda: ['FMIN',k('PILEBURN',d(),1,70,10,80,c.r.choice([0,20])),'END'],lambda: ['FMIN',k('SIMFIRE',d(),c.r.choice([5,8,10]),3,c.r.choice([60,70]),1,c.r.choice([70,100]),c.r.choice([1,4])),'POTFIRE','FUELOUT','END'],
        lambda: [*plant(c,d()),*([k('MECHPREP',d(),c.r.choice([30,60]))] if c.r.random()<.4 else []),'END'],lambda: [k('FERTILIZ',d(),200,None,None,1)] if c.V not in METRIC else [k('BAIMULT',d(),c.g,c.r.choice([1.1,1.2]))],
        lambda: [k('FIXMORT',d(),0,c.r.choice([.05,.1]),0,(8))],lambda: [k('THINBTA',c.r.choice([10,20]),c.r.choice([150,200]))],lambda: ['FMIN',k('FUELMOVE',d(),6,9,0,.5,999,0),'END']]
    return [c.r.choice([k('THINBBA',y,c.cut(50,60,80)),k('THINDBH',y,(c.r.choice([8,10])),999,.9,0,0,0)]),'IF',c.r.choice(['CUT EQ 1','RTPA GT 0','ATPA GT 0 AND CUT GT 0','RBA GT 1']),'THEN',*[x for f in c.r.sample(do,c.r.choice([1,2,2,3])) for x in f()],'ENDIF']
def automatic(c): return [k('THINAUTO',c.y+c.r.choice([0,10]),c.r.choice([40,45,50]),c.r.choice([60,70]),1)]
def by_points(c): y=c.y+c.r.choice([5,10]); return [k('SETPTHIN',y,0,2),k('THINPT',y,c.r.choice([60,80,100]),1,0,0,999,c.r.choice([0,1]))]
def prune(c): y=c.y+c.r.choice([0,5]); return [k('PRUNE',y,4,None,c.r.choice([.3,.5]),0,1,c.r.choice([8,12])),k('THINBBA',y+10,c.cut(60,80))]
def storm(c): y=c.y+c.r.choice([2,7,12]); return [k('FIXMORT',y,0,c.r.choice([.2,.4,.6]),c.r.choice([0,8]),999),'FMIN',k('SALVAGE',y+1,9,999,5,0,c.r.choice([.5,.8]),.1),'SNAGSUM','END']
def coppice(c): y=c.y+c.r.choice([5,10]); return [k('THINDBH',y,0,999,1,0,0,0),'ESTAB',k('SPROUT',y,0,c.r.choice([.8,1,1.2])),'END',k('THINBTA',y+c.r.choice([15,20]),c.r.choice([200,300]))]
def site_prep(c): y=c.y+c.r.choice([5,10]); return [k('THINDBH',y,0,999,.95,0,0,0),k('ESTAB',y),k('BURNPREP',y+1,c.r.choice([30,60])),k('MECHPREP',y+1,c.r.choice([10,20])),k('NATURAL',y+2,c.sp,c.r.choice([300,800]),c.r.choice([70,90])),'END']
def interplant(c): y=c.y+c.r.choice([1,3,5]); return [*plant(c,y,c.r.choice([150,250,400])),*([k('NATURAL',y+c.r.choice([2,5]),c.sp2,c.r.choice([200,400]),c.r.choice([70,90]))] if c.r.random()<.5 else []),'END']
def least_harvest(c): return [k('MINHARV',c.r.choice([300,500]),None,c.r.choice([20,40])),*['IF','BBA GT 90 AND MOD(CYCLE,2) EQ 0','THEN',k('THINBBA',0,c.cut(60,70)),'ENDIF']]
PLANS={f.__name__:(f,w) for f,w in ((grow,3),(after_harvest,3),(thin_below,4),(thin_twice,3),(clearcut_plant,3),(rotation,3),(shelterwood,3),(seed_tree,2),(selection,2),(density,2),(diameter_limit,2),(favour_species,2),(leave_big,2),(precommercial,2),(prescribed_fire,3),(fuel_treatment,3),(wildfire_salvage,3),(carbon,2),(economics,2),(local_growth,2),(local_limits,1),(merchandising,1),(wildlife,1),(relative_density,2),(height_class,1),(automatic,2),(by_points,1),(prune,1),(storm,3),(coppice,2),(site_prep,2),(interplant,2),(least_harvest,1))}
# ---------------------------------------------------------------- recipes in which an extension acts (values from the guide and from the test keys of FVS, varied)
RDV='BC BM CI CR EC EM IE KT NC PN SO TT UT WC WS'.split(); NODM='CS LS NE SN ON'.split()
ROOT_CODES={21000,21001,21010,21017}      # damage codes of the trees with which a root disease can start (rd/rddam.f)
ROOT_KINDS={1:{108,109,113,116,117,119,122},2:{11,15,17,19,20,21,22,263,264},4:{11,15,17,19,202,263,264}}      # annosus of pine, of fir and hemlock, Phellinus: the species that it kills; Armillaria takes all
def root_disease(c,cut=False):
    t=c.r.choice([3,3]+[i for i,z in ROOT_KINDS.items() if sum(x for s,x in c.mix.items() if s in z)>=.2]); n=c.r.choice([3,5,10]); a=c.r.choice([50,100]); y=c.y+10; o=['RDIN',k('RRTYPE',t),k('SAREA',a)]      # 1, 2 annosus of pine and fir, 3 Armillaria, 4 Phellinus
    o+=['RRTREIN'] if c.codes&ROOT_CODES and c.r.random()<.5 else [k('RRINIT',0,n,(c.r.choice([20,40,80])),(c.r.choice([20,60])),c.r.choice([.1,.3]),c.r.choice([.1,.2,.4])*a,t)]
    o.append('RRDOUT')
    if c.r.random()<.3: o.append(k('INFMULT',0,0,c.sp,c.r.choice([.3,.5,.8])))
    if c.r.random()<.3: o+=[k('BBTYPE1',y,c.sp,(c.r.choice([0,5])),1,c.r.choice([.2,.5])),'BBOUT']
    if c.r.random()<.15: o.append(k('WINDTHR',y,c.r.choice([.1,.2]),c.r.choice([1,5])))
    if c.r.random()<.25: o.append(k('RRCOMP',c.r.choice([50,150,300])))
    if cut and c.r.random()<.5: o.append(k('BORATE',y,c.r.choice([.8,.95]),(12)) if t<3 else k('PSTUMP',y,c.r.choice([.5,.8]),(c.r.choice([8,12]))))
    return o+['END']+([k('STRCLASS',1)] if c.r.random()<.35 else [])
def root_disease_cut(c): return root_disease(c,True)+[k('THINBBA',c.y+10,c.cut(60,80,100))]+(plant(c,c.y+11)+['END'] if c.r.random()<.4 else [])
def mistletoe(c):
    o=['MISTOE',k('MISTPINF',0,c.sp,c.r.choice([.3,.5,.8]),c.r.choice([2,3,4]),1),'MISTPRT']
    if c.r.random()<.4: o.append(k('MISTMULT',c.y+5,c.sp,c.r.choice([.8,1.2]),1))
    o.append('END'); return o+([k('THINMIST',c.y+c.r.choice([5,10])),k('THINBBA',c.y+20,c.cut(60,80))] if c.r.random()<.4 else [])
def climate(c):
    j=json.load(open(H+'/climate.json')); N=j['header'].split(',')[3:]; rows=[]; w=c.r.choice([.6,.8,1,1.1])
    now={CLIMATE[c.V][s]:c.r.choice([.6,.75,.9]) for s in c.mix if s in CLIMATE[c.V]}                # the species of the stand can live there today
    for y,row in zip((1990,2100),j['rows']):
        v=[float(x) for x in row.split(',')]; g=c.r.uniform(.9,1.1)*(w if y==2100 else 1)
        v=[max(x,now[n]*(1 if y==1990 else .6)) if n in now else x for n,x in zip(N,v)]
        rows.append(f"*,CGCM3_A2,{y},".replace('*',c.cn)+','.join(f"{min(1,x*g) if N[i].isupper() else x*g:.4g}" for i,x in enumerate(v)))
    o=['CLIMATE','CLIMDATA','CGCM3_A2','*',j['header'],*rows,'-999']
    if c.r.random()<.5: o.append(k('MORTMULT',c.y+10,c.sp,c.r.choice([.5,1.5])))
    if c.r.random()<.5: o.append(k('GROWMULT',c.y+10,c.sp,c.r.choice([.8,1.2])))
    if c.r.random()<.4: o.append(k('AUTOESTB',c.y+10,c.r.choice([40,50]),(c.r.choice([200,400])),c.r.choice([2,3,4])))
    if c.r.random()<.3: o.append(k('MXDENMLT',c.y+10,c.r.choice([.7,.85])))
    return o+['CLIMREPT','END']
def cover(c): return ['COVER','CANOPY','SHRUBS']+(['SHOWSHRB','      ACGL      VAME      CARX'] if c.r.random()<.4 else [])+(['SHRUBHT','VAME%6.1fACGL%6.1fCOMB%6.1f-999'%(c.r.choice([2,3]),c.r.choice([6,9]),2)] if c.r.random()<.4 else [])+['END']+([k('THINBBA',c.y+10,c.cut(40,60))] if c.r.random()<.6 else [])
def econ_full(c):
    o=['ECON',k('STRTECON',c.r.choice([0,0,c.y+5]),c.r.choice([3,4,5]),c.r.choice([0,200]),1),k('ANNUCST',3),k('ANNURVN',c.r.choice([1,4]),2)]
    if c.r.random()<.5: o+=[k('PLANTCST',c.r.choice([80,120]),1),k('MECHCST',55,1),k('BURNCST',25,1)]
    for d0,d1,p in ((6,12,90),(12,16,70),(16,999,50)): o.append(k('HRVVRCST',p,2,d0,d1))
    for d0,p in ((4,20),(10,50),(14,300)): o.append(k('HRVRVN',p,c.r.choice([2,3,4]) if d0<14 else 4,d0,'ALL'))
    if c.r.random()<.3: o.append(k('PRETEND',c.y+20,10))
    if c.r.random()<.5: o+=[k('PCTSPEC',5,2,500),k('PCTFXCST',50),k('PCTVRCST',.5,1,0,4)]
    return [k('THINBBA',c.y+10,c.cut(60,80)),k('THINDBH',c.y+30,0,999,1,0,0,0)]+o+['END']+(plant(c,c.y+31)+['END'] if c.r.random()<.5 else [])
def fertilizer(c): return [k('FERTILIZ',c.y+c.r.choice([0,5,10]),200,None,None,c.r.choice([.5,1]))]+([k('THINBBA',c.y+5,c.cut(80,100))] if c.r.random()<.6 else [])
def compress(c): return [k('COMPRESS',c.y+c.r.choice([5,10]),max(5,5*round(c.r.choice([.4,.6,.8])*c.n/5)),50)]+([k('THINBBA',c.y+15,c.cut(60,80))] if c.r.random()<.5 else [])
def pictures(c): return [k('SVS',c.r.choice([0,1,2,3]),None,None,None,c.r.choice([0,1]))]
# The insects and blister rust: an outbreak that comes for certain or nearly so, and in most cases up to three further cards of the model (docs/guide/keywords/insects.md, blister-rust.md)
def some(c, *cards):
    """Up to three of the cards, in this order; a list among them is one choice."""
    m = set(c.r.sample(range(len(cards)), min(len(cards), c.r.choice([0, 1, 1, 2, 3])))); return [y for i, x in enumerate(cards) if i in m for y in (x if isinstance(x, list) else [x])]
def yearly(w, *z): return [k(w, 1), ''.join('%10.1f' % x for x in z)]
def beetle_df(c):
    a=c.r.choice; y=c.y+a([5,10]); how=a(['date','date','date','chance','under way'])
    o={'date':['MANSTART',k('MANSCHED',y)],'chance':['RANSTART',k('STOPROB',.9),k('RANSCHED',10,.3,c.y-20)],'under way':[k('CUROUTBK',a([1,2]),a([None,5])),'MANSTART',k('MANSCHED',y)]}[how]
    return ['DFB']+o+some(c,k('EXYRMORT',a([3,8]),a([1,2])),k('OLENGTH',a([2,3,6])),'MORTDIS',k('WINDTHR',y,a([.4,.7]),1),k('RANNSEED',a([4711,20201])))+['END']
def beetle_pine(c):
    a=c.r.choice; y=c.y+a([5,10]); o=[k('MPBSTART',y)] if c.r.random()<.75 else [k('RANSTART',y),k('EPIPROB',.9)]
    if c.r.random()<.35: return ['MPB','POPDYN']+o+some(c,k('BEETLES',a([800,2000,5000])),k('CRITAD',a([1.2,1.8])),k('AMP',900,500),k('GENOTYPE',a([1,2]),2500,600),k('STRONG',.8),k('STNDSIZE',a([40,200])),k('EMERINC',5),k('HABSUIT',.8),k('AGGTHRES',2.2,3.2,1.6,.1),k('BETTER',2,1),k('LATITUDE',46),
                                                     yearly('PSFOUND',.5,.6,.7)+yearly('PSPKILL',.8,.8,.8)+yearly('PSDBHLIM',8,7,6),yearly('DCFOUND',.3,.3,.3)+yearly('DCPKILL',.5,.5,.5),a([yearly('AGGPHERM',1.5,1.5,1.5),yearly('REPPHERM',.5,.5,.5)]))+['END']      # the population model
    return ['MPB']+o+some(c,'INVMORT',k('MAXYEARS',a([5,7])),k('NUMCLASS',a([10,20])),k('PRBSCALE',.8),k('RANNSEED',a([777,4711])))+['END']
def tussock_moth(c):
    a=c.r.choice; o=[k('MANSCHED',c.y+a([5,10]),1)] if c.r.random()<.85 else ['RANSTART',k('RANSCHED',10,.3,c.y-20),k('PROBMETH',a([1,2,3]),a([2,4])),k('TOPO',a([1,2,3])),k('ASHDEPTH',a([5,10]))]
    df,fir=c.mix.get(202,0),sum(x for q,x in c.mix.items() if q!=202 and q in TUSSOCK.get(c.V,())); one=[a(['NODFRUN','NOGFRUN'])] if df>.1 and fir>.1 else []   # the outbreak on one of the two hosts only
    return ['DFTM']+o+some(c,k('BIOMASS',a([1,2,3])),k('NUMCLASS',a([10,20]),a([10,20])),a([k('RANLARVA',1,10,4,1.5),k('DETLARVA',1,20,15,10)]),k('WEIGHT',2,1),k('SALVAGE',a([30,60])),k('CHEMICAL',a([2,3]),a([3,4]),.5),a(['NPV2','NPV3']),
                           a(['NOREDIST',k('REDIST',.3)]),k('DFBIOMAS',200,60,30,10),k('GFBIOMAS',220,60,35,7),'DATELIST',k('RANNSEED',a([4711,12345])),one)+['END']
def budworm(c):
    a=c.r.choice
    if c.r.random()<.4:                                                                             # the model computes the defoliation from weather data (w.dat: compose.py puts the file beside the keywords)
        when=a([[k('OBSCHED',3,c.y+5,c.y+13,c.y+25,c.y+32)],[k('OBSCHED',4,c.y+5)],[k('OBSCHED',a([1,2])),k('OUTBRLOC',a([1,2,3]),4711)]])
        return ['WSBW',k('GENDEFOL',1,c.y-3),k('WEATHER',a([1,2]),None,None,2),'w.dat',*when,'DAMAGE']+some(c,'PERDAM',k('BWOUTPUT',1,1,1,1,1,1,1),k('NEMULT',a([1,2,3,4]),1.2,.8,1.1),k('PARASITE',2),k('FQUALDEV',2),k('FQUALWT',2),
                     k('BWSPRAY',2,30,2,85,2),k('BWSPRAY',1,c.y+7,3,70),k('RANNSEED',12345))+['END']
    n=a([2,3,5]); q=a([2,7]); d=a([(80,40,20,10),(60,50,40,30),(90,60,30,15),(50,20,10,5)])
    return ['WSBW',*[k('DEFOL',c.y+q+i,0,0,*d) for i in range(n)],'DAMAGE']+some(c,'PERDAM',k('SETPRBIO',c.y+q,0,0,.8,.6,.4),k('BWOUTPUT',1,1,1,1,1,1,1),k('DEFOL',c.y+q+n+10,0,0,70,30,10,5),k('RANNSEED',12345))+['END']
def blister_rust(c):
    a=c.r.choice; y=c.y+a([5,10]); m=a([0,0,1,2,3,4]); curve={3:[a(['0 0 0 0','0.002 0.01 25 4'])],4:[a(['0 0 0 0','0.0005 0.01 1.8 1.1'])]}.get(m,[])      # the curves over stand age read a record of four values, 0 = default
    return ['BRUST',k('BROUT',1,1),k('BRSEED',a([101,3355])),k('RUSTINDX',a([.025,.05,.2]),None,m)]+curve+some(c,k('RIBES',0,a([20,100]),a([10,50])),k('GROWRATE',0,0,a([4,6]),a([4,7])),k('INACT',0,a([.1,.2]),.02),[k('PRUNE',y,.9,1,a([0,1]))]+a([[],[k('PRNSPECS',0,.5,a([8,16]),6,24)]]),
                           [k('EXCISE',y,.5)]+a([[],[k('EXSPECS',0,3,6,50,95,3)]]),[k('STOCK',0,c.sp,1,.6),k('STOCK',0,c.sp,2,.4)],k('DEVFACT',0,c.sp,a([.5,2])),k('BRTLST',0),k('BRCLST',0))+['END']
W=lambda *s: (lambda V: V not in s)
EXT={'root_disease':(root_disease,lambda V:V in RDV,('root_mortality','root_spread')),'root_disease_cut':(root_disease_cut,lambda V:V in RDV,('root_mortality',)),'mistletoe':(mistletoe,W(*NODM),('mistletoe_infected',)),'climate':(climate,W('AK',*NODM),('climate_mortality','climate_growth')),
 'cover':(cover,W('BC',*NODM),('cover',)),'econ_full':(econ_full,W('BC','ON'),('econ_harvest',)),'fertilizer':(fertilizer,W('BC','ON'),('done:FERTILIZ',)),'compress':(compress,W(),('done:COMPRESS',)),'pictures':(pictures,W(),('pictures',)),
 'beetle_df':(beetle_df,W('AK','CS','LS','NE','ON','SN'),('dfb',)),'beetle_pine':(beetle_pine,W('NC','CS','LS','NE','ON','SN'),('mpb',)),'tussock_moth':(tussock_moth,W('CS','LS','NE','ON','SN'),('dftm',)),'budworm':(budworm,W('CS','SN'),('wsbw',)),'blister_rust':(blister_rust,W('AK'),('rust',))}
INSECTS={'beetle_df','beetle_pine','tussock_moth','budworm','blister_rust'}
# FIA species codes of the hosts: the case takes a stand in which the host has at least a fifth of the basal area
SHARE=dict(climate=.5,beetle_df=.5,beetle_pine=.6,tussock_moth=.5,budworm=.5)
HOST=dict(beetle_df={202},beetle_pine={108},tussock_moth=(),budworm=(),blister_rust=(),mistletoe=(),climate=(),coppice=(),sprouts_group=(),root_disease={202,15,17,19,122,108,93,242,263},root_disease_cut={202,15,17,19,122,108,93,242,263})
BUDWORM={}
for q in csv.DictReader(open(f'{C.DATA}/insect_hosts.csv')):
    if q['wsbw'] in set('123456') and q['fia'].isdigit(): BUDWORM.setdefault(q['variant'],set()).add(int(q['fia']))
for V,x in re.findall(r'(?m)^const WSBWE_IBWSPM_(\w\w) *= *Int\[([\d, ]+)\]',open(C.ROOT+'/src/engine/wsbwe.jl').read()):      # the variants with a host table of their own (bwebk<v>.f), in the order of their species
    BUDWORM[V]={int(z['code_fia']) for z,h in zip(csv.DictReader(open(f'{C.DATA}/{C.FOLDER[V]}/species_coefficients.csv')),x.split(',')) if int(h)<7 and (z.get('code_fia') or '').strip().isdigit()}
TUSSOCK={}                                                                                     # Douglas-fir and one fir: by number in dftm/tminit*.f, for the other variants in insect_hosts.csv
for V,fir in dict(BM=4,IE=4,KT=4,UT=4,EC=6,EM=9,TT=9,SO=12).items():
    z=[q['code_fia'] for q in csv.DictReader(open(f'{C.DATA}/{C.FOLDER[V]}/species_coefficients.csv'))]; TUSSOCK[V]={int(z[2]),int(z[fir-1])}
for q in csv.DictReader(open(f'{C.DATA}/insect_hosts.csv')):
    if q['dftm'] in ('1','2') and q['fia'].isdigit(): TUSSOCK.setdefault(q['variant'],set()).add(int(q['fia']))
RUST=dict(IE={119,113},KT={119},SO={119,117},CR={108,122})      # the rust model's hosts: FVS's own tables (wpbr/brblkd*.f), and below those of the other variants
for q in csv.DictReader(open(f'{C.DATA}/insect_hosts.csv')):
    if q['brust'] in ('1','2') and q['fia'].isdigit(): RUST.setdefault(q['variant'],set()).add(int(q['fia']))
MISTLETOE={}
for f in ('src/variants/inlandempire/mistoe_coefficients.jl','src/variants/inlandempire/mistoe_tables_west2.jl','src/variants/britishcolumbia/newspred.jl','data/centralrockies/dwarf_mistletoe.jl'):      # MISFIT (mistoe/misint<v>.f), in the order of the species
    for V,x in re.findall(r'(?ms)^const (\w\w)_(?:MIS_FIT|DM_MISFIT) *= *Int\d+\[(.*?)\]',open(f'{C.ROOT}/{f}').read()):
        MISTLETOE[V]={int(z['code_fia']) for z,h in zip(csv.DictReader(open(f'{C.DATA}/{C.FOLDER[V]}/species_coefficients.csv')),re.findall(r'\d+',re.sub('#.*','',x))) if h=='1' and (z.get('code_fia') or '').strip().isdigit()}
CLIMATE={}                                                                                # the species with a column in climate.json (FVS finds it by the PLANTS code); the others die at once
for V,x in C.FOLDER.items():
    CLIMATE[V]={int(q['code_fia']):q['code_plants'].strip() for q in csv.DictReader(open(f'{C.DATA}/{x}/species_coefficients.csv')) if (q.get('code_fia') or '').strip().isdigit() and (q.get('code_plants') or '').strip() in json.load(open(H+'/climate.json'))['header'].split(',')}
SPROUTERS={}                                                                              # ISPSPE (<v>/blkdat.f), as FVSjl has it
for V,x in re.findall(r'"(\w\w)" => vcat\(([\d:, ]+)\)',open(C.ROOT+'/src/io/debug_regen.jl').read()):
    at={i for z in x.split(',') for i in (range(int(z.split(':')[0]),int(z.split(':')[-1])+1))}
    SPROUTERS[V]={int(q['code_fia']) for q in csv.DictReader(open(f'{C.DATA}/{C.FOLDER[V]}/species_coefficients.csv')) if int(q['species_index']) in at and (q.get('code_fia') or '').strip().isdigit()}
TABLES=dict(tussock_moth=TUSSOCK,budworm=BUDWORM,blister_rust=RUST,mistletoe=MISTLETOE,climate=CLIMATE,coppice=SPROUTERS,sprouts_group=SPROUTERS)
def hosts(V,e): return TABLES[e].get(V,set()) if e in TABLES else HOST[e]
def plans(V): return [n for n in PLANS if n!='economics' or V not in METRIC]
def alpha(V):
    al={}
    for q in csv.DictReader(open(f'{C.DATA}/{C.FOLDER[V]}/species_coefficients.csv')):
        z=(q.get('code_fia') or '').strip()
        if z.isdigit(): al.setdefault(int(z),q['code_alpha'].strip())
    return al
# ---------------------------------------------------------------- further options of the cards
OPTIONS = {}
def named(f): OPTIONS[f.__name__] = f; return f
FM=lambda *x: ['FMIN',*x,'END']; ES=lambda y,*x: [k('ESTAB',y),*x,'END']; EC=lambda *x: ['ECON',*x,'END']; RD=lambda *x: ['RDIN',*x,'END']
@named
def thin_cover_density(c): y=c.y; return [k('THINCC',y+5,60,None,0,0,999,1),k('THINRDEN',y+15,35,None,0,0,999,2),k('THINRDSL',y+25,60,None,0,0,999,0),k('THINSDI',y+35,150,1,c.sp,0,999,2)]
@named
def qfactor_units(c): y=c.y; return [k('THINQFA',y+5,(2),(20),0,1.3,(2),60),'1',k('THINQFA',y+25,(2),(24),0,1.4,(2),150),'2']
@named
def points(c): return [x for i,(m,t) in enumerate(((1,150),(2,60),(3,120),(4,50),(5,30))) for x in (k('SETPTHIN',c.y+5+10*i,0 if i!=1 else 1,m),k('THINPT',c.y+5+10*i,t,None,0,0,999,i%3))]
@named
def species_groups(c): return [k('SPGROUP','PAIR'),f'{c.sp} {c.sp2}',k('THINBBA',c.y+15,c.cut(60,80)),k('SPECPREF',c.y+15,'PAIR',50),k('BAIMULT',c.y+5,'PAIR',1.1),k('HTGMULT',c.y+5,'PAIR',.9),k('MORTMULT',c.y+5,'PAIR',1.2,0,999),k('CRNMULT',c.y+5,'PAIR',1.1,0,999),k('VOLUME',0,'PAIR',(6),(4),1),k('BFVOLUME',0,'PAIR',(9),(6),1),k('SDIMAX','PAIR',400),k('FIXDG',c.y+20,'PAIR',.9),k('FIXHTG',c.y+20,'PAIR',1.1),k('FIXCW',c.y+20,'PAIR',.9),k('SPLEAVE',c.y+30,'PAIR',1),k('THINDBH',c.y+30,0,999,.5,'PAIR',0,0),k('MCDEFECT',c.y+5,'PAIR',.02,.03,.05,.05,.05),k('BFDEFECT',c.y+5,'PAIR',.02,.03,.05,.05,.05),k('FIXMORT',c.y+25,'PAIR',.1)]
@named
def species_group_fire(c): return [k('SPGROUP','PAIR'),f'{c.sp} {c.sp2}',*FM(k('SNAGBRK','PAIR',20,10,40,25),k('SNAGDCAY','PAIR',1.2),k('SNAGFALL','PAIR',1.1,.1),k('SALVSP',c.y+12,'PAIR',0),k('SIMFIRE',c.y+10,15,2,70,1,100,3),k('SALVAGE',c.y+12,(9),999,5,0,.8,.1),k('SNAGOUT',0),k('FMORTMLT',c.y+10,1.2,'PAIR',0,999),'BURNREPT','SNAGSUM')]
@named
def fixmort_options(c): return [k('FIXMORT',c.y+5,0,.05,0,999,1),k('FIXMORT',c.y+15,c.sp,.2,(4),999,2),k('FIXMORT',c.y+25,0,1.5,0,999,3),k('FIXMORT',c.y+35,0,.2,0,999,0,10),k('FIXMORT',c.y+45,0,.2,0,999,0,20)]
@named
def fixmort_points(c): return [k('FIXMORT',c.y+5,0,.2,0,999,0,1),k('FIXMORT',c.y+15,0,.2,0,999,1,11),k('FIXMORT',c.y+25,0,.2,0,999,2,21)]
@named
def site_change(c): return [k('SETSITE',c.y+10,0,0,0,10,1,0),k('SETSITE',c.y+20,0,200,c.sp,(70),0,450),k('SPGROUP','PAIR'),f'{c.sp} {c.sp2}',k('SETSITE',c.y+30,0,0,'PAIR',-10,1,0),'STATS']
@named
def site_index(c): return [k('SITECODE',c.sp,c.r.choice([40,55,70,85]),1),k('THINBBA',c.y+10,c.cut(60,80))]
@named
def cheapo_file(c): return ['CHEAPO',k('THINBBA',c.y+10,c.cut(60,80)),k('THINDBH',c.y+30,0,999,1,0,0,0),*plant(c,c.y+31),'END']
@named
def tree_tables(c): return ['FVSSTAND',k('THINBBA',c.y+10,c.cut(60,80))]
@named
def tree_tables_inventory(c): return [k('FVSSTAND',0,2),k('TREELIST',0,3,1,0,1),k('CUTLIST',0,None,-1),k('ATRTLIST',0),k('THINBBA',c.y+10,c.cut(60,80))]
@named
def picture_square(c): return [k('SVS',0,50,1,1,-2),k('THINBBA',c.y+10,c.cut(60,80))]
@named
def picture_round(c): return [k('SVS',2,100,1,1,2),k('THINBBA',c.y+10,c.cut(60,80))]
@named
def picture_round_metric(c): return [k('SVS',3,100,1,1,2,1),k('THINBBA',c.y+10,c.cut(60,80)),*plant(c,c.y+11),'END']
@named
def picture_square_metric(c): return [k('SVS',1,100,1,1,1,1),*ES(c.y+2,k('NATURAL',c.y+3,c.sp,(800)))]
def _fire(c,g): return [k('SVS',g,100,1,1,2,1 if g==3 else None),*FM(k('SVIMAGES',4),k('SIMFIRE',c.y+10,20,1,80,1,100,3),k('SNAGINIT',c.sp,(12),(60),(60),5,(20)),k('SNAGINIT',c.sp,(8),(40),(30),1,(40)),k('SIMFIRE',c.y+30,8,3,60,1,70,1),k('SALVAGE',c.y+22,(5),999,20,0,.5,.3),'SNAGSUM')]
@named
def picture_fire_square(c): return _fire(c,0)
@named
def picture_fire_plots(c): return _fire(c,1)
@named
def picture_fire_round(c): return _fire(c,2)
@named
def picture_fire_round_metric(c): return _fire(c,3)
@named
def econ_sev(c): return [k('THINBBA',c.y+10,c.cut(60,80)),k('THINDBH',c.y+40,0,999,1,0,0,0),*EC(k('STRTECON',c.y,4,0,1),k('PCTSPEC',5,2,1),k('ANNUCST',3),k('ANNURVN',4),k('PLANTCST',120,6),k('PLANTCST',300,7),k('MECHCST',55),k('BURNCST',25),k('SPECCST',c.y+5,'ROAD',75),k('SPECRVN',c.y+15,'LEASE',40),k('HRVVRCST',90,2,6,12),k('HRVVRCST',30,4,12,999),k('HRVFXCST',200),k('HRVRVN',20,3,4,'ALL'),k('HRVRVN',150,4,10,'ALL'),k('HRVRVN',2,1,2,'ALL')),*plant(c,c.y+41),k('MECHPREP',c.y+41,60),k('BURNPREP',c.y+41,20),'END']
@named
def econ_known_sev(c): return [k('THINDBH',c.y+30,0,999,1,0,0,0),*EC(k('STRTECON',c.y,4,250,0),k('PCTSPEC',5,3,1),k('ANNUCST',3),k('HRVVRCST',30,4,6,999),k('PCTVRCST',60,1,6,999) if False else k('HRVFXCST',100),k('HRVRVN',120,4,8,'ALL'),k('PRETEND',c.y+10,10))]
@named
def econ_twice(c): return [k('THINBBA',c.y+20,c.cut(50,70)),*EC(k('STRTECON',c.y,3,0,1),k('ANNUCST',3),k('HRVRVN',150,4,8,'ALL')),'IF','YEAR GE %d'%(c.y+30),'THEN',*EC(k('STRTECON',0,5,0,1)),k('THINBBA',5,c.cut(30,40)),'ENDIF']
@named
def econ_rates(c): return [k('THINBBA',c.y+20,c.cut(50,70)),k('THINBTA',c.y+5,(200),1,0,(5)),*EC(k('STRTECON',c.y,4,0,1),k('PCTSPEC',5,3,1),k('PCTFXCST',50),k('PCTVRCST',.5,1,0,4),k('ANNUCST',3,None,2,10,1,20),k('HRVRVN',150,4,8,'ALL',1.5,10,1,30),k('HRVVRCST',30,4,6,999,1.5,10))]
@named
def regeneration_plots(c): return ES(c.y+3,k('MECHPREP',c.y+4,40),k('BURNPREP',c.y+4,30),k('TALLY',c.y+8,c.y+3),k('TALLY',c.y+13,c.y+3),k('STOCKADJ',c.y+4,1.5),k('SPECMULT',c.y+4,c.sp,2),k('HTADJ',c.y+4,c.sp,1),k('RESETAGE',c.y+4,0),'PASSALL','OUTPUT')
@named
def regeneration_after_cut(c): return [k('THINDBH',c.y+10,0,999,.95,0,0,0),*ES(c.y+10,k('TALLYONE',c.y+15,c.y+10),k('TALLYTWO',c.y+25,c.y+10),k('PLANT',c.y+11,c.sp,(200),90,2,(1.5),1),k('PLANT',c.y+11,c.sp2,(150),80,1,None,2),k('NATURAL',c.y+12,c.sp,(500),80),k('SPROUT',c.y+10,0,1.5,.9),k('BUDWORM',c.y+5,c.y+8),k('MINPLOTS',50)),]
@named
def shrubs(c): return ['COVER',k('CANOPY',0),k('SHRUBS',3,None,1),k('SHRBLAYR',4.5,40,2,25,.5,10),'SHRUBHT','VAME   3.0ACGL   9.0COMB   2.0-999','SHRUBPC','VAME  12.0CARX   5.0ACGL  10.0-999','SHOWSHRB','      ACGL      VAME      CARX','END',k('THINBBA',c.y+15,c.cut(40,60))]
@named
def shrubs_layers(c): return ['COVER','CANOPY','SHRUBS',k('SHRBLAYR',6,30,3,25,1,20),'END',k('THINDBH',c.y+10,0,999,.9,0,0,0)]
@named
def fuels(c): return FM(k('FUELFOTO',c.r.choice([2,3,5,6,8]),c.r.choice([1,3,5])),k('DUFFPROD',1,None,None,None,None,None,.1),k('DUFFPROD',5,.05,.05,.05,.05,.05),k('FUELDCAY',2,.5,.02,.3,.15,.08,.04),k('FUELDCAY',5,.5,.02,.3,.15,.08,.04),k('FUELMULT',1.1,1.1,1.1,1.1),k('FUELMOVE',c.y+12,3,11,None,.5),k('FUELMOVE',c.y+15,6,0,2),k('FUELMOVE',c.y+17,0,6,3),k('POTFMOIS',1,3,4,6,10,30,80),k('POTFMOIS',2,8,8,10,15,50,100),k('POTFWIND',20,6),k('POTFTEMP',80,60),'POTFIRE','FUELOUT','DWDVLOUT','DWDCVOUT')
@named
def own_fuel_models(c): return FM(k('FUELMODL',c.y+5,9,.7,10,.3),'',k('FUELMODL',c.y+15,8,.3,9,.3,10,.4),'',k('DEFULMOD',c.y,14,1800,109,30,1500,.10),'%10.2f%10.2f%10.2f%10.2f%10.2f%10d%10.2f'%(.1,.05,.1,1,.2,1600,.03),k('SIMFIRE',c.y+16,15,2,70,1,100,2),k('FLAMEADJ',c.y+26,1.2),k('SIMFIRE',c.y+26,10,2,70,1,100,2),k('FLAMEADJ',c.y+36,None,6,20,8),k('SIMFIRE',c.y+36,10,2,70,1,100,2),'BURNREPT','FUELREPT','POTFIRE')
@named
def fuel_reports(c): return FM(k('FMODLIST',0,9,1),k('FMODLIST',0,10,-1),k('FIRECALC',c.y,2,2),k('CANCALC',1,0,(6),30),k('MOISTURE',c.y+10,4,5,8,12,40,90,60),k('SIMFIRE',c.y+10,10,None,70,1,100,2),k('DROUGHT',c.y,20),k('PILEBURN',c.y+20,2,60,20,80,5),k('FUELTRET',c.y+20,1,2),k('SNAGCLAS',10,20,30),k('CARBCALC',1,0),'CARBREPT','CARBCUT','CANFPROF','POTFIRE')
@named
def two_root_diseases(c): return RD(k('RRTYPE',3,4),k('SAREA',100),k('RRINIT',0,3,(40),(20),.2,10,3),k('RRINIT',0,3,(30),(20),.2,10,4),k('SPREAD',c.y+10,1,None,None,5,3),k('SPREAD',c.y+10,0,2,3,None,4),k('STREAD',c.sp,3,50,3,4),k('RRMINK',5,5,5,5),k('PSTUMP',c.y+10,.8,(10)),k('TDISTN',c.y+10,1),k('INFSIMS',3,'Y'),k('BBTYPE1',c.y+5,c.sp,(5),1,.3),k('BBTYPE2',c.y+10,c.sp,None,None,.4),k('BBTYPE3',c.y+15,c.sp,(8),None,.3),'RRDOUT','BBOUT')+[k('THINBBA',c.y+10,c.cut(50,70))]+[k('THINBBA',c.y+25,c.cut(40,50))]
@named
def root_disease_plots(c): return RD(k('RRTYPE',3),k('SAREA',50),'RRTREIN',k('SPREAD',c.y+5,2,None,None,5),'RRDOUT')
@named
def climate_all(c): z=climate(c); z=[x for x in z if x.split()[0] not in('MORTMULT','GROWMULT','AUTOESTB','MXDENMLT','CLIMREPT','END')]; return z+[k('SETATTR','mtcm',-5,-4,-3,-2),k('MORTMULT',c.y+10,c.sp,1.5,1.5),k('MORTMULT',c.y+20,'ALL',.5,.5),k('GROWMULT',c.y+10,'ALL',1.1),k('AUTOESTB',c.y+10,70,(400),4),k('MXDENMLT',c.y+10,.8),'CLIMREPT','END',k('THINDBH',c.y+20,0,999,.8,0,0,0)]
CALLS=['SPMCDBH(1,ALL,0)','SPMCDBH(2,%s,0,5,999)','SPMCDBH(3,%s,2,0,20,0,200,1)','SPMCDBH(4,ALL,3)','SPMCDBH(5,ALL,0)','SPMCDBH(6,ALL,0)','SPMCDBH(7,ALL,0)','SPMCDBH(8,ALL,0)','SPMCDBH(9,ALL,0)','SPMCDBH(10,ALL,0)','SPMCDBH(11,ALL,0)','SPMCDBH(12,ALL,0)','BCCFSP(0)','ACCFSP(%s)','HTDIST(50)','DBHDIST(3,90)','SUMSTAT(%d,1)','NORMAL(1,0)','LININT(12,0,10,20,1,2,3)','MININDEX(3,1,2)','MAXINDEX(3,1,2)','DECADE(1,2,3,4,5,6,7,8,9)','INDEX(2,5,6,7)','BOUND(1,5,3)','TIME(1,%d,2)','CYCLE(1)','MOD(7,3)','INT(3.7)','FRAC(3.7)','ABS(-2)','SQRT(4)','EXP(1)','ALOG(3)','ALOG10(3)','ARCCOS(.5)','ARCSIN(.5)','ARCTAN(.5)','COS(1)','SIN(1)','TAN(1)','MAX(1,2,3)','MIN(1,2,3)','STRSTAT(1)','STRSTAT(5)','STRSTAT(12)','ACORNS(1,1,0,999)','POINTID(1)','DBHDIST(2,50)','HTDIST(90)']
FIRE=['POTFLEN(1)','POTFLEN(2)','POTFLEN(3)','POTFMORT(1)','POTFMORT(2)','POTFTYPE(1)','POTSRATE(1)','POTREINT(1)','FUELLOAD(1,3)','FUELMODS(1,1)','FUELMODS(1,2)','SNAGS(1,ALL,0)','SNAGS(2,ALL,1,5)','SNAGS(3,%s,2)','CARBSTAT(1)','CARBSTAT(6)','CARBSTAT(9)','DWDVAL(1,1,1,3)','DWDVAL(2,2,1,6)','HERBSHRB(3)','TREEBIO(1,1,1,ALL,0,999,0,999)','TREEBIO(-1,0,-1,%s)','SALVVOL(1,ALL)','SALVVOL(%d,ALL,0,999)']
WORDS='YEAR AGE BBA ABA ACC PAI MAI DBA SMR CUT LAT IRR PNV SEV BTPA BCCF ATPA RTPA MORT DTPA DBA% DCCF ACCF RANN ELEV SITE BSDI ASDI FIRE LONG BGMD AGMD BBDFT BADBH ABDFT AADBH RBDFT DTPA% DCCF% CYCLE SLOPE STATE BRDEN ARDEN ASDI2 BSDI2 BTCUFT BMCUFT BTOPHT ATCUFT AMCUFT ATOPHT RTCUFT RMCUFT ASPECT SAMPWT COUNTY FORTYP SIZCLS STKCLS BMAXHS AMAXHS BMINHS AMINHS BNUMSS ANUMSS AGECMP BRDEN2 ARDEN2 ECCUFT ECBDFT ORG%CC ORGAHT BSCUFT ASCUFT RSCUFT HABTYPE INVYEAR TOTALWT EVPHASE OLDTARG BSDIMAX ASDIMAX BSCLASS ASCLASS BSTRDBH ASTRDBH MINSOIL BCANCOV ACANCOV PCTCOST PROPSTK BHTWTBA AHTWTBA BABVBIO BMERBIO BSAWBIO BFOLBIO BABVCRB BMERCRB BSAWCRB BFOLCRB AABVBIO RABVBIO AMERBIO RMERBIO ASAWBIO RSAWBIO AABVCRB RABVCRB AMERCRB RMERCRB ASAWCRB RSAWCRB AFOLBIO RFOLBIO AFOLCRB RFOLCRB LOCCODE NUMTREES MSPERIOD CENDYEAR FIREYEAR CROWNIDX CRBASEHT TORCHIDX CRBULKDN DISCCOST DISCREVN FORSTVAL HARVCOST HARVREVN RPRODVAL DISCRATE UNDISCST UNDISRVN BDBHWTBA ADBHWTBA SILVAHFT FISHERIN'.split()
def compute(c,items):
    o=['COMPUTE   '+' '*9+'0']
    for i,x in enumerate(items): x=x.replace('%s',c.sp) if '%s' in x else x%(c.y+10) if '%d' in x else x; o.append(f'V{i} = {x}')
    return o+['END']
def _split(name,items,extra,m=12):
    for j in range(0,len(items),m): OPTIONS[f'{name}_{j//m}']=(lambda q: lambda c: extra(c)+compute(c,q))(items[j:j+m])
_split('functions',CALLS,lambda c: [k('THINBBA',c.y+15,c.cut(60,80))])
_split('fire_functions',FIRE,lambda c: FM(k('SIMFIRE',c.y+10,15,2,70,1,100,3),'POTFIRE','CARBREPT'),8)
_split('words',WORDS,lambda c: [*([] if c.V in METRIC else ['FIAVBC']),k('THINBBA',c.y+15,c.cut(60,80)),k('STRCLASS',1),*FM('POTFIRE',k('SIMFIRE',c.y+25,8,3,70,1,70,1)),*([] if c.V in METRIC else EC(k('STRTECON',c.y,4,0,1),k('ANNUCST',3),k('HRVRVN',150,4,8,'ALL')))],20)
@named
def conditions(c): return [z for i,e in enumerate(('BBA GT 60 AND NOT (YEAR LT %d)'%(c.y+10),'BTPA GE 100 OR AGE LE 20','BBA NE 0 AND CYCLE EQ 4','SQRT(BBA) LT 12 AND BADBH GT 3','(BBA/BTPA) LE 5 AND (BTPA*2-1) GT 0','AGE**2 GT 100 AND -BBA LT 0')) for z in ('IF',e,'THEN',k('BAIMULT',0,0,1+.05*i),'ENDIF')]
@named
def policies(c): return ['SPLABEL','NORTH SLOPES, WINTER RANGE, FUEL BREAK, &','LONG LABEL OF A STAND GROUP','IF','BBA GT 60','THEN','AGPLABEL','WINTER RANGE, OTHER',k('THINBBA',5,c.cut(50,60)),'ALSOTRY','AGPLABEL','NORTH SLOPES',k('THINBTA',5,(150)),'ENDIF','SPLABEL','ALL']
@named
def expressions(c): return ['THINBBA   '+f'{c.y+10:10d}'+' PARMS(MAX(40,BBA*.6), 1, 0, 999, 0, &','999)','IF','YEAR GE %d AND BBA GT 50'%(c.y+20),'THEN','THINBTA   '+' '*9+'0'+' PARMS(BTPA*.7, .95, 0, 999, 0, 999)','ENDIF',k('OPLIST') if False else k('STATS')]
@named
def prune_with_fire(c): return [k('PRUNE',c.y+5,.9,0,1,0),*FM(k('SIMFIRE',c.y+15,10,2,70,1,100,2),'POTFIRE')]
@named
def crown_width(c): return [k('CWEQN',c.sp,(5)),'%10.4f'*8%(1.5,1.2,0,1,3,1,0,1),k('FIXCW',c.y+5,c.sp2,1.2,(3),(20)),k('FIXCW',c.y+15,0,.9)]
@named
def fia_volumes(c): return ['FIAVBC',k('THINBBA',c.y+10,c.cut(60,80))]
@named
def defect_lines(c): return [k('MCFDLN',0,.1,.98),k('BFFDLN',0,.1,.98),k('THINBBA',c.y+10,c.cut(60,80))]
@named
def crown_cover(c): return [k('CCADJ',c.y+5,c.r.choice([.8,1.2])),k('THINCC',c.y+15,60,None,0,0,999,0),*([k('PRMFROST',c.y+5,1)] if c.V=='AK' else [])]
@named
def own_volume_equations(c):                                                                     # cubic feet from inches and feet
    e=lambda *z: [''.join('%10.4f'%x for x in (z+(0,)*14)[:7]),''.join('%10.4f'%x for x in (z+(0,)*14)[7:14])]
    return [k('CFVOLEQU',c.sp,6),*e(-.64,.0022,0,0,0,0,0,1.45,.0017),k('BFVOLEQU',c.sp,9),*e(-8.5,.011,0,0,0,0,0,4.2,.0125),k('THINBBA',c.y+10,c.cut(60,80))]
@named
def breakup(c): return [k('MORTMSB',(6),-3,.9,(3),999,1),]
@named
def breakup_below(c): return [k('MORTMSB',(6),-2,.9,(3),999,2)]
@named
def mistletoe_plots(c): return ['MISTOE',k('MISTPINF',2,c.sp,.5,3,2),'MISTPRT',k('MISTPRT',c.y+20,2),k('MISTHMOD',c.y+5,c.sp),'1 1 1 .9 .8 .7',k('MISTGMOD',c.y+5,c.sp,1.1,1.1,1,1,.9,.8) if False else k('MISTPREF',c.y+10,c.sp),'10 20 30 40 50 60','END',k('THINBBA',c.y+10,c.cut(60,80))]
@named
def compress_twice(c): return [k('COMPRESS',c.y+5,max(8,c.n//2),50),k('COMPRESS',c.y+12,max(6,c.n//3),50),*plant(c,c.y+3),'END']
@named
def sprouts_group(c):                                                                             # FVS refuses a group with a species that does not sprout
    al=alpha(c.V); two=[al[q] for q in sorted(SPROUTERS.get(c.V,())) if q in al and al[q]!=c.sp]
    return [k('SPGROUP','PAIR'),f'{c.sp} {c.r.choice(two or [c.sp2])}',*ES(c.y,k('SPROUT',c.y,'PAIR',1.5,1.1,0,(15)),k('SPROUT',c.y+20,c.sp,.5,.9)),k('THINDBH',c.y+5,0,999,.9,0,0,0),k('THINDBH',c.y+25,0,999,.9,0,0,0)]
def database(tab): return ['DATABASE','SQLOUT',str(0),"CREATE TABLE IF NOT EXISTS Own (S text, C text, M text, B real);",'ENDSQL','SQLOUT',str(1),"INSERT INTO Own VALUES ('%StandID%','%Stand_CN%','%MgmtID%','%BBA%');",'ENDSQL','SQLIN',str(1),"SELECT BASAL_AREA_FACTOR AS MYBAF, INV_YEAR AS MYYEAR FROM FVS_STANDINIT_COND WHERE STAND_CN = '%StandID%'",'ENDSQL','END']
@named
def own_sql(c): return [*database(0),'COMPUTE   '+' '*9+'0','TWICE = MYBAF * 2','END','MGMTID','AB12']
# Options of single variants. The US variants and BC no longer read these equations (FVS45, FVS46); in BC and ON the card FIAVBC ends the input like PROCESS (FVS_SOURCE_BUGS.md).
ONLY=dict(own_volume_equations={'ON'},fia_volumes=set(C.FOLDER)-set(METRIC))
OPTION_OF=dict(shrubs='cover',shrubs_layers='cover',two_root_diseases='root_disease',root_disease_plots='root_disease',climate_all='climate',mistletoe_plots='mistletoe',econ_sev='econ_full',econ_known_sev='econ_full',econ_twice='econ_full',econ_rates='econ_full')      # the extension that these options belong to


def species(con, cn, al): return [al[int(s)] for s, in con.execute("select SPECIES from FVS_TREEINIT_COND where STAND_CN=? group by SPECIES order by sum(TREE_COUNT*DIAMETER*DIAMETER) desc", (cn,)) if s and str(s).isdigit() and int(s) in al] or ["1"]
