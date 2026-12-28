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
| restart_state.jl, restart_fire.jl, _climate, _cover, _econ, _rd, _organon, _ak, _bc, _keys | FVSjl's state ⇄ those arrays, for the stand and for each extension |
| restart_events.jl | Expressions and events of the Event Monitor ⇄ the operation codes of FVS |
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

The Fortran file does not hold the whole state, so a run that goes on from it can differ from the same run without a stop. That is so in FVS, and FVSjl gives what FVS gives there. The list is in
[FVS_SOURCE_BUGS.md](FVS_SOURCE_BUGS.md), "pg/putstd.f, getstd.f"; the main points are the stumps that sprout, the insect models, the tables of the report printed before the stop, the heights to the top diameters,
and the ecological unit in SN. To lose nothing, use FVSjl's own format.
