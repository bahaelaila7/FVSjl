# gen.py: keyfiles for test_report_echo_extensions.jl: every keyword of every extension block, blank, normal and bad cards.
#   python3 gen.py      writes k/<v>_<name>.key, and k/<v>_<name>.aux (copied as x.aux) for the cases that read a second file
import os
os.makedirs('k',exist_ok=True)
FIX=os.path.join(os.path.dirname(os.path.abspath(__file__)),'..','..')

# FMIN (fire)
def c(*f): # f0 keyword, fields
    s=f[0].ljust(10)
    for x in f[1:]: s+=str(x).rjust(10)
    return s.rstrip()
HD=lambda extra=[]: ['STDIDENT','TESTX     echo test','INVYEAR       2000.0','NUMCYCLE         2.0','NOTREES','SPGROUP   MYGRP','%s'%GRP]+extra
SP={'ie':('DF','LP','WP LP'),'sn':('LP','VP','LP VP'),'bc':('FD','PL','FD PL'),'on':('PJ','SW','PJ SW'),'so':('DF','LP','WP LP'),'ls':('RP','JP','RP JP'),'ne':('BF','RS','BF RS'),'ak':('SS','WH','SS WH'),'cr':('DF','LP','DF LP'),'ws':('DF','WF','DF WF'),'ca':('DF','WF','DF WF')}
def w(v,name,blk,pre=[]):
    global GRP; GRP=SP[v][2]
    open(f'k/{v}_{name}.key','w').write('\n'.join(HD(pre)+blk+['PROCESS','STOP'])+'\n')
def fm(v):
    A,B,_=SP[v]
    w(v,'fm1',['FMIN',c('SALVSP',2001,A,0),c('SALVSP',2001,B,1.5),c('SALVSP'),c('SALVSP',2.6,'MYGRP',1),c('SALVSP',1,3),c('SALVSP',1,'ZZ'),c('SALVSP',1,300),c('SALVSP',1,'all'),
     c('SVIMAGES',5),c('SVIMAGES'),c('BURNREPT'),c('MOISTURE',2001,3,4,5,6,30,70),c('MOISTURE'),c('MOISTURE',1,3.25,4,5,6,30,70,80),
     c('SIMFIRE',2001,10,2,60,1,50,3),c('SIMFIRE'),c('SIMFIRE',2.6,10.5,2.7,60.6,.5,150,9),c('SIMFIRE',1,0,9,-5,-1,-1,-1),
     c('FLAMEADJ',2001,2),c('FLAMEADJ'),c('FLAMEADJ',1,-2,5.5,40),c('FLAMEADJ',1,'',-5,140,12.25),c('POTFIRE'),
     c('SNAGFALL',A,2.5,30),c('SNAGFALL',B),c('SNAGFALL','',-1,-1),c('SNAGFALL','ZZ',1),c('SNAGFALL','MYGRP',1.5,40),c('SNAGFALL','',1.25),
     'END'])
    w(v,'fm2',['FMIN',c('SNAGBRK',A,20,10,50,30),c('SNAGBRK',B),c('SNAGBRK'),c('SNAGBRK','',5),c('SNAGBRK','ZZ'),
     c('SNAGDCAY',A,1.5),c('SNAGDCAY',B),c('SNAGDCAY'),c('SNAGDCAY','',-2),c('SNAGDCAY','ZZ',1),
     c('SNAGOUT'),c('SNAGOUT',2001,50,5,41,1),c('SNAGCLAS'),c('SNAGCLAS',1,2,40,999),c('LANDOUT',1,2),c('FUELOUT'),
     c('FUELDCAY',1,.5,.01,.2,.3,1.4,.05),c('FUELDCAY',2),c('FUELDCAY',5,.5),c('FUELDCAY',-1),c('FUELDCAY'),
     c('DUFFPROD',1,.5,.01,.2,.3,1.4),c('DUFFPROD',2),c('DUFFPROD',5,.5,'','','','',.3),c('DUFFPROD'),c('DUFFPROD',0,-1),
     c('MOREOUT'),c('FUELPOOL',A,3),c('FUELPOOL',A),c('FUELPOOL','',2),c('FUELPOOL','ZZ',9),c('FUELPOOL','ZZ'),c('FUELPOOL',B,7),c('FUELPOOL','MYGRP',1),
     c('SALVAGE',2001,5,20,3,2,.8,.1),c('SALVAGE'),c('SALVAGE',1,5,20,3,0,1.8,-.1),c('SALVAGE',1,'','','',7),'END'])
    w(v,'fm3',['FMIN',c('FUELINIT'),c('FUELINIT',1,2,3,4,5,6,7,8,9,10,11,12),c('SNAGINIT',A,10,50,40,5,20.5),c('SNAGINIT'),c('SNAGINIT','ZZ',1),c('SNAGINIT',B),c('SNAGINIT','MYGRP',10),
     c('PILEBURN'),c('PILEBURN',2001,2),c('PILEBURN',1,1,60,20,70,5),c('SNAGPBN'),c('SNAGPBN',.5,1.6,0,-1,-1),c('SNAGPBN','','',5,10,7.7),
     c('FUELTRET'),c('FUELTRET',2001,5,7,.5),c('FUELTRET',2.7,1,2,-3),c('STATFUEL'),c('FUELREPT'),c('MORTREPT'),c('FUELMULT'),c('FUELMULT',2,'',.5,9),
     c('POTFMOIS'),c('POTFMOIS',2),c('POTFMOIS',1,2.5,3.5,4.5,5.5,30.5,70.5,80.5),c('POTFMOIS',7,1,2,3,4,5,6),c('SNAGSUM'),c('SNAGSUM',-1),c('MORTCLAS'),c('MORTCLAS',1,2,'',4),
     c('DROUGHT'),c('DROUGHT',2001,5.7),c('FUELMOVE'),c('FUELMOVE',2001,3,4,5,.6,7,8),c('FUELMOVE',1,12),c('FUELMOVE',1,'',5),c('FUELMOVE',1,3,3),c('FUELMOVE',1,3,4,-1),c('FUELMOVE',1,3,4,1,2),'END'])
    w(v,'fm4',['FMIN',c('POTFWIND'),c('POTFWIND',25,9),c('POTFWIND','',12.5),c('POTFTEMP'),c('POTFTEMP',80,55.5),c('SNAGPSFT',A,.5),c('SNAGPSFT',B),c('SNAGPSFT','',1.4),c('SNAGPSFT','ZZ',1),
     c('FUELMODL',2001,8,.5,10,.5),'',c('FUELMODL'),'',c('FUELMODL',1,8,'',10,3,99,1),c('0.0'),c('FUELMODL',1,300),'',c('FUELMODL',1,5,1),'       xxx       1.0',c('FUELMODL',1,1,1,2,1,3,1),'       4.0       2.0',
     c('DEFULMOD',2001,8,'','','','',.1),'',c('DEFULMOD',1,10,2000,109,30,1500,.1),'       .05       .02       .01       1.2       .25      1500        .1',c('DEFULMOD',1,300),'',c('DEFULMOD',1,8,-5),'',c('DEFULMOD',1,8),'       abc',c('DEFULMOD',1,8),'                                     0.0       1.5',
     c('CANCALC'),c('CANCALC',1,5,1,25,90),c('POTFSEAS'),c('POTFSEAS',3,4),c('POTFPAB'),c('POTFPAB',50,60.5),c('SOILHEAT'),c('SOILHEAT','','',9),c('SOILHEAT','','',2),
     c('CARBREPT'),c('CARBCUT'),c('CARBCALC'),c('CARBCALC',1,2,.05,8,12),c('CARBCALC',5,-5,2,8.5,1200),c('CANFPROF'),
     c('FUELFOTO',2,5),c('FUELFOTO'),c('FUELFOTO',4,1),c('FUELFOTO',8,99),c('FUELFOTO',12,90),c('FUELFOTO',33,1),c('FUELFOTO',9,3),
     c('FIRECALC'),c('FIRECALC',2001,1,2,2100,1700,1600,.11,.7,8100),c('FIRECALC',1,5,-1,-5),c('FMODLIST'),c('FMODLIST',2001,10,0),c('FMODLIST',1,-4,9),
     c('DWDVLOUT'),c('DWDCVOUT'),c('FUELSOFT'),c('FUELSOFT',1,2,3,4,5,6,7,8,9),c('FMORTMLT'),*([] if v in('bc','on') else [c('FMORTMLT',2001,.5,A,5,20)]),c('FMORTMLT',1,.5,'MYGRP'),c('FMORTMLT',1,.5,A,20,5),c('FMORTMLT',1,.5,'ZZ',2,5),c('POTFLAME'),c('BADKW',1),'END'])
    w(v,'fm5',['NOECHO','FMIN',c('SALVSP',2001,A,0),c('SALVSP',1,'ZZ'),c('FUELDCAY'),c('DUFFPROD'),'COMMENT','some text','END',c('LANDOUT'),'* star comment',c('FUELFOTO'),'END','ECHO'])
