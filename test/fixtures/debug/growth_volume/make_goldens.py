#!/usr/bin/env python3
"""Goldens of test/integration/test_debug_trace_growth_volume.jl: the DEBUG text of the growth and volume routines.

  make_goldens.py [case ...]      (all cases of cases.txt without arguments)

Runs the live programs FVS<v>_up (read only) on the key files that cases.txt names, with a DEBUG card and the names of the case, and writes
<case>.gold: the number of lines of the report after `norm`, "stop" where the program ended with a run-time error inside the trace (then only the
lines up to there count), and the first 8 digits of the SHA-256 of every 100 lines.

cases.txt: case | variant | key file below test/fixtures | cycle of the DEBUG card (- = all) | NUMCYCLE (- = as in the file) | names
The Julia test builds the same key file and applies the same `norm`: keep the two alike.
"""
import hashlib, os, re, shutil, subprocess, sys, tempfile
HERE = os.path.dirname(os.path.abspath(__file__)); FIX = os.path.normpath(os.path.join(HERE, '..', '..'))
ORACLE = os.environ.get('FVS_ORACLES', '/workspace/.fvsup/oracles')
# FVSie_up stops at the first tree of these cases (profile.f:1403): FVSie with docs/patches/livecrash_nvel_jb2_dib_unset.patch
# and FVSsn_up in sn_ck3 (r8vol2.f:1806): FVSsn with livecrash_nvel_r8clark_old.patch
GUARDED = os.environ.get('FVS_GUARDED', '/workspace/.fvsup/tmp/rep1228')
PRIVATE = {'ie_jb': GUARDED + '/FVSie_vol', 'ie_jb2': GUARDED + '/FVSie_vol', 'sn_ck3': GUARDED + '/FVSsn_vol'}

def key(src, v, cyc, ncyc, names):
    s = open(os.path.join(FIX, src), encoding='latin1').read().replace('\r', '').replace('@OUT@', 'out.db').replace('@DB@', 'stands.db')
    out = []; seen = False
    for l in s.split('\n'):
        if l.startswith('NUMCYCLE') and ncyc != '-': l = 'NUMCYCLE  ' + (ncyc + '.0').rjust(10)
        if l.strip().upper() == 'PROCESS' and not seen:
            seen = True
            out += ['DEBUG     ' + ('' if cyc == '-' else cyc).rjust(10) + '         1', ''.join(n.ljust(10) for n in names).rstrip()]
        out.append(l)
    return '\n'.join(out)

# dates and versions; I1 (never set, vvolume/fvsvol.f) and VM of organon/vols.f:287 (never set under ORGVOLS); CTKFLG and BTKFLG at the first tree of each call of VOLS
SUB = [(re.compile(r'\d\d-\d\d-20\d\dS? +\d\d:\d\d:\d\d'), 'DATE'), (re.compile(r'VERSION +[0-9a-f]{8}'), 'VERSION'), (re.compile(r'VERSION ON \([0-9a-f]{8}'), 'VERSION ON ('),
       (re.compile(r'(HTTYPE,H,I1 =.*\S) +-?\d+$'), r'\1'), (re.compile(r'(IN VOLS AFTER VOLCAL I,VM,BBFV= +\d+) +\S+'), r'\1')]
FIRST = re.compile(r'(ENTERING NATCRS .*\S) +[TF] +[TF]( +-?\d+)$')
# lines of routines that belong to other parts of the trace: VOLKEY (under the name VOLS), BADIST (under DGDRIV)
DROP = re.compile(r' BFMIND= .* BFTOPD= .* BFSTMP= .* SPECIES=')
TBA = re.compile(r'( TBA BY SPECIES =)?( +-?\d+\.\d{4})+$')

def norm(text):
    out = []; first = False; lines = text.split('\n'); i = 0
    while i < len(lines):
        l = lines[i].rstrip(); i += 1
        if DROP.match(l): continue
        if l.lstrip().startswith('IN BADIST TOTBA'):
            while i < len(lines) and not lines[i].startswith(' TBA BY SPECIES'): i += 1
            n = 0
            while i < len(lines) and TBA.match(lines[i].rstrip()): n += lines[i].count('.'); i += 1
            if n % 11 == 0 and i < len(lines) and lines[i].strip() == '': i += 1        # cr/badist.f:83, the format after a full line
            continue
        if 'NUMBER OF RECORDS CODED AS RECENT MORTALITY' in l:      # CRATET writes it after DGF's lines: also the base trace's
            if out and out[-1] == '': out.pop()
            if 'SPECIES HAVE BEEN DROPPED' in ''.join(lines[i + 1:i + 2]): i += 4
            continue
        for a, b in SUB: l = a.sub(b, l)
        if 'LEAVING VOLS' in l: first = False
        if not first and 'ENTERING NATCRS' in l: l = FIRST.sub(r'\1\2', l); first = True
        out.append(l)
    while out and out[-1] == '': out.pop()
    return out

def main():
    want = sys.argv[1:]
    for l in open(os.path.join(HERE, 'cases.txt')):
        l = l.split('#')[0].strip()
        if not l: continue
        case, v, src, cyc, ncyc, names = [x.strip() for x in l.split('|')]
        if want and case not in want: continue
        with tempfile.TemporaryDirectory(dir=os.environ.get('TMPDIR')) as d:
            k = key(src, v, cyc, ncyc, names.split())
            open(os.path.join(d, 't.key'), 'w', encoding='latin1').write(k)
            shutil.copy(os.path.join(FIX, 'tiered', v, 'stands.db'), d)
            own = os.path.join(FIX, src.split('.')[0] + '.stand.db')
            if os.path.exists(own): shutil.copy(own, d)
            r = subprocess.run(['bash', '-c', f'ulimit -c 0; ulimit -f 400000; timeout 100 {PRIVATE.get(case, f"{ORACLE}/FVS{v}_up")} --keywordfile=t.key'], cwd=d,
                               stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
            stop = b'Backtrace' in r.stdout or b'untime error' in r.stdout
            a = norm(open(os.path.join(d, 't.out'), encoding='latin1').read())
        if stop: a = a[:-1]                                       # the last line may be cut
        h = [hashlib.sha256('\n'.join(a[i:i + 100]).encode('latin1')).hexdigest()[:8] for i in range(0, len(a), 100)]
        open(os.path.join(HERE, case + '.gold'), 'w').write(f'{len(a)}{" stop" if stop else ""}\n' + '\n'.join(h) + '\n')
        print(case, len(a), 'stop' if stop else '', r.returncode)

if __name__ == '__main__': main()
