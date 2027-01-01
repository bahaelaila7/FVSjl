#!/usr/bin/env python3
"""Goldens of test/integration/test_api_stops.jl from the shared libraries of Fortran FVS.

    python3 make_goldens.py <dir of FVS<v>.so> [case ...]

For each <case>.key (<VARIANT>-<name>), with <case>.txt (the calls; build/library/api_driver.py says what they mean), <case>.kcp and <case>.tre where
the keywords name them, and the stands of stands.db.gz: writes <case>.gold.gz, what the calls returned and what the run wrote, as ../api/make_goldens.py
shortens it, with every table. The libraries are the repaired reference (test/harness/sweep/reference), built as FVS<v>.so; FVSie_rust.so has the
blister rust model as well (the sources of reference/insects.sh)."""

import gzip
import importlib.util
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location("api_goldens", HERE.parent / "api" / "make_goldens.py")
api = importlib.util.module_from_spec(spec)
sys.dont_write_bytecode = True
spec.loader.exec_module(api)


def main():
    libs, want = Path(sys.argv[1]).resolve(), sys.argv[2:]
    for key in sorted(HERE.glob("*.key")):
        c = key.stem
        if want and c not in want:
            continue
        with tempfile.TemporaryDirectory() as d:
            for suffix, name in ((".key", "s.key"), (".txt", "script.txt"), (".kcp", "added.kcp"), (".tre", "s.tre")):
                if (HERE / (c + suffix)).exists():
                    shutil.copy(HERE / (c + suffix), Path(d, name))
            Path(d, "stands.db").write_bytes(gzip.decompress((HERE / "stands.db.gz").read_bytes()))
            sh = f"ulimit -c 0; ulimit -f 400000; exec timeout 900 {sys.executable} {api.DRIVER} {libs}/FVS{c.split('-')[0].lower()}{'_rust' if '-rust' in c else ''}.so script.txt"
            r = subprocess.run(["bash", "-c", sh], cwd=d, stdout=open(f"{d}/trace", "wb"), stderr=subprocess.PIPE)
            trace = Path(d, "trace").read_text("latin-1").splitlines()
            k = next((i for i, x in enumerate(trace) if "VARIANT -- RV" in x), len(trace))       # the summary that FVS writes on the screen
            trace = trace[:k] + [x for x in trace[k:] if x[:1] == ">" or x[:1].islower()]
            text = "\n".join([*map(api.shorten, trace), *([] if r.returncode == 0 else [f"rc {r.returncode}"]), *api.files(d, tables=True)]) + "\n"
        (HERE / f"{c}.gold.gz").write_bytes(gzip.compress(text.encode("latin-1", "replace"), 9, mtime=0))
        print(c, len(text), "rc", r.returncode)


if __name__ == "__main__":
    main()
