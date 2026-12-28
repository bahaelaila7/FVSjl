#!/usr/bin/env python3
"""Regenerate the goldens of integration/test_debug_trace_extensions.jl: the DEBUG text of the extensions.
Run from this directory:  python3 make_goldens.py [regular expression of cases]
<case>.key, the variant first. Its trees come from <case>.tre or from the stands.db named below. The reference program:
  <v>_ins_*   FVS<v>_S, FVS with the insect models linked (../../insects_repaired/build_reference.sh)          INS=<dir>
  <v>_rust_*  FVS<v>s, FVS with the blister rust model linked (../../brust/build_oracle.sh)                   RUST=<dir>
  ec_land_*   FVSppe, the landscape program of 2014 (../../ppe/land)                                          PPE=<program>
  bm_wwpb_*   FVSppbmp, the same with the Westwide Pine Beetle (../../wwpb_ppin)                              WWPB=<program>
  the others  the shared FVS<v>_up                                                                            UP=<dir>
Writes <case>.gold: the number of lines of the main report, then one hash for 100 lines (version, date and time masked). The landscape programs
are older than the FVS that FVSjl follows: of their reports only the trace lines are kept, <case>.trace.gz."""
import gzip, hashlib, os, re, shutil, subprocess, sys, tempfile
here = os.path.dirname(os.path.abspath(__file__)); fix = os.path.realpath(f'{here}/../..')
E = os.environ.get
INS, RUST, UP = E('INS', '/workspace/.fvsup/tmp/insrep/bin'), E('RUST', ''), E('UP', '/workspace/.fvsup/oracles')
PPE, WWPB = E('PPE', '/workspace/.fvsup/tmp/ppe1227/FVSppe'), E('WWPB', '/workspace/.fvsup/tmp/ppbmp/FVSppbmp')
ONLY = sys.argv[1] if len(sys.argv) > 1 else ''

def mask(t): return [re.sub(r'\d\d-\d\d-\d{4}|\d\d:\d\d:\d\d|RV:\S+|VERSION (ON \()?[0-9a-f]{8}', '#', l).rstrip() for l in t.split('\n')]

def db(v, case):
    if '_rust_' in case: return f'{fix}/brust/{v}_stands.db'
    p = f'{here}/{case}.db'
    if os.path.islink(p) or os.path.exists(p): return p
    return f'{fix}/insects/{v}_stands.db' if '_ins_' in case and os.path.exists(f'{fix}/insects/{v}_stands.db') else f'{fix}/tiered/{v}/stands.db'

for case in sorted(f[:-4] for f in os.listdir(here) if f.endswith('.key')):
    if not re.search(ONLY, case): continue
    v, kind = case.split('_')[0], case.split('_')[1]
    with tempfile.TemporaryDirectory() as td:
        shutil.copy(f'{here}/{case}.key', f'{td}/x.key'); shutil.copy(db(v, case), f'{td}/stands.db'); os.chmod(f'{td}/stands.db', 0o644)
        shutil.copy(f'{td}/stands.db', f'{td}/s.db')
        if os.path.exists(f'{here}/{case}.tre'): shutil.copy(f'{here}/{case}.tre', f'{td}/x.tre')
        exe = f'{INS}/FVS{v}_S' if kind == 'ins' else f'{RUST}/FVS{v}s' if kind == 'rust' else f'{UP}/FVS{v}_up'
        rc = subprocess.run(f'ulimit -c 0; ulimit -f 400000; timeout 100 {exe} --keywordfile=x.key', shell=True, cwd=td, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode
        assert rc in (0, 10, 20), f'{case}: reference rc {rc}'
        L = mask(open(f'{td}/x.out', encoding='latin1').read())
    H = [hashlib.sha256('\n'.join(L[i:i + 100]).encode('latin1')).hexdigest()[:8] for i in range(0, len(L), 100)]
    open(f'{here}/{case}.gold', 'w').write(f'{len(L)}\n' + '\n'.join(' '.join(H[i:i + 12]) for i in range(0, len(H), 12)) + '\n')
    print(case, len(L))
