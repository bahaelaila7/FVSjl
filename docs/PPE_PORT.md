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
| REWIND | rewind a data set | to do |  |
| ADDSTAND | read one stand; field 1 = number of automatic replications | to do |  |
| DEBUG / NODEBUG | PPE debug text on / off; field 1 = unit of the report | to do |  |
| PROJECT | run the master cycles | to do |  |
| MSTRINT | length of a master cycle or of all | to do |  |
| MSTRCYCS | number of master cycles | to do |  |
| STARTYR | first year of the master schedule | to do |  |
| ENDFILE | write an end of file mark | to do |  |
| READHIST | read a simulation history file | to do |  |
| SELISN / SELSTAND / SELMGMID | select stands for output by internal number, stand id, management id | to do |  |
| SELSPLAB / SELMSPLB | select stands by stand policy label / multistand policy label | to do |  |
| NOSELECT | clear the selections | to do |  |
| NEWEIGHT | new branch weight of a stand | to do |  |
| COMPID | identifier of the composite tables | to do |  |
| COMPOSIT / NOCOMPOS | composite yield tables on / off | to do |  |
| SUMMARY / NOSUM | stand summary tables on / off | to do |  |
| COPYSUM / NOCOPSUM | copy the summary tables without headings | to do |  |
| ACTSUM / NOACTSUM | activity summaries on / off | to do |  |
| STNDTABS | print the stand tables | to do |  |
| YIELDS | print summaries, activities, composites | to do |  |
| SNDCMP / NOSNDCMP | stand composition tables on / off | to do |  |
| SMPTRE / NOSMPTRE | sample tree tables on / off | to do |  |
| CVOUTPUT | print the COVER tables | to do |  |
| MXCLRCUT | limit of contiguous clear cuts | to do |  |
| PPSINIT | start over with the PPE defaults | to do |  |
| INTERACT | a master cycle in which stands interact (mode 2) | to do |  |
| PAUSE | save everything and stop, now or after a master cycle | to do |  |
| RESTORE | continue a paused run | to do |  |
| NBDENEFF | density of the neighbours acts on growth | to do |  |
| MSPOLICY | multistand harvest policy | to do |  |
| EXACT / NOTEXACT | split stands to reach the target exactly | to do |  |
| DEFCCUT | definition of a clear cut | to do |  |
| WSBWALL | multistand budworm | to do |  |
| TMPLINIT / TEMPLATE | start / stop using the first stand's options as a template | to do |  |
| AREALOCS | stand sizes and locations | to do |  |
| NEIGHBOR | neighbour lists | to do |  |
| OPEN / CLOSE | open or close a data set | to do |  |
| AUTOID / NOAUTOID | management ids made automatically | to do |  |
| BYSTAND / BYMGMID / BYSPLAB / BYMSPLB / NOBYGRP | grouping of the YIELDS output | to do |  |
| COPYCOMP / NOCOPCMP | copy the composite tables | to do |  |
| LABWTS / NOLABWTS / LABWTSID | labels and weights file | to do |  |
| RDACCESS | road distance file | to do |  |
| CMUNIT / NOCMUNIT | stands with the same management id are cut together | to do |  |
| LDMGMTID | read new management ids | to do |  |
| COMMENT | comment block | to do |  |
| ADDFILE | read keywords from another data set | to do |  |
| BMPPIN | pine beetle landscape options (bmppin.f) | to do |  |
| SYSTEM | run a system command | to do |  |

## Policy options (hvin.f, records after MSPOLICY)

| Option | What it does | FVSjl | Test |
|---|---|---|---|
| fields of MSPOLICY | policy number, report, old target form, hierarchy, debug, machine readable output, external selection | to do |  |
| MSPLABEL | label set of the policy | to do |  |
| TARGET | target expression or number | to do |  |
| PRIORITY | priority expression | to do |  |
| CREDIT (UNITS) | credit expression | to do |  |
| END | end of the block | to do |  |

## Routines

### Driver, schedule, stand list

| Routine | What it does | FVSjl | Test |
|---|---|---|---|
| ppmain | main program: read, project, report | to do |  |
| ppinit, ppeblk, ppeprm | defaults | to do |  |
| ppin | master keyword reader | to do |  |
| ppmclk | master clock | to do |  |
| instnd, sched, inscyc | cycle years of a stand from the master schedule | to do |  |
| mstime | master schedule from the first stand | to do |  |
| grstnd | advance a stand to a year | to do |  |
| grcend | end of a stand cycle | to do |  |
| groend | end of a stand | to do |  |
| alinit | start of the projection | to do |  |
| alstd1 | work for all stands before a master cycle | to do |  |
| alstd2 | work for all stands between the two phases | to do |  |
| ppintr | mode of a stand in this cycle | to do |  |
| ldarea | stand areas from AREALOCS | to do |  |
| ldsum | one row of the summary | to do |  |
| pparps | automatic replications | to do |  |
| ppauid | automatic management ids | to do |  |
| ppisn, srtisn, c11srt | internal stand numbers and their order | to do |  |
| pperrp | error messages 1-16 | to do |  |
| ppeatv | "is PPE linked" | to do |  |
| ppkey | PPE activities in the keyword table | to do |  |
| mstrit, mstrpt, mstrgt | option template | to do |  |
| ppause, ppeget | pause and restore | to do |  |
| ppecyc | CYCLEAT allowed (always yes) | to do |  |
| fndkey, keyopn users | keyword search and OPEN | to do |  |