SP.update(bm=('DF','LP','WP LP'),em=('DF','LP','WB LP'),oc=('DF','GF','DF GF'))

# RDIN (root disease)
NSP={'ie':23,'bc':15,'kt':11,'so':33,'cr':38,'ws':43}
def rows(n,f=lambda i:f'{0.1*(i%9+1):.1f}'): 
    v=[f(i) for i in range(n)]; return [' '.join(v[i:i+10]) for i in range(0,n,10)]
def rd(v):
    A,B,_=SP[v]; n=NSP[v]
    w(v,'rd1',['RDIN',c('RRTYPE',3),c('RRINIT',0,5,30.5,20.25,.3,12.5),c('SAREA',50),c('SAREA'),c('SPREAD',2001,0,1.5,2.5,12,3),c('SPREAD',2001,1,'','',7),c('SPREAD',1,2,'','',99),c('SPREAD'),c('SPREAD',1,0,1.5,2.5,'',0),
      c('PSTUMP',2001,.5,10),c('PSTUMP'),c('PSTUMP',1,1.5,10),c('TTDMULT'),c('TTDMULT',2010,3,A,.5),c('TTDMULT',0,9,B,.5),c('TTDMULT',1,3,'ZZ',1),c('TTDMULT',1,3,'MYGRP',1),c('TTDMULT',2020)]+rows(n)+
      [c('INFMULT'),c('INFMULT',0,3,A,.25),c('INFMULT',2015,3,B,.25),c('INFMULT',2015,8,'')]+rows(n)+[c('INFMULT',2015,3,'QQ'),'END'])
    w(v,'rd2',['RDIN',c('RRTYPE',1,2),c('RRINIT',1,3),'  100.0  200.0   30.0','   1500   99990     50','99999.0   10.0   20.0',c('RRINIT',0,1,'','','',50,1),c('RRINIT',0,150,4,'','','',2),
      c('INFSIMS'),c('INFSIMS',99,1),c('INFSIMS',5,1,41),c('RRDOUT'),c('INFKILL'),c('INFKILL',1,A,.7),c('INFKILL','',B),c('INFKILL',9,'')]+rows(n)+[c('INFKILL',1,'XX'),c('WINDTHR'),c('WINDTHR',2001,.5,20),
      c('BBTYPE1'),c('BBTYPE1',2001,A,5,20.5,.2,1),c('BBTYPE1',1,'ZZ'),c('BBTYPE1',1,'MYGRP',2),c('BBTYPE2'),c('BBTYPE2',2001,A,5,20.5,.2,1),c('BBTYPE2',1,'ALL'),c('BBTYPE3'),c('BBTYPE3',2001,B,5,20.5,.2,1,.9),
      c('BBTYPE4'),'',c('BBTYPE4',2001,A,5,20.5,.2,1,.9),'        .1        .2        .3',c('DNSCALC'),c('BBTYPE1',2001,A,5,.55,.2),c('DNSCALC',1,1,1,-1.7),c('DNSCALC',1,1,1,-7),
      c('INOCSPAN',5,'',7.5),c('RRCOMP',300),c('RRCOMP'),c('RRCOMP',500),c('RRECHO'),c('RRECHO',44),'END'])
    w(v,'rd3',['RDIN',c('RRTYPE',4),c('STREAD',A,2,10.5,4,5),c('STREAD',A),c('STREAD','ZZ',1,1,1),c('STREAD','MYGRP',1,1,1),c('STREAD','ALL',1,1,1),c('STREAD',A,9,1,1),c('STREAD',A,1,-1,1),c('STREAD',A,1,1,7),c('STREAD',A,1,1,3,-4),
      c('TDISTN'),c('TDISTN',2010,1,2.5),c('TDISTN',2010,0),c('RRJUMP',1,2,3,4.5),c('RRMINK','',10,'',20),c('RSEED'),c('RSEED',12345),c('PLREAD'),'1','2','30','-999',c('PLREAD',4)]+[str(i) for i in range(1,31)]+['-999','--RDv3--',c('RRTREIN'),
      c('INFCOLO'),c('INFCOLO',A,.45),c('INFCOLO',B,'',3),c('INFCOLO','',.4,9)]+rows(n)+[c('BORATE',2001),c('SPORE'),c('SPORE',2001,.5,10,2,3,2),c('SMCOUT'),c('SMCOUT',45),c('BBOUT'),
      c('PLOTINF'),'   1  .50','   2   25','-999',c('PLOTINF',3)]+[f'{i:4d}{.01*i:5.2f}' for i in range(1,31)]+['-999',c('SDIRMULT'),c('SDIRMULT',400,-.005),c('TIMEDEAD'),c('TIMEDEAD',1,2,3,4,5),c('RRHOSTS'),c('RRHOSTS',A,3),c('RRHOSTS',A,9),c('RRHOSTS','ZZ',1),c('RRHOSTS','MYGRP',1),
      c('INOCLIFE'),c('INOCLIFE',.1,.2,.3,.4,.5,.6,3),c('INOCLIFE',.1,.2,.3,.4,.5,.6,8),c('BBCLEAR'),c('CARRY',1),'COMMENT','hello','  there','END ',c('NOPE'),'END'])
    w(v,'rd4',['RDIN',c('RRTYPE',1,2),c('RRTREIN'),c('BORATE'),c('BORATE',2001,.8,10),c('RRHOSTS'),c('RRHOSTS',A,2),c('RRHOSTS',B,7),c('RRHOSTS','')]+rows(n,lambda i:str(i%6))+[c('BBTYPE2'),c('DNSCALC',1),'END'])
    w(v,'rd5',['RDIN',c('RRTYPE',1,3),'END','RDIN','RRTYPE',c('RRINIT',0,1,'','','',25),c('SAREA',25),'END','RDIN',c('RRTYPE',2,3),'END','RDIN',c('RRTYPE',7),c('OPEN',45),'junk.txt','END'])

