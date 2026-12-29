# DEBUG text of the base routines

What a DEBUG card makes FVS write to the main report in the main program, the setup and density routines, crown change, mortality, cutting, the
structure and compression routines, the event monitor and the option processor, and what FVSjl writes. Counts are the WRITE statements to JOSTND
under DEBUG in the sources the programs are built from (comments left out); a file several variants link counts once.

Code: `src/io/debug_trace.jl` (the switch, the sections of a cycle), `debug_trace_base.jl`, `debug_trace_cratet.jl`, `debug_trace_crown.jl`,
`debug_trace_morts.jl`, `debug_trace_cuts.jl`, `debug_trace_event.jl`, `debug_trace_habtyp.jl`, and `dbg(s, "…")` lines in the engine.
Test: `test/integration/test_debug_trace_base.jl`; cases in `test/fixtures/debug/base/cases.txt`, goldens by `make_goldens.py` from FVS<v>_up.
"Compared" means: the whole report against FVS<v>_up, no differing line except those named below. "Test" = in the test, "by hand" = compared once
while the text was written.

## The switch

`DEBUG`, field 1 the cycle (blank or 0 = all), field 2 not blank = the names on the next record, field 3 the unit of the report. `NODEBUG` empties the
list. A routine asks DBCHK with its own name and ICYC; ICYC is 0 while the keywords are read, 1 from fvs.f:179 to CRATET, 0 again from fvs.f:213
to the first cycle. With `INITRE` in the list every card that is read is dumped (KEYDMP); the DATABASE, ECON, MPB, DFB, DFTM and WWPB blocks read their cards
with DEBUG off and are not dumped (dbsin.f:61). A second name decides for the blocks of ESTAB (ESIN), COVER (CVIN), the root disease model (RDIN),
blister rust (BRIN) and mistletoe (MISIN).

A run stopped with `--stoppoint` writes the text up to the stop, a run with `--restart` the text from there on. test_debug_stop.jl compares both with FVSsn_up and FVSie_up at the stop points. After the
restart FVS prints other values where its file does not hold the state (FVS_SOURCE_BUGS.md, "pg/putstd.f, getstd.f"); the test names each of them.

## Routines

| Routine | Files | Statements | Ported | Compared in | Not ported, why |
|---|---|---|---|---|---|
| MAIN | base/fvs.f | 6 | 6 | test, all variants | |
| TREGRO, GRINCR, GRADD | base/, canada/bc/grincr.f; name TREGRO | 64 | 64 | test, all variants; SETSITE in IE SN BC | |
| CRATET | 23 files | 191 | 191 | test, all variants | |
| SMHTRG | kt/smhtrg.f; caller CRATET | 4 | 4 | by hand, KT | |
| HTONT | canada/on/htont.f | 1 | 1 | test, ON | |
| DENSE, PTBAL | base/, metric/base, vbase/ | 17 | 17 | test, all variants | |
| SDICAL, SDICLS, CCCLS, RDCLS, RDCLS2, RDSLTR | vbase/sdical.f | 28 | 28 | test, all variants; CCCLS, RDCLS, RDCLS2 and RDSLTR in IE SN | |
| SDICHK, FORTYP, STKVAL | base/, metric/base, vbase/ | 28 | 28 | test, all variants | |
| CWIDTH | base/, metric/base | 18 | 18 | test, all variants; FIXCW in IE BC | |
| CROWN, DUBSCR | 24 + 17 files | 294 | 294 | test, all variants; ON 9030 against a repaired build | |
| BADIST | cr/badist.f; caller CROWN | 4 | 4 | test, CR | |
| MORTS | 21 files | 627 | 627 | test, all variants; FIXMORT in IE AK | EM, OP: live stops (undefined REAL), compared up to there |
| VARMRT, BMTMRT, TTMRT, UTMRT, NWCMRT, SCOMRT | 9 + 5 files | 225 | 225 | test, by the stand each variant has | |
| SEAMRT | ak/seamrt.f | 16 | 16 | test, AK | |
| MSBMRT | base/msbmrt.f; caller MORTS | 8 | 8 | test, IE SN | |
| SITSET | 24 files | 55 | 55 | test, all variants but OP | |
| HABTYP, ECOCLS | 18 files | 66 | 66 | test, the variants that have it | bm, ec: the LEAVING line after a parallel-code error (DEBUG has no value there) |
| RCON | ie/rcon.f, em/rcon.f | 14 | 14 | test, all variants; after a SETSITE in IE SN; READCORH and READCORR in IE BC; version 2 of BC | |
| MAICAL | 7 files | 13 | 13 | test, IE EM BM SO TT UT CR | |
| CUTS, CUTQFA | vbase/cuts.f, base/cutqfa.f | 72 | 72 | test, IE SN; THINPT, THINCC, THINRDEN and THINAUTO by hand | CUTSTK (cs/cutstk.f) asks DBCHK and writes nothing |
| COMPRS, COMCUP | base/ | 17 | 17 | test, IE SN | |
| SSTAGE, COVOLP | base/, metric/base | 30 | 30 | test, IE SN; the metric copy in BC ON | |
| FFERT | base/ffert.f | 4 | 4 | test, IE SN | |
| INTREE | base/intree.f | 6 | 6 | test, IE SN | |
| ORG_INTREE | vorganon/org_intree.f | 6 | 6 | test, OC | |
| UPDATE | base/update.f | 1 | 1 | test, all variants | |
| VOLKEY | base/volkey.f; caller VOLS | 1 | 1 | by hand | |
| EVMON | base/evmon.f | 14 | 14 | test, IE SN; statements 50, 60 and 70 in a landscape run against FVSppe (test_debug_trace_extensions.jl, ec_split) | |
| EVTSTV, EVPRED, EVLDX, OPEVAL, OPNEW, OPCACT | base/, metric/base, vbase/ | 36 | 36 | test, IE SN; the metric EVLDX in BC ON | |
| ALGCMP, EVCOMP | base/; caller OPNEWC, INITRE, ESIN | 5 | 5 | test, IE SN; expressions that do not compile in IE | |
| OPSAME | base/opsame.f | 8 | 8 | test, in a landscape run against FVSppe (ec_split) | |
| RGNTSW | canada/on/rgntsw.f | 3 | 0 | | linked in ON, nothing calls it |
| CLCWD | clim/bc/clcwd.f | 2 | 0 | | linked in BC, its only call (fmcrbout.f:269) is a comment |
| canada/on/cuts.f | | | | | not linked: ON is built with vbase/cuts.f |

