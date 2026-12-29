# The Parallel Processing Extension (PPE) in FVSjl: checklist

PPE is the landscape module of FVS: many stands are projected side by side, one master cycle at a time, and may
influence each other (shared harvest targets, neighbours, bark beetles). FVS deleted it after 2014 (last source: the
parent of commit bc6e2377 of ForestVegetationSimulator). The reference programs are `/workspace/.ppework/FVSppe`
(East Cascades, 2014) and a copy of it with the deleted routine `fmpphv.f` put back.

FVSjl keeps one `StandState` per stand in memory. The part of PPE that moves stands between the common blocks and
direct access files is therefore not needed. "Not needed" in the tables always means this, and nothing else.

## Master keywords (ppin.f)

| Keyword | What it does | FVSjl | Test |
|---|---|---|---|
| REWIND | rewind a data set | `ppe_keywords.jl` `_ppk("REWIND")` | test_ppe_landscape_runs: t1 |
| ADDSTAND | read one stand; field 1 = number of automatic replications | `ppe_begin!`, `ppe_pparps!` | test_ppe_landscape_runs: all; replications q3 |
| DEBUG / NODEBUG | PPE debug text on / off; field 1 = unit of the report | `ppe_keywords.jl` `_ppk("DEBUG")` | test_ppe_landscape_runs: q9; the trace: test_debug_trace_extensions |
| PROJECT | run the master cycles | `ppe_main!` | test_ppe_landscape_runs: all |
| MSTRINT | length of a master cycle or of all | `ppe_keywords.jl` `_ppk("MSTRINT")` | test_ppe_landscape_runs: all |
| MSTRCYCS | number of master cycles | `ppe_keywords.jl` `_ppk("MSTRCYCS")` | test_ppe_landscape_runs: all |
| STARTYR | first year of the master schedule | `ppe_keywords.jl` `_ppk("STARTYR")` | test_ppe_landscape_runs: all |
| ENDFILE | write an end of file mark | `ppe_keywords.jl` `_ppk("ENDFILE")` | test_ppe_landscape_runs: t1 |
| READHIST | read a simulation history file | `ppe_histrd!` | test_ppe_landscape_runs: q2 |
| SELISN / SELSTAND / SELMGMID | select stands for output by internal number, stand id, management id | `ppe_keywords.jl` `_ppk("SELISN")` | test_ppe_landscape_runs: q2, q9 |
| SELSPLAB / SELMSPLB | select stands by stand policy label / multistand policy label | `ppe_keywords.jl` `_ppk("SELSPLAB")` | test_ppe_landscape_runs: q2 |
| NOSELECT | clear the selections | `ppe_keywords.jl` `_ppk("NOSELECT")` | test_ppe_landscape_runs: q2 |
| NEWEIGHT | new branch weight of a stand | `ppe_keywords.jl` `_ppk("NEWEIGHT")` | test_ppe_landscape_runs: q2, q9 |
| COMPID | identifier of the composite tables | `ppe_keywords.jl` `_ppk("COMPID")` | test_ppe_landscape_runs: q2 |
| COMPOSIT / NOCOMPOS | composite yield tables on / off | `ppe_keywords.jl` `_ppk("COMPOSIT")` | test_ppe_landscape_runs: q2 |
| SUMMARY / NOSUM | stand summary tables on / off | `ppe_keywords.jl` `_ppk("SUMMARY")` | test_ppe_landscape_runs: q2 |
| COPYSUM / NOCOPSUM | copy the summary tables without headings | `ppe_keywords.jl` `_ppk("COPYSUM")` | test_ppe_landscape_runs: q2, beetle cases |
| ACTSUM / NOACTSUM | activity summaries on / off | `ppe_keywords.jl` `_ppk("ACTSUM")` | test_ppe_landscape_runs: q2 |
| STNDTABS | print the stand tables | `ppe_sndtbs!` | test_ppe_landscape_runs: q1, q9 |
| YIELDS | print summaries, activities, composites | `ppe_yields!` | test_ppe_landscape_runs: all |
| SNDCMP / NOSNDCMP | stand composition tables on / off | `ppe_keywords.jl` `_ppk("SNDCMP")` | test_ppe_landscape_runs: q1, t1 |
| SMPTRE / NOSMPTRE | sample tree tables on / off | `ppe_keywords.jl` `_ppk("SMPTRE")` | test_ppe_landscape_runs: q1, t1 |
| CVOUTPUT | print the COVER tables | `ppe_cvout!` | test_ppe_landscape_runs: t1 |
| MXCLRCUT | limit of contiguous clear cuts | `ppe_keywords.jl` `_ppk("MXCLRCUT")` | test_ppe_landscape_runs: p7, q9 |
| PPSINIT | start over with the PPE defaults | `ppinit!` | test_ppe_landscape_runs: t1 |
| INTERACT | a master cycle in which stands interact (mode 2) | `ppe_keywords.jl` `_ppk("INTERACT")` | test_ppe_landscape_runs: q5, beetle cases |
| PAUSE | save everything and stop, now or after a master cycle | `ppause!` | test_ppe_landscape_runs: q8, q9 |
| RESTORE | continue a paused run | `ppeget!` | test_ppe_landscape_runs: q8b |
| NBDENEFF | density of the neighbours acts on growth | `ppe_hvdnsl!`, `ppe_dds`, `ppe_regt_*` | test_ppe_landscape_runs: p8, v_kt_n, v_so_n, v_ie_n, v_bm_n, ci_neighbours |
| MSPOLICY | multistand harvest policy | `ppe_hvin!` | test_ppe_landscape_runs: p1-p5, p7, p8, q1, q6, q7 |
| EXACT / NOTEXACT | split stands to reach the target exactly | `ppe_keywords.jl` `_ppk("EXACT")` | test_ppe_landscape_runs: q9, p2 |
| DEFCCUT | definition of a clear cut | `ppe_keywords.jl` `_ppk("DEFCCUT")` | test_ppe_landscape_runs: p7 |
| WSBWALL | multistand budworm | `ppe_keywords.jl` `_ppk("WSBWALL")` | test_ppe_landscape_runs: t2 |
| TMPLINIT / TEMPLATE | start / stop using the first stand's options as a template | `ppe_template_store!`, `ppe_template_merge!` | test_ppe_landscape_runs: q4, t2 |
| AREALOCS | stand sizes and locations | `splard!` | test_ppe_landscape_runs: p7 |
| NEIGHBOR | neighbour lists | `spnbrd!` | test_ppe_landscape_runs: p7 |
| OPEN / CLOSE | open or close a data set | `ppe_keywords.jl` `_ppk("OPEN")` | test_ppe_landscape_runs: q2, t1, t3 |
| AUTOID / NOAUTOID | management ids made automatically | `ppe_keywords.jl` `_ppk("AUTOID")` | test_ppe_landscape_runs: q3, t1 |
| BYSTAND / BYMGMID / BYSPLAB / BYMSPLB / NOBYGRP | grouping of the YIELDS output | `ppe_keywords.jl` `_ppk("BYSTAND")` | test_ppe_landscape_runs: q2, q3 |
| COPYCOMP / NOCOPCMP | copy the composite tables | `ppe_keywords.jl` `_ppk("COPYCOMP")` | test_ppe_landscape_runs: q2 |
| LABWTS / NOLABWTS / LABWTSID | labels and weights file | `ppe_keywords.jl` `_ppk("LABWTS")` | test_ppe_landscape_runs: q2 |
| RDACCESS | road distance file | `sprdrd!` | test_ppe_landscape_runs: p8, q9 |
| CMUNIT / NOCMUNIT | stands with the same management id are cut together | `ppe_keywords.jl` `_ppk("CMUNIT")` | test_ppe_landscape_runs: p8, t1 |
| LDMGMTID | read new management ids | `ppe_keywords.jl` `_ppk("LDMGMTID")` | test_ppe_landscape_runs: q2 |
| COMMENT | comment block | `ppe_keywords.jl` `_ppk("COMMENT")` | test_ppe_landscape_runs: q9, t1, t3 |
| ADDFILE | read keywords from another data set | `ppe_keywords.jl` `_ppk("ADDFILE")` | test_ppe_landscape_runs: t3 |
| BMPPIN | pine beetle landscape options (bmppin.f) | `wwpb_ppin.jl`, `bmppin!` | test_ppe_beetle_runs; test_wwpb_ppin |
| SYSTEM | run a system command | `ppe_system` | test_ppe_landscape_runs: t1 |