# ESIN (establishment)
SPR={'ie':'AS','sn':'RM','bc':'AT','on':'PT','ls':'QA','ak':'AS','so':'AS','cr':'AS'}
def es(v):
    A,B,_=SP[v]; S=SPR.get(v,'AS'); G=['SPGROUP   SPRTS',S]
    w(v,'es1',[c('ESTAB',2003.7),c('PLANT',2005,A,300),c('PLANT'),c('PLANT',2005,A),c('PLANT',2005,A,-5),c('PLANT',2005,'ZZ',100),c('PLANT',1,2,250.5,80,2,1.5,1),c('PLANT',2.6,'MYGRP',250,101),c('PLANT',1,99,3),c('PLANT',1,'',100),
      c('NATURAL',2010,B,500,90,3,.5,2),c('NATURAL',1,'MYGRP',0),c('BURNPREP'),c('BURNPREP','',50),c('BURNPREP',2022,50),c('BURNPREP',2023,50),c('BURNPREP',1.7,101),c('MECHPREP',2005,33.3),c('MECHPREP','',-1),
      c('OUTPUT'),c('OUTPUT',0),c('OUTPUT',-1),c('OUTPUT',1.7,6),c('OUTPUT',1),c('SPECMULT'),c('SPECMULT',1,A,2.5),c('SPECMULT','',A),c('SPECMULT',2010.9,'MYGRP',-2),c('SPECMULT',1,'ZZ',1),c('SPECMULT','','',.5),
      c('EZCRUISE'),c('TALLYONE'),c('TALLYONE',2005),c('TALLYONE',2005,-3),c('TALLYONE',2005.9,2004.6),c('TALLYTWO',2015,2004),c('TALLY',2020,2015),c('TALLY',3.6),'END'])
    w(v,'es2',['ESTAB']+[c('BUDWORM')]+[c('BUDWORM',1990+i,1990+i+i%3) for i in range(19)]+[c('BUDWORM',2000),c('BUDWORM',2000)]+[c('BURNPREP','',50),c('MECHPREP',1,50),c('TALLY',2001),c('HABGROUP'),'END'])
    w(v,'es3',G+['ESTAB',c('STOCKADJ'),c('STOCKADJ',2001,.5),c('STOCKADJ',.5),c('STOCKADJ',1.9,-1),c('HTADJ'),c('HTADJ',2001,A,1.5),c('HTADJ',1,'MYGRP',-1),c('HTADJ',1,'ZZ',1),c('HTADJ','','',2),
      c('ESRANSD'),c('ESRANSD',1234),c('ESRANSD',12345.5),c('PASSALL'),c('PASSALL',5.5),c('PASSALL',.5),c('RESETAGE'),c('RESETAGE',2001,30.5),c('RESETAGE',1.6,30),c('MINPLOTS'),c('MINPLOTS',10),c('MINPLOTS',50.7),
      'INGROW','NOINGROW','NOAUTALY','AUTALLY',c('THRSHOLD'),c('THRSHOLD',1,99),c('THRSHOLD',99,1),c('THRSHOLD',12.3,45.6),
      c('SPROUT'),c('SPROUT',2001,S,2,.5,5,20),c('SPROUT',2001,'SPRTS',2),c('SPROUT',2001,'MYGRP',2),c('SPROUT',1,A),c('SPROUT',1,'ZZ'),c('SPROUT',1,S,1,1,1,1,1),c('SPROUT',2.6,'','','',10),'NOSPROUT',
      c('ESTAB',2008),c('ADDTREES'),c('ADDTREES',2001,5,1),'mycmd.sh  arg',c('ADDTREES',2002,6.7,1.2),' ',c('ADDTREES',1,2,3),'ESTAB',c('TALLY',2009),'ESTAB',c('BOGUS',1),'COMMENT','text','END ',c('ESTAB'),'END'])
    w(v,'es4',G+['ESTAB',c('PLOTINFO'),*[f'{i:4d}{10*i:4d}{45*i:4d} 260   {i%5}   0' for i in range(1,6)],'-999','END',c('ESTAB',2004),
      c('PLANT',2005,A,'PARMS(100,50,1)'),c('NATURAL',2006,'PARMS(2,TPA*2,50)'),c('SPECMULT',1,'PARMS(3,.5)'),c('HTADJ',1,'PARMS(3,.5)'),c('SPROUT',1,'PARMS(0,1,1,0,99)'),c('RESETAGE',2005,'PARMS(AGE)'),c('STOCKADJ',2005,'PARMS(.5)'),
      c('ADDTREES',2001,5,1,'PARMS(1)'),'cmd x',c('ADDTREES',2001,'PARMS(1,1)'),'END'])
    w(v,'es5',['IF','      (YEAR GE 2000)','THEN',c('ESTAB',2003),c('PLANT',1,A,100),c('TALLYONE',5),c('TALLYTWO',15,2003),c('BURNPREP',1,20),c('BURNPREP','',20),c('ESTAB'),c('PLANT','',B,100),'END','ENDIF',
      'IF','      (YEAR GE 2010)','THEN','ESTAB','END','ENDIF',c('NOAUTOES')])
    w(v,'es6',['NOECHO',c('ESTAB',2003),c('PLANT',1,A,100),c('SPECMULT',1,A,2),c('BURNPREP','',20),c('BUDWORM',0)]+['BUDWORM   2000']*21+['END','ECHO',c('ESTAB',2003),c('PLANT',2005,A,100),'END'])