The lines HTCALC, FINDAG and HTDBH write when SITSET and CRATET call them, and those of CLMAXDEN when SDICAL does, are compared in the same cases.
BALMOD, HTCALC, FINDAG, POTHTG, HTGR5, MIN (canada/bc) and OLDGRO write with the DEBUG of a growth or volume routine and are listed there.
INITRE, KEYRDR, FNDKEY, ALGEVL and ALGKEY have no statement of their own under DEBUG for JOSTND.

## Values live never sets

FVSjl writes the value given here; the test leaves them out.

| Where | Value | Live | FVSjl |
|---|---|---|---|
| sn/sitset.f:640, "VAR,IREGN,…,ERRFLAG=" | ERRFLAG | another number in every run | 0 |
| morts, "EQ I,XCHECK,…" before the first tree that sets it | XCHECK | a leftover number | the last one set |
| ak/morts.f FIXMORT lines without a card | KPOINT, KBIG, ITODO | leftover numbers | 0 |
| canada/bc/morts.f | the start value of ITODO | a leftover number | 0 |
| cuts.f:887, "RSTOCK,REMOVE,ICUT,CCCDIF,CCCLC1=" | CCCDIF | nothing ever sets it: live stops with SIGFPE at a THINSDI, THINCC, THINRDEN or THINPT card | 0, and goes on |
| cwidth.f, "ITODO,IDATE,IACTK,NP,PRM=" | PRM(5) | a leftover number, or SIGFPE | four numbers |
| op/sitset.f:164, "CALLING HTCALC SINDX,ISISP,AG,SI=" | SI | live stops with SIGFPE | 0, and goes on |

The programs FVS<v>_up trap undefined REAL values; one built without that goes on with whatever the memory holds.

## ALSOTRY

The programs FVS<v>_up stop with SIGSEGV at an ALSOTRY card (evtact.f:116), so the text of a stand with several activity groups was compared with
FVSppe, the landscape program of 2014, which has that fault repaired. It writes one line more, "IN EVMON: PPEATV=", and so does FVSjl in a landscape run.
IEVACT(IALNK,4:5) are places in an activity store of 2000 there and 4000 today; the test leaves them out. Where the alternatives of an event split a
stand, EVMON's lines are written for each branch in the order FVS tries them, also for those it gives up: FVSjl plans the branches first and runs the kept ones
afterwards, so it collects the text of the planning and leaves out the second writing (`DbgSections.skip`, `dbg_unmute!`).

In a run of single stands OPSAME adds the labels of a group it drops to the group it keeps; FVSjl does that for the text only.
