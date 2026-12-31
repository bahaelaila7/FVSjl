#!/usr/bin/env python3
"""The text files of TREELIST, CUTLIST and ATRTLIST (vbase/prtrls.f, metric/vbase/prtrls.f) and of FVSSTAND (vbase/fvsstd.f, metric/vbase/fvsstd.f):
writes <case>.key.in and <case>.txt.gz, every text file FVS<v>_up makes besides .sum; .out only for the cases of OUT. Dates, times and version masked.
Run from this directory:  python3 make_goldens.py <dir of FVS*_up> [case ...]
Cases: <v>_all, all four cards in every variant over one or two thinned stands (at least one with dead trees); <v>_ddg7, TREELIST's field 7 with
measured growth on live and dead trees; then the other fields (cycle 0 or 1 off, dead trees, no heading, unformatted), lists in the main report, units
and names by OPEN and CLOSE, two lists in one file, the table alone, YARDLOSS, GROWTH types, COMPRESS, planting, a bare stand, only dead trees, a fire, a KT stand without a site species, RESETAGE.
land_*.key are landscape runs; FVSppe, the program of 2014 (see ../ppe/land/make_goldens.py), gives land_*.txt: the lists with a first record in their order,
as stand number, cycle, kind and tree numbers, those of the harvest trials included; after them the ones of FVSSTAND. Run that part alone with  python3 make_goldens.py <dir of FVS*_up> land
Values that these corrections change come from the repaired reference (test/harness/sweep/reference; pass a folder with its programs as FVS<v>_up):
unapplied_cr_htgf_ihtg, unapplied_fvsstand_no_site_species."""
import gzip, os, re, shutil, subprocess, sys, tempfile
here = os.path.dirname(os.path.abspath(__file__)); odir = os.path.abspath(sys.argv[1])
def card(k, *f): return (k.ljust(10) + ''.join(('' if x == '' else str(x)).rjust(10) for x in f)).rstrip() + '\n'
def stand(sid, mid, body, cyc=3, top=''):
    return (f"{top}STDIDENT\n{sid}\nMGMTID\n{mid}\nDATABASE\nDSNout\nout.db\nDSNin\nstands.db\nStandSQL\nSELECT * FROM FVS_STANDINIT_COND WHERE STAND_CN = '%StandID%'\n"
            f"EndSQL\nTreeSQL\nSELECT * FROM FVS_TREEINIT_COND WHERE STAND_CN = '%StandID%'\nEndSQL\nTREELIDB\nCUTLIDB\nATRTLIDB\nEND\n" + card('NUMCYCLE', cyc) + body + "PROCESS\n")
def OP(u, f, st=''): return card('OPEN', u, '', st) + f + '\n'
LISTS = card('TREELIST', 0) + card('CUTLIST', 0) + card('ATRTLIST', 0) + card('FVSSTAND', 0)
SITE = card('COMPUTE', 0) + 'XS = SITE\nEND\n'
THIN = card('THINBTA', 1, 150.) + card('THINBBA', 2, 40.)
F = 'FMIn\nSNAGOUT                                      %s\nSIMFIRE          1.0     10.00         1      50.0\nEnd\n'
S = dict(ak=['10709344010497','666741868126144'], bc=['YSM029-246','YSM029-267'], bm=['22960873010497','41136808010497'], ca=['374203872489998','22960323010497'], 
 ci=['51050054020004'], cr=['31673493010690'], cs=['1813567613290487'], ec=['450445010497','374615528489998'], em=['196378260020004','684750664126144'], 
 ie=['11855985010690','374547584489998'], kt=['196396140020004'], ls=['68756497010661','301218549489998'], nc=['7690091010901'], ne=['259381087489998','66746760010538'], 
 oc=['645182389126144','15148784010497'], on=['245908831010661','92320368010661'], op=['374608587489998'], pn=['645179405126144'], sn=['200267456010854','157577477010854'], 
 so=['374286168489998'], tt=['5397515010690'], ut=['42642675010690'], wc=['22404557010497'], ws=['850400255290487'])
