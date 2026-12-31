#!/usr/bin/env python3
"""Live main reports (<base>.out) for test/integration/test_report.jl.
cases.txt, one case a line: name, variant, keyword file (relative to test/fixtures), and pairs of the name under which the case
reads a file and that file (relative to test/fixtures). The tree file with the keyword file's name is always read. The cases were chosen from ~5,300 live reports so that together they
hold nearly every kind of line FVS printed there. A name's tables come from the tests of the folder that holds its keyword file.
Run from this directory:  python3 make_goldens.py [/path/to/oracle/dir] [name filter]
Runs FVS<v>_up (USECFIM cases: FVS<v>_cfim, docs/FVS_SOURCE_BUGS.md) in a scratch directory and writes live/<name>.out.gz; the version, run date and
run time are masked. keys/left_*.key: see `left`."""
import gzip, os, re, shutil, sqlite3, subprocess, sys, tempfile
from concurrent.futures import ThreadPoolExecutor
ODIR = sys.argv[1] if len(sys.argv) > 1 else '/workspace/.fvsup/oracles'
FLT = sys.argv[2] if len(sys.argv) > 2 else ''
CFIM = '/workspace/.fvsup/tmp/cfim1225/bin'
# cases named repaired~: a private build with the patch named here (docs/patches), because live stops or reads outside an array
REPAIRED = {'ie_treedata2': '/workspace/.fvsup/tmp/intree2/FVSie_intree',   # unapplied_intree_imax_save.patch
            'em_cards2': '/workspace/.fvsup/tmp/insrep/bin/FVSem_S',   # test/fixtures/insects/build_reference.sh, repaired models: live has no budworm model
            'bc_db_zones': '/workspace/.fvsup/tmp/rep1228/bc/FVSbc_log50',   # divergence_bc_log_over50.patch: trees of more than 50 logs
            'cr_cards2': '/workspace/.fvsup/tmp/brust1225/bin/FVScrs',  # test/fixtures/brust/build_oracle.sh: live has no rust model
            'on_brust_end': '/workspace/.fvsup/tmp/ins1228/ref/bin/FVSon_S',   # insects_repaired/build_reference.sh: live has no rust or budworm model
            'on_wsbw_end': '/workspace/.fvsup/tmp/ins1228/ref/bin/FVSon_S',
            'ie_d_e_orbb': '/workspace/.fvsup/tmp/rdwk1225/FVSie_rdp'}      # rd_nonhost_parea0_hht_wk1.patch
# FVS_REPAIRED (folder of FVS<v>: the source with every repair of docs/patches that FVSjl has) and FVS_INSECTS (the same with the insect and rust
# models) take the place of these private builds; the committed values come from them (docs/testing/FINAL_SWEEP.md)
if os.environ.get('FVS_REPAIRED'):
    CFIM, INS = os.environ['FVS_REPAIRED'], os.environ['FVS_INSECTS']
    REPAIRED = {k: f"{INS if k in ('em_cards2', 'cr_cards2', 'on_brust_end', 'on_wsbw_end') else CFIM}/FVS{k[:2]}" for k in REPAIRED}
here = os.path.dirname(os.path.abspath(__file__)); R = os.path.dirname(here)
SKIP = ('.save', '.csv', '.py', '.key', '.key.in', '.sha256', '.gz')

def mask(t):
    t = re.sub(rb'VERSION ((?:ON|BC) \()?[0-9a-f]{8}', rb'VERSION \1########', t)
    return re.sub(rb'RV:[ 0-9]{8}([ A-Z]+)\d\d-\d\d-\d{4}[ A-Z]{2,4}\d\d:\d\d:\d\d', rb'RV:########\1##-##-####  ##:##:##', t)

def run(l):
    p = l.split(); name, v, key = p[:3]; src = os.path.join(R, os.path.dirname(key)); d = tempfile.mkdtemp()
    for f in os.listdir(src):
        if not f.endswith(SKIP) and os.path.isfile(os.path.join(src, f)): os.symlink(os.path.join(src, f), os.path.join(d, f))
    own = os.path.join(R, re.sub(r'\.key(\.in)?$', '.tre', key))
    for q, f in [('zz.tre', own)] * os.path.exists(own) + [(p[i], os.path.join(R, p[i + 1])) for i in range(3, len(p), 2)]:
        q = os.path.join(d, q)
        if os.path.lexists(q): os.remove(q)
        os.symlink(f, q)
    t = open(os.path.join(R, key), 'rb').read()
    exe = CFIM + (f'/FVS{v}' if os.environ.get('FVS_REPAIRED') else f'/FVS{v}_cfim') if b'USECFIM' in t.upper() else f'{ODIR}/FVS{v}_up'
    if name.startswith('repaired~'): exe = REPAIRED[name[9:]]
    open(os.path.join(d, 'zz.key'), 'wb').write(t.replace(b'@OUT@', b'out.db').replace(b'@OUTDB@', b'out.db').replace(b'@DB@', b'stands.db').replace(b'@IN@', b'stands.db'))
    rc = subprocess.run(f'ulimit -c 0; ulimit -f 200000; exec timeout 120 {exe} --keywordfile=zz.key', shell=True, cwd=d,
                        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode
    out = open(os.path.join(d, 'zz.out'), 'rb').read(); shutil.rmtree(d)
    if rc in (0, 10, 20, 30):
        with open(os.path.join(here, 'live', name + '.out.gz'), 'wb') as g: g.write(gzip.compress(mask(out), 9, mtime=0))
    return f'{name} rc={rc}'

def left(k):
    """keys/left_<v>_<name>.key: the work files that stay (_genrpt, _RegenRpt), the stand pictures' index and the first line of the pictures, and
    the number of cases in the database"""
    v = k.split('_')[1]; d = tempfile.mkdtemp(); os.symlink(f'{R}/tiered/{v}/stands.db', d + '/stands.db'); shutil.copy(f'{here}/keys/{k}.key', d + '/s.key')
    rc = subprocess.run(f'ulimit -c 0; ulimit -f 200000; exec timeout 60 {ODIR}/FVS{v}_up --keywordfile=s.key', shell=True, cwd=d, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode
    t = ''
    for f in sorted(os.listdir(d)):
        if f.endswith(('pt.txt', '_index.svs')): t += f'==== {f}\n' + open(f'{d}/{f}').read()
        elif f.endswith('.svs'): t += f'==== {f}\n' + open(f'{d}/{f}').readline()
        elif f == 'out.db': t += f'==== {f} cases {sqlite3.connect(d + "/" + f).execute("select count(*) from FVS_Cases").fetchone()[0]}\n'
    shutil.rmtree(d)
    with open(f'{here}/live/{k}.txt.gz', 'wb') as g: g.write(gzip.compress(t.encode(), 9, mtime=0))
    print(k, 'rc', rc)

os.makedirs(os.path.join(here, 'live'), exist_ok=True)
for k in sorted(f[:-4] for f in os.listdir(here + '/keys') if f.startswith('left_') and FLT in f): left(k)
L = [l for l in open(os.path.join(here, 'cases.txt')) if l.strip() and FLT in l]
with ThreadPoolExecutor(5) as ex:
    for r in ex.map(run, L):
        if not re.search(r'rc=(0|10|20|30)$', r): print('NOT USED:', r)
print(len(L), 'cases')
