# DEBUG text of the extensions

What a DEBUG card makes FVS write to the main report in the extensions, and what FVSjl writes. Counts are the WRITE statements under DEBUG in the
Fortran sources that the programs are built from; a file that several variants link counts once. "Compared" means that the report was compared line by
line with the live program of that variant, with the names of these routines on the DEBUG card.

Test: `test/integration/test_debug_trace_extensions.jl`; keys, goldens and `make_goldens.py` in `test/fixtures/debug/extensions/`.

Notes for all tables:

- A name on the card also answers for the names at its end: `FMEVMON` for EVMON, `FMCUTS` for CUTS, `CLMORTS` for MORTS, `MISDGF` for DGF.
- Some routines ask for another name than their own: FMCFMD3 for `FMCFMD`; FMFMOV, DMSUM and BWEDEF, whose calls give a length that is too short,
  for `FMFMO`, `DMSU` and `BWEDE`.
- FVSjl runs some routines in another order than FVS or keeps only their results. Their text is then written by running the same functions on a copy
  of the stand in FVS's order (`tr_replay`, `src/io/debug_trace_ext.jl`); the projection does not change.
- Where FVS prints a variable that it never set, FVSjl prints 0 or the value named in the remark.
- Variants with their own copies of fire routines, compared one by one: all of them (FMCBA, FMCFMD, FMCROW, FMMOIS,
  FMSFALL, FMR6FALL, FMR6HTLS, FMR6SDCY, FMDOUT, FMFOUT, FMCONS, FMPOFL, FMTRET, FMSNAG).

| Area | Statements | Ported |
|---|---|---|
| Fire and fuels | 386 | 386 |
| SVS | 102 | 102 |
| Root disease | 169 | 168 |
| Dwarf mistletoe | 72 | 49 |
| COVER | 57 | 57 |
| Climate-FVS | 33 | 31 |
| Insects | 242 | 207 |
| Blister rust | 110 | 110 |
| Database output | 1 | 0 |
| Landscape runs (PDEBUG) | 96 | 71 |
| Westwide Pine Beetle | 83 | 83 |
| All | 1351 | 1264 |

## Fire and fuels

Code: `src/io/debug_trace_fire.jl`, called from `src/engine/fire/`.