# CVIN (COVER)
def cv(v):
    A,B,_=SP[v]
    w(v,'cv1',[c('COVER'),c('CANOPY'),c('CANOPY',1.5),c('SHRUBS'),c('SHRUBS',12.5,530,1,1),c('SHRUBS',3,'',2,2),c('SHRUBS','','',3,3),c('SHRUBS','','',4,4),c('SHRUBS','','',5,5),c('SHRUBS','','',6,2.7),
      c('SHRBLAYR'),c('SHRBLAYR',1,20,5.5,30,2,10),c('SHRBLAYR',3,'',5,20),'NOCOVOUT','NOSHBOUT','NOSUMOUT','DEBUG',c('COVER',2003.6,16),c('COVER',-3),c('COVER',2,33),c('SHOWSHRB'),'      ARUV      BERB                VAME','SHOWSHRB','      aruv      XXXX      SALX      SORB      FERN      COMB',
      c('CVNOHEAD'),c('CVNOHEAD',44),'BOGUS','END'],[c('STDINFO','','',55)])
    w(v,'cv2',[c('COVER',2001),'SHRUBHT','ARUV   1.5BERB    25LIBO','-999','SHRUBHT','aruv   1.5XXXX   2.5       5.0-999','SHRUBPC','VAME  12.0XETE  1234SALX  -1.5SAMB   0.1SORB   9.9PRVI   8.8PREM   7.7HODI   6.6',' ','CEVE    10-999',
      'SHRUBS','SHRUBHT','ARUV   1.5','BERB   1.5','LIBO   1.5','PAMY   1.5','SPBE   1.5','-999','END'])
    w(v,'cv3',[c('COVER',2001),'SHRUBHT','ARUV   1.5','BERB   1.5','LIBO   1.5','PAMY   1.5','SPBE   1.5','VASC   1.5','CARX   1.5','LONI   1.5','END'])
    w(v,'cv4',[c('COVER',2001,17),'SHRUBPC','ARUV   1.5','BERB   1.5','LIBO   1.5','PAMY   1.5','END'])

# MISIN (dwarf mistletoe)
def dm(v):
    A,B,_=SP[v]; six='1 2 3 4 5 6'
    w(v,'dm1',['MISTOE',c('MISTMULT'),c('MISTMULT',2001.9,A,2,.5),c('MISTMULT',1,'MYGRP',2),c('MISTMULT',1,'ZZ',2),c('MISTMULT',1,B,-2,-.5),c('MISTMULT',1,99),c('MISTMULT',1,3,'',7),
      c('MISTHMOD'),six,c('MISTHMOD',2001,A),'.9,.8,,.6','2*.5',c('MISTHMOD',1,'ZZ'),c('MISTHMOD',1,'MYGRP'),c('MISTPREF'),'1 2 /',c('MISTPREF',2003,B),six,c('MISTPREF',1,'MYGRP'),c('MISTGMOD'),'1 .9 .8 .7 .6 .5',c('MISTGMOD',2002.7,2),six,
      c('MISTMORT'),c('MISTMORT',2001,A,1.5),c('MISTMORT',1,B,-1.5),c('MISTMORT',1,'ZZ'),c('MISTMORT',1,'MYGRP'),c('MISTPRT'),c('MISTPRT',5),c('MISTPRT',-5),
      c('MISTPINF'),c('MISTPINF',2001,A,.5,3,1),c('MISTPINF',1,A,1.5,3,1),c('MISTPINF',1,A,.5,7,1),c('MISTPINF',1,A,.5,.4,1),c('MISTPINF',1,A,.5,3,3),c('MISTPINF',1,'MYGRP',.5),c('MISTPINF',1,'ZZ',.5),c('MISTPINF',1,A,-1,9,9),
      c('MISTABLE'),c('MISTABLE',2001,A),c('MISTABLE',1,'MYGRP'),c('MISTABLE',1,'ZZ'),'MISTOFF','NOPE',c('NUMCYCLE',3),c('MISTMULT',1,'PARMS(1,2)'),'NEWSPRED','COMMENT','abc','END ','END'],[])
    if v!='bc': return
    G2=['SPGROUP   GRP2','PL']
    sp=lambda k,*x:[c(k),c(k,A),c(k,B,*x[:1]),c(k,'ZZ',1),c(k,'MYGRP',1),c(k,'GRP2',1),c(k,'ALL',x[1]),c(k,4,x[2])]
    w(v,'dm2',G2+['MISTOE','NEWSPRED',c('DMCRTHRD'),*[f'{0:10d}{i//2:10d}{i-i//2:10d}' for i in range(1,6)],c('DMCRTHRD'),*[f'{0:10d}{1:10d}{1:10d}' for i in range(1,6)],c('DMSED',123),c('DMSED',4567.5),c('DMSED')]+
      sp('DMOPAQ',1.25,-1,.5)+sp('DMKTUNE',2.7,-1,7)+sp('DMSTUNE',1.25,-1,.5)+sp('DMITUNE',1.25,-1,.5)+sp('DMETUNE',1.25,-1,.5)+['END'])
    w(v,'dm3',G2+['MISTOE','NEWSPRED']+sp('DMDEATH',.25,-1,1.5)+sp('DMCAP',1.25,-1,.5)+sp('DMFLOWER',5.5,-1,.5)+[c('DMCLUMP'),c('DMCLUMP',2001,1.5),c('DMCLUMP','',0),c('DMAUTO'),c('DMAUTO',2001,-.5,-.25),c('DMAUTO',1,.5,-.25),'DMTABLE',c('DMOPQMLT'),c('DMOPQMLT',2.5),c('DMOPQMLT',-1),
      c('DMBCA'),c('DMBCA',2001,2.5,30,60),c('DMBCA',1,9,-1,-1),c('DMBCA',1,'PARMS(1,1)'),c('DMBCI'),c('DMBCI',9,A),c('DMBCI',1,'MYGRP'),'END'])
    pts=[c('',0,.1,0,1),c('',.5,.2,.5,.5),c('',1,.3,1,0)]
    w(v,'dm4',G2+['MISTOE','NEWSPRED',c('DMLIGHT',B)]+pts+['-999',c('DMLIGHT','ALL')]+[c('',0,.1,0,1),c('',.5,.2),c('',1,.3,1,0),c('',1.5,.3,1,0)]+[c('DMLIGHT',A),c('',0,.1,.7,.2),c('',.5,1.2,.5,.6),'-999',c('DMLIGHT',A),c('',0,.1),'-999',c('DMLIGHT','MYGRP'),c('DMLIGHT','ZZ'),c('DMLIGHT','GRP2'),'END'])
    w(v,'dm5',G2+['MISTOE','NEWSPRED',c('DMBCI',1,A),'      10.0      20.0      30.0     400.0','      50.0     -10.0        5.       6.','       2.0       0.0        3.     1000.',c('DMBCI',2,'ZZ'),*['       1.0']*3,c('DMBCI',3,'GRP2'),*['       1.0']*3,'END'])