## Policy options (hvin.f, records after MSPOLICY)

| Option | What it does | FVSjl | Test |
|---|---|---|---|
| fields of MSPOLICY | policy number, report, old target form, hierarchy, debug, machine readable output, external selection | `ppe_hvin!` | test_ppe_landscape_runs: p1-p8, q1, q6, q7 |
| MSPLABEL | label set of the policy | `ppe_hvin!`, `ppe_hvalid!` | test_ppe_landscape_runs: p1, p2, p4 |
| TARGET | target expression or number | `ppe_hvin!`, `_ppe_eval` | test_ppe_landscape_runs: p1-p4; p9 (the landscape's averages) |
| PRIORITY | priority expression | `ppe_hvin!`, `_ppe_eval` | test_ppe_landscape_runs: p1-p4 |
| CREDIT (UNITS) | credit expression | `ppe_hvin!`, `_ppe_eval` | test_ppe_landscape_runs: p1-p4; m2 (depends on SELECTED) |
| END | end of the block | `ppe_hvin!` | test_ppe_landscape_runs: p1 |

## Routines

### Driver, schedule, stand list

| Routine | What it does | FVSjl | Test |
|---|---|---|---|
| ppmain | main program: read, project, report | `ppe_main!`, `ppe_master_cycle!`, `run_landscape` | test_ppe_landscape_runs: all |
| ppinit, ppeblk, ppeprm | defaults | `ppinit!`, `PpeRun` | test_ppe_landscape_runs: all |
| ppin | master keyword reader | `ppin!` | test_ppe_landscape_runs: all |
| ppmclk | master clock | `ppe_main!` | test_ppe_landscape_runs: all |
| instnd, sched, inscyc | cycle years of a stand from the master schedule | `ppe_instnd!`, `ppe_schedule!`, `ppe_sched2!`, `ppe_inscyc!` | test_ppe_landscape_runs: p6, q5, q10 |
| mstime | master schedule from the first stand | `ppe_mstime!` | test_ppe_landscape_runs: all |
| grstnd | advance a stand to a year | `ppe_grstnd!` | test_ppe_landscape_runs: all |
| grcend | end of a stand cycle | `ppe_cycle!` | test_ppe_landscape_runs: all |
| groend | end of a stand | `ppe_groend!` | test_ppe_landscape_runs: all |
| alinit | start of the projection | `ppe_begin!` | test_ppe_landscape_runs: all |
| alstd1 | work for all stands before a master cycle | `ppe_phase1!` | test_ppe_landscape_runs: q5; test_ppe_beetle_runs |
| alstd2 | work for all stands between the two phases | `ppe_interact!` | test_ppe_landscape_runs: q5; test_ppe_beetle_runs |
| ppintr | mode of a stand in this cycle | `ppe_mode!` | test_ppe_landscape_runs: q5; test_ppe_beetle_runs |
| ldarea | stand areas from AREALOCS | `ppe_ldarea!` | test_ppe_landscape_runs: p7 |
| ldsum | one row of the summary | `ppe_rows` | test_ppe_landscape_runs: all |
| pparps | automatic replications | `ppe_pparps!`, `ppe_copy_stand` | test_ppe_landscape_runs: q3 |
| ppauid | automatic management ids | `ppauid!` | test_ppe_landscape_runs: q3 |
| ppisn, srtisn, c11srt | internal stand numbers and their order | `ppe_sort!`, `_bycisn` | test_ppe_landscape_runs: q9, q10 |
| pperrp | error messages 1-16 | `pperrp!` | test_ppe_landscape_runs: q8b, q9 (errors 7 and 8 and warnings; not every number has a case) |
| ppeatv | "is PPE linked" | `ppe_link(s) !== nothing` | test_ppe_landscape_runs: all |
| ppkey | PPE activities in the keyword table | `_ppe_carry` of `keyword_dispatch.jl` (PPE activities accepted in a stand) | test_ppe_landscape_runs: q5; test_ppe_beetle_runs |
| mstrit, mstrpt, mstrgt | option template | `mstrit!`, `ppe_template_store!`, `ppe_template_load!`, `ppe_template_merge!` | test_ppe_landscape_runs: q4, t2 |
| ppause, ppeget | pause and restore | `ppause!`, `ppeget!` (file format of FVSjl) | test_ppe_landscape_runs: q8, q8b |
| ppecyc | CYCLEAT allowed (always yes) | always allowed | test_ppe_landscape_runs: q5 |
| fndkey, keyopn users | keyword search and OPEN | `_ppk`, `ppe_unit` | test_ppe_landscape_runs: q2, t1, t3 |
| ppweig | weight of a stand | `ppweig` | test_ppe_landscape_runs: q3, p5 |

### Event monitor

| Routine | What it does | FVSjl | Test |
|---|---|---|---|
| ppevmi | stand splits at an event with alternatives | `ppevmi!` | test_ppe_landscape_runs: p5, q9, q10, r1, r2 |
| evagrp | apply an alternative | `_ppe_evagrp!` | test_ppe_landscape_runs: q9, q10 |
| lbrnls | labels of the branches | `_ppe_lbrnls` | test_ppe_landscape_runs: q10 |
| ppldev | variables BRCHWT, STNDAREA, RDACCESS, STARTYR, STANDWT, NODES | `ppe_ldev!` | test_ppe_landscape_runs: p8, q9 |
| ppldx | policy variables in expressions | `ppe_ldx` | test_ppe_landscape_runs: p1-p4, q1; p9, last testset |
| add1 | next letter/number of an internal stand number | `ppe_add1` | test_ppe_add1; test_ppe_landscape_runs: q10 |

### Output

| Routine | What it does | FVSjl | Test |
|---|---|---|---|
| yields | YIELDS keyword | `ppe_yields!` | test_ppe_landscape_runs: all |
| cmadds | sum of a composite | `ppe_cmadds!` | test_ppe_landscape_runs: all; test_ppe_composite_oracle |
| cmprt2 | composite table | `ppe_cmprt` | test_ppe_landscape_runs: all; test_ppe_composite_oracle |
| bygrps | groups | `ppe_bygrps` | test_ppe_landscape_runs: q2, q3 |
| ppclop | close a group | `ppe_close_heading!` | test_ppe_landscape_runs: all |
| pplabs | labels in the report | `ppe_pplabs` | test_ppe_landscape_runs: all |
| plbwts | labels and weights file | `ppe_plbwts` | test_ppe_landscape_runs: q2 |
| hvlbwt, lbsplw | label records | `_ppe_labels` | test_ppe_landscape_runs: q2 |
| prtbrh, ppbrph | branch history | `ppe_prtbrh` | test_ppe_landscape_runs: q9, q10 |
| sndtbs | STNDTABS keyword | `ppe_sndtbs!` | test_ppe_landscape_runs: q1, q9 |
| rptwtr, stoprt, getprt | stand tables kept during the run and printed later | `ppe_rptwtr`, `ppe_stoprt!` | test_ppe_landscape_runs: q1, q9 |
| oneisn, onerpt | one stand of the tables | `ppe_onerpt` | test_ppe_landscape_runs: q1, q9 |
| histrd, histwt, wrthst | simulation history file | `ppe_histrd!`, `ppe_wrthst!` | test_ppe_landscape_runs: q2 |
| ppcvut, cvget, cvput | COVER tables | `ppe_cvout!` | test_ppe_landscape_runs: t1 |
| selint, slcond, spamgm | selections | `ppe_selint!`, `ppe_slcnd1` - `ppe_slcnd4` | test_ppe_landscape_runs: q2, q9 |
| exmd, mpsdlp | stub of the old beetle model | stubs: they do nothing | - |

### Harvest policies

| Routine | What it does | FVSjl | Test |
|---|---|---|---|
| hvinit | defaults | `PpeHarvest()` | test_ppe_landscape_runs: all |
| hvin, hvalid | policy reader | `ppe_hvin!`, `ppe_hvalid!` | test_ppe_landscape_runs: p1-p8 |
| hvaloc | policies of a master cycle | `hvaloc!`, `ppe_hook!` | test_ppe_landscape_runs: p1-p8, q6, q7 |
| hvsel | selection of stands | `ppe_hvsel!` | test_ppe_landscape_runs: p1-p8; m2 (equal priorities); test_ppe_harvest |
| hvstsl | selection status of a stand | `ppe_hvstsl!` | test_ppe_landscape_runs: p1-p4 |
| hvreps | split stands for an exact target | `hvreps!` | test_ppe_landscape_runs: p1, p3, q9 |
| hvfxlb | labels and weights after the cycle | `hvfxlb!` | test_ppe_landscape_runs: p1-p4 |
| hvupst | status of a new stand | `hvupst!` | test_ppe_landscape_runs: q9, p3 |
| hvhrv1, hvthn1 | was the stand cut or thinned | `_ppe_hvhrv1!` | test_ppe_landscape_runs: p1-p8 |
| hvccut | is it a clear cut | `hvccut` | test_ppe_landscape_runs: p7; test_ppe_harvest |
| hvcntg, spcntg | contiguous clear cut area | `hvcntg`, `spcntg!` | test_ppe_landscape_runs: p7; test_ppe_harvest_lhvmxc |
| hvdnsl, hvnedn, pppden | density of the neighbours | `ppe_hvdnsl!`, `ppe_hvnedn!`, `_ppe_dens!` | test_ppe_landscape_runs: p8, v_*_n |
| hvproj | projected yields for an external selection | `ppe_hvproj!`, `ppe_hvext_priority!`, `ppe_hvext_selected!` | test_ppe_landscape_runs: q6, q7 |
| hvlbwt | policy labels | `_ppe_setlab!` | test_ppe_landscape_runs: p1-p4 |
| hxindx | hexagon neighbours | `ppe_hxindx` | test_ppe_hxindx |
| fmpphv (fire) | fire attributes for the external selection | `_ppe_fmpphv!` | test_ppe_landscape_runs: q6, q7 |

### Space

| Routine | What it does | FVSjl | Test |
|---|---|---|---|
| splaar, splads, splaex, splait, splalo, splard | sizes and locations | `ppe_splaar`, `ppe_splads`, `ppe_splaex!`, `splait!`, `splard!` | test_ppe_landscape_runs: p7; test_ppe_beetle_runs |
| spnbbd, spnbed, spnbex, spnbit, spnbrd | neighbours | `ppe_spnbbd`, `ppe_spnbex!`, `spnbit!`, `spnbrd!`; spnbed has no caller | test_ppe_landscape_runs: p7 |
| sprdis, sprdit, sprdrd | road distances | `sprdis`, `sprdit!`, `sprdrd!` | test_ppe_landscape_runs: p8; test_ppe_harvest |
| spextr, spbsrx, sparls, prtspa, spasgn | extremes, search, listings | `ppe_spbsrx`, `ppe_splaex!`; sparls prtspa spasgn manage the space of the direct access file: not needed | test_ppe_search; test_ppe_landscape_runs: p7 |

### Group parameters

| Routine | What it does | FVSjl | Test |
|---|---|---|---|
| gpadd gpadsd gpclos gpcset gpcycl gpget gpget2 gpinit gpload gpnew | activities of all stands | `gp_*!` of `wwpb_ppin.jl`, `WwpbGP` | test_ppe_landscape_runs: p6, q5; test_ppe_beetle_runs |

### Budworm

| Routine | What it does | FVSjl | Test |
|---|---|---|---|
| exwsbw | stub | stub: it does nothing | test_ppe_landscape_runs: t2 |

### Lists and sorting

| Routine | What it does | FVSjl | Test |
|---|---|---|---|
| lladd llconc llcopy lldele lldisp llerrp llinit lllist llnew llnext llnull llscrh llsetp llvalu | linked lists | not needed: Julia vectors hold the lists | - |
| c26bsr c26srt ch8bsr ch8srt c11srt | sort and search | `ppe_index_qsort!`, `ppe_c26bsr`, `ppe_idsort` | test_ppe_sort, test_ppe_search |

### Moving stands

| Routine | What it does | FVSjl | Test |
|---|---|---|---|
| putstd, getstd, ppeput | whole stand to and from the file | not needed: one state per stand is in memory | - |
| bfread bfwrit chread chwrit ifread ifwrit lfread lfwrit | buffers | not needed: one state per stand is in memory | - |
| stash dstash chstsh chdsth chget chput | buffers | not needed: one state per stand is in memory | - |
| ecnget ecnput | economics | one state per stand is in memory; FVS keeps only the cards by stand, see below | test_ppe_landscape_runs: s18 |
| varget varput (variants) | variant data | not needed: one state per stand is in memory | - |
| ritcol, ppeopn | files | not needed: one state per stand is in memory | - |

### Variant folders

| Routine | What it does | FVSjl | Test |
|---|---|---|---|
| ppdgf (bm ci kt ni so; none in cr ec) | neighbours in the diameter growth | `ppe_dds` | test_ppe_landscape_runs: v_bm_n, v_kt_n, v_ie_n, v_so_n; CI call by call |
| ppregt (ci kt ni so; none in bm cr ec) | neighbours in the small tree growth | `ppe_regt_ci`, `ppe_regt_kt`, `ppe_regt_ni`, `ppe_regt_pol` | test_ppe_landscape_runs: v_kt_n, v_ie_n, v_so_n; CI call by call |

### Metric (metric/ppbase, before the removal)

| Routine | What it does | FVSjl | Test |
|---|---|---|---|
| cmprt2 hvinit hvsel ppin ppldx rptwtr splard | metric units in keywords and tables | `_pm(P)` in the routines above | none: the metric source has no build; read against the source only |

### Westwide pine beetle

| Routine | What it does | FVSjl | Test |
|---|---|---|---|
| bmblkd* (bm ca cr nc ni so wc) | data of each variant | `wwpb_ppe_init(variant)` | BM: test_ppe_beetle_runs, test_wwpb_ppe_drv. KT, never linked with the beetle, uses NI's file, whose 11 species it has. All seven: the tables were printed from the compiled files (bm cr nc ni) or read (ca so wc), equal; no test |
| bmin | stand keywords of the beetle | `wwpb_bmin!` | test_ppe_beetle_runs: b1, b2; one stand: s1, s1a, s1n |

The beetle also runs in a landscape of one stand, and in an ordinary run whose stand has the landscape's cards AREALOCS and BMPPIN among its keywords
(`src/engine/wwpb_one.jl`; [FVS_SOURCE_BUGS.md](../FVS_SOURCE_BUGS.md), "Insect models"). The other variants with a host of the beetle take their snag fall classes from data/insect_hosts.csv.
The tussock moth block (DFTM) also runs in a landscape; the programs of 2014 had only its stub.

## How the tests name their cases

`test_ppe_landscape_runs` runs the key files of `test/fixtures/ppe/land`; the letters in the tables are their names. The goldens next to
them are the reports of the reference program (`make_goldens.py`). `test_ppe_beetle_runs` runs `test/fixtures/wwpb_ppin/drv` and `bmin`.

## A split stand and its later activities

FVS finds the activities of a cycle by pointers into the sorted list of activities, not by their dates. When an event splits a stand (`ppevmi.f`), each part starts from a
template that brings back the list but not the pointers. The part without a treatment, and a part whose activity group is empty, so keep the pointers of the
part made before them, whose list was longer. They find their activities one or more places too far: a THINDBH or TREELIST of a later cycle can be done one cycle or more too
early, not at all, or (PLANT, NATURAL) twice. This changes their growth. It lasts until something new is scheduled in that stand. The program does the same in every run, so FVSjl
does it too (`ppe_dates.jl`; test_ppe_landscape_runs: s1-s15; test_tree_lists: land_r6). [FVS_SOURCE_BUGS.md](../FVS_SOURCE_BUGS.md) has the cause and a repair.

Activities that FVS looks up by their dates keep them (`_ACT_BYDATE`: BURNPREP, MECHPREP, SPECCST, SPECRVN and others), and ECON's STRTECON and PRETEND, though found early,
take effect in the year of their card. The planting delay (PLANT, NATURAL), the new stand age (RESETAGE), the years of a DROUGHT and the year of a budworm spray also count from the date on the card (`act_card_date`; s22, s23 have the first two).
RESETAGE changes the age in the summary table one row later than in a run of one stand: the landscape program stores the next row before the age is reset (`grcend.f`). s16-s20 have such stands with cards of mistletoe and COVER, of fire, of ECON, of root disease and of climate: what was done and when is as in 2014, and
so are, but for ECON and climate, the summary and composite tables without their volumes. The numbers in the fire reports are those of today's fire model.

## What differs from the program of 2014

- The DEBUG keyword writes the trace text of the landscape routines; what is left out is listed in [DEBUG_TRACE_EXTENSIONS.md](../testing/DEBUG_TRACE_EXTENSIONS.md).
- PAUSE writes a file in FVSjl's own format; it cannot be read by the program of 2014, nor the other way round.
- Stand growth, volumes, fire and root disease are those of today's FVS.
- The layout of the tree lists (`.trl`, `.fst`) is that of today's FVS. Which lists there are, their order, stand numbers and trees are those of 2014, the cut lists of the
  harvest trials included (`test/integration/test_tree_lists.jl`, four key files).
- A part of a split stand that keeps the option pointers of the part before it (next section) can find numbers of activities that it does not have. FVSjl leaves
  them out; the program of 2014 has the date and code of the earlier stand there.
- Every stand has its own ECON totals. The program of 2014 saves ECON's cards by stand (`ecnput.f`) but not its state (COMMON /ECONSAVE/), so the costs, revenues and PRETEND of
  all stands run together: a stand of three parts shows costs of 60, 120 and 210 where each has 60, and PRETEND in one stand stops the cuts of the next. FVSjl gives a stand in a
  landscape run what today's FVS gives it alone (compared for stand A of s18 with a thinning in 2000: 30, 60 and 90).
- Every stand has its own climate data and settings. The program of 2014 never calls the routines that save them by stand (`clputget.f`): all stands use what was read or set last, and a
  last stand without CLIMATE cards switches the model off for all.
- DATABASE tables of a landscape run did not exist in 2014 (the program had a stub). FVSjl writes them for every stand; the stands into
  which one stand is split share its case, as FVS keeps one case number per stand.