| Routine | Sources | Statements | Ported | Compared in | Remarks; not ported, why |
|---|---|---|---|---|---|
| FMBURN | canada/fire/bc, fire/vbase | 10 | 10 | the variants listed above |  |
| FMCADD | fire/base | 5 | 5 | IE SN |  |
| FMCANC | canada/fire/bc | 5 | 5 | BC |  |
| FMCBA | 23 files | 46 | 46 | the variants listed above |  |
| FMCBIO | fire/base | 1 | 1 | IE SN |  |
| FMCFIM | canada/fire/bc | 1 | 1 | BC | the shared BC program stops at the echo of USECFIM; compared with FVSbc_cfim (test/fixtures/cfim) |
| FMCFIR | fire/base | 13 | 13 | IE SN |  |
| FMCFMD | 18 files | 63 | 63 | the variants listed above |  |
| FMCFMD2 | fire/vbase | 9 | 9 | IE SN | the name of FMCFMD3 is `FMCFMD` |
| FMCHRVOUT | fire/base | 2 | 2 | IE SN |  |
| FMCMPR | fire/base | 1 | 1 | IE | written before the records of the classes are merged (COMPRESS) |
| FMCONS | canada/fire/bc, fire/ie, fire/so | 8 | 8 | BC CS IE LS NE ON PN SN SO WC | called by FMTRET (PILEBURN), PSMOKE is never set: FVS prints 0.0000 in IE and 273.1219 in SN, FVSjl 0 |
| FMCRBOUT | fire/base | 2 | 2 | IE SN |  |
| FMCROW | 24 files | 55 | 55 | the variants listed above |  |
| FMCROWE | fire/vbase | 7 | 7 | IE SN |  |
| FMCWD | fire/base | 8 | 8 | IE SN |  |
| FMDOUT | canada/on, fire/base, metric/fire/base | 18 | 18 | the variants listed above |  |
| FMDYN | fire/base | 1 | 1 | IE SN |  |
| FMEFF | fire/vbase | 4 | 4 | the variants listed above |  |
| FMEVMON | fire/base | 18 | 18 | IE SN | DBCHK name of FMEVTBM: FMEVMON. :626-:628 (TREEBIO with a salvaged snag) stop FVS with a run-time error; FVSjl writes the lines and goes on, not compared |
| FMFINT | fire/base | 19 | 19 | IE SN |  |
| FMFOUT | fire/vbase, metric/fire/vbase | 8 | 8 | the variants listed above |  |
| FMGFMV | fire/base | 2 | 2 | IE SN | the DBCHK of cycle 1 answers in every cycle |
| FMKILL | fire/base | 4 | 4 | IE SN |  |
| FMMAIN | fire/base | 4 | 4 | IE SN |  |
| FMMOIS | 6 files | 6 | 6 | the variants listed above |  |
| FMPHOTOCODE | fire/base | 3 | 3 | IE SN |  |
| FMPHOTOVAL | fire/base | 4 | 4 | IE SN |  |
| FMPOCR | fire/vbase | 7 | 7 | IE SN |  |
| FMPOFL | fire/vbase, metric/fire/vbase | 8 | 8 | the variants listed above |  |
| FMPRUN | fire/base | 2 | 2 | IE SN |  |
| FMR6FALL | fire/vbase | 3 | 3 | the variants listed above |  |
| FMR6HTLS | fire/vbase | 2 | 2 | the variants listed above |  |
| FMR6SDCY | fire/vbase | 2 | 2 | the variants listed above |  |
| FMSADD | fire/base | 3 | 3 | IE SN |  |
| FMSALV | fire/base | 1 | 1 | IE SN | FMSALV turns DEBUG off at :105 |
| FMSCRO | fire/base | 2 | 2 | IE SN |  |
| FMSCUT | fire/base | 2 | 2 | IE SN |  |
| FMSDIT | fire/base | 1 | 1 | IE SN |  |
| FMSFALL | fire/pn, fire/so | 5 | 5 | the variants listed above |  |
| FMSNAG | fire/vbase | 3 | 3 | the variants listed above |  |
| FMSOILHEAT | fire/vbase | 2 | 2 | IE SN |  |
| FMSOUT | fire/base, metric/fire/base | 4 | 4 | IE SN |  |
| FMSSEE | fire/base | 1 | 1 | IE SN | DEBUG comes from the caller |
| FMSVOL | canada/fire/bc, fire/base | 2 | 2 | all with FMDOUT | DEBUG comes from the caller |
| FMSVOUT | fire/base | 3 | 3 | IE SN |  |
| FMSVSYNC | fire/base | 3 | 3 | IE SN |  |
| FMTRET | fire/base | 3 | 3 | BC CS IE LS NE ON PN SN SO WC | FMFMOV asks DBCHK for `FMFMO` |

## SVS

Code: `src/io/debug_trace_svs.jl`, `src/engine/svs.jl`.

| Routine | Sources | Statements | Ported | Compared in | Remarks; not ported, why |
|---|---|---|---|---|---|
| SVCWD | base | 10 | 10 | IE SN BC ON |  |
| SVESTB | base | 21 | 21 | IE SN BC ON | :252 (too many objects): not reached by the cases, not compared |
| SVOUT | vbase | 15 | 15 | IE SN BC ON | :105, :791: not reached by the cases, not compared |
| SVRMOV | base | 18 | 18 | IE SN BC ON |  |
| SVSALV | base | 11 | 11 | IE SN BC ON | :97, :327: not reached by the cases, not compared |
| SVSNAD | base | 21 | 21 | IE SN BC ON | :535, :551, :607, :812: not reached by the cases, not compared |
| SVSNAGE | base | 4 | 4 | IE SN | :430 prints FALRATE before it is set and FVS may stop with a floating point exception; compared up to there |
| SVSTART | vbase | 2 | 2 | IE SN BC ON |  |

## Root disease

Code: `src/io/debug_trace_rd.jl`, `src/engine/root_disease.jl`.