# CLIN (climate)
T=FIX+'/tiered/ie/11855985010690_climate.key'
L=open(T).read().split('\n'); i=L.index('*'); H=L[i+1]; R=[x.replace('11855985010690','TESTX') for x in L[i+2:i+4]]
def cl(v):
    A,B,_=SP[v]
    D=['ClimData','CGCM3_A2','*',H]+R+['-999']
    w(v,'cl1',['CLIMATE',c('SETATTR','mat',1,2),'CLIMREPT',c('GROWMULT'),c('GROWMULT','','',1.5),c('GROWMULT','',A,.5),c('GROWMULT','',B),c('GROWMULT',2001.5,A,.5),c('GROWMULT',1,'MYGRP',.5),c('GROWMULT',1,'ZZ',.5),c('GROWMULT','','ZZ',.5),c('GROWMULT','','MYGRP',.5),c('GROWMULT',2001),
      c('MORTMULT'),c('MORTMULT','','',1.5,.5),c('MORTMULT','',A,.5),c('MORTMULT','',B,'',2.5),c('MORTMULT',2001.5,A,.5,3),c('MORTMULT',1,'MYGRP',.5),c('MORTMULT',1,'ZZ',.5),c('MORTMULT','','ZZ',.5),
      c('AUTOESTB'),c('AUTOESTB','',30,100,99),c('AUTOESTB','','','',3),*([] if v=='bc' else [c('AUTOESTB',2010),c('AUTOESTB',2010,20.5,400,2.7)]),
      c('MXDENMLT'),c('MXDENMLT','',.5),c('MXDENMLT',2001),c('MXDENMLT',2001,1.5),*D,'CLIMREPT',c('SETATTR','mat',1,2,3,4),c('SETATTR','xx',1,2),c('SETATTR'),c('SETATTR','DEdd5',1.25,'',3,4),'NOPE','END'])
    big=[R[0].split(',') for _ in range(1)][0]
    many=[','.join(big[:2]+[str(1990+k)]+big[3:]) for k in range(20)]
    w(v,'cl2',['CLIMATE','CLIMDATA','CGCM3_A2','nofile.csv','CLIMDATA','  XXX','*',H]+R+['-999','CLIMDATA','CGCM3_A2','*',H]+many+['-999',c('SETATTR','mat',1),'END'])
    w(v,'cl3',['CLIMATE','CLIMDATA','CGCM3_A2','*','mytag,Scenario,Year,DEdd5,mat,XYZ,DE,longlabel1,'+PL[v]+',mat']+['TESTX,CGCM3_A2,2050,1.234,2.345,3.456,4,5,.6,7','OTHER,CGCM3_A2,2051,1,2,3,4,5,.6,7','TESTX,CGCM3_A2,2010,-1.234,-2.345,-3.456,4,5,.6,7','TESTX,CGCM3_A2,2050,8,8,8,8,8,.8,8']+['-999',c('GROWMULT',1,'PARMS(1,.5)'),c('MORTMULT',1,'PARMS(1,.5,1)'),c('MXDENMLT',1,'PARMS(.5)'),c('MXDENMLT',1,'','PARMS(.5)'),*([] if v=='bc' else [c('AUTOESTB',1,'PARMS(1,.5,1)')]),'END'])
    w(v,'cl4',['CLIMATE','CLIMDATA','CGCM3_A2','*','-999','END'])
    w(v,'cl5',['CLIMATE','CLIMDATA','CGCM3_A2','x.aux',c('SETATTR','mat',1),'END']); open(f'k/{v}_cl5.aux','w').write('\n'.join(['"Stand_ID","Scenario","Year",'+','.join('"%s"'%x for x in H.split(',')[3:])]+[ '"TESTX","CGCM3_A2",'+r.split(',',2)[2] for r in R])+'\n')
    if v=='bc': w(v,'cl6',['CLIMATE',c('AUTOESTB',2010,20.5,400,2.7),'END'])
PL={'ie':'PSME','so':'PSME','bc':'PSME','ca':'PSME'}

