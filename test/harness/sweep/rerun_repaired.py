"""rerun_repaired.py <folder> ...: the runs of the repaired landscape program again, for the harvest policy cases of these folders."""
import os, sys
from concurrent.futures import ThreadPoolExecutor
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import landscape as L
def one(d):
    v = os.path.basename(d).split("-")[0]
    if v != "beetle": L.reference(d, "repaired", f"{L.REPAIRED}/FVSppe" if v == "ec" else f"{L.REPAIRED}/v/FVSpp{v}")
D = [f"{f}/{c}" for f in sys.argv[1:] for c in sorted(os.listdir(f)) if os.path.isdir(f"{f}/{c}")]
with ThreadPoolExecutor(4) as ex: list(ex.map(one, D))
print(len(D))