| Routine | Sources | Statements | Ported | Compared in | Remarks; not ported, why |
|---|---|---|---|---|---|
| RDAREA | rd | 5 | 5 | IE |  |
| RDBB1 | rd | 5 | 5 | IE |  |
| RDBBDO | rd | 5 | 5 | IE |  |
| RDCENT | rd | 7 | 7 | IE |  |
| RDCNTL | rd | 13 | 13 | TT | FVS stops in :351 (I2 for a real), so :381 and :391 are not compared |
| RDCSD | rd | 10 | 10 | IE | PAREA(0), ASD and SDIVAL without trees: read before they are set; FVSjl prints 0 |
| RDDAM | rd | 8 | 8 | IE |  |
| RDEND | rd | 1 | 1 | IE |  |
| RDINF | rd | 1 | 1 | IE |  |
| RDINOC | rd | 5 | 5 | IE |  |
| RDINSD | rd | 6 | 6 | IE |  |
| RDMN1 | rd | 2 | 2 | IE |  |
| RDMN2 | rd | 1 | 1 | IE |  |
| RDMORT | rd | 14 | 14 | IE |  |
| RDPR | rd | 3 | 3 | IE |  |
| RDPRIN | rd | 1 | 1 | IE |  |
| RDRATE | rd | 6 | 6 | IE |  |
| RDRDEL | rd | 6 | 6 | IE |  |
| RDSETP | rd | 18 | 17 | IE TT | :355 cannot be reached (PAREA = SAREA takes the branch before) |
| RDSHRK | rd | 5 | 5 | IE |  |
| RDSLP | rd | 3 | 3 | IE |  |
| RDSPOR | rd | 11 | 11 | IE |  |
| RDSPRD | rd | 6 | 6 | IE |  |
| RDSPUP | rd | 12 | 12 | IE | |
| RDSTP | rd | 4 | 4 | IE |  |
| RDSTR | rd | 5 | 5 | IE |  |
| RDTDEL | rd | 2 | 2 | IE |  |
| RDTREG | rd | 3 | 3 | IE |  |
| RDZERO | rd | 1 | 1 | IE |  |

## Dwarf mistletoe

Code: `src/io/debug_trace_mist.jl`, `src/variants/britishcolumbia/newspred.jl`.

| Routine | Sources | Statements | Ported | Compared in | Remarks; not ported, why |
|---|---|---|---|---|---|
| DMCW | canada/newmist | 3 | 2 | BC | the NOTREES line cannot be reached (mistoe.f:193 returns before) |
| DMCYCL | canada/newmist | 8 | 8 | BC |  |
| DMSHAP | canada/newmist | 3 | 2 | BC | the NOTREES line cannot be reached (mistoe.f:193 returns before) |
| DMSUM | canada/newmist | 3 | 2 | BC | the name is `DMSU`; the NOTREES line cannot be reached (mistoe.f:193 returns before) |
| MISCNT | mistoe | 2 | 2 | IE CI CR |  |
| MISCPF | mistoe | 4 | 4 | IE CI CR |  |
| MISDAM | canada/newmist, mistoe | 2 | 2 | IE CI CR |  |
| MISDGF | mistoe | 2 | 2 | IE CI CR BC | a card `MISDGF` also answers for DGF |
| MISHGF | mistoe | 2 | 2 | IE CI CR |  |
| MISIN | metric/newmist, mistoe | 4 | 4 | IE CI CR BM BC | ITYPE before a stand record: not compared |
| MISINF | mistoe | 2 | 2 | IE CI CR |  |
| MISMRT | mistoe | 2 | 2 | IE CI CR |  |
| MISPRT | metric/newmist, mistoe | 6 | 6 | IE CI CR |  |
| MISPUTZ | canada/newmist | 3 | 3 | BC |  |
| MISRAN | mistoe | 2 | 2 | IE CI CR |  |
| MISTOE | canada/newmist, mistoe | 4 | 4 | IE CI CR |  |
| MISINT | mistoe/misint*.f | 20 | 0 | - | called before the first keyword is read (INITRE), when no DEBUG card can be known |

## COVER

Code: `src/io/debug_trace_cover.jl`.

