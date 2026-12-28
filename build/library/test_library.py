"""Check libraries made by build.jl as Python sees them. Not part of the test suite: the libraries are not in the repository.

    python3 test_library.py <directory of FVS<v>.so> [Fortran library of IE]

1. each FVS<v>.so exports the names of the API (all those of the Fortran library, if one is given);
2. for IE, SN, CS and BC, those that were built, the scripts of test/fixtures/api through ctypes give the traces and the files of the Fortran libraries (the goldens of test_api.jl);
3. the tables in memory;
4. two variants in one process; calls from another thread; SIGINT; the environment is as it was; a child of fork() is refused;
5. time and memory of the first call.
"""

from __future__ import annotations

import gzip
import os
import subprocess
import sys
import tempfile
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
FIX = HERE.parents[1] / "test" / "fixtures" / "api"
sys.path[:0] = [str(HERE), str(FIX)]

LIBS = Path(sys.argv[1]).resolve()
failed = 0


def check(what: str, ok: bool, more: object = "") -> None:
    global failed
    failed += not ok
    print("ok    " if ok else "FAILED", what, more, flush=True)


def exports(lib: Path) -> set[str]:
    out = subprocess.run(["nm", "-D", "--defined-only", lib], capture_output=True, text=True, check=True).stdout
    return {w[-1] for w in map(str.split, out.splitlines()) if len(w) == 3 and w[1] == "T"}


def child(code: str, cwd: str) -> subprocess.CompletedProcess:
    """A Python process of its own: Julia can be started once in a process."""
    pre = f"import sys; sys.path[:0] = [{str(HERE)!r}, {str(FIX)!r}]; import ctypes, os, time; from ctypes import *; from api_driver import Api, run\n"
    return subprocess.run([sys.executable, "-c", pre + code], cwd=cwd, capture_output=True, text=True, timeout=1800)


def main() -> None:
    import make_goldens as g

    api = {n for n in exports(LIBS / "FVSie.so") if n.lower().startswith(("fvs", "cfvs"))}
    if len(sys.argv) > 2:
        want = {n for n in exports(Path(sys.argv[2])) if n.lower().startswith(("fvs", "cfvs"))} - g.NOT_API
        check("exported names", want <= api, sorted(want - api) or len(want))
    check("the same names in every library", all(exports(p) >= api for p in LIBS.glob("FVS*.so")), len(list(LIBS.glob("FVS*.so"))))

    for v, s in g.CASES:
        if not (LIBS / f"FVS{v}.so").exists():
            continue
        with tempfile.TemporaryDirectory() as td:
            t = time.time()
            keep = lambda text: [x for x in text.split("\n") if not x.startswith("tree wk6 ") and x != " Not yet implemented"]  # as test_api.jl
            got = keep(g.run_case(v, s, LIBS / f"FVS{v}.so", td))
            gold = keep(gzip.decompress((FIX / f"{v}_{s}.txt.gz").read_bytes()).decode())
            bad = [i for i, (x, y) in enumerate(zip(got, gold)) if x != y]
            check(f"{v} {s}", got == gold, f"{time.time() - t:.0f} s" + (f", first line that differs: {bad[0] + 1}" if bad else ""))

    with tempfile.TemporaryDirectory() as td:
        for v in ("ie", "sn"):
            g.inputs(v, td)
        r = child(f"""
genv = CDLL(None).getenv; genv.restype = c_char_p; KEYS = (b'JULIA_DEPOT_PATH', b'JULIA_LOAD_PATH'); before = [genv(k) for k in KEYS]
t = time.time()
a = Api({str(LIBS / 'FVSie.so')!r}); b = Api({str(LIBS / 'FVSsn.so')!r}); print('load', round(time.time() - t, 2))
t = time.time(); a.dims(); print('first', round(time.time() - t, 2))
assert a.dims()[4] == 23 and b.dims()[4] == 90
print('env', [genv(k) for k in KEYS] == before)
import io
sa, sb = io.StringIO(), io.StringIO()
run(a, ['cmd --keywordfile=ie_a.key', 'stop 2 -1'], sa); run(b, ['cmd --keywordfile=sn_a.key', 'stop 2 -1'], sb)
na, nb = a.dims()[0], b.dims()[0]; run(a, ['run'], sa)
print('two', na > 0 and nb > 0 and b.dims()[0] == nb)
import threading
def work(): run(a, ['finish', 'summary'], sa)
th = threading.Thread(target=work); th.start(); th.join(); print('thread', 'fvs 2' in sa.getvalue())
import signal
hit = []; signal.signal(signal.SIGINT, lambda *x: hit.append(1)); os.kill(os.getpid(), signal.SIGINT); run(b, ['finish'], sb); print('sigint', hit == [1] and 'fvs 2' in sb.getvalue())
pid = os.fork()
if pid == 0: a.dims(); os._exit(0)
print('fork', os.waitpid(pid, 0)[1] != 0)
import resource; print('rss', resource.getrusage(resource.RUSAGE_SELF).ru_maxrss // 1024)
""", td)
        out = dict(ln.split(None, 1) for ln in r.stdout.splitlines() if ln.split(None, 1)[0] in ("load", "first", "env", "two", "thread", "sigint", "fork", "rss") and " " in ln)
        for k in ("env", "two", "thread", "sigint", "fork"):
            check(k, out.get(k) == "True", "" if out.get(k) == "True" else r.stderr[-400:])
        print("      load", out.get("load"), "s, first call", out.get("first"), "s, memory at the end", out.get("rss"), "MB")
    print("failed:", failed)
    sys.exit(failed != 0)


if __name__ == "__main__":
    main()
