# the default section of every variant after the keywords that change it
def c(k,*f): return ('%-10s'%k+''.join(str(x).rjust(10) for x in f)).rstrip()
G={'bamax':[c('BAMAX',210)],
 'bamax2':[c('BAMAX',210),c('SDIMAX',1,400),c('SITECODE',2,70)],
 'sdimax':[c('SDIMAX',1,400,'','','',60,80),c('SDIMAX',3,300)],
 'sdimax0':[c('SDIMAX',0,350)],
 'site':[c('SITECODE',3,65,1)],
 'site0':[c('SITECODE',0,55)],
 'site1':[c('SITECODE',1,40),c('SITECODE',4,90)],
 'sitex':[c('SITECODE','',12)],
 'std':[c('STDINFO','','',50,45,20,10)],
 'stdbad':[c('STDINFO',999,999,50,45,20,10)],
 'design':[c('DESIGN',20,100,5,7,2,1,.9)],
 'design2':[c('DESIGN',-10,0,0)],
 'vol8':[c('VOLUME',0,0,7,6,4,8,1,8),c('BFVOLUME',0,0,9,8,1,8,1,8)],
 'volcf8':[c('VOLUME',0,0,7,6,4,8,1,8)],
 'volbf8':[c('BFVOLUME',0,0,9,8,1,8,1,8)],
 'zeide':[c('SDICALC',3,5,1)],
 'grow':[c('GROWTH',1,10,1,5,5),c('INVYEAR',1999)],
 'setsite':[c('SETSITE',1,'',200,3,60,1),c('SETSITE',0,'',220,0,70)],
 'mod':[c('MODTYPE',2,0),c('MODTYPE',0,0)]}
for v in 'ak bc bm ca ci cr cs ec em ie kt ls nc ne oc on op pn sn so tt ut wc ws'.split():
    for g,L in G.items(): open('k/%s_%s.key'%(v,g),'w').write('\n'.join(['STDIDENT','S'+g,c('NUMCYCLE',1)]+L+['NOTREES','ZZCHECK','PROCESS','STOP','']))
