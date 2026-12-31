# Stands of the sweep trial

Each case is a stand of the forest inventory with a random mix of keywords, on which the trial of the final sweep (December 2026) found a fault of FVSjl. The faults are corrected; the cases
keep them from coming back. `test/integration/test_sweep_trial.jl` runs them and compares every table and every output file.

| File | Content |
|---|---|
| `cases.tsv` | variant, reference and stop point of each case. Reference `live`: the unchanged FVS. `ref`: FVS with the corrections of `docs/patches`, built with `test/harness/sweep/reference`, where live FVS has a fault that one of them corrects, stops, or writes memory it never set |
| `<case>.key.in`, `<case>.<name>.in` | keyword file and other input files |
| `stands.db.gz` | the stands |
| `digests.sha256` | one line for each table and file: its SHA-256, without date, time, version and case number |
| `make_goldens.py` | writes the digests: `FVS_REPAIRED=<folder of the repaired programs> python3 make_goldens.py [cases]` |

To see what differs in a case, run it with `test/harness/sweep/sweep.py`. `SWEEP_TRIAL_CASES="^(IE|KT)-"` runs a part of the test.