| Routine | Sources | Statements | Ported | Compared in | Remarks; not ported, why |
|---|---|---|---|---|---|
| CVBCAL | covr | 9 | 9 | IE |  |
| CVBROW | vcovr | 5 | 5 | IE | PCTEST and VTEST (:539) are never set outside the call after a thinning: FVS stops with a floating point exception in cycle 1. FVSjl prints 0.00. Compared with a private build that sets both to 0 |
| CVCBMS | vcovr | 3 | 3 | IE |  |
| CVCLAS | covr | 19 | 19 | IE |  |
| CVCNOP | covr | 5 | 5 | IE |  |
| CVCW | covr | 3 | 3 | IE |  |
| CVIN | covr | 1 | 1 | IE |  |
| CVSCON | covr | 5 | 5 | IE |  |
| CVSHAP | vcovr | 3 | 3 | IE |  |
| CVSUM | covr | 4 | 4 | IE |  |

## Climate-FVS

Code: `src/io/debug_trace_clim.jl`.

| Routine | Sources | Statements | Ported | Compared in | Remarks; not ported, why |
|---|---|---|---|---|---|
| CLAUESTB | clim/base, metric/clim | 16 | 16 | IE |  |
| CLCWD | clim/bc | 2 | 0 | - | nothing calls CLCWD: 2 statements |
| CLGMULT | clim/base | 6 | 6 | IE |  |
| CLMAXDEN | clim/base | 2 | 2 | IE | the lines FVSjl writes belong to its own calls of SDICAL; FVS calls SDICAL at more places, whose lines come with SDICAL (last section but one) |
| CLMORTS | clim/base | 7 | 7 | IE | a card `CLMORTS` also answers for MORTS |

## Insects

FVS links these models in no variant; the reference is a build with them (`test/fixtures/insects_repaired/build_reference.sh`). The beetles and the
tussock moth write their text after `DEBUG` in their own block, the budworm after the base DEBUG card.

| Model | Sources | Statements | Ported | Compared in | Remarks; not ported, why |
|---|---|---|---|---|---|
| Douglas-fir beetle | dfb/ | 23 | 23 | IE | |
| Mountain pine beetle | lpmpb/ | 31 | 31 | IE | with DEBUG the program stops in GENRPT after the last table (`Sequential READ or WRITE not allowed after EOF marker`); FVSjl goes on |
| Tussock moth | dftm/ | 20 | 20 | IE | |
| Budworm: BWECUP BWEDAM BWEDEF BWEDR BWEIN BWELIT BWEOB BWEPDM BWESIT BWEWEA | wsbwe/ | 133 | 133 | EM | BWESIT prints the whole arrays WK3 and WK4; FVSjl prints the part that the routine sets |
| BWEINT | wsbwe/bweint.f | 3 | 0 | - | called before the first keyword is read |
| BWEPPGT, BWEPPPT | wsbwe/ | 32 | 0 | - | records of the landscape program's direct access file, under its own DEBUG; no program links them together with today's budworm |

## Blister rust

FVS links the model in no variant; the reference is a build with it (`test/fixtures/brust/build_oracle.sh`). Code: `src/engine/wpbr.jl`,
`src/io/debug_trace_ins.jl`.

| Routine | Sources | Statements | Ported | Compared in | Remarks; not ported, why |
|---|---|---|---|---|---|
| BRCANK BRCDEL BRCGRO BRCINI BRCMPR BRCRED BRCREM BRCSTA BRECAN BRESTB BRGI BRIBA BRIBES BRICAL BRPR BRSETP BRSOR BRSTAT BRSTYP BRTARG BRTDEL BRTREG BRTRIP BRTSTA I4PSRT | wpbr/ | 104 | 104 | IE | |
| BRIN | wpbr/brin.f | 6 | 6 | IE | the first of them stops FVS (brin.f:104, a format error); compared with a build that has the format repaired (docs/FVS_SOURCE_BUGS.md, `wpbr/brin.f:104`) |

## ECON and database output

These have no text under DEBUG but one line: DBSTREESIN (dbsqlite/dbstreesin.f:36). It gets DEBUG from INTREE and is written with INTREE's text, which
belongs to the base routines.

## Landscape runs

`DEBUG` among the landscape keywords (PDEBUG, 96 statements). Reference: the landscape program of 2014 (`test/fixtures/ppe/land`). Code:
`src/io/debug_trace_ppe.jl` and `src/engine/ppe_*.jl`.

