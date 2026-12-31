"""landscape_alone.py <folder of landscape cases> <out> [n]: what the landscape programs of 2014 show of their age, stand by stand.

Each stand of the harvest policy cases, without policy, labels and events, is run three times: alone in the landscape program of 2014 (ref),
alone in FVS of today (live, the strict oracles), and by FVSjl as a landscape of one stand (landscape_alone.jl). FVSjl's summary must equal the
one of today's FVS in every column. Where the program of 2014 has other volumes, density index or last digits, it differs from FVS itself
in them, and not from FVSjl's landscape code."""
import os, re, subprocess, sys
from concurrent.futures import ThreadPoolExecutor
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import landscape as L

ORACLES = os.environ.get("FVS_ORACLES", "/workspace/.fvsup/oracles")


def stands(key):
    """The keyword blocks of the stands, without IF blocks, labels and what belongs to the landscape."""
    head, *blocks = re.split(r"(?m)^ADDSTAND.*\n", key)
    for b in blocks:
        b = b[: b.index("PROCESS") + 7] if "PROCESS" in b else b
        b = re.sub(r"(?ms)^IF *\n.*?^ENDIF *\n", "", b); b = re.sub(r"(?m)^(SPLABEL|AGPLABEL) *\n.*\n", "", b)
        b = re.sub(r"(?m)^REWIND.*\n", "", b)
        yield re.search(r"(?m)^STDIDENT *\n(\S+)", b).group(1), b


def one(job):
    v, d, b, tre = job; os.makedirs(d, exist_ok=True)
    y = re.search(r"(?m)^INVYEAR *(\d+)", b).group(1); n = int(re.search(r"(?m)^NUMCYCLE *(\d+)", b).group(1))
    t = re.search(r"(?m)^TIMEINT.*", b); step = 10
    open(f"{d}/e.tre", "w").write(tre)
    open(f"{d}/e.key", "w").write(f"STARTYR   {y:>10}\nMSTRINT   {'':10}{step:10}\nMSTRCYCS  {n:10}\nADDSTAND\n{b}\nPROJECT\nCOPYSUM\nYIELDS\nSTOP\n")
    L.reference(d, "ref", f"{L.PROGRAMS}/FVSppe" if v == "ec" else f"{L.PROGRAMS}/v/FVSpp{v}")
    os.makedirs(d + "/live", exist_ok=True); open(d + "/live/s.key", "w").write(b.rstrip("\n") + "\nSTOP\n"); open(d + "/live/s.tre", "w").write(tre)
    p = subprocess.run(f"ulimit -c 0; ulimit -f 200000; timeout 100 {ORACLES}/FVS{v}_up --keywordfile=s.key", shell=True, cwd=d + "/live", capture_output=True, text=True, errors="replace")
    open(d + "/live/status", "w").write(str(p.returncode))


if __name__ == "__main__":
    src, out = sys.argv[1:3]; n = int(sys.argv[3]) if len(sys.argv) > 3 else 10**6; jobs = {}
    for c in sorted(os.listdir(src)):
        v = c.split("-")[0]
        if v == "beetle" or not os.path.exists(f"{src}/{c}/e.key"): continue
        for sid, b in stands(open(f"{src}/{c}/e.key").read()):
            k = re.sub(r"(?m)^STAND\d+", "STAND", b)
            jobs.setdefault((v, k), (v, f"{out}/{c}-{sid}", b, open(f"{src}/{c}/e.tre").read()))
    jobs = list(jobs.values())[:n]; print(len(jobs), "different stands")
    with ThreadPoolExecutor(3) as ex: list(ex.map(one, jobs))
