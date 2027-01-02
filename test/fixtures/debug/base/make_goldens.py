#!/usr/bin/env python3
"""Goldens of test/integration/test_debug_trace_base.jl: the DEBUG text of the base, density, crown, mortality, cutting and event routines.

  make_goldens.py [case ...]      (all cases of cases.txt without arguments)

Runs the programs FVS<v> of the repaired reference ($FVS_REPAIRED) on the key files that cases.txt names, with DEBUG cards for the names of the case and the cards of
cards/<cards>.txt ahead of PROCESS, and writes <case>.gold: the number of lines of the report after `norm`, "stop" where the program ended with a
run-time error inside the trace (then only the lines up to there count), and the first 8 digits of the SHA-256 of every 100 lines.

cases.txt: case | variant | key file below test/fixtures | cycle of the DEBUG card (- = all) | NUMCYCLE | cards (- = none) | names
ak_fix and ie_fix come from the program of clean.sh (test/harness/sweep/reference), in which every local starts at 0: the trace of FIXMORT prints locals that nothing has set.
The Julia test builds the same key file and applies the same `norm`: keep the two alike.
"""
import hashlib, os, re, shutil, subprocess, sys, tempfile
HERE = os.path.dirname(os.path.abspath(__file__)); FIX = os.path.normpath(os.path.join(HERE, '..', '..'))
ORACLE = os.environ.get('FVS_ORACLES', '/workspace/.fvsup/oracles')

# canada/on/crown.f stops at its own FORMAT 9030, metric/base/cwidth.f at a PRM(5) that nothing sets: programs built with docs/patches/debug_on_crown_9030.patch
# and other cases meet faults that FVSjl does not have: all cases run in the repaired reference (test/harness/sweep/reference)
REPAIRED = os.environ.get('FVS_REPAIRED', '/workspace/.postswap/sweep-final/refG')

def key(src, cyc, ncyc, cards, names):
    s = open(os.path.join(FIX, src), encoding='latin1').read().replace('\r', '').replace('@OUT@', 'out.db').replace('@DB@', 'stands.db')
    out = []; seen = False
    for l in s.split('\n'):
        if l.startswith('NUMCYCLE'): l = 'NUMCYCLE  ' + (ncyc + '.0').rjust(10)
        early = 'INTREE' in names and cards == '-'                 # the trees are read inside the DATABASE block
        if l.strip().upper() == ('DATABASE' if early else 'PROCESS') and not seen:
            seen = True
            for i in range(0, len(names), 7):
                out += ['DEBUG     ' + ('' if cyc == '-' else cyc).rjust(10) + '         1', ' '.join(names[i:i + 7])]
            if cards != '-': out += open(os.path.join(HERE, 'cards', cards + '.txt')).read().rstrip('\n').split('\n')
        out.append(l)
    return '\n'.join(out)

# dates and versions; ERRFLAG (never set, sn/sitset.f:637-647) and XCHECK before the first tree of cr/sn mortality (docs/testing/DEBUG_TRACE_BASE.md)
SUB = [(re.compile(r'\d\d-\d\d-20\d\dS? +\d\d:\d\d:\d\d'), 'DATE'), (re.compile(r'VERSION +[0-9a-f]{8}'), 'VERSION'), (re.compile(r'VERSION ON \([0-9a-f]{8}'), 'VERSION ON ('),
       (re.compile(r'(VOLEQ,ERRFLAG= .*\S) +-?\d+$'), r'\1'), (re.compile(r'(EQ I,XCHECK,X,P,RIP,FINT,WKI= +\d+) +\S+ *'), r'\1 '),
       (re.compile(r'(ITODO,IDATE,IACTK,NP,PRM=(?: +\d+){4}(?: +\S+){4}) +\S+$'), r'\1')]                       # PRM(5) of FIXCW, never set
# HTCALC, FINDAG and POTHTG write under the name of the routine that calls them: they are in the tests of the growth routines

def norm(text):
    out = []
    for l in text.split('\n'):
        l = l.rstrip()
        for a, b in SUB: l = a.sub(b, l)
        out.append(l)
    while out and out[-1] == '': out.pop()
    return out

def main():
    want = sys.argv[1:]
    for l in open(os.path.join(HERE, 'cases.txt')):
        l = l.split('#')[0].strip()
        if not l: continue
        case, v, src, cyc, ncyc, cards, names = [x.strip() for x in l.split('|')]
        if want and case not in want: continue
        with tempfile.TemporaryDirectory(dir=os.environ.get('TMPDIR')) as d:
            open(os.path.join(d, 't.key'), 'w', encoding='latin1').write(key(src, cyc, ncyc, cards, names.split()))
            shutil.copy(os.path.join(FIX, 'tiered', v, 'stands.db'), d)
            for x in ('.inp',):                                      # cards/<cards>.inp: the file an INPFILE card names
                if os.path.exists(os.path.join(HERE, 'cards', cards + x)): shutil.copy(os.path.join(HERE, 'cards', cards + x), d)
            r = subprocess.run(['bash', '-c', f'ulimit -c 0; ulimit -f 400000; timeout 100 {REPAIRED}/FVS{v} --keywordfile=t.key'], cwd=d,
                               stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
            stop = any(x in r.stdout for x in (b'Backtrace', b'untime error', b'loating point exception'))
            text = open(os.path.join(d, 't.out'), encoding='latin1').read(); a = norm(text)
            keep = os.environ.get('KEEP')
            if keep: open(os.path.join(keep, case + '.live'), 'w').write(text); shutil.copy(os.path.join(d, 't.key'), os.path.join(keep, case + '.key'))
        if stop: a = a[:-1]                                       # the last line may be cut
        h = [hashlib.sha256('\n'.join(a[i:i + 100]).encode('latin1')).hexdigest()[:8] for i in range(0, len(a), 100)]
        open(os.path.join(HERE, case + '.gold'), 'w').write(f'{len(a)}{" stop" if stop else ""}\n' + '\n'.join(h) + '\n')
        print(case, len(a), 'stop' if stop else '', r.returncode, flush=True)

if __name__ == '__main__': main()
