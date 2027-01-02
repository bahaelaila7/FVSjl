#!/usr/bin/env python3
"""Regenerate the goldens of integration/test_debug_trace_extensions.jl: the DEBUG text of the extensions.
Run from this directory:  python3 make_goldens.py [regular expression of cases]
<case>.key, the variant first. Its trees come from <case>.tre or from the stands.db named below. The reference program:
  <v>_ins_*   FVS<v>_S, FVS with the insect models linked (../../insects_repaired/build_reference.sh)          INS=<dir>
  <v>_rust_*  FVS<v>s, FVS with the blister rust model linked (../../brust/build_oracle.sh)                   RUST=<dir>
  ec_land_*, ec_split_*   FVSppe, the landscape program of 2014 (../../ppe/land)                                          PPE=<program>
  bm_wwpb_*   FVSppbmp, the same with the Westwide Pine Beetle (../../wwpb_ppin)                              WWPB=<program>
  <v>_cfim    FVS<v>_cfim (../../cfim); the shared program stops at the echo of USECFIM                       CFIM=<dir>
  the others  the shared FVS<v>_up                                                                            UP=<dir>
Writes <case>.gold: the number of lines of the main report ("stop": the reference stops there), then one hash for each 100 lines (version, date and time masked). The landscape programs
are older than the FVS that FVSjl follows: their whole report is kept, <case>.ref.gz, and the test leaves out what has changed since.
Values that these corrections change come from the repaired reference (test/harness/sweep/reference; pass a folder with its programs as FVS<v>_up):
fmsvl2_arguments, metric_evldx_constants, esuckr_root_disease (ie_rd0), fmsadd_broken_top_mean_height (ci_fire1, ie_fire1, ie_fire4, ie_svs, ie_vol_1).
<v>_fire1: the trace prints locals that nothing has set; these goldens come from the program of clean.sh, in which every local starts at 0.
ec_land_*, ec_split_*, bm_wwpb_*: the programs of 2014 with the correction of htcalc.f (height growth of the landscape and beetle programs)."""
import gzip, hashlib, os, re, shutil, subprocess, sys, tempfile
here = os.path.dirname(os.path.abspath(__file__)); fix = os.path.realpath(f'{here}/../..')
E = os.environ.get
INS, RUST, UP = E('INS', '/workspace/.fvsup/tmp/insrep/bin'), E('RUST', ''), E('UP', '/workspace/.fvsup/oracles')
PPE, WWPB = E('PPE', '/workspace/.fvsup/tmp/ppe1227/FVSppe'), E('WWPB', '/workspace/.fvsup/tmp/ppbmp/FVSppbmp')
CFIM = E('CFIM', '/workspace/.fvsup/tmp/cfim1225/bin')
ONLY = sys.argv[1] if len(sys.argv) > 1 else ''

WK = r'(IN BWESIT: OPGET.*WK3=|IN BWESIT: bwebms WK4=.{85}).*'                 # whole work arrays, set only in part: that part
FMD = r'(ENTERING FMPOFL .*FMD=)\*{4}'                                         # FMMAIN's FMD, never set in CR, TT and UT without a fire: 0
def mask(t): return [re.sub(r'\d\d-\d\d-\d{4}|\d\d:\d\d:\d\d|RV:\S+|VERSION (ON \()?[0-9a-f]{8}', '#', re.sub(r'(HTTYPE,H,I1 =.*\S) +-?\d+ *$|(ENTERING NATCRS .*\S) +[TF] +[TF] +1 *$', r'\1\2', re.sub(FMD, r'\1   0', re.sub(WK, r'\1', l)))).rstrip() for l in t.split('\n')]

def evmon(t):
    """The lines of EVMON and OPSAME with their second lines; IEVACT(IALNK,4:5) are places in an activity store of 2000, today 4000."""
    o = []
    for l in t.replace('\r', '').split('\n'):
        l = l.rstrip()
        if re.match(r' IN (EVMON|OPSAME)', l) or (o and re.match(r' {11}(\S|$)', l) and ('MAELNK' in l or 'SLSET=' in o[-1] or
                ('AGLSET=' in o[-1] and 'IN OPSAME' not in o[-1] and 'IALNK' not in o[-1]))): o.append(l)
    return [re.sub(r'4:5\)=.*?ISCHDS', '4:5)= # ISCHDS', l) for l in o]