def growth(v, dbh='DIAMETER'):      # field 7 with a measured growth on every tree, one tree in four dead
    return stand(S[v][0], 'Q1', card('TREELIST', 0, '', '', '', '', '', 1) + card('FVSSTAND') + THIN, cyc=2).replace("SELECT * FROM FVS_TREEINIT_COND",
        "SELECT STAND_CN,PLOT_ID,TREE_ID,\nTREE_COUNT,(case when (TREE_ID & 3)=1 then 6 else 1 end) AS HISTORY,\n"
        f"{dbh},0.5+(TREE_ID & 15)*0.1 AS DG,2+(TREE_ID & 15)*0.5 AS HTG,HTTOPK,\nSPECIES,HT,CRRATIO,DAMAGE1,SEVERITY1 FROM FVS_TREEINIT_COND")
SNL, SNS = S['sn'][1], S['sn'][0]
CASES = {f'{v}_all': ''.join(stand(x, 'M%d' % i, LISTS + THIN, cyc=2) for i, x in enumerate(l)) for v, l in S.items()}
CASES.update({f'{v}_ddg7': growth(v, 'DBH' if v == 'bc' else 'DIAMETER') for v in ('sn', 'ls', 'ie', 'on', 'bc')})
CASES.update({
    'sn_forms': stand(SNL,'F1',card('TREELIST',0,-41)+card('TREELIST',0,42,1)+card('TREELIST',0,43,-1)+THIN+card('CUTLIST',0,-41)+card('ATRTLIST',0,42,1),top=OP(41,'a.txt')+OP(42,'b.txt')+OP(43,'c.txt')),
    'ie_forms': stand(S['ie'][0],'F1',card('TREELIST',0,-41)+card('TREELIST',0,42,1)+card('TREELIST',0,43,-1)+THIN+card('CUTLIST',0,-41)+card('ATRTLIST',0,42,1),top=OP(41,'a.txt')+OP(42,'b.txt')+OP(43,'c.txt')),
    'on_forms': stand(S['on'][0],'F1',card('TREELIST',0,-41)+card('TREELIST',0,42,1)+THIN+card('CUTLIST',0,-41)+card('ATRTLIST',0,42,1),top=OP(41,'a.txt')+OP(42,'b.txt')),
    'bc_forms': stand(S['bc'][0],'F1',card('TREELIST',0,-41)+card('TREELIST',0,42,1)+THIN+card('CUTLIST',0,-41)+card('ATRTLIST',0,42,1),top=OP(41,'a.txt')+OP(42,'b.txt')),
    'cr_opts': stand(S['cr'][0],'O1',card('TREELIST',1,'','',1)+card('TREELIST',2,'','','',1)+card('TREELIST',2)+card('TREELIST',2)+card('TREELIST',3,'','',2)+THIN+card('CUTLIST',1,'','',2)+card('CUTLIST',2,'','','',1)+card('ATRTLIST',2,'','',1)+card('FVSSTAND',1,1)+card('FVSSTAND',2)+card('FVSSTAND',2,0),cyc=4),
    'nc_opts': stand(S['nc'][0],'O1',card('TREELIST',1,'','',2,1,'',1)+card('TREELIST')+card('TREELIST',2039,'','','',2)+THIN+card('CUTLIST')+card('ATRTLIST',2)+card('FVSSTAND',1,2)+card('FVSSTAND',3),cyc=4),
    'ne_opts': stand(S['ne'][0],'O1',card('TREELIST',1,'','',2,'','',1)+card('FVSSTAND',2,2)),
    'ie_resage': stand(S['ie'][0],'A1',card('FVSSTAND',0)+card('RESETAGE',2,20)+card('THINBBA',2,60.)+card('THINBBA',3,40.),cyc=4),
    'pn_est': stand(S['pn'][0],'E1',card('TREELIST',0,'','','','','',1)+card('FVSSTAND')),
    'sn_main': stand(SNL,'P1',card('TREELIST',0,16)+card('CUTLIST',0,16)+THIN),
    'ie_main': stand(S['ie'][1],'P1',card('TREELIST',0,16,1)+card('CUTLIST',0,-16)+card('ATRTLIST',0,16)+THIN),
    'sn_u27': stand(SNL,'U1',card('TREELIST',0,27)+card('FVSSTAND',1)+THIN,top=OP(27,'t27.txt'))+stand(SNS,'U2',card('TREELIST',0,27)+card('FVSSTAND',0)+THIN,top=card('CLOSE',27)),
    'sn_open3': stand(SNL,'U1',card('TREELIST',0)+THIN,top=OP(3,'t3.txt',3))+stand(SNS,'U2',card('TREELIST',0)+THIN,top=OP(3,'t3.txt',3))+stand(SNS,'U3',card('TREELIST',0)+THIN,top=OP(3,'t4.txt',0))+stand(SNL,'U4',card('TREELIST',0)+THIN,top=OP(3,'t4.txt',0)),
    'sn_dbonly': stand(SNL,'D1',LISTS+THIN).replace('TREELIDB\n',card('TREELIDB',2)).replace('CUTLIDB\n',card('CUTLIDB',2)),
    'ie_yard': stand(S['ie'][0],'Y1',card('YARDLOSS',1,.3,.4,.5)+card('YARDLOSS',2,.2,.4,.5)+card('FVSSTAND',0)+THIN+card('THINATA',2,30.)),
    'sn_growth': stand(SNL,'G1',card('GROWTH',1,5,1,5)+card('FVSSTAND',0)+THIN),
    'nc_growth': stand(S['nc'][0],'G3',card('GROWTH',3,10,3,10)+card('FVSSTAND',0)+card('FVSSTAND',2,0)+THIN),
    'ie_growth': stand(S['ie'][1],'G2',card('GROWTH',1,10,2,5)+card('FVSSTAND',0)+card('COMPRESS',2,20)+THIN,cyc=4),
    'cr_cmpr': stand(S['cr'][0],'C1',card('COMPRESS',2,15)+card('GROWTH',1,10,1,10)+card('FVSSTAND',0)+card('TREELIST',0)+THIN,cyc=4),
    'sn_plant': stand(SNL,'R1',card('ESTAB',2020)+card('PLANT',2020,'LP',300)+card('NATURAL',2020,'SU',12000)+'END\n'+LISTS+card('THINBBA',2020,20.),cyc=4),
    'sn_bare': stand(SNL,'B1',LISTS+'NOTREES\n').replace("TreeSQL\nSELECT * FROM FVS_TREEINIT_COND WHERE STAND_CN = '%StandID%'\nEndSQL\n",''),
    'sn_dead': stand(SNL,'B1',LISTS).replace("SELECT * FROM FVS_TREEINIT_COND WHERE STAND_CN = '%StandID%'","SELECT * FROM FVS_TREEINIT_COND WHERE STAND_CN = '%StandID%' and HISTORY > 5").replace(SNL,SNS),
    'on_dead': stand(S['on'][0],'B1',LISTS).replace("FVS_TREEINIT_COND WHERE STAND_CN = '%StandID%'","FVS_TREEINIT_COND WHERE STAND_CN = '%StandID%' and HISTORY > 5"),
    'sn_fire': stand(SNS,'S1',LISTS+F%35),
    'ls_sng2': stand(S['ls'][0],'U1',F%35+card('CUTLIST',0,35)+THIN)+stand(S['ls'][1],'U2',F%35+card('CUTLIST',0,35)+THIN),
    'ls_units2': stand(S['ls'][0],'U1',card('TREELIST',0,71)+card('CUTLIST',0,72)+card('ATRTLIST',0,71)+THIN+F%72+card('FVSSTAND',0),top=OP(71,'t71.txt')+OP(72,'t72.txt',0))+stand(S['ls'][1],'U2',card('TREELIST',0,71)+card('CUTLIST',0,72)+THIN+F%72+card('FVSSTAND',0),top=OP(71,'t71.txt')),
    'kt_bare': stand('999','N1','NOTREES\nNOAUTOES\n'+LISTS+SITE,cyc=2),                      # no site species: SITEAR(0), FIAJSP(0)
    'kt_site': stand(S['kt'][0],'N2',LISTS+card('SITECODE','ALL',70)+card('SETSITE',2022,'','','',10,1)+SITE+THIN),   # MBACAL; SITE is 0 until SETSITE
})
OUT = ('sn_main', 'ie_main', 'nc_opts', 'kt_site')
def mask(t):
    t = re.sub(r"(VERSION (?:(?:ON|BC) \()?)[0-9a-f]{8}", r"\1########", t)
    return re.sub(r"\d\d-\d\d-20\d\d([ A-Z]*)\d\d:\d\d:\d\d", r"##-##-####\1##:##:##", t)
