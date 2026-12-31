#!/usr/bin/env python3
"""The text snag lists of FMIN's SNAGOUT (fmsout.f): writes <case>.key.in and <case>.txt.gz, every text file FVS<v>_up makes besides .out, .sum
and .trl.  Run from this directory:  python3 make_goldens.py <dir of FVS*_up>
Cases: the default list, a dated and short one without headings, unit and file by OPEN over two stands, the table alone (SNAGOUDB 2), two SNAGOUT
cards, and the metric list of BC and ON.  on_default comes from the repaired FVSon (test/harness/sweep/reference; on_dgf_bark.patch changes the
diameter growth):  python3 make_goldens.py <dir with FVSon as FVSon_up> on_default"""
import gzip, os, re, shutil, subprocess, sys, tempfile
here = os.path.dirname(os.path.abspath(__file__)); odir = os.path.abspath(sys.argv[1])
def stand(v, sid, snag, dbs='', top='', fire='SIMFIRE          2.0     10.00         1      50.0\n'):
    return (f"{top}STDIDENT\n{sid}\nDATABASE\nDSNout\nout.db\nDSNin\nstands.db\nStandSQL\nSELECT * FROM FVS_STANDINIT_COND WHERE STAND_CN = '%StandID%'\n"
            f"EndSQL\nTreeSQL\nSELECT * FROM FVS_TREEINIT_COND WHERE STAND_CN = '%StandID%'\nEndSQL\nEND\nNUMCYCLE         5.0\nFMIn\n{fire}{snag}End\n"
            f"DATABASE\nSUMMARY\n{dbs}END\nECHOSUM\nPROCESS\n")
OPEN = 'OPEN              71\nsnags.txt\n'
CASES = {
    'ls_default': stand('ls', '103337570010661', 'SNAGOUT\n'),
    'ls_dated': stand('ls', '104685266010661', 'SNAGOUT          2.0      12.0                           1.0\n', 'SNAGOUDB\n'),
    'sn_open': stand('sn', '156207237010854', 'SNAGOUT                                      71.0\n', '', OPEN)
             + stand('sn', '157577477010854', 'SNAGOUT                                      71.0\n'),
    'ie_table': stand('ie', '11855985010690', 'SNAGOUT\n', 'SNAGOUDB         2.0\n'),
    'ie_two': stand('ie', '1287253083290487', 'SNAGOUT          1.0       5.0\nSNAGOUT          4.0\n', 'SNAGOUDB         1.0\n'),
    'bc_default': stand('bc', 'Fir.20', 'SNAGOUT\n'),
    'on_default': stand('on', '21769405010661', 'SNAGOUT\n', 'SNAGOUDB\n'),
}
for c, key in CASES.items():
    if sys.argv[2:] and c not in sys.argv[2:]: continue
    v = c[:2]; key += 'STOP\n'; open(f'{here}/{c}.key.in', 'w').write(key)
    with tempfile.TemporaryDirectory() as td:
        shutil.copy(f'{here}/../tiered/{v}/stands.db', td); open(f'{td}/s.key', 'w').write(key)
        r = subprocess.run(f"ulimit -c 0; ulimit -f 200000; timeout 100 {odir}/FVS{v}_up --keywordfile=s.key", shell=True, cwd=td, capture_output=True)
        txt = ''
        for f in sorted(os.listdir(td)):
            if f.endswith('.db') or f in ('s.key', 's.out', 's.sum', 's.trl', 'fort.1'): continue      # fort.1: debug lines of BC's FMSVOL
            txt += f'==== {f}\n' + open(f'{td}/{f}', encoding='latin1').read()
        with open(f'{here}/{c}.txt.gz', 'wb') as o, gzip.GzipFile(filename='', fileobj=o, mode='wb', mtime=0) as g: g.write(txt.encode('latin1'))
        print(c, 'rc', r.returncode, len(txt.split('\n')), 'lines', [l for l in txt.split('\n') if l.startswith('====')])