def db(v, case):
    if '_rust_' in case: return f'{fix}/brust/{v}_stands.db'
    if '_cfim' in case: return f'{fix}/cfim/{v}_stands.db'
    return f'{fix}/tiered/{v}/stands.db'

for case in sorted(f[:-4] for f in os.listdir(here) if f.endswith('.key')):
    if not re.search(ONLY, case): continue
    v, kind = case.split('_')[0], case.split('_')[1]
    if kind in ('land', 'split', 'wwpb'):
        with tempfile.TemporaryDirectory() as td:
            shutil.copy(f'{here}/{case}.key', f'{td}/e.key'); src = f'{fix}/wwpb_ppin'
            if kind != 'wwpb': shutil.copy(f'{fix}/ppe/land/ecpp.tre', f'{td}/e.tre')
            else:
                for f in [f'{src}/lpst.tre'] + [f'{src}/drv/{x}st.tre' for x in ('pp', 'dm', 'gf')]: shutil.copy(f, td)
                shutil.copy(f'{td}/lpst.tre', f'{td}/e.tre')
            names = '\n'.join(['f95', 'f94', 'f14', 'e.key', 'e.tre', 'e.out', 'e.tls', 'e.sum', 'NULL']) + '\n'
            env = dict(os.environ, PATH=f'{fix}/ppe/land/tools:' + os.environ['PATH'])
            subprocess.run(f"ulimit -c 0; ulimit -f 200000; timeout 100 {WWPB if kind == 'wwpb' else PPE}", shell=True, cwd=td, input=names, text=True, env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            t = open(f'{td}/e.out', encoding='latin1').read()
            if kind == 'split': t = '\n'.join(evmon(t)) + '\n'
        with open(f'{here}/{case}.ref.gz', 'wb') as f:
            with gzip.GzipFile(fileobj=f, mode='wb', mtime=0, filename='') as g: g.write(t.encode('latin1'))
        print(case, t.count('\n')); continue
    with tempfile.TemporaryDirectory() as td:
        shutil.copy(f'{here}/{case}.key', f'{td}/x.key'); shutil.copy(db(v, case), f'{td}/stands.db'); os.chmod(f'{td}/stands.db', 0o644)
        shutil.copy(f'{td}/stands.db', f'{td}/s.db')
        if os.path.exists(f'{here}/{case}.tre'): shutil.copy(f'{here}/{case}.tre', f'{td}/x.tre')
        if kind == 'ins':                                                       # the budworm's station files, as in ../../insects_repaired
            os.makedirs(f'{td}/c:/fvsbin')
            for q in ('IDAHO', 'MONTANA'): shutil.copy(f'{fix}/insects_repaired/state.dat', f'{td}/c:/fvsbin/{q}.DAT')
        exe = f'{INS}/FVS{v}_S' if kind == 'ins' else f'{RUST}/FVS{v}s' if kind == 'rust' else f'{CFIM}/FVS{v}_cfim' if kind == 'cfim' else f'{UP}/FVS{v}_up'
        rc = subprocess.run(f'ulimit -c 0; ulimit -f 400000; timeout 100 {exe} --keywordfile=x.key', shell=True, cwd=td, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode
        stop = rc == 2 and '_mpb' in case                                       # GENRPT fails after the beetle's DEBUG text: the lines before that count
        assert stop or rc in (0, 10, 20), f'{case}: reference rc {rc}'
        L = mask(open(f'{td}/x.out', encoding='latin1').read())
        if stop: L = L[:-2]
    H = [hashlib.sha256('\n'.join(L[i:i + 100]).encode('latin1')).hexdigest()[:8] for i in range(0, len(L), 100)]
    open(f'{here}/{case}.gold', 'w').write(f'{len(L)}{" stop" if stop else ""}\n' + '\n'.join(' '.join(H[i:i + 12]) for i in range(0, len(H), 12)) + '\n')
    print(case, len(L))
