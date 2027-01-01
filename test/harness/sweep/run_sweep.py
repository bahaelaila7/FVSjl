#!/usr/bin/env python3
"""run_sweep.py <folder> [--workers 4] [--blocks 10] [--first N] [--state]: runs the final sweep (docs/testing/FINAL_SWEEP.md).

First block 1 of every variant, so that each has been seen early, then the other blocks of one variant after another: a Julia process that stays with its variant compiles once. <folder>/<V>/<block> is made by compose.py when
its turn comes, and sweep.py runs it. The environment says which programs are compared (FVS_REPAIRED, FVS_INSECTS, FVSJL_ROOT; sweep.py).
 - A different case holds its variant after the block: <folder>/<V>/HOLD gets the block. The other variants go on. When the cause is settled, remove the file and start the program again: cases with a result are not repeated.
 - Every 30 minutes <folder>/state.txt gets the four classes of each variant and the extensions that acted. --state prints it now.
 - The file <folder>/STOP ends the run after the blocks that are running. --first N takes the first N cases of block 1 only (rehearsal)."""
import argparse, collections, json, os, subprocess, sys, threading, time
sys.dont_write_bytecode = True; HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE); import classes
VARIANTS = "SN LS CR NE OP ON CS IE BC KT EM CI AK BM CA EC NC OC PN SO TT UT WC WS".split()             # the largest first


def results(p): return {r["id"]: r for r in map(json.loads, open(p + "/results.jsonl"))} if os.path.exists(p + "/results.jsonl") else {}


def cases(p): return sum(1 for _ in open(p + "/cases.jsonl")) if os.path.exists(p + "/cases.jsonl") else 0


def finished(p): return cases(p) > 0 and len(results(p)) >= cases(p)


def turn(folder, v, blocks, first):
    """These blocks of a variant in one process, up to the first with a different case."""
    for b in blocks:
        p = f"{folder}/{v}/{b}"
        if not cases(p): subprocess.run([sys.executable, HERE + "/compose.py", v, p, "--blocks", str(b)] + (["--first", str(first)] if first else []), check=True, stdout=open(f"{folder}/{v}.log", "a"), stderr=subprocess.STDOUT)
    todo = [f"{folder}/{v}/{b}" for b in blocks if not finished(f"{folder}/{v}/{b}")]
    if todo: subprocess.run([sys.executable, HERE + "/sweep.py", *todo, "--hold", "--keep", "--free", "12"], stdout=open(f"{folder}/{v}.log", "a"), stderr=subprocess.STDOUT)
    for p in todo:
        bad = [i for i, r in results(p).items() if classes.classify(r) in ("different", "not read")]
        if bad or not finished(p): open(f"{folder}/{v}/HOLD", "w").write(f"{p}: {'not finished ' if not finished(p) else ''}{' '.join(bad)}\n"); return


def state(folder):
    out = [time.strftime("%F %H:%M")]; all_ = collections.Counter(); wants, acts = collections.Counter(), collections.Counter()
    for v in VARIANTS:
        n = collections.Counter(); blocks = sorted((int(b) for b in os.listdir(f"{folder}/{v}") if b.isdigit())) if os.path.isdir(f"{folder}/{v}") else []
        for b in blocks:
            for r in results(f"{folder}/{v}/{b}").values(): n[classes.classify(r)] += 1; n["refused card"] += bool(r.get("refused")); n["corrected only"] += r["state"] == "equal" and r.get("by") not in ("live", "insects"); wants.update((v, w) for w in r.get("wants", ())); acts.update((v, w) for w in r.get("acts", ()))
        all_ += n; hold = f"{folder}/{v}/HOLD"
        out.append(f"{v}: {sum(n[k] for k in classes.CLASSES)} of {sum(cases(f'{folder}/{v}/{b}') for b in blocks)} in {len(blocks)} blocks; " + ", ".join(f"{n[k]} {k}" for k in classes.CLASSES if n[k]) + f" ({n['corrected only']} equal to the corrected FVS only)" + ("   HELD " + open(hold).read().strip()[:200] if os.path.exists(hold) else ""))
    out.append("all: " + ", ".join(f"{all_[k]} {k}" for k in classes.CLASSES) + f"; {all_['refused card']} with a card that FVS ignores with an error (library)"); kinds = sorted({w for _, w in wants})
    out += [f"acting, {w}: " + " ".join(f"{v} {acts[v, w]}" for v in VARIANTS if wants[v, w]) for w in kinds]
    return "\n".join(out) + "\n"


if __name__ == "__main__":
    a = argparse.ArgumentParser(); a.add_argument("folder"); a.add_argument("--workers", type=int, default=4); a.add_argument("--blocks", type=int, default=10); a.add_argument("--first", type=int); a.add_argument("--state", action="store_true"); a = a.parse_args(); F = os.path.abspath(a.folder)
    if a.state: print(state(F)); raise SystemExit
    for v in VARIANTS: os.makedirs(f"{F}/{v}", exist_ok=True)
    turns = [(v, [1]) for v in VARIANTS] + ([(v, list(range(2, a.blocks + 1))) for v in VARIANTS] if a.blocks > 1 and not a.first else []); lock = threading.Lock(); busy = set()

    def worker():
        while not os.path.exists(F + "/STOP"):
            with lock:
                turns[:] = [t for t in turns if not os.path.exists(f"{F}/{t[0]}/HOLD") and not all(finished(f"{F}/{t[0]}/{b}") for b in t[1])]; t = next((t for t in turns if t[0] not in busy), None)
                if t: turns.remove(t); busy.add(t[0])
                elif not turns: return
            if not t: time.sleep(5); continue
            try: turn(F, *t, a.first)
            finally: busy.discard(t[0])
    w = [threading.Thread(target=worker) for _ in range(a.workers)]; last = time.time(); [x.start() for x in w]
    while any(x.is_alive() for x in w):
        time.sleep(5)
        if time.time() - last > 1800: open(F + "/state.txt", "w").write(state(F)); last = time.time()
    open(F + "/state.txt", "w").write(state(F)); print(state(F))