for c, key in CASES.items():
    if sys.argv[2:] and c not in sys.argv[2:]: continue
    v = c[:2]; key += 'STOP\n'; open(f'{here}/{c}.key.in', 'w').write(key)
    with tempfile.TemporaryDirectory() as td:
        shutil.copy(f'{here}/../tiered/{v}/stands.db', td); open(f'{td}/s.key', 'w').write(key)
        r = subprocess.run(f"ulimit -c 0; ulimit -f 200000; timeout 100 {odir}/FVS{v}_up --keywordfile=s.key", shell=True, cwd=td, capture_output=True)
        txt = ''
        for f in sorted(os.listdir(td)):
            if f.endswith('.db') or f in ('s.key', 's.sum', 'fort.1') or (f == 's.out' and c not in OUT): continue
            txt += f'==== {f}\n' + mask(open(f'{td}/{f}', encoding='latin1').read())
        with open(f'{here}/{c}.txt.gz', 'wb') as o, gzip.GzipFile(filename='', fileobj=o, mode='wb', mtime=0) as g: g.write(txt.encode('latin1'))
        print(c, 'rc', r.returncode, len(txt.split('\n')), 'lines', [l[5:] for l in txt.split('\n') if l.startswith('====')], flush=True)
def lists(path):       # [(stand number, cycle, kind, tree numbers)]
    o = []; on = False
    for l in open(path, errors='replace'):
        if l.startswith('-999'):
            on = True; o.append([l.rstrip()[-8:], l.split()[2], re.search(r' ([TCA]) +\d+ 0\.', l)[1], ''])
        elif 'LIST --' in l: on = False
        elif on and re.match(r'^[ \w]{8} +\d+ [A-Z]{2} ', l): o[-1][3] += ' ' + l[:8].strip()
    return o
if not sys.argv[2:] or 'land' in sys.argv[2:]:
    land = os.path.join(here, '..', 'ppe', 'land')
    for n in ('m1', 'p2', 'p3', 'r6'):
        w = tempfile.mkdtemp()
        subprocess.run([sys.executable, land + '/run_reference.py', '/workspace/.fvsup/tmp/ppe1227/FVSppe', f'{here}/land_{n}.key', land + '/ecpp.tre', w],
                       env=dict(os.environ, PBIN=os.path.abspath(land + '/tools')), capture_output=True)
        x = lists(w + '/e.tls') + (lists(w + '/e.fst') if os.path.exists(w + '/e.fst') else []); print('land_' + n, len(x), 'lists')
        open(f'{here}/land_{n}.txt', 'w').write(''.join(' '.join(y[:3]) + ':' + y[3] + '\n' for y in x)); shutil.rmtree(w)
