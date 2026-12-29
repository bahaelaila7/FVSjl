# gen.py: own keyfiles k/<v>_<group>.key for the base and database keywords
import os,shutil,sys
V={'ie':('DF','LP','ES',624,118),'sn':('LP','SA','WO','','80106'),'cr':('DF','PP','AS','',213),'bc':('FD','PL','SE','',''),'on':('SW','PJ','BF','','')}
def c(k,*f):
    s='%-10s'%k
    for x in f:
        x='' if x is None else str(x)
        s+=x.ljust(10) if not x.replace('.','').replace('-','').isdigit() else x.rjust(10)
    return s.rstrip()
CW='       1.0       2.0       3.0       4.0       5.0       6.0       7.0       8.0'
def groups(v):
    QF=[' ','0','1','2','9','','1','0','1']
    a,b,d,hab,loc=V[v]; G={}
    def thin(k,*args): return [c(k,*args)]
    G['cuts1']=[c('THINAUTO'),c('THINAUTO',3,50,80,.9),c('THINAUTO',2020,'','',.9),
      c('THINBTA',1,100),c('THINBTA',2,100,.9,2,20,3,60),c('THINBTA','',50),c('THINBTA',2),c('THINBTA',2,100,1.5,'','','',''),
      c('THINATA',2,100,.9,2,20,3,60),c('THINBBA',3,80,.95,1,30),c('THINBBA',2,80,.95,30,10),c('THINABA',2010,80,.95,1,30,5,100),
      c('THINPRSC',2,.9),c('THINPRSC',2),c('THINPRSC','',.5,3),c('THINPRSC',2,-1),c('THINPRSC',2,1.5)]
    G['cuts2']=[c('THINDBH',2,0,10,.9,a,20,10),c('THINDBH',2,0,10,.9,'ALL'),c('THINDBH','','','','',''),c('THINDBH',2,12,5,.9,a),c('THINDBH',2,0,10,.9,'XX',5),
      c('THINDBH',2,0,10,1.2,3,5),c('THINHT',2,0,30,.9,b,20,10),c('THINHT',2),c('THINHT',2,40,20,.5),c('THINSDI',2,200,.9,a,1,20,1),c('THINSDI',2,200),c('THINSDI',2),
      c('THINSDI',2,200,.9,0,'',''  ,2),c('THINSDI',2,200,.9,'QQ'),c('THINCC',2,40,.9,a,0,20,1),c('THINCC',2,40),c('THINCC',2),c('THINCC',2,40,.9,0,5,2,0)]
    G['cuts3']=[c('THINRDEN',2,40,.9,a,0,20,1),c('THINRDEN',2,40),c('THINRDEN',2),c('THINRDSL',2,40,.9,a,0,20,1),c('THINRDSL',2,40),c('THINRDSL',2),c('THINRDSL',3,20,.9,0,10,2),
      c('THINMIST',2,.9,1,20),c('THINMIST',2),c('THINMIST',2,.9,.8,.7,.6,.5,.4),c('THINQFA',2,2,24,a,1.3,2,100),QF.pop(0),c('THINQFA',2,2,24,0,1.3,2,100,1),QF.pop(0),c('THINQFA',2),QF.pop(0),c('THINQFA',2,20,4,0,1.3,2,100),QF.pop(0),c('THINQFA',2,2,24,0,1.3,2,100,5),QF.pop(0),c('THINQFA',2,2,24,'ZZ',1.3,2),QF.pop(0),
      c('SETPTHIN',2,1),c('SETPTHIN',2,3,1),c('SETPTHIN',2),c('SETPTHIN',2,4,2),c('SETPTHIN',2,5,3),c('SETPTHIN',2,6),c('THINPT',2,40,.9,a,0,20,1),c('THINPT',2,40),c('THINPT',2),c('THINPT',2,40,.9,0,20,5,2)]
    G['cuts4']=[c('MINHARV',2,100,200,300),c('MINHARV',2,100,200,300,50,60),c('MINHARV'),c('MINHARV','','',5),c('MINHARV',1,-5),c('CUTEFF'),c('CUTEFF',.9),c('CUTEFF',0),c('CUTEFF',1.5),c('SPECPREF',2,a,100),c('SPECPREF',2,a),c('SPECPREF',2,0,50),c('SPECPREF',2,'ALL',50),c('SPECPREF','',b,-50),c('SPECPREF',2,'X1',9),
      c('TCONDMLT',2,1,2,3),c('TCONDMLT',2),c('TCONDMLT'),c('TFIXAREA',2,10),c('TFIXAREA',2),c('TFIXAREA'),c('SPLEAVE',2,a,1),c('SPLEAVE',2,a),c('SPLEAVE',2),c('SPLEAVE',2,0),c('SPLEAVE',2,b,0),c('YARDLOSS',2,.5,.6,.7),c('YARDLOSS',2),c('YARDLOSS',2,1.5),c('YARDLOSS',2,.5),
      c('PRUNE',2,1,20,.5,a,0,20,5),c('PRUNE',2),c('PRUNE',2,2,20,.5,0),c('PRUNE',2,3,20,.5,'',5,2),c('PRUNE',2,1,.4,.5,'V9'),c('PRUNE',2,4,20,.5),
      c('TOPKILL',2,a,10,50,.5,2,3),c('TOPKILL',2),c('TOPKILL',2,0),c('TOPKILL',2,b,50,10,.5),c('HTGSTOP',2,a,10,50,.5,2,3),c('HTGSTOP',2),c('HTGSTOP',2,'ALL',0,80,1.5),
      c('COMPRESS',2),c('COMPRESS',2,150,50,3),c('COMPRESS'),c('COMPRESS',2,1500,50),c('COMPRESS',2,10,200)]
    G['mult']=[]
    for k in('BAIMULT','HTGMULT','REGHMULT','REGDMULT','CRNMULT','MORTMULT','FIXDG','FIXHTG','FIXMORT'):
        G['mult']+=[c(k,2,a,1.1),c(k,2,a,1.1,5,20,1),c(k),c(k,'',0,.9),c(k,2,'ALL',.9,20,5),c(k,2,'ZZ',1),c(k,2,-1,.8),c(k,2,b),c(k,2010,b,.9,5,20,3,1),c(k,2,b,1.5,1,2,2,2)]
    G['fixmort']=[c('FIXMORT',2,a,.5,1,20,i,j) for i in(0,1,2,3,4) for j in (0,1,2)]+[c('SPGROUP','GRPA'),a+' '+b,c('FIXMORT',2,'GRPA',.5),c('BAIMULT',2,'GRPA',.5),c('MORTMULT',2,-1,.5),c('THINDBH',2,0,99,.5,'GRPA'),c('SETSITE',2,'','','GRPA',50),c('SETSITE',2),c('SETSITE',2,hab,150,a,20,1,300),c('SETSITE',2,'',0,0,0,0,0),c('SETSITE',2,'','','YY',50),c('SETSITE',2,99999),
      c('CRNMULT',2,'GRPA',.5,0,20,1),c('RESETAGE',2,50),c('RESETAGE',2),c('RESETAGE'),c('CCADJ',2,.5),c('CCADJ'),c('PRMFROST',2,1),c('PRMFROST',2,0),c('PRMFROST'),c('MANAGED',2,1),c('MANAGED',2,0),c('MANAGED'),c('FERTILIZ',2,200),c('FERTILIZ',2),c('FERTILIZ',2,200,10,20,.5)]
    G['vol']=[c('VOLUME'),c('VOLUME',2,a,1,6,4.5,8,6,1),c('VOLUME',2,0,1,6,4.5),c('VOLUME',2,'W2',1),c('VOLUME',2,b,3,6,4.5,2,12,3),c('BFVOLUME'),c('BFVOLUME',2,a,1,9,8,5),c('BFVOLUME',2,0,1,9),c('BFVOLUME',2,'W2'),c('BFVOLUME',2,b,1,9,8,2,1,1),
      c('MCDEFECT',2,a,.1,.2,.3,.4,.5),c('MCDEFECT',2,0,.1),c('MCDEFECT',2),c('MCDEFECT',2,'RR',.1),c('BFDEFECT',2,a,.1,.2,.3,.4,.5),c('BFDEFECT',2,0,.1),c('BFDEFECT',2),
      c('MCFDLN',a,.1,.9),c('MCFDLN',0,.1,.9),c('MCFDLN'),c('MCFDLN',b),c('MCFDLN','RR'),c('BFFDLN',a,.1,.9),c('BFFDLN',0,.1,.9),c('BFFDLN'),c('BFFDLN',b,-1),
      c('CFVOLEQU',a,1),'       1.0       2.0       3.0       4.0       5.0       6.0       7.0','       1.0       2.0       3.0       4.0       5.0       6.0       7.0',
      c('BFVOLEQU',a,1),'       1.0       2.0       3.0       4.0       5.0       6.0       7.0','       1.0       2.0       3.0       4.0       5.0       6.0       7.0']
    G['vol2']=[c('CFVOLEQU'),'       1.0       2.0','       1.0       2.0       3.0',c('VOLEQNUM',a,'I00FW2W202','I00FW2W202'),c('VOLEQNUM',0,'I00FW2W202'),c('VOLEQNUM'),c('VOLEQNUM',b),c('VOLEQNUM','JJ','I00FW2W202'),c('VOLEQNUM',b,'','B01BEHW202'),
      c('SPGROUP','SPG'),a+' '+b,c('VOLUME',2,'SPG',1,6,4.5,8,6,1),c('BFVOLUME',2,'SPG',1,9,8),c('MCDEFECT',2,'SPG',.1),c('MCFDLN','SPG',.1,.9),c('BFFDLN','SPG',.1,.9),c('VOLEQNUM','SPG','I00FW2W202')]
    G['fiavbc']=[c('FIAVBC'),c('FIAVBC',1),c('FIAVBC',2),c('FIAVBC',0,1),c('FIAVBC',0,'',a,5,4,1,9,7,1),c('FIAVBC',0,'',0,6),c('SPGROUP','SPG'),a+' '+b,c('FIAVBC',0,'','SPG','',3),c('FIAVBC',0,'','N1'),
      c('VOLUME',2,a),c('MCDEFECT',2,a,.1),c('MCFDLN',a,.1),c('BFFDLN',a,.1),c('VOLEQNUM',a,'I00FW2W202'),c('BFVOLUME',2,a),c('CFVOLEQU'),c('BFVOLEQU')]
    G['spgroup']=[c('SPGROUP','abc'),a+' '+b+' '+d,c('SPGROUP'),a+' ALL '+b+' '+a+' 5 0 99 QW',c('SPGROUP','two'),a+' &',b+' '+d+'&','7 8 9 10 11 12 13 14',c('SPGROUP','EMPTY'),'XX',c('SPGROUP','LONGNAMEXX'),a.lower(),c('SDIMAX','ABC',400,'','',55,85),c('SPECPREF',2,'LONGNAMEXX',5),c('SPECPREF',2,-2,5),c('SPECPREF',2,-9,5)]+sum([[c('SPGROUP'),a] for i in range(27)],[])
    G['ptgroup']=[c('PTGROUP','pab'),'1 2 3',c('PTGROUP'),'4 5 5 900 1x',c('PTGROUP','P2'),'1 &','2 3',c('POINTREF',1),c('POINTREF',2),c('POINTREF',3),c('POINTREF')]+sum([[c('PTGROUP'),'1'] for i in range(28)],[])
    G['ptg2']=[c('PTGROUP','pab'),'1 2 3',c('SETPTHIN',2,'PAB',1)]
    G['ptg3']=[c('PTGROUP','pab'),'1 2 3',c('SETPTHIN',2,-1,1),c('SETPTHIN',2,'PZZ',1),c('SETPTHIN',2,-8,1),c('SETPTHIN',2,2,1)]
    G['misc1']=[c('SCREEN'),c('NOSCREEN'),c('ECHOSUM'),c('ECHOSUM',21),c('NOSUM'),c('NOTRIPLE'),c('NUMTRIP',3),c('NUMTRIP'),c('NUMTRIP',9),c('NUMTRIP',-1),c('STATS',.1),c('STATS'),c('STATS',5),c('DGSTDEV',1.5),c('DGSTDEV'),c('DGSTDEV',0),c('DGSTDEV',-2),c('NOCALIB'),c('NOCALIB',a),c('NOCALIB','PA'),c('NOCALIB',0),
      c('SERLCORR',.7,.4),c('SERLCORR'),c('SERLCORR',-1),c('NOHTDREG'),c('NOHTDREG',a),c('NOHTDREG',a,1),c('NOHTDREG',0,1),c('NOHTDREG','Q1'),c('CALBSTAT'),c('CALBSTAT',10),c('CALBSTAT',4,3),c('CALBSTAT','',2),c('RANNSEED',55),c('RANNSEED',55329),c('RANNSEED',''  ),c('FVSSTAND'),c('FVSSTAND',1),c('FVSSTAND',2),c('MGMTID'),'ABCD',c('MGMTID','X'),'ab',c('AGPLABEL'),'g1, g2,g3',c('SPLABEL'),'s1, s2, s3 & ','s4',c('SPLABEL'),'']
    G['misc2']=[c('REUSCORD'),c('REUSCORH'),c('REUSCORR'),c('READCORD'),'      1.10      1.20      1.30      1.40      1.50      1.60      1.70      1.80','      1.10      1.20      1.30      1.40      1.50      1.60      1.70      1.80']+['      1.10']*{'ie':1,'cr':3,'sn':10,'bc':0,'on':7}[v]+[c('READCORH')]+['      1.10      1.20      -1.0']+['      1.10']*{'ie':2,'cr':4,'sn':11,'bc':1,'on':8}[v]+[c('READCORR')]+['']*{'ie':3,'cr':5,'sn':12,'bc':2,'on':9}[v]+[
      c('DELOTAB',1),c('DELOTAB',4),c('DELOTAB'),c('DELOTAB',8),c('SDICALC',1,2,1),c('SDICALC'),c('SDICALC','',5),c('SDICALC',3,3,0),c('MORTMSB',10,.5,20),c('MORTMSB'),c('MORTMSB',10),c('MORTMSB',10,.5,20,1,2,3),c('MORTMSB',3,2),
      c('CWEQN',a,1),CW,c('CWEQN'),CW,c('CWEQN',0,0),CW,c('CWEQN','ZZ',0),CW,c('FIXCW',2,a,1.2),c('FIXCW',2,a,1.2,5,10,1),c('FIXCW'),c('FIXCW',2,'YQ'),c('MODTYPE',1),c('MODTYPE'),c('MODTYPE',2,1),c('MODTYPE',9),c('BAMAX',200),c('BAMAX'),c('BAMAX',0),c('BAMAX',-5),c('TREESZCP',a,20,.5,1,100),c('TREESZCP'),c('TREESZCP',0,20,.5,3,100),c('TREESZCP',b),c('TREESZCP','QZ',5),c('TREESZCP',b,20,.5,7)]
    G['sdimax']=[c('SDIMAX'),c('SDIMAX',a,400),c('SDIMAX',0,500,'','',55,85),c('SDIMAX',b,'','','',90,20),c('SDIMAX','SY',5),c('SPGROUP','G9'),a+' '+b,c('SDIMAX','G9',333),c('SDIMAX','','','','',60),c('SDIMAX',a,0),c('SDIMAX',a,300,'','','',99,1),c('SDIMAX',a,300,'','','',99,5),c('SDIMAX',a,'','','',0,200)]
    G['site']=[c('SITECODE',a,60),c('SITECODE',b,55,1),c('SITECODE',0,70),c('SITECODE',0),c('SITECODE',a),c('SITECODE','DD',5),c('SITECODE',b,3),c('SITECODE','ALL',4),c('SPGROUP','G9'),a+' '+b,c('SITECODE','G9',44),c('SITECODE','G9'),c('SITECODE','G9',3),c('SITECODE',d,'',1),c('SITECODE')]
    G['site2']=[c('SITECODE',a,60),c('SPCODES',1),'AA',c('SPCODES',99),c('SPCODES',a),'BB']
    G['spcodes']=[c('SPCODES')]+['S%d'%i for i in range(1,{'ie':24,'cr':39,'sn':91,'bc':16,'on':73}[v])]
    G['spcodes0']=[c('SPCODES','2'),'  Q2',c('SPCODES',b),'QQ',c('SPCODES','NO')]
    G['time']=[c('INVYEAR',2000),c('INVYEAR'),c('TIMEINT'),c('TIMEINT',0,5),c('TIMEINT',2,7),c('TIMEINT',3),c('TIMEINT',50,7),c('TIMEINT',-1,7),c('TIMEINT','',8),c('CYCLEAT',2015),c('CYCLEAT'),c('CYCLEAT',0),c('CYCLEAT',5),c('GROWTH'),c('GROWTH',0,10,2,5,10),c('GROWTH',1,5,3,5,5),c('GROWTH',5),c('GROWTH',0,0,0,0,0),c('NUMCYCLE',3.7)]
    G['ncyc1']=[c('NUMCYCLE',50),c('INVYEAR',2000.9)]
    G['ncyc2']=[c('NUMCYCLE',-2),c('NUMCYCLE'),c('NUMCYCLE',0)]
    G['trl']=[c('TREELIST'),c('TREELIST',2,3,1),c('TREELIST',0,'',2,5),c('TREELIST',2,3,1,0,1,1),c('CUTLIST'),c('CUTLIST',0,3),c('CUTLIST',0,'',1,2,1),c('ATRTLIST'),c('ATRTLIST',0,3,1),c('ATRTLIST',2,'','',5,0,1),c('SVS'),c('SVS',1,2,3,1,0,5),c('SVS',0,0,1,1,1),c('SVS',9,9,9,9,9,9),c('STRCLASS'),c('STRCLASS',1,20,4,22,10,300,40),c('STRCLASS',0,'',10,5),c('DEBUG'),c('DEBUG',1),'NOSUCH',c('DEBUG',9),'NOSUCH',c('NODEBUG'),c('NODEBUG',1),'NOSUCH']
    G['files']=['OPEN              25','abc.txt',c('OPEN',26,'ZERO',1,80,1),'def.txt',c('OPEN',27,'',2,200,2),'ghi.txt',c('OPEN'),'zzz.txt',c('OPEN',28,'',3),'jkl.txt',c('OPEN',29,0,4),'nofile.txt',c('OPEN',25),'again.txt',c('REWIND',25),c('REWIND'),c('REWIND',77),c('ENDFILE',25),c('ENDFILE'),c('CLOSE',25),c('CLOSE'),c('CLOSE',77),c('ADDFILE'),'add.kcp',c('ADDFILE'),'nosuch.kcp',c('OPEN',31),'add2.kcp',c('ADDFILE',31),c('ADDFILE',88)]
    G['echo']=[c('NOECHO'),c('THINBTA',2,100),c('THINDBH',2,12,5),c('NOTAKEY'),'* a comment',c('COMMENT'),'some words','END',c('ECHO'),c('THINBTA',2,100),'* another','!hidden',c('COMMENT'),'more words','END','',c('thinbta',2,'abc'),c('NOTAKEY',1,2),c('THINBTA','2.5e0','1.e2'),'THINBTA   PARMS(100,1,0,0,0,999)',c('PPE')]
    G['parms']=['THINBTA          2     PARMS(100,1,0,99,0,999)','THINDBH          2     PARMS(0,10,BBA/2,&',' '+a+',0,0)','THINBTA          2     PARMS(100,1,0,99,0)','THINBTA          2     PARMS(100,1,0,99,(0,999)','THINBTA          2     PARMS(FOO,1,0,99,0,999)','THINBBA    PARMS(BBA*.5,1,0,99,0,999)','SPECPREF         2     PARMS('+a+',MAX(5,10))',
      'SETSITE          2     PARMS(0,150,0,0,0,0)','FIXMORT          2     PARMS('+a+',.5,0,999,0,0)','MINHARV          2     PARMS(1,2,3,4,5,6)','THINSDI          2     PARMS(200,.9,0,0,999,1)','PRUNE            2     PARMS(1,20,.5,0,0,999)','TREESZCP   PARMS(1,2)','VOLUME           2     PARMS(0,1,6,4,1,6,4,1)','FERTILIZ         2     PARMS(200,0,0,1)','TREELIST         2     PARMS(3,0,0,0,0,0)','COMPRESS         2     PARMS(150,50,5,0)','MCDEFECT         2     PARMS(0,.1,.1,.1,.1,.1)','YARDLOSS         2     PARMS(.5,.5,.5)','HTGSTOP          2     PARMS(0,0,999,1,.5,.1)','THINAUTO         2     PARMS(50,80,.9)','BAIMULT          2     PARMS(0,1.1)','THINQFA          2     PARMS(2,24,0,1.3,2,100)','THINMIST         2     PARMS(1,0,999,0,0,0)','CRNMULT          2     PARMS(0,1.1,0,99,0)','MORTMULT         2     PARMS(0,1.1,0,99)','SETPTHIN         2     PARMS(1,1)']
    G['ev']=[c('COMPUTE',0),' A = BBA*2','B=A+1','C = MAX(A,&',' B,3)','END',c('COMPUTE','2010.7'),'D=FRAC(A)','E = A +* 2','A = 5','END',c('COMPUTE'),'END',c('COMPUTE',1),'LONGNAME1=3','_U=4','BBA=5','F 5','G=ZORK+1','END',
      c('IF'),'BBA GT 100 AND &',' YEAR GE 2010',c('THEN'),c('THINBTA',0,100),c('THINBTA',5,100),c('ENDIF'),c('IF',10),'(YEAR EQ 2010)',c('THEN'),c('THINBBA','',100),c('ENDIF'),
      c('IF'),'YEAR EQ (',c('THEN'),c('THINBBA','',50),c('ENDIF'),c('THEN'),c('ALSOTRY'),c('ENDIF')]
    G['ev2']=[c('IF'),'FRAC(CYCLE/2.0) EQ 0.0',c('THINBTA',0,100),c('THEN'),c('COMPUTE'),'H1=BSDI','END',c('ENDIF'),c('IF'),'CYCLE EQ 1',c('IF'),'CYCLE EQ 2',c('THEN'),c('ENDIF'),c('IF'),'',c('THEN'),c('ENDIF'),c('IF',5,3),'NEWVAR GT 3',c('THEN'),c('ENDIF'),c('IF'),'CYCLE EQ 3',c('THEN'),c('THINPRSC',0,1),c('THEN'),c('ENDIF'),c('IF'),'CYCLE EQ 3',c('ENDIF')]
    G['ev3']=[c('ALGEXP'),'2+3','SQRT(4)*(2','END',c('IF'),'CYCLE EQ 1',c('THEN'),c('THINBTA','',50)]
    G['std']=[c('STDIDENT'),'  MYSTAND    A LONG TITLE FOR THE STAND WITH MANY WORDS IN IT AND SOME MORE TO FILL THE LINE',c('STANDCN'),'  123456789012',c('STDINFO',loc,hab,55,200,30,40,60,300,1),c('LOCATE'),c('LOCATE',45.5,-110.5,16,30),c('LOCATE',45.5,110.5),c('DESIGN'),c('DESIGN',20,300,9,5,1,.9,10,99,0),c('DESIGN',-10,'','','',2),c('MANAGED',2,1),c('DESIGN',0,0,0,0,0,0,0,0)]
    G['std2']=[c('STDIDENT'),'S2',c('STDINFO','','','','','','','','',5),c('STDINFO',loc,'XYZ'),c('STDINFO',999),c('STDINFO','','',50,400,30,40),c('STDINFO','','',50,'','',400,70)]
    G['std3']=[c('STDIDENT'),'S3',c('STDINFO',loc,'99999',12.7,90.6,30.5,40.4)]
    G['trfmt']=[c('TREEFMT'),'(I4,I4,F6.1,I1,A3,F5.1,F4.1,F3.0,F3.0,F3.1,I1,','6I2,I2,I1,5I1,I3,2I1,I2,2I3,2I1,F3.0)',c('TREEFMT'),'','',c('DATASCRN',5,20),c('DATASCRN'),c('DATASCRN',20,5),c('DATASCRN',5,20,1),c('TREEDATA',15,1),'-999']
    T=['   1 101   1.0 1 %-3s 10.0 1.2 60 0   4.0 3'%a,'   1 102   1.0 1 %-3s  8.0 1.0 50 0   4.0 3'%b,'   2 201   1.0 1 QXY 12.0 1.0 70 0   4.0 3','   2 202   5.0 1 %-3s  3.0 1.0 20 0   4.0 3'%d,'   3 301   1.0 8 %-3s  9.0 1.0 20 0   4.0 3'%d,'-999']
    G['trees']=[c('INVYEAR',2000),c('SITECODE',a,60),c('DATASCRN',2,30),c('TREEFMT'),'(I4,I4,F6.1,I2,1X,A3,F5.1,F4.1,F3.0,F2.0,F6.1,I2,T70,6I1,2I1,5I1,F1.0)','',c('TREEDATA',15)]+T+[c('NOTREES'),c('TREEFMT'),'(I4)','']
    G['trees2']=[c('INVYEAR',2000),c('SITECODE',a,60),c('SPCODES',a),'ZA',c('TREEFMT'),'(I4,I4,F6.1,I2,1X,A3,F5.1,F4.1,F3.0,F2.0,F6.1,I2,T70,6I1,2I1,5I1,F1.0)','',c('TREEDATA',15),'   1 101   1.0 1 ZA  10.0 1.2 60 0   4.0 3','   1 102   1.0 1 %-3s  8.0 1.0 50 0   4.0 3'%a,'-999']
    D8='       .10       .20       .30       .40       .50       .60       .70       .80'
    G['defect']=[c('DEFECT',2,a,1),D8,c('DEFECT'),D8,c('DEFECT',1,b),D8,c('DEFECT',3),D8,c('SPGROUP','G9'),a+' '+b,c('DEFECT',1,'G9'),D8,c('DEFECT',0,'QQ'),D8]
    G['ref1']=[c('STDIDENT'),'R1',c('STDINFO',loc,'CWF211',50,0,0,0,'0000000000')]
    G['ref2']=[c('STDIDENT'),'R2',c('STDINFO',loc,'310',50,0,0,0,110)]
    G['ref3']=[c('STDIDENT'),'R3',c('STDINFO',loc,'310',50,0,0,0,99999)]
    G['ref4']=[c('STDIDENT'),'R4',c('STDINFO',loc,'CDS711')]
    for i,k in enumerate(('MPB','DFTM','WSBW','COVER','ESTAB','CHEAPO','BRUST','RRIN','MISTOE','ANIN','DFB','RDIN','FMIN','ECON','BMIN','CLIMATE','ORGANON')):
        G['x%s'%k.lower()]=[c(k),c('END')]
    G['dbs4']=[c('DATABASE'),c('STANDIN'),c('DRIVERS'),c('DSNESTAB'),c('REGREPTS'),c('REGREPTS',2),c('SQLOUT',1),'END']
    G['notre']=[c('NOTREES'),c('NOTREES')]
    ro=lambda p:[p%x for x in('0','1','2')]
    D=['SUMMARY','COMPUTDB','TREELIDB','CUTLIDB','ATRTLIDB','STRCLSDB','CALBSTDB','STATS1DB','VBCSUMDB','VBCTRLDB','VBCCUTDB','VBCATRDB','INVSTATS','RDSUM','RDDETAIL','RDBBMORT','DM_STND_SUM','ECONRPTS','POTFIRDB','FUELSOUT','FUELREDB','BURNREDB','MORTREDB','SNAGSUDB','SNAGOUDB','CARBREDB','DWDVLDB','DWDCVDB','CANFPROF','CLIMREDB','MISRPTS','BMPPIN','PPBMMAIN','PPBMTREE','PPBMBKP','PPBMVOL','STRCLASS','MORTRPT','CUTRPT','DEFECT','PPSTAND']
    if v in('ie','cr','bc'): D=[x for x in D if not x.startswith('PPBM')]   # live refuses them (FVS11); FVSjl has the landscape pine beetle there
    G['dbs1']=[c('DATABASE'),c('DSNOUT'),'o1.db']+sum([[c(x),c(x,0),c(x,2)] for x in D],[])+['END']
    G['dbs2']=[c('DATABASE'),c('NOTDB'),c('DSNOUT'),'o2.db',c('SQLOUT',2),"UPDATE X SET Y='%StandID%'",'ENDSQL',c('SQLOUT'),'SELECT 1',' FROM Y','ENDSQL',c('DSNIN'),'stands.db',c('SQLIN',2),'SELECT Q FROM FVS_NONE','ENDSQL',c('SQLIN'),'','ENDSQL',c('STANDSQL'),"SELECT * FROM NOSUCHTABLE WHERE STAND_ID='%StandID%'",'ENDSQL',c('TREESQL'),'SELECT * FROM NOPE','ENDSQL',c('STANDSQL'),"SELECT NOCOL FROM FVS_STANDINIT_COND WHERE STAND_CN = '%Stand_CN%'",'ENDSQL',c('STANDSQL'),"SELECT * FROM FVS_STANDINIT_COND WHERE STAND_CN = 'none'",'ENDSQL',c('DSNOUT',1,1),'o2.db',c('COMPUTDB',1,1),c('CUTLIDB',2,1),'END']
    G['dbs3']=[c('DATABASE'),c('DSNIN'),'missing_file.db',c('STANDSQL'),"SELECT * FROM FVS_STANDINIT_COND",'ENDSQL','END',c('DATABASE'),'END']
    return G
if __name__=='__main__':
    shutil.rmtree('k',ignore_errors=True); os.mkdir('k')
    T='/workspace/.wt-outa/test/fixtures/tiered/'
    for v in V:
        for g,L in groups(v).items():
            if g=='ptg2' and v in('bc','on'): continue      # live crashes in the WRITE of FORMAT 12812
            pre=[] if g.startswith('std') else ['STDIDENT','S'+g]
            if g not in('ncyc1','ncyc2','time'): pre+=[c('NUMCYCLE',2)]
            if not g.startswith('t') and g!='notre': L=L+[c('NOTREES')] if g not in('ev3',) else [c('NOTREES')]+L
            open('k/%s_%s.key'%(v,g),'w').write('\n'.join(pre+[c('NOAUTOES')]*(v!='sn')+L+['ZZCHECK']+['PROCESS','STOP',''])) 
