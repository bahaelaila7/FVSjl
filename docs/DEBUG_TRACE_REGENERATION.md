# DEBUG text of regeneration and small trees

What a DEBUG card makes FVS write to the main report in REGENT, the small-tree height and diameter routines, and the establishment and
sprouting code, and what FVSjl writes. Counts are the WRITE statements under DEBUG to JOSTND, unit 16, JSTND2 (the same report) and JOREGT
(the regeneration report) in the Fortran sources the programs are built from; a file several variants link counts once. Total 1119, ported 1117.

Code: `src/io/debug_regen.jl` (REGENT and its helpers, ESTAB of the strp, ls and metric builds, ESNUTR, ESUCKR), `src/io/debug_estab.jl`
(ESTAB of IE EM KT CI: a transcription of estb/estab.f that runs beside the engine under DEBUG only), `src/io/debug_estab_ak.jl` and `tr && …`
lines in `src/variants/southeastalaska/establishment.jl` (ESTAB of AK).
Test: `test/integration/test_debug_trace_regeneration.jl`, cases in `test/fixtures/debug/regeneration/cases.txt`: 138 runs over the 24 variants,
four to nine for each. "Compared in" means that the whole main output of these runs is compared with FVS<v>_up, less the lines named below. The
statements the runs do not reach are listed after the table: they are ported from the source only.

| Routine | Files | Statements | Ported | Compared in | Not ported, why |
|---|---|---|---|---|---|
| REGENT | 23 files, wc/regent.f also in PN | 633 | 631 | all variants | ci/regent.f:1114, :1128: the branch TTVAR, species 13; CI sets TTVAR for other species only |
| SMHGDG | vwc/smhgdg.f (OP PN WC); DEBUG from REGENT, ESSUBH | 7 | 7 | OP PN WC | |
| SMHTGF | bm ca ci ec so tt ws, ca/smhtgf.f also in OC; DEBUG from REGENT | 13 | 13 | BM CA CI EC OC SO TT WS | |
| SMHTRG | kt/smhtrg.f; DEBUG from CRATET | 4 | 4 | KT, by hand | not in the test: the DEBUG name is CRATET, whose own text belongs to the base routines |
| HTGR5 | nc/htgr5.f; DEBUG from REGENT | 1 | 1 | NC | |
| ESTAB with ESPSUM | strp/estab.f (15 variants) 26, ls/estab.f (CS LS NE) 26, metric/strp/estab.f (BC ON) 26 | 78 | 78 | all of them | |
| ESTAB with ESPSUM | estb/estab.f (IE EM KT CI) | 60 | 60 | IE EM KT CI | |
| ESTAB with ESPSUM | ak/estab.f | 210 | 210 | AK | |
| ESTOCK, ESTPP, ESNSPE, ESADVH, ESXCSH | ak/; DEBUG from ESTAB | 5 | 5 | AK | the estb files of these names have no trace |
| ESSUBH | ak bm cs ec ls ne sn so wc (also OP PN) | 25 | 25 | all ten | |
| ESGENT | ak/, estb/, strp/esgent.f | 6 | 6 | all variants | |
| ESNUTR | ak/, estb/, strp/esnutr.f | 27 | 27 | all variants | |
| ESUCKR | estb/, strp/, metric/strp/esuckr.f | 32 | 32 | all variants with sprouting species (KT has none) | |
| ESCPRS | estb/, strp/escprs.f; DEBUG from ESTAB, ESNUTR | 2 | 2 | IE SN | |
| ESADDT | estb/, strp/esaddt.f | 4 | 4 | all variants | |
| ESIN | estb/, strp/, metric/strp/esin.f | 6 | 6 | all variants | |
| ESPLT2 | estb/, strp/esplt2.f | 6 | 6 | all variants | |

ESPSUM writes 2 statements in each ESTAB; they count with ESTAB. No DEBUG statement: ESBLKD, ESDLAY, ESETPR, ESFLTR, ESINIT, ESMSGS, ESPADV,
ESPREP, ESPSUB, ESPXCS, ESRANN, ESSPRT, ESTIME, ESTUMP.

### Ported, but not reached by the test

| Statement | When it is written |
|---|---|
| ak/estab.f:1293, :1591 "NO SPECIES SELECTED" | a random number above the sum of all species shares, which only rounding can give; not seen in any run |
| ls/regent.f:207 "HTI>=HTMAX" | LS, a small tree within 1 foot of the height limit |
| canada/on/regent.f:516 " NPLT=" | ON, small-tree height calibration; the test stands have no measured height growth |
| estb/esuckr.f:249, metric/strp/esuckr.f:248 "NO TREE RECORD CREATED" | fewer than 0.001 sprouts per acre; the same line of strp/esuckr.f is reached |
| kt/smhtrg.f, all 4 | see SMHTRG in the table |

28 more statements have no text of their own (a list of values after a heading, a line of a table). A search for their text cannot show that they
are reached; most follow directly on a heading that is.

Not ported, other files with a DBCHK name near this area:

| Routine | Statements | Why |
|---|---|---|
| RGNTSW (canada/on/rgntsw.f) | 4 | linked in ON, but nothing calls it (REGENT replaced it) |
| RCON (ie/rcon.f, em/rcon.f) | 7 | a table of the site constants of all growth models (DGCON, ATTEN, HTCON, RHCON, CRCON, H2COF, HDGCOF), set up by CRATET and GRINCR: with the base routines, see DEBUG_TRACE_BASE.md |
| writes to JOCALB in every regent.f | | the calibration statistics file, not the main report, and not under DEBUG |

The lines HTCALC, FINDAG and BALMOD write with the DEBUG of REGENT, ESSUBH or ESTAB belong to the growth routines (`dbg_htcalc`, `dbg_findag`,
`dbg_balmod`); the calls stand here and the test compares their lines too.

## Values live never sets

FVSjl writes the value given here; the test leaves them out, except the last two, which come out the same in every run.

| Where | Value | Live | FVSjl |
|---|---|---|---|
| esnutr.f, "CALLING ESTAB: IDT=" | IDT without a tally card | a leftover number | 0 |
| ak/essubh.f, "IN ESSUBH (1)" | N | a leftover number | 0 |
| ak/estab.f:1017, "LOOPING BY NTIMES" | ITPP of the first plot of a later tally | a leftover number | 0 |
| canada/on/regent.f, "HTMAX" | HTMAX of the first record ESTAB sends | a leftover number | 0 |
| ut/regent.f, calibration, format 9988 | J | the same number in each run | that number |
| cs, ls, ne/regent.f, last line of HTCALC | HTG1, and AGET in CS and NE, of the trees within a foot of HTMAX that come before the first tree with an age | a leftover number | 0 |
| kt/smhtrg.f, "XN=" | XN, BB, AA, DEN of a first species with fewer than three heights | 0 | 0 |

## Where live stops

With DEBUG ESSUBH the strict builds of CS LS NE OP OC PN WC stop with SIGFPE (exit code 136), because the trace prints values never set: HTG1 of
ESSUBH in ls/htcalc.f (CS LS NE), and ITRE(0) and PTBAA(ITRE(0)) in vwc/smhgdg.f:196, called with IT=0 (OP OC PN WC). The goldens of these
variants are made with the floating-point trap switched off. A PLANT card for species 0 stops live; FVSjl passes over it.