# ECIN (economics)
def ec(v):
    A,B,_=SP[v]
    def many(k,n,*a): return [c(k,i+1,*a) for i in range(n)]
    G=c('','')
    w(v,'ec1',['ECON',c('ANNUCST'),c('ANNUCST',2.5,'some text','&'),' 1.5   10  2.   5.7','ANNUCST        12345.678one',*many('ANNUCST',8,'x'),
       c('ANNURVN'),c('ANNURVN',2.5,'some text','&'),' 1.5   10  2.   0.5 3  4    5',c('ANNURVN',-1),*many('ANNURVN',8),
       c('BURNCST'),c('BURNCST',12.5,'&'),'  1.   10',c('BURNCST',1234567),c('MECHCST'),c('MECHCST',99,'&'),'  xx   10',c('MECHCST',99,'&'),'-101.   10',
       c('HRVFXCST'),c('HRVFXCST',5,'fixed','&x'),'  1.   10','HRVFXCST        22.4 a longer text than',*many('HRVFXCST',8,'x'),
       c('PCTFXCST'),c('PCTFXCST',5,'fixed','&'),'  1.   10',*many('PCTFXCST',8,'x'),'BOGUS',c('ANNUCST',1,'','&'),'','END'])
    w(v,'ec2',['ECON',c('HRVVRCST'),c('HRVVRCST',0,2),c('HRVVRCST',1),c('HRVVRCST',10,1,5,12),c('HRVVRCST',10.5,3,5.55,'','&'),'  1.   10  2.  5',c('HRVVRCST',10,4),*many('HRVVRCST',7,2),
       c('PCTVRCST'),c('PCTVRCST',5),c('PCTVRCST',5,1,2,9),c('PCTVRCST',5,2,2,'&'),'  1.   10',c('PCTVRCST',5,3,2,9),*many('PCTVRCST',7,3),
       c('PCTSPEC'),c('PCTSPEC',3,2,400),c('PCTSPEC','',3),c('PCTSPEC',5.55,3,1.5),
       c('PLANTCST',5),c('PLANTCST',0,6),c('PLANTCST',5,6,'&'),'  1.   10',c('PLANTCST',5,6),c('PLANTCST',7,7),c('PLANTCST',7,7),'END'])
    w(v,'ec3',['ECON',c('HRVRVN'),c('HRVRVN',5),c('HRVRVN',5,1,5,'ZZ'),c('HRVRVN',5,1,5,A),c('HRVRVN',6,1,5,A),c('HRVRVN',5,2,5,B,'&'),'  1.   10  2.    5',c('HRVRVN',5,2,8,'ALL','&'),'  3.   10  4.    5',
       c('HRVRVN',5,2,8,A),*[c('HRVRVN',5,3,i,A) for i in range(9)],c('HRVRVN',5,3,2.5,'','&'),'  1.   10',c('HRVRVN',500,4,8,3),c('HRVRVN',5,5,'','ALL'),
       c('LBSCFV'),c('LBSCFV',22),c('LBSCFV',22,A),'END'])
    w(v,'ec4',['ECON',c('LBSCFV',22.5,A),c('LBSCFV',22,A),c('LBSCFV',22,'ZZ'),c('LBSCFV',22,4),c('LBSCFV',33,'ALL'),c('LBSCFV',33,'ALL'),
       c('NOTABLE'),c('NOTABLE',1),c('NOTABLE',2),c('NOTABLE',3),
       c('PRETEND'),c('PRETEND',-1),c('PRETEND',2005,20),c('PRETEND',2005,'PARMS(20)'),c('PRETEND',2005,'','PARMS(20)'),c('PRETEND','','PARMS(20)'),
       c('SPECCST'),c('SPECCST',-1,'x',5),c('SPECCST',2005,'spec text',5),c('SPECCST','','spec text',5.5),c('SPECCST',2005,'spec text','PARMS(3)'),c('SPECCST',2005,'PARMS(3)'),
       c('SPECRVN'),c('SPECRVN',-1,'x',5),c('SPECRVN',2005,'spec text',5),c('SPECRVN','','spec text',5.5),c('SPECRVN',2005,'spec text','PARMS(3)'),c('SPECRVN',2005,'PARMS(3)'),
       c('STRTECON'),c('STRTECON',-1),c('STRTECON',2005,4.55),c('STRTECON',2005,4,250,1),c('STRTECON',2005,4,'',1),c('STRTECON',2005,'',-5,1),'END'])
    w(v,'ec5',['IF','YEAR GT 2000','THEN','ECON',c('PRETEND',2,20),c('PRETEND'),c('SPECCST',1,'x',5),c('SPECRVN','','y',5),c('STRTECON',1,4,250),c('STRTECON'),c('SPECRVN',1,'spec text','PARMS(3)'),'END','ENDIF'])
    w(v,'ec6',['ECON',c('ANNUCST',1,'','&')])
    w(v,'ec7',['ECON',c('LBSCFV',22,'MYGRP'),c('HRVRVN',5,2,8,'MYGRP','&'),'  1.   10','END'])

# BRIN (blister rust)
HST={'ie':(1,13,3),'so':(1,2,3),'cr':(11,13,1)}
def br(v):
    a,b,n=HST[v]
    w(v,'br1',['BRUST',c('PRUNE'),c('PRUNE',1,.5,1,0),c('PRUNE','','',0,1),c('PRUNE',2005,.5,1,1,1),c('PRUNE',-5,'',1,2),
      c('PRNSPECS'),c('PRNSPECS',0,.6,9,2,7),c('PRNSPECS',2005,.7),c('PRNSPECS','','',8.5),c('EXCISE'),c('EXCISE',2005,.25),c('EXCISE',0,.25),
      c('EXSPECS'),c('EXSPECS',0,4,7,55,95,3),c('EXSPECS',2005,'',8),c('EXSPECS',2005,5,6,50,90,2),
      c('RIBES'),c('RIBES',0,10,20,30,40,50,60),c('RIBES',0),c('RIBES',2005,1,'',3),c('RIBES',2005,1,2,3,4,5,6),
      c('INACT'),c('INACT','',.1,.2),c('INACT',2005,.3),'COMMENT','  a comment','END','NOPE',c('PRUNE',1,'PARMS(1)'),'END'])
    w(v,'br2',['BRUST',c('GROWRATE'),c('GROWRATE',a,2,2,3),c('GROWRATE',b,'',2,3),c('GROWRATE',n),c('GROWRATE',99),c('GROWRATE',-3),c('GROWRATE',a,7),c('GROWRATE','',3,.05,12),c('GROWRATE',a,'',1.5),
      c('DEVFACT'),c('DEVFACT',0,a,1,2,3,4),c('DEVFACT',0,'',.001,'',9),c('DEVFACT',0,n,1),c('DEVFACT',0,99),c('DEVFACT',2005,a,7,7,7,7),c('DEVFACT',2005,a,.5,'',.7),
      c('RUSTINDX'),c('RUSTINDX',.02),c('RUSTINDX',.02,'',1),c('RUSTINDX',.02,'',2,.5,.5,.5),c('RUSTINDX',.02,'',2,-1,.2,.2),c('RUSTINDX','','',3),'0.0 0.01 30. 0',c('RUSTINDX','','',4),'0.0001,,2.,/',c('RUSTINDX','','',9),c('RUSTINDX','','',0),'END'])
    w(v,'br3',['BRUST',c('BRTLST'),c('BRTLST',2005,60),c('BRTLST',0,61,1),'my file name.txt',c('BRCLST'),c('BRCLST',2005,62,1),' another.txt','CANFMT','(I7,1X,I1,1X,F3.0,1X,F5.1,1X,F5.1,1X,F4.0,1X,F4.0)',
      c('BRSEED'),c('BRSEED',12345),c('BRSEED',2222),c('STOCK'),c('STOCK',0,a,1,.5,.6),c('STOCK',0,a,2),c('STOCK',2005,a,3,.5),c('STOCK',0,n,1),c('STOCK',0,a,5),
      c('CANKDATA',15),'* a remark','    101 1  20   3.0   1.0   0.   1.','   -999',c('CANKDATA',15,1,1),'   -999',c('CANKDATA',64),'x.aux',c('CANKDATA',65),'',
      c('BROUT'),c('BROUT',0),c('BROUT',1,1),c('BROUT',0,0),'END'])
    open(f'k/{v}_br3.aux','w').write('* remark in the file\n    102 1  20   3.0   1.0   0.   1.\n')

