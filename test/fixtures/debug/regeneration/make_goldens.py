#!/usr/bin/env python3
"""Goldens of the DEBUG trace of regeneration and small trees: python3 make_goldens.py [id ...]

Runs the oracles FVS<v>_up (strict build; /workspace/.fvsup/oracles, or $FVS_ORACLES) on the cases of cases.txt and writes one file per case,
<id>.sha: the number of lines of the masked main output, then the first eight hex digits of the SHA-256 of every 100 lines. The input data
is test/fixtures/tiered/<v>/stands.db; `sql` of a case changes a copy of it first (the test does the same).

The strict build of CS, LS, NE, OP, OC, PN and WC stops with SIGFPE inside the trace of ESSUBH (it prints values
never set: HTG1 in ls/htcalc.f, ITRE(0) in vwc/smhgdg.f), so their trap request is made a no-op, as in a build without -ffpe-trap.
"""
import hashlib, os, re, shutil, sqlite3, subprocess, sys, tempfile
H = os.path.dirname(os.path.abspath(__file__)); T = os.path.join(H, '../../tiered')
ORACLES = os.environ.get('FVS_ORACLES', '/workspace/.fvsup/oracles')
# FVS_REPAIRED (FVS with the corrections of docs/patches that FVSjl has) for all variants but UT, whose REGENT
# prints a J that it never sets (ut/regent.f:638): the committed lines are those of FVS_ORACLES
REPAIRED = os.environ.get('FVS_REPAIRED', '/workspace/.postswap/sweep-final/refG')
NOTRAP = ('cs', 'ls', 'ne', 'op', 'oc', 'pn', 'wc')
NAMES = 'REGENT ESTAB ESSUBH ESPSUM ESGENT ESNUTR ESUCKR ESADDT ESIN ESPLT2'
HEAD = """STDIDENT
%s
DATABASE
DSNout
out.db
DSNin
s.db
StandSQL
SELECT * FROM FVS_STANDINIT_COND WHERE STAND_CN = '%%StandID%%'
EndSQL
TreeSQL
SELECT * FROM FVS_TREEINIT_COND WHERE STAND_CN = '%%StandID%%'
EndSQL
END
"""

def cases():
    """cases.txt: blocks '== id  v  stand  [names]', the keyword lines; '-- sql' lines ahead of them."""
    out = {}; c = None
    for l in open(os.path.join(H, 'cases.txt')):
        l = l.rstrip('\n')
        if l.startswith('== '):
            f = l[3:].split(); c = out[f[0]] = dict(v=f[1], stand=f[2], names=' '.join(f[3:]) or NAMES, sql=[], key=[])
        elif l.startswith('-- '): c['sql'].append(l[3:])
        elif l and not l.startswith('#'): c['key'].append(l)
    return out

def keyfile(c):
    return HEAD % c['stand'] + f"{'DEBUG':<10}{'':>10}{'1':>10}\n{c['names']}\n" + '\n'.join(c['key']) + '\nECHOSUM\nPROCESS\nSTOP\n'

def mask(t):
    """Dates and versions; variables FVS has not set."""
    for a, b in ((r'(\n  HTMAX) +-?\d+\.\d+(E[-+]\d+)? *(?=\n  (?:HTMAX|JOSTND) )', r'\1 #'),                     # ON REGENT: HTMAX of the first record
                 (r'(ESTAB: IDT=)(\s+0|[3-9]\d{3}|\d{5}|-\d+|\*+);', r'\1 #;'),                # ESNUTR: IDT without a tally card
                 (r'(IN ESSUBH \(1\) DELAY=.{10,20}? N=) *-?\d+', r'\1 #'),                    # AK ESSUBH: N
                 (r'(LOOPING BY NTIMES.*ITPP=) *-?\d+', r'\1 #'),                              # AK ESTAB: ITPP of the first plot
                 (r'(IN REGENT SI,RELSI,X,ISPC,J = .*?) +-?\d+ *(?=\n)', r'\1 #'),               # UT REGENT: J
                 (r'\d\d-\d\d-\d{4}|\d\d:\d\d:\d\d|RV:\S+|VERSION (?:ON .)?[0-9a-f]{8}', '#')):
        t = re.sub(a, b, t)
    out = []; unset = True                       # CS LS NE REGENT: HTG1 and AGET of the trees ahead of the first one with an age
    for l in t.split('\n'):
        if 'ENTERING SUBROUTINE REGENT' in l: unset = True
        elif 'IN HTCALC AGET=' in l: unset = False
        elif unset and ',HTG1,AGET=' in l: l = l[:-34]
        out.append(l.rstrip())
    return out

def sha(lines):
    return [str(len(lines))] + [hashlib.sha256('\n'.join(lines[i:i + 100]).encode('latin-1', 'replace')).hexdigest()[:8] for i in range(0, len(lines), 100)]

def run(c, d):
    db = os.path.join(d, 's.db'); shutil.copy(os.path.join(T, c['v'], 'stands.db'), db); os.chmod(db, 0o644)
    if c['sql']:
        q = sqlite3.connect(db); [q.execute(x) for x in c['sql']]; q.commit(); q.close()
    open(os.path.join(d, 's.key'), 'w').write(keyfile(c)); env = dict(os.environ)
    if c['v'] in NOTRAP:
        so = os.path.join(d, 'notrap.so'); env['LD_PRELOAD'] = so
        subprocess.run(['gcc', '-shared', '-fPIC', '-x', 'c', '-', '-o', so], input=b'void _gfortran_set_fpe(int e) { (void)e; }', check=True)
    exe = f"{REPAIRED}/FVS{c['v']}"
    p = subprocess.run(f"ulimit -c 0; ulimit -f 1000000; exec timeout 100 {exe} --keywordfile=s.key", shell=True, cwd=d, env=env,
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    if p.returncode not in (0, 10, 20): sys.exit(f"{c}: exit code {p.returncode}")
    return open(os.path.join(d, 's.out'), encoding='latin-1').read()

if __name__ == '__main__':
    for i, c in cases().items():
        if sys.argv[1:] and i not in sys.argv[1:]: continue
        with tempfile.TemporaryDirectory(dir=os.environ.get('TMPDIR', H)) as d: t = run(c, d)
        open(os.path.join(H, i + '.sha'), 'w').write('\n'.join(sha(mask(t))) + '\n'); print(i, len(mask(t)))
