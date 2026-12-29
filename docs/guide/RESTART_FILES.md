# Restart files of FVS

FVSjl reads the restart file that the Fortran program of the same variant has written, and goes on from it; and it writes one that the Fortran program goes on from. How to ask for it is in
[COMMAND_LINE.md](COMMAND_LINE.md), "The restart file". FVSjl's own format stays the default: it loses nothing, and it is described there too.

## The file

`--stoppoint=code,year,file` stores COMMON (pg/putstd.f) and `--restart=file` reads it back (pg/getstd.f). The file has no names, types or record marks:

| Part | Content |
|---|---|
| Header | Three 4-byte integers (stop point, year, length of the name) and the name of the keyword file (base/cmdline.f) |
| Each stand | Buffers of 1024 words with all numbers and switches, then buffers of 4096 characters |

The variables, their order and their number differ from variant to variant, and with the extensions a stand uses. A file can be read only by the variant that wrote it, and only by an FVS that has the
same COMMON blocks: a file of an older or newer release may not fit. FVSjl's layout is that of the FVS version it is a port of. FVSjl looks at the header and at the variant's code in the first
stand; when neither fits, it says that the file is no restart file and ends with status 20.

## How FVSjl does it

It is a translation at the point where a stop file is written or read. The models and the state of a stand know nothing of it, and a run without a stop does not enter it.

| File (src/io) | Task |
|---|---|
| restart_file.jl | The session's side: header, stands one after the other |
| restart_layout.jl | Bytes ⇄ named arrays in the shape COMMON has them |
| restart_state.jl, restart_fire.jl, _climate, _cover, _econ, _rd, _organon, _ak, _bc, _svs, _keys | FVSjl's state ⇄ those arrays, for the stand and for each extension |
| restart_events.jl | Events and test variables of the Event Monitor, and the operation codes of FVS (which FVSjl keeps as well) |
| restart_rcon.jl | Constants of the site that FVS keeps in COMMON and FVSjl does not |
| restart_reports.jl | The scratch file on which FVS collects the tables of the report |
| restart_cards.jl, restart_read.jl | Reading: activities and events are written as keyword cards and go through FVSjl's keyword handlers; then the numbers of the file replace what the handlers and the setup have made |

The tables in data/restart come from the Fortran source. After a change of the source:

```bash
python3 tools/restart/make_layout.py  <Fortran source>                         # layout.txt, dims.txt
python3 tools/restart/make_rcon.py    <Fortran source> data/restart/rcon.txt
python3 tools/restart/make_evnames.py <Fortran source> data/restart/evnames.txt
julia --project tools/restart/make_init.jl <programs> <scratch folder>          # init.txt, from the live programs FVS<v>_up
```

## What a restarted run lacks

The Fortran file does not hold the whole state, so a run that goes on from it can differ from the same run without a stop. That is so in FVS, and FVSjl reading the file gives what FVS gives there,
apart from the places in the next section. To lose nothing, use FVSjl's own format. The Fortran lines are in [FVS_SOURCE_BUGS.md](../FVS_SOURCE_BUGS.md), "pg/putstd.f, getstd.f".

| Lost at the stop | Effect afterwards |
|---|---|
| The code of an IF whose expression FVS has rejected (FVS12) | FVS21 in every cycle after the restart, status 20 |
| Stumps cut before the stop | They do not sprout |
| State of the insect models and of the white pine blister rust model | The run goes on without them. FVS gives no message; FVSjl names the model when it writes the file |
| Dead trees of the inventory (stop point 7) | Not in the file; see the next section |
| CRNMULT done before the stop | No effect on later cycles |
| Summary rows from about cycle 11 on | The last ones are cut short |
| Height to the top diameter (HT2TD) | 0 or the value of another stand in the tree lists |
| SN: the ecological unit (PCOM) | Other site constants, also after a later SETSITE |
| NE: basal area by diameter class (EBAU), stop points 5 and 6 | Trees planted in that cycle grow as if they had no competition |
| Period of the growth measurement, stop points 1 to 4 of the first cycle | The serial correlation of growth takes the length of the cycle |
| Number of records before the thinning, stop points 3 and 4 of a cycle that can triple | `grincr.f:77` decides again: the records triple when no more than a third of the maximum are left, also if there were more before |
| Ecological region, and the biomass totals of FIAVBC | Not stored |
| Files of OPEN cards | The units are closed: tree lists go to the end of `<keyword file>.trl`, the rows of FVSSTAND to `fort.27` |
| Parts of the report on the scratch file | Not printed when no later table asks for them |

## Where FVSjl goes on otherwise than FVS

In these places FVS stops, or loses a value that FVSjl has. FVSjl does not imitate that.

| Case | FVS after a restart from its own file | FVSjl |
|---|---|---|
| Dead trees in the inventory, stop point 7 | Stops with a floating-point exception in most variants; goes on with species 0 in the others | Goes on without those trees |
| AK, stop point 6, establishment | PTPAA is 0, so other trees are established | Computes PTPAA from the trees of the file |
| AK: PRMFROST done before the stop | The switch LPERM is not stored: growth goes on as without permafrost (`ak/dgf.f:503`, `ak/htgf.f:316`) | Goes on with permafrost, as the activity in the file says |
| BC, root disease, stop points 2 and 3 | Stops, or does not end | Goes on |
| AK, BC, EM, IE, ON: sprouts of suckering species | Stops: `esuckr.f` divides by ASTPAR, which is not stored | Goes on |
| WC, stop point 6, no living trees | Stops at `morts.f:463` | Goes on |
| A stand without RDIN after one with root disease | Goes on with the root disease of the stand before: `getstd.f:841` reads the model's data for a stand that has some and does not clear it for one that has none | Goes on without root disease |
| SVS without the fire model | `putstd.f:868` stores the constants of the snags (fall rate, decay, height loss) with the fire model only, but the pictures use them without it (`svsnage.f`). They are 0 after the restart: the run stops in `fmsfall.f`, or dead trees are soft at once and keep their height | Goes on with the constants of the variant |
| Root disease, more than 500 records, stop points 1 to 4 of a cycle that triples | `grincr.f:77` decides anew without the limit of the root disease model (`rdtrp.f`), whose arrays have 1500 places. The run stops in `rdinsd.f` or does not end | Does not triple, as without the stop |
| COVER, stop point 6 | The row of that cycle's end is all 0: LCVATV is lost, `gradd.f:261` | Writes the row |

FVS also ends (FVS19, status 40) in the run that writes the file, when a stand has stopped and a later one does not stop: `prtexm.f` finds the sample trees of the stopped stand on the scratch file. The
stands after it are not run and not stored. FVSjl runs and stores them.

The DEBUG text goes on after a restart, too: the names of the DEBUG cards are in the file. Some lines cannot be the same as in another run of FVS, because FVS prints a variable that nobody has set (the
random `IDT=` of ESNUTR, `H,I1=` of the volume routines, `TPACRE=` of ESTAB), and COVER at stop point 6 has the text of the row that FVS leaves out.

When tree lists of several OPENed units go to the one `.trl` file after a restart, FVS loses part of the text, because each unit has its own position in the file; FVSjl writes all of it.

Other stops of FVS on its own file have been seen in single cases (cuts of the mistletoe and Climate-FVS fixtures); FVSjl goes on there too.