# DFBIN, MPBIN, BWEIN (insects)
def ins(v):
    w(v,'df1',['DFB',c('CUROUTBK'),c('CUROUTBK',2),c('CUROUTBK',3,45.7),c('DEBUG'),c('NODEBUG'),c('DFBECHO'),'','DFBECHO','my dfb file.txt',
      c('MANSTART'),c('RANSTART'),c('RANNSEED'),c('RANNSEED',2222),c('RANNSEED'),c('RANNSEED',777),c('RANSCHED'),c('RANSCHED',12,.35,1985),c('MANSCHED'),c('MANSCHED',2005),c('MANSCHED',3),
      c('WINDTHR'),c('WINDTHR',2005,.65,12),c('WINDTHR',2,'',3),c('STOPROB'),c('STOPROB',.4),c('STOPROB',1.4),c('STOPROB',-1),c('MORTDIS'),c('OLENGTH'),c('OLENGTH',3),c('OLENGTH',11),
      c('EXYRMORT'),c('EXYRMORT',7.5),c('EXYRMORT',8,3),'* note','COMMENT','  a comment','END',c('MORTDIS',1,'PARMS(1)'),c('MORTDIS','','','','','','','','PARMS(1)'),'NOPE',c('MORTDIS'),'END'])
    f8=lambda *a:''.join('%10s'%x for x in a)
    w(v,'mp1',['MPB',c('PSFOUND'),c('PSFOUND',1),f8(1,2,3,.5,5,6,7,8),c('DCFOUND',2),f8(.1,.2),f8(.3),c('INVMORT'),c('INVMORT',1),c('MANSTART'),c('MANSTART',2005),c('MPBSTART',2),
      c('AGGPHERM',4),f8(1),f8(2),f8(3),f8(4,5,6,7,8,9),c('AGGPHERM',1),f8(1.5),c('REPPHERM',1),f8(.5,'',.4),c('REPPHERM',-1),c('DEBUG'),c('NODEBUG'),c('PRBSCALE'),c('PRBSCALE',.5),
      c('RANNSEED'),c('RANNSEED',2222),c('RANNSEED'),c('BETTER'),c('BETTER',2,3,4,5),c('RANSTART'),c('RANSTART',2005),c('NUMCLASS'),c('NUMCLASS',12),c('NUMCLASS',31),c('AMP'),c('AMP',1000,500),
      c('ACTSRF',1),f8(10,20,30),c('CRITAD'),c('CRITAD',2.5),c('MPBECHO'),'',c('CRITAD',2.5,'PARMS(1)'),'END'])
    w(v,'mp2',['MPB',c('BEETLES'),c('BEETLES',300),c('HABSUIT'),c('HABSUIT',.7),c('MAXYEARS'),c('MAXYEARS',12),c('MAXYEARS',99),c('STNDSIZE'),c('STNDSIZE',30),c('GENOTYPE'),c('GENOTYPE',3,10,20,30),c('GENOTYPE',1),c('GENOTYPE',7,11),
      c('STRONG'),c('STRONG',.5),c('EMERINC'),c('EMERINC',12),c('NOPOPDYN'),c('NOPOPDYN',1),c('NOPOPDYN'),c('NOPOPDYN',0),c('AGGTHRES'),c('AGGTHRES',1,2,3,4),c('CURRMORT'),'',
      c('CURRMORT',1,2,3,4,5,6,7),f8(8,'',10),c('EPIPROB'),c('EPIPROB',.3),c('EPIPROB',3),c('MPBGRF'),c('NOMPBGRF'),c('QVALUES',1,.9,.8),f8(.7,.6,.5),c('INITMORT','',.1),f8('','',.3),
      c('PSDBHLIM',1),f8(9,8,7),c('PSPKILL',1),f8(.9),c('DCPKILL',1),f8(.8),c('LATITUDE'),c('LATITUDE',45.5),c('PARTIAL'),c('PARTIAL',3),c('PARTIAL',3,12.5),c('PARTIAL','',12.5),'END'])
    a,b=IN.get(v,(3,10))
    w(v,'bw1',['WSBW','* a remark','',' ',c('MGMTID'),'AB12',c('RANNSEED'),c('RANNSEED',777),c('RANNSEED',22222),c('RANNSEED'),c('RANNSEED',0),c('STARTYR'),c('STARTYR',1995),'COMMENT','  a comment line','  another','END',
      c('DEFOL'),c('DEFOL',2005,'DF',5,10,20,30,40),c('DEFOL',2,a,16,1),c('DEFOL',2,b,3,1),c('DEFOL',2,'ALL',3,1),c('DEFOL',2,'XX',3,1),c('DAMAGE'),c('NODAMAGE'),c('PERDAM'),c('NOPERDAM'),
      '! hidden','NOPE',c('DAMAGE',1,'PARMS(1)'),c('OPEN',45,1,0,133),'some file.txt',c('OPEN'),'x.txt',c('OPEN',46,0,1),'y2.txt',c('CLOSE'),c('CLOSE',45),'END'])
    w(v,'bw2',['WSBW',c('OUTBRLOC'),c('OUTBRLOC',1),c('OUTBRLOC',3,33334),c('RANNSEED'),c('RECOVERY'),c('WEATHER'),' a',' b',c('WEATHER',2,41,12345,1,55,4),' a',' b',c('WEATHER',1,41,'',2),'weather file.dat',c('WEATHER',2,'','',2),'w.dat',
      c('WEATHER',1,'','',3),'raws.dat','1950 1990',c('WEATHER',1,'','',3),'raws.dat','0 0',c('NEMULT'),c('NEMULT',2,3,'',.5),c('NEMULT',2),c('NEMULT',5),
      c('BWOUTPUT'),c('BWOUTPUT',1,'',1),c('BWOUTPUT','',1,0,1,1,1,1),c('PARASITE'),c('PARASITE',2),c('FQUALDEV'),c('FQUALDEV',2),c('FQUALWT'),c('FQUALWT',2),c('FQUALWT',3),'TITLE','My budworm title',
      c('BWSPRAY'),c('BWSPRAY',1,2005,2,85),c('BWSPRAY',2,40,3,75.5),c('BWSPRAY',2,40,1,75.5,0),c('OBSCHED'),c('OBSCHED',2),c('OBSCHED',3,1995,2000,'',2010,2015,2020),c('OBSCHED',4),c('OBSCHED',5),c('DEFOL',2005,0,5,10),'END'])
    w(v,'bw3',['WSBW',c('OUTBRLOC'),c('OUTBRLOC',1),c('OUTBRLOC',3,33334),c('RANNSEED'),c('RECOVERY'),c('WEATHER'),' a',' b',c('WEATHER',2,41,12345,1,55,4),' a',' b',c('NEMULT'),c('NEMULT',2,3,'',.5),c('NEMULT',2),c('NEMULT',5),
      c('BWOUTPUT'),c('BWOUTPUT',1,'',1),c('BWOUTPUT','',1,0,1,1,1,1),c('PARASITE'),c('PARASITE',2),c('FQUALDEV'),c('FQUALDEV',2),c('FQUALWT'),c('FQUALWT',2),c('FQUALWT',3),'TITLE','My budworm title',
      c('BWSPRAY'),c('BWSPRAY',1,2005,2,85),c('BWSPRAY',2,40,3,75.5),c('BWSPRAY',2,40,1,75.5,0),c('OBSCHED'),c('OBSCHED',2),c('OBSCHED',3,1995,2000,'',2010,2015,2020),c('OBSCHED',4),c('OBSCHED',5),c('DEFOL',2005,0,5,10),'END'])