### Event monitor

| Routine | What it does | FVSjl | Test |
|---|---|---|---|
| ppevmi | stand splits at an event with alternatives | to do |  |
| evagrp | apply an alternative | to do |  |
| lbrnls | labels of the branches | to do |  |
| ppldev | variables BRCHWT, STNDAREA, RDACCESS, STARTYR, STANDWT, NODES | to do |  |
| ppldx | policy variables in expressions | to do |  |
| add1 | next letter/number of an internal stand number | to do |  |

### Output

| Routine | What it does | FVSjl | Test |
|---|---|---|---|
| yields | YIELDS keyword | to do |  |
| cmadds | sum of a composite | to do |  |
| cmprt2 | composite table | to do |  |
| bygrps | groups | to do |  |
| ppclop | close a group | to do |  |
| pplabs | labels in the report | to do |  |
| plbwts | labels and weights file | to do |  |
| hvlbwt, lbsplw | label records | to do |  |
| prtbrh, ppbrph | branch history | to do |  |
| sndtbs | STNDTABS keyword | to do |  |
| rptwtr, stoprt, getprt | stand tables kept during the run and printed later | to do |  |
| oneisn, onerpt | one stand of the tables | to do |  |
| histrd, histwt, wrthst | simulation history file | to do |  |
| ppcvut, cvget, cvput | COVER tables | to do |  |
| selint, slcond, spamgm | selections | to do |  |
| exmd, mpsdlp | stub of the old beetle model | to do |  |

### Harvest policies

| Routine | What it does | FVSjl | Test |
|---|---|---|---|
| hvinit | defaults | to do |  |
| hvin, hvalid | policy reader | to do |  |
| hvaloc | policies of a master cycle | to do |  |
| hvsel | selection of stands | to do |  |
| hvstsl | selection status of a stand | to do |  |
| hvreps | split stands for an exact target | to do |  |
| hvfxlb | labels and weights after the cycle | to do |  |
| hvupst | status of a new stand | to do |  |
| hvhrv1, hvthn1 | was the stand cut or thinned | to do |  |
| hvccut | is it a clear cut | to do |  |
| hvcntg, spcntg | contiguous clear cut area | to do |  |
| hvdnsl, hvnedn, pppden | density of the neighbours | to do |  |
| hvproj | projected yields for an external selection | to do |  |
| hvlbwt | policy labels | to do |  |
| hxindx | hexagon neighbours | to do |  |
| fmpphv (fire) | fire attributes for the external selection | to do |  |

### Space

| Routine | What it does | FVSjl | Test |
|---|---|---|---|
| splaar, splads, splaex, splait, splalo, splard | sizes and locations | to do |  |
| spnbbd, spnbed, spnbex, spnbit, spnbrd | neighbours | to do |  |
| sprdis, sprdit, sprdrd | road distances | to do |  |
| spextr, spbsrx, sparls, prtspa, spasgn | extremes, search, listings | to do |  |

### Group parameters

| Routine | What it does | FVSjl | Test |
|---|---|---|---|
| gpadd gpadsd gpclos gpcset gpcycl gpget gpget2 gpinit gpload gpnew | activities of all stands | to do |  |

### Budworm

| Routine | What it does | FVSjl | Test |
|---|---|---|---|
| exwsbw | stub | to do |  |

### Lists and sorting

| Routine | What it does | FVSjl | Test |
|---|---|---|---|
| lladd llconc llcopy lldele lldisp llerrp llinit lllist llnew llnext llnull llscrh llsetp llvalu | linked lists | to do |  |
| c26bsr c26srt ch8bsr ch8srt c11srt | sort and search | to do |  |

### Moving stands

| Routine | What it does | FVSjl | Test |
|---|---|---|---|
| putstd, getstd, ppeput | whole stand to and from the file | not needed: one state per stand is in memory | - |
| bfread bfwrit chread chwrit ifread ifwrit lfread lfwrit | buffers | not needed: one state per stand is in memory | - |
| stash dstash chstsh chdsth chget chput | buffers | not needed: one state per stand is in memory | - |
| ecnget ecnput | economics | not needed: one state per stand is in memory | - |
| varget varput (variants) | variant data | not needed: one state per stand is in memory | - |
| ritcol, ppeopn | files | not needed: one state per stand is in memory | - |

### Variant folders

| Routine | What it does | FVSjl | Test |
|---|---|---|---|
| ppdgf (bm ci kt ni so; none in cr ec) | neighbours in the diameter growth | to do |  |
| ppregt (ci kt ni so; none in bm cr ec) | neighbours in the small tree growth | to do |  |

### Metric (metric/ppbase, before the removal)

| Routine | What it does | FVSjl | Test |
|---|---|---|---|
| cmprt2 hvinit hvsel ppin ppldx rptwtr splard | metric units in keywords and tables | to do |  |

### Westwide pine beetle

| Routine | What it does | FVSjl | Test |
|---|---|---|---|
| bmblkd* (bm ca cr ec ls nc ni pn so ut wc) | data of each variant | to do |  |
| bmin | stand keywords of the beetle | to do |  |