| Routine | Statements | Remarks |
|---|---|---|
| BYGRPS CMADDS EVAGRP GRCEND GRSTND INSTND LDAREA MSTIME PPARPS PPCVUT PPEVMI PPINTR PPLDEV PPMAIN PPWEIG RPTWTR SCHED SNDTBS STOPRT WRTHST YIELDS | 71 | ported |
| CHDSTH CHSTSH DSTASH ECNGET ECNPUT GETPRT GETSTD MSTRGT MSTRPT PPAUSE PPEGET PUTSTD SPARLS STASH | 25 | not ported: record numbers of the direct access files, which FVSjl does not have |

PPARPS prints 0 for the record numbers of the keyword file (ISNKEY). EVAGRP's IEVACT numbers count down from the size of the activity table, 2000 in
2014 and 4000 today; FVSjl follows today's.

`DEBUG` in a BMPPIN block (Westwide Pine Beetle, 80 statements, and two lines under the base DEBUG card; reference FVSppbmp, `test/fixtures/wwpb_ppin`). Code: `src/engine/wwpb_ppe_drv.jl`.

| Routine | Statements | Remarks |
|---|---|---|
| BMAGDW BMATCT BMCBET BMCBKP BMCGRF BMCNUM BMCSPT BMCWIN BMDFOL BMDRGT BMDRV BMFIRE BMFMRT BMIPS BMISTD BMKILL BMLITE BMMORT BMOBB BMOUT BMPHER BMPSTC BMQMRT BMSALV BMSANI BMSDIT BMSETP BMSMGT | 80 | ported. LNEAR in BMSETP is always F: SPNBEX gets a count that nothing sets |
| BMDAM | 1 | ported; the base DEBUG card of a stand |
| BMINIT | 2 | ported. Written at the first BMPPIN block when the stand read last has a DEBUG card for it; a block before the first stand writes nothing |

In a landscape run each stand keeps its own DEBUG cards (putstd.f, chput.f), and reading a stand starts without those of the stand before (GRINIT calls DBINIT).

BMSDIT's basal areas can differ from the program of 2014 in the last digit (bm_wwpb_3). SDICAL of 2014 adds up the trees in record order, today's by species (vbase/sdical.f,
`I=IND1(II)`), and the maximum SDI is then another in the last bit, and so the mortality. FVSjl follows today's; with the order of 2014 it gives the numbers of 2014.

## CLMAXDEN together with SDICAL

SDICAL calls CLMAXDEN at every place where FVS works out the maximum SDI. FVSjl calls it less often. The text of SDICAL and the calls belong to the
density routines: their trace (`dbg_sdical!`) has to call `clim_sdical_xmax` with `_mrep(s).e[:tr_sdical] = true` around it, and must not return
early when only `CLMAXDEN` is on the card. Until then FVSjl writes the lines of its own calls.

## Changes to results

Found while the text was compared, each checked against live:

- Blister rust: HT**5 in the target area of small trees (brstar.f:34) is HT * HT**4; the expected cankers differed in the last digits.
- SVS: the snags drawn for dead trees by regeneration used an undefined cycle number; ILYEAR is set only when there are objects (svout.f:388).
- SVMORT gets the cycle's own PROB, not the survivors plus the mortality, which can differ in the last bit.
- COVER sums the trees by species as DENSE does (TPROB, OLDTPA).
- Fire: SSIGMA of a fuel model with several classes (fmfint.f:427, :513); small trees under 1 inch have no volume in CS, LS and NE (volinit.f:168).
- Root disease: RDINOC and RDINSD follow the order and the conditions of rdtreg.f:76-95 and rdinsd.f:184.
- Event monitor: TREEBIO counts salvaged snags.
- Fire, CR TT UT: the understory of the fuel model choice is what is lower than half the mean height of the 40 tallest trees (fire/vut/fmcfmd.f:166-182), not of the 40 thickest.
- Fire, CR EC SO TT UT: the structure class after a fire is taken with the trees per acre from before it (sstage.f:476).
- Fire, KT: the merchantable volume of salvaged snags with a lost top follows kt/cftopk.f; the harvested carbon was up to 20 percent low.