IN={'ie':(3,7),'em':(3,7),'bm':(3,7),'so':(3,10),'ci':(3,7),'ec':(3,7),'tt':(3,7)}

# ORIN (ORGANON input; or2.aux is test/fixtures/kwfin_misc/oc_inp.inp)
def org(v):
    w(v,'or1',['ORGANON',c('ORGINFO'),c('ORGINFO',1),c('ORGINFO',2),c('ORGINFO',3,0,0,0,0,0),c('ORGINFO',9,2,2,2,2,2),c('ORGINFO','',-1,.5,1.9,'',''),
      c('OSUBFVOL',5),c('ORGVOLS'),c('ORGVOLS',.5),c('ORGVOLS',1),c('OSUCFVOL'),c('OSUCFVOL',-1,5,2),c('OSUCFVOL',9,'',''),c('OSUBFVOL'),c('OSUBFVOL',1,2,9,16,12),
      'INPFILE','nosuch.inp','BOGUS','ORGOFF','END'])
    w(v,'or2',['ORGANON','INPFILE','x.aux',c('ORGVOLS',1),'END'])
    open(f'k/{v}_or2.aux','w').write(open(FIX+'/kwfin_misc/oc_inp.inp').read())

# a block that ends with STOP and the end of the file instead of END
def st(v,B=('FMIN','ESTAB','RDIN','MISTOE','ECON','CLIMATE','COVER')):
    for b in B: w(v,'st'+b.lower(),[b,'NOPE'])

# the fire potential model of the Canadian versions
def cf(v): w(v,'cf1',['FMIN','USECFIM',c('USECFIM',.2,300,400,'',5000,.003,2),'CFIMCALC',c('CFIMCALC',.5,100,3),c('CFIMCALC','',200),'POTFIRE',c('USECFIM',.1,-5),'END'])

# the insect and rust blocks: in WC, whose hosts FVSjl knows from data/insect_hosts.csv, and in variants without a host tree
UN={'DFB':['MANSTART',c('MANSCHED',2005)],'MPB':['MPBSTART'],'WSBW':[c('DEFOL',2005)],'BRUST':['DEVFACT']}
def un(v,B):
    L=[x for b in B for x in [b]+UN[b]+['END']]
    open(f'k/{v}_un1.key','w').write('\n'.join(HD()[:5]+L+['PROCESS','STOP'])+'\n')

for f,V in ((fm,'ie bc on'),(rd,'ie bc'),(es,'ie sn bc on'),(cv,'ie'),(dm,'ie bc'),(cl,'ie bc'),(ec,'ie'),(br,'ie so'),(ins,'ie em'),(org,'oc'),(st,'ie bc'),(cf,'bc on')):
    for v in V.split(): f(v)
st('sn',('FMIN','ESTAB','ECON')); GRP=''; un('wc',('DFB','MPB','WSBW','BRUST')); un('sn',('DFB','MPB','WSBW')); un('ak',('DFB','BRUST'))
# stock FVS stops on these (a FORMAT without its comma, a division by zero, RDIN's endless loop at the end of the file), reads the clock, or takes no other path than another variant's
for f in 'ie_strdin bc_strdin bc_cl6 ie_ec7 ie_fm5 bc_fm5 on_fm5 ie_bw1 ie_bw2 ie_bw3 em_bw2 em_df1 em_mp1 em_mp2 bc_es6 on_es6 sn_es6 on_cf1 so_br2 so_br3'.split():
    os.remove(f'k/{f}.key')
os.remove('k/so_br3.aux')
