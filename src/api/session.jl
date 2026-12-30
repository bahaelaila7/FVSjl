# =============================================================================
# session.jl — FVS as its callers see it: a command line, then `CALL FVS(rtnCode)` again and again (base/main.f90, base/cmdline.f, base/fvs.f).
#
# DESIGN
#
# `fvs_step!(ses)` is one CALL FVS: it runs to the next stop point, to the end of a stand, or to the end of the input, and returns the return code
# (0 = call again, 1 = error, 2 = no more input; after ERRGRO or RCDSET the ICCODE).
#
# In the middle of a cycle FVS returns through TREGRO, GRINCR and GRADD and later jumps back to the place it left; all it knows is in COMMON. There
# were two ways to do the same here. A Task that yields at the stop points leaves the engine as it was, but the locals of a suspended Task cannot be
# written to a file, which `--stoppoint=code,year,file` needs. So the engine is cut into parts at the stop points, and what one part hands to the next
# is kept in plain structs: `KeyRun` (the run through the keyword file, simulate.jl), `SumRun` (the stand's projection, summary.jl) and `GrowCycle`
# (the cycle that is running, summary.jl). Nothing is suspended when `fvs_step!` returns: `ses.run.s`, the StandState, can be read and changed, and
# the KeyRun can be written with Serialization. `run_keyfile` runs the same parts without a stop.
#
#   stop point   where FVS has it                                     the part that ended
#   7            fvs.f, after NOTRE and the schedule, before CRATET    run_schedule!
#   1            grincr.f, before the first EVMON                      sum_part1!
#   2            grincr.f, after it, before CUTS                       sum_part2!
#   3            grincr.f, after CUTS, before the second EVMON         sum_part3!
#   4            grincr.f, after it, before the growth                 sum_part4!
#   5            gradd.f, after the mortality, before UPDATE           sum_part5!
#   6            gradd.f, after UPDATE, before the establishment       sum_part6!
#
# RESTART FILE: FVSjl's own format, read only by the build that wrote it (`_BUILD_ID`: the engine's source and
# the Julia version). A first line that names it, a header, then for each stopped stand the names of the files written so far and its KeyRun.
# Restart files of the Fortran programs are read, too, and written with `--stopformat=fvs`: src/io/restart_file.jl.
#
# The members of `FvsSession` are those of common/GLBLCNTL.F77, with their names and values.
# =============================================================================

const _RESTART_MAGIC = "FVSjl restart file 1\n"
"What a restart file must agree with: the engine's source and the Julia version."
const _BUILD_ID = let h = UInt64(0xcbf29ce484222325)
    root = dirname(@__DIR__)
    for (d, _, fs) in walkdir(root), f in sort(fs)
        endswith(f, ".jl") || continue
        for b in codeunits(relpath(joinpath(d, f), root)); h = (h ⊻ b) * 0x00000100000001b3; end
        for b in read(joinpath(d, f)); h = (h ⊻ b) * 0x00000100000001b3; end
    end
    string(string(h; base = 16, pad = 16), " julia ", VERSION)
end

"""
    FvsSession(; variant, faithful = true, screen = true)

The state of one FVS program: what the command line asked for, the return, stop and restart codes, and the run (`run::KeyRun`, whose `s` is the
current StandState and `reader` the keyword reader). `screen` lets the SCREEN keyword write its table to the terminal.
"""
mutable struct FvsSession
    variant::AbstractVariant
    faithful::Bool
    screen::Bool
    keywordfile::String                  # character*250
    restartfile::String
    stopptfile::String
    fvsRtnCode::Int                      # -1: the command line has not been read
    jstash::Union{Nothing,IOStream}      # the file stands are stored to
    jdstash::Union{Nothing,IOStream}     # the file they are read back from
    fvsfile::FvsFile                     # restart files of the Fortran programs (src/io/restart_file.jl)
    minorstopptcode::Int                 # fvsSetStoppointCodes: stop without storing
    minorstopptyear::Int
    majorstopptcode::Int                 # --stoppoint
    majorstopptyear::Int
    oldstopyr::Int
    originalRestartCode::Int
    restartcode::Int
    stopstatcd::Int                      # 0 none, 1 stopped by --stoppoint, 2 the stand has ended, 3 stopped by the minor codes, 4 reloaded
    firstWrite::Bool
    readFilePos::Int                     # where the stand that is running was stored, -1 = nowhere
    run::Union{Nothing,KeyRun}
    outfile::String                      # JOSTND
    out_new::Bool                        # it is still to be created
    icc::Int                             # ICCODE
    ask::Union{Nothing,IO}               # where the answers to the prompts come from
    api::Union{Nothing,ApiCommon}        # what the attribute functions (attributes.jl) keep from stand to stand; nothing: they are not used
end
FvsSession(; variant::AbstractVariant = Southern(), faithful::Bool = true, screen::Bool = true, ask::Union{Nothing,IO} = nothing, api::Bool = true) =
    FvsSession(variant, faithful, screen, "", "", "", -1, nothing, nothing, FvsFile(), 0, 0, 0, 0, -1, 0, 0, 0, true, -1, nothing, "", true, 0, ask,
               api ? ApiCommon() : nothing)

"The stand as the attribute functions see it."
function api_view(ses::FvsSession)
    ses.api === nothing && error("this session was made with api = false")
    K = ses.run
    (K === nothing || K.s === nothing) && return ApiView(ses.variant, ses.api)
    s = K.s::StandState; stop = ses.fvsRtnCode == 0 ? ses.restartcode : K.run === nothing ? 0 : 100       # (ICYC = 0: fvs.f:95)
    return ApiView(s, s.variant, ses.api, stop, stop == 5 ? (K.run::SumRun).gc : nothing)
end

"The current stand, or `nothing`."
fvs_stand(ses::FvsSession) = ses.run === nothing ? nothing : ses.run.s

# ── cmdline.f: the codes ─────────────────────────────────────────────────────────────────────────────────────────────
"The return code: -1 before the start, 0 while the run goes on, 1 after an error, 2 when all stands are done."
fvsGetRtnCode(ses::FvsSession)::Int = ses.fvsRtnCode
"A code other than 0 also closes the files (FILCLOSE)."
function fvsSetRtnCode(ses::FvsSession, code::Integer)
    ses.fvsRtnCode = code
    code == 0 || _filclose!(ses)
    return
end
"The codes set with `fvsSetStoppointCodes`, not those of `--stoppoint`."
fvsGetStoppointCodes(ses::FvsSession) = (ses.minorstopptcode, ses.minorstopptyear)
"""
Stop, without storing, at stop point `code` (-1 = every one, 0 = none) of the cycle that holds `year` (0 or less = every cycle).
"""
fvsSetStoppointCodes(ses::FvsSession, code::Integer, year::Integer) = (ses.minorstopptcode = code; ses.minorstopptyear = year; nothing)
"The stop point the run stands at, 100 at the end of a stand, 0 after an error or when it is not stopped."
fvsGetRestartCode(ses::FvsSession)::Int = ses.fvsRtnCode == 0 ? ses.restartcode : 0
"The keyword file's name, at most `mxch` characters."
fvsGetKeywordFileName(ses::FvsSession, mxch::Integer = 250)::String = first(ses.keywordfile, max(0, mxch))
"ICCODE, the severity of the worst message so far (errgro.f, rcdset.f)."
fvsGetICCode(ses::FvsSession)::Int = ses.run === nothing ? ses.icc : max(ses.icc, Int(run_code!(ses.run)))
"RCDSET(ic, .FALSE.)"
_rcdset!(ses::FvsSession, ic::Int) = (ses.icc = max(ses.icc, ic); fvsSetRtnCode(ses, ses.icc))

"""
    fvsRestart(ses) -> code

What the next `fvs_step!` does (it calls this itself): 0 = read the next stand, 1 to 7 = go on from there, negative = a stand has just been read
back from the restart file and FVS returns to its caller first.
"""
function fvsRestart(ses::FvsSession)::Int
    ses.fvsRtnCode == 0 || (ses.restartcode = -1; return -1)     # cmdline.f:345 leaves the argument unset; FVS then looks only at the return code
    st = ses.stopstatcd
    if st == 0
        ses.restartcode = 0
    elseif st in (1, 2)
        if ses.jdstash !== nothing
            ses.readFilePos = position(ses.jdstash)
            _getstd!(ses)
            ses.restartcode = -ses.originalRestartCode; ses.stopstatcd = 4
        else
            ses.stopstatcd = 0; ses.restartcode = 0
        end
    elseif st == 3
        ses.stopstatcd = 0
    elseif st == 4
        ses.stopstatcd = 0; ses.restartcode = ses.originalRestartCode
    end
    return ses.restartcode
end

"Read the stand that is running once more from the restart file. Returns the return code: 1 when it did not come from one."
function fvsRestartLastStand(ses::FvsSession)::Int
    if ses.readFilePos == -1 || ses.jdstash === nothing
        fvsSetRtnCode(ses, 1)
    else
        seek(ses.jdstash, ses.readFilePos)
        _getstd!(ses)
        ses.restartcode = -1; ses.stopstatcd = 4
    end
    return ses.fvsRtnCode
end

# ── cmdline.f: the command line ──────────────────────────────────────────────────────────────────────────────────────
"INDEX(s(i:),t), 0 = not found."
_findex(s::AbstractString, t::AbstractString, i::Int = 1) = (r = i > lastindex(s) ? nothing : findnext(t, s, i); r === nothing ? 0 : first(r) - i + 1)
_f250(s::AbstractString) = String(rstrip(first(s, 250)))

"""
    fvs_join_args(args) -> String

The command line as FVSSETCMDLINE puts it together from the program's arguments: at most 1024 characters; an argument of more than 256 ends it.
"""
function fvs_join_args(args)::String
    line = ""
    for (k, a) in enumerate(args)
        ncodeunits(a) > 256 && break
        line = k == 1 ? String(a) : rstrip(line, ' ') * " " * a
        line = first(line, 1024)
    end
    return rstrip(line, ' ')
end

"READ (stopptfile,*) code,year: `nothing` where gfortran ends the program with a run-time error."
function _read_two_ints(txt::AbstractString)
    out = Union{Nothing,Int}[]; i = 1; n = lastindex(txt); sep = true       # sep: a comma stands before the next item
    while length(out) < 2
        while i <= n && txt[i] in (' ', '\t'); i += 1; end
        i > n && return nothing                                             # End of file
        if txt[i] == '/'
            while length(out) < 2; push!(out, nothing); end; break
        elseif txt[i] in (',', ';')
            push!(out, nothing); i += 1; continue
        end
        j = i; while j <= n && !(txt[j] in (' ', '\t', ',', ';', '/')); j += 1; end
        w = txt[i:j-1]; m = match(r"^(?:(\d+)\*)?([+-]?\d+)?$", w)
        m === nothing && return nothing                                     # Bad integer
        k = m[1] === nothing ? 1 : parse(Int, m[1]); k == 0 && return nothing
        v = m[2] === nothing ? nothing : tryparse(Int32, m[2]); (m[2] !== nothing && v === nothing) && return nothing
        for _ in 1:min(k, 2 - length(out)); push!(out, v === nothing ? nothing : Int(v)); end
        while j <= n && txt[j] in (' ', '\t'); j += 1; end
        j <= n && txt[j] in (',', ';') && (j += 1)
        i = j
    end
    return (something(out[1], 0), something(out[2], 0))                     # an empty item keeps the value, which is 0
end

"""
    fvsSetCmdLine(ses, line) -> return code

FVSSETCMDLINE: starts the session anew and reads the command line, `--keywordfile=`, `--stoppoint=code,year[,file]` and `--restart=file`, the
way cmdline.f does: the first "--", the first "=" after it, the value up to the next blank; what is between them and is none of the three names is
passed over. Then it opens the files (`FILOPN`); without a name it asks for them.
"""
function fvsSetCmdLine(ses::FvsSession, line::AbstractString)::Int
    (ses.fvsRtnCode != 0 || ses.restartcode != 0) && ses.run !== nothing && _filclose!(ses)
    for f in (:jstash, :jdstash)
        io = getfield(ses, f); io === nothing || close(io); setfield!(ses, f, nothing)
    end
    ses.keywordfile = ""; ses.stopptfile = ""; ses.restartfile = ""; ses.fvsRtnCode = 0; ses.restartcode = 0
    ses.minorstopptcode = ses.minorstopptyear = ses.majorstopptcode = ses.majorstopptyear = 0
    ses.stopstatcd = 0; ses.originalRestartCode = 0; ses.readFilePos = -1; ses.oldstopyr = -1; ses.firstWrite = true
    ses.run = nothing; ses.outfile = ""; ses.out_new = true; ses.icc = 0; ses.fvsfile = FvsFile()
    cmd = _bytes_line(line); n = length(cmd)
    n == 0 && return _filopn!(ses)
    i = 1
    while i < n
        k = _findex(cmd, "--", i)
        k == 0 && break                                                     # cmdline.f goes on one character back; `--keywordfile= name` makes it loop for ever
        i += k - 1
        ieq = _findex(cmd, "=", i)
        ieq == 0 && break
        ieq += i - 1
        iend = _findex(cmd * " ", " ", ieq + 1); iend = iend + ieq - 1
        name = cmd[i:ieq]; val = _unbytes(cmd[ieq+1:iend])
        if name == "--keywordfile="
            ses.keywordfile = _f250(val)
        elseif name == "--stoppoint="
            cy = _read_two_ints(first(val, 250))
            cy === nothing && error("FVS stops here with a run-time error: --stoppoint= needs a stop point and a year, as in --stoppoint=2,2020 (found \"$val\")")
            ses.majorstopptcode = clamp(cy[1], -1, 7); ses.majorstopptyear = cy[2]
            p = split(val, ','; limit = 3)
            ses.stopptfile = length(p) == 3 ? _f250(p[3]) : ""
            isempty(strip(ses.stopptfile)) && (ses.stopptfile = "[none]")
        elseif name == "--restart="
            ses.restartcode = 1
            isempty(val) || (ses.restartfile = _f250(val))
        elseif name == "--stopformat="                                      # not of FVS, which passes over it
            stop_format!(ses, val) || return ses.fvsRtnCode
        end
        i = iend + 1
    end
    if ses.restartcode != 0
        if !isempty(ses.keywordfile)
            println(" Specifying a keyword file conflicts with using a restart file; keyword file is ignored.")
            ses.keywordfile = ""
        end
        _open_restart!(ses) || return ses.fvsRtnCode
    end
    if ses.majorstopptcode != 0
        hd = string(" Stop point code=", lpad(ses.majorstopptcode, 2), " Year=", _fi(ses.majorstopptyear, 5))
        if ses.stopptfile != "[none]"
            try
                ses.jstash = open(ses.stopptfile, "w")
            catch e
                e isa SystemError || rethrow()
                println(" Stop point open error on file=", ses.stopptfile); ses.fvsRtnCode = 1
                return 1
            end
            println(hd, " File= ", ses.stopptfile)
        else
            println(hd, " Will stop without saving data.")
        end
    end
    return _filopn!(ses)
end
# cmdline.f counts bytes: the line as one character a byte, and back.
_bytes_line(line) = String(rstrip(first(String(Char.(codeunits(String(line)))), 1024), ' '))
_unbytes(s) = String(UInt8[UInt8(c) for c in s])

# ── filopn.f ─────────────────────────────────────────────────────────────────────────────────────────────────────────
"KWDFIL and the name `openIfClosed` starts from: up to the first \".k\", else the first \".K\". (Without either FVS loses the last character: docs/patches/filopn_name_without_extension.patch.)"
function _kwd_stems(name::String)
    for t in (".k", ".K")
        r = findfirst(t, name); r === nothing || (n = name[1:prevind(name, first(r))]; return n, n)
    end
    lowercase(splitext(name)[2]) in (".yaml", ".yml") && (n = first(splitext(name)); return n, n)     # FVSjl's own input
    return name, name
end
_now() = (Base.Libc.strftime("%m-%d-%Y", Base.time()), Base.Libc.strftime("%H:%M:%S", Base.time()))
_openable(f) = try; open(close, f, "a"); true; catch e; e isa SystemError || rethrow(); false; end

function _filopn!(ses::FvsSession)::Int
    isempty(ses.keywordfile) && return _filopn_ask!(ses)
    key = String(lstrip(ses.keywordfile)); (stem, stem2) = _kwd_stems(key)
    again = fvsGetRestartCode(ses) != 0
    ses.outfile = stem * ".out"
    if again
        ses.out_new = false
    elseif !isfile(key)
        println(" File open error on: ", key); fvsSetRtnCode(ses, 1); return 1
    end
    if !_openable(ses.outfile)
        println(" File open error on: ", ses.outfile); ses.outfile = ""; fvsSetRtnCode(ses, 1); return 1
    end
    again && return 0                                                       # the run comes from the restart file
    write(ses.outfile, ""); ses.out_new = false
    _start_run!(ses, key, String(stem), String(stem2))
    return 0
end

function _start_run!(ses::FvsSession, key::String, stem::String, stem2::String)
    (date, time) = _now()
    reader = StandReader(key; variant = ses.variant, faithful = ses.faithful, report = (date, time))
    ses.variant = reader.variant
    reader.base = stem2; reader.kr.name = _keyfn(stem)
    lists = delete_old_lists!(ListUnits(reader.kr, stem)); lists.base = stem2; lists.screen = ses.screen
    ses.run = KeyRun(reader, lists, key, stem, stem, :mainout; date = date, time = time)
    return ses.run
end

"FILOPN's questions. An empty answer takes the name of the keyword file with the usual extension."
function _filopn_ask!(ses::FvsSession)::Int
    io = something(ses.ask, stdin); met = _metric_variant(ses.variant)
    ask(q, u, tail = " ") = (print(" ENTER ", q, " (", lpad(u, 2, '0'), "):", tail, "\n"); eof(io) ? nothing : String(strip(first(readline(io), 250), ' ')))
    print("\n", " "^19, uppercase(variant_code(ses.variant)), met ? " FVS METRIC VARIANT -- RV:" : " FVS VARIANT -- RV:", FVS_VERSION_DATE, "\n\n")
    key = ask("KEYWORD FILE NAME", 15)
    if key === nothing                                                      # INITRE then finds no keywords
        ses.outfile = "fort.16"; write(ses.outfile, "")
        write("fort.15", ""); _start_run!(ses, "fort.15", "", "")
        return 0
    elseif isempty(key)
        println(" A KEYWORD FILE NAME IS REQUIRED"); _rcdset!(ses, 3); return ses.fvsRtnCode
    elseif !isfile(key)
        println(" OPEN FAILED FOR ", key); println(" A KEYWORD FILE IS REQUIRED"); _rcdset!(ses, 3); return ses.fvsRtnCode
    end
    ses.keywordfile = key; stem = first(splitext(key)); r = findlast('.', key); r === nothing || (stem = key[1:prevind(key, r)])
    K = _start_run!(ses, key, stem, String(_kwd_stems(key)[2])); kr = K.reader.kr
    kr.name = _keyfn(key); K.kwfile = key; ses.outfile = "fort.16"
    unit!(u, f) = (write(f, ""); kr.units[u] = f; push!(kr.written, f); nothing)
    for (q, u, sfx, tail) in (("TREE DATA FILE NAME", 2, "", " "), ("MAIN OUTPUT FILE NAME", 16, ".out", " "), ("TREELIST OUTPUT FILE NAME", 3, ".trl", "  "),
                              ("SUMMARY OUTPUT FILE NAME", 4, ".sum", " "), ("CHEAPOII/CALBSTAT OUTPUT FILE NAME", 13, ".chp", " "))
        f = ask(q, u, tail); f === nothing && break
        isempty(f) && (f = isempty(sfx) ? "" : stem * sfx)
        isempty(f) && continue
        if u == 2
            isfile(f) || (_openable(f) && write(f, ""))                      # MYOPEN makes one that does not exist
            isfile(f) ? (kr.units[2] = f) : println(" OPEN FAILED FOR ", f)
        elseif !_openable(f)
            println(" OPEN FAILED FOR ", f)
            u == 16 && (println(" ALL OUTPUT IS SENT TO STANDARD OUT"); ses.outfile = "")
        elseif u == 16
            write(f, ""); ses.outfile = f
        else
            unit!(u, f)
        end
    end
    isempty(ses.outfile) || write(ses.outfile, "")
    ses.out_new = false
    return 0
end
"KEYFN (base/keyrdr.f): CKEYFN, 110 characters."
_keyfn(n::AbstractString) = length(n) > 110 ? first(n, 4) * "..." * last(n, 103) : String(n)

"What the report has gained goes to its file."
function _flush_out!(ses::FvsSession)
    K = ses.run; K === nothing && return
    txt = take!(K.rep)
    s = K.s
    s === nothing || !rpt_on(s) || append!(txt, mr_take!(s; stopped = true))
    isempty(txt) && return
    isempty(ses.outfile) ? write(stdout, txt) : open(io -> write(io, txt), ses.outfile, "a")
    return
end

"FILCLOSE. The other files are open only while they are written."
function _filclose!(ses::FvsSession)
    _flush_out!(ses)
    ses.jstash === nothing || ses.firstWrite || ses.fvsfile.write || (_put_frame(ses.jstash, ses.run, UInt8[]); flush(ses.jstash))
    return
end

# ── putstd.f, getstd.f: the restart file ─────────────────────────────────────────────────────────────────────────────
_put_blob(io, b) = (write(io, htol(Int64(length(b)))); write(io, b))
_get_blob(io) = (n = ltoh(read(io, Int64)); b = read(io, n); length(b) == n || throw(EOFError()); b)
"A frame: the number of SVS pictures and the names of the files written so far, then the stand (none in the last frame)."
_put_frame(io, K::KeyRun, blob) =
    (_put_blob(io, Vector{UInt8}(join([string(svs_pictures(K)); sort!(collect(K.reader.kr.written))], "\n"))); _put_blob(io, blob))

"PUTSTD: the stand that has just stopped at stop point `code`, for which `year` was asked."
function _putstd!(ses::FvsSession, code::Int, year::Int)
    ses.fvsfile.write && code == 7 && !isempty(ses.run.s.control.error_msgs) && dbs_flush_case!(ses.run.s)      # DBSERROR has written them by now (errgro.f:651)
    ses.fvsfile.write && code != 7 && ses.run.col !== nothing && dbs_write!(ses.run.col.dbo, code in (5, 6) ? (:error, :rd_beetle) : (:error,))      # RDTREG (gradd.f:131) has written its rows
    ses.fvsfile.write && (putstd_fvs!(ses, code, year); return crn_at_stop!(ses.run.s, code))
    K = ses.run::KeyRun; s = K.s::StandState; io = ses.jstash::IOStream; kr = K.reader.kr
    if ses.firstWrite
        write(io, _RESTART_MAGIC)
        _put_blob(io, Vector{UInt8}(join((_BUILD_ID, code, year, ses.keywordfile), "\n"))); ses.firstWrite = false
    end
    t = get!(() -> zeros(Int, 5), _mrep(s).e, :itable)                      # putstd.f:144
    t[2] == 0 && (t[2] = 1; println(" FVS turned off the example tree table output."))
    _flush_out!(ses)
    # The keyword file and the stand before this one belong to the program that stops here.
    keep = (K.prev, K.reader.last, kr.rep_state, kr.io, kr.streams)
    K.prev = nothing; K.reader.last = nothing; kr.rep_state = nothing; kr.io = IOBuffer(); kr.streams = Dict{Int,IO}()
    b = IOBuffer()
    try
        Serialization.serialize(b, (K, _GETSED_I4[]))
    finally
        (K.prev, K.reader.last, kr.rep_state, kr.io, kr.streams) = keep
    end
    _put_frame(io, K, take!(b)); flush(io); crn_at_stop!(s, code)
    return
end

"The header of the restart file (cmdline.f:153-185)."
function _open_restart!(ses::FvsSession)::Bool
    f = ses.restartfile; bad(m) = (println(m); ses.fvsRtnCode = 1; false)
    isfile(f) || return bad(" Restart open error on file=" * f)
    io = try; open(f); catch e; e isa SystemError || rethrow(); return bad(" Restart open error on file=" * f); end
    ses.jdstash = io
    eof(io) && return bad(" Premature end of data on file=" * f)
    if read(io, ncodeunits(_RESTART_MAGIC)) != codeunits(_RESTART_MAGIC)
        open_fvs!(ses, io) && return _restarting!(ses)
        ses.icc = 2; return bad(" The file is not a restart file of FVSjl or of FVS, file=" * f)
    end
    h = try; split(String(_get_blob(io)), '\n'; limit = 4); catch e; e isa EOFError || rethrow(); return bad(" Premature end of data on file=" * f); end
    if h[1] != _BUILD_ID
        ses.icc = 2
        return bad(" The restart file was written by another version of FVSjl or Julia and cannot be used; run the stop again with this one. file=" * f *
                   "\n   file: " * h[1] * "\n   this: " * _BUILD_ID)
    end
    ses.restartcode = parse(Int, h[2]); ses.oldstopyr = parse(Int, h[3]); ses.keywordfile = h[4]
    return _restarting!(ses)
end
function _restarting!(ses::FvsSession)::Bool
    println(" Restarting from file=", ses.restartfile, " Year=", _fi(ses.oldstopyr, 5), " Stop point code=", lpad(ses.restartcode, 2))
    ses.originalRestartCode = ses.restartcode; ses.stopstatcd = 1
    return true
end

"GETSTD: the next stand of the restart file. At its end the return code is 2."
function _getstd!(ses::FvsSession)
    io = ses.jdstash::IOStream; old = ses.run
    old === nothing || (_flush_out!(ses); ses.icc = max(ses.icc, Int(run_code!(old))))
    eof(io) && return fvsSetRtnCode(ses, 2)
    ses.fvsfile.reading && return (K = getstd_fvs!(ses, old); K === nothing ? fvsSetRtnCode(ses, 2) : _take_run!(ses, K, old, Set{String}(), 0))
    pos = position(io); names = Set{String}(); blob = UInt8[]; npic = 0
    try
        _get_blob(io); blob = _get_blob(io)
        next = position(io); seek(io, pos)
        # A file any of the stands has written to before the stop goes on where it ends, and no picture gets the number of an older one.
        while !eof(io)
            h = split(String(_get_blob(io)), '\n'); npic = max(npic, parse(Int, h[1])); union!(names, h[2:end])
            skip(io, ltoh(read(io, Int64)))
        end
        seek(io, next)
    catch e
        e isa EOFError || rethrow()
        println(" Premature end of data on file=", ses.restartfile); return fvsSetRtnCode(ses, 1)
    end
    isempty(blob) && return fvsSetRtnCode(ses, 2)                           # the last frame has only the names
    (K, i4) = Serialization.deserialize(IOBuffer(blob))
    _GETSED_I4[] = i4
    return _take_run!(ses, K::KeyRun, old, names, npic)
end
"The run read back takes the place of `old`; the stands of its file have written to the files `names` and `npic` pictures."
function _take_run!(ses::FvsSession, K::KeyRun, old::Union{Nothing,KeyRun}, names::Set{String}, npic::Int)
    union!(K.reader.kr.written, names)
    if old !== nothing                                                      # stands of this program came before
        kr = K.reader.kr; kr0 = old.reader.kr
        union!(kr.written, kr0.written)
        for (u, f) in kr0.units; get!(kr.units, u, f); end
        own = K.s.cover isa CoverState && K.s.cover.active ? Int(K.s.control.cycle) + 2 : 0      # CVGET reads the cycles 1 to IP1
        for (i, r) in old.cover_mem; i > own && (K.cover_mem[i] = r); end
        K.svs_index_open |= old.svs_index_open; K.case = max(K.case, old.case); npic = max(npic, svs_pictures(old))
    end
    npic = K.svs_nimage = max(npic, K.svs_nimage); K.s.svs isa SVSState && (K.s.svs.nimage = npic)
    (K.date, K.time) = _now()
    s = K.s::StandState
    a = s.control.ev_x.api
    ses.api === nothing || (a isa ApiCommon ? (ses.api = a) : (s.control.ev_x.api = ses.api))
    m = _mrep(s); m.date = K.date; m.time = K.time
    dbg_restored!(s)
    s.control.error_code = Int32(0); K.icc = Int32(0)                       # ICCODE is not stored
    K.lists.screen = ses.screen
    old === nothing && rpt_on(K.s) && (_mrep(K.s).e[:svs_closed] = true)      # NIMAGE is counted when the index is opened again, by the first picture (svout.f:134)
    ses.run = K; ses.variant = s.variant
    return
end

# ── fvs.f ────────────────────────────────────────────────────────────────────────────────────────────────────────────
"The first year of cycle `c` + 1, and whether stop point `code` is due there: by `--stoppoint`, by `fvsSetStoppointCodes`."
function _stops_due(ses::FvsSession, c::Int, code::Int)
    ctl = ses.run.s.control; y1 = Int(cycle_year_at(ctl, c)); y2 = Int(cycle_year_at(ctl, c + 1))
    due(k, y) = k != 0 && (k < 0 || k == code) && (y <= 0 || y1 <= y < y2)
    return y1, ses.majorstopptyear != 0 && due(ses.majorstopptcode, ses.majorstopptyear), due(ses.minorstopptcode, ses.minorstopptyear)
end

"""
    fvsStopPoint(ses, code) -> Bool

FVSSTOPPOINT: whether the run stops at stop point `code` of the current cycle. The codes of `--stoppoint` come first and store the stand when a
file was named; then those of `fvsSetStoppointCodes`. -1 marks the end of the stand.
"""
function fvsStopPoint(ses::FvsSession, code::Int)::Bool
    ses.stopstatcd = 0
    code == -1 && (ses.restartcode = 100; ses.stopstatcd = 2; return true)
    code in (4, 6) && restart_passed!(ses, code)
    (y1, major, minor) = _stops_due(ses, code == 7 ? 0 : ses.run.run.c, code)
    (code < 7 && (major || minor)) && dbg_stop!(ses.run.s, code)
    if major
        ses.jstash === nothing || _putstd!(ses, code, ses.majorstopptyear > 0 ? ses.majorstopptyear : y1)
        ses.stopstatcd = 1; ses.restartcode = code
        return true
    end
    minor || return false
    ses.stopstatcd = 3; ses.restartcode = code
    return true
end

"""
    fvs_step!(ses) -> return code

`CALL FVS(rtnCode)`: reads the next stand, or goes on with the stopped one, and runs until the next stop point, the end of the stand or the end of
the input. See the top of this file.
"""
function fvs_step!(ses::FvsSession)::Int
    ses.fvsRtnCode == -1 && (fvsSetCmdLine(ses, "") == 0 || return ses.fvsRtnCode)
    try
        return _fvs!(ses)
    finally
        _flush_out!(ses)
    end
end

function _fvs!(ses::FvsSession)::Int
    k = fvsRestart(ses)
    (ses.fvsRtnCode != 0 || k < 0) && return ses.fvsRtnCode
    K = ses.run
    if k == 0
        K === nothing && (_rcdset!(ses, 2); return ses.fvsRtnCode)          # a restart file only: there are no keywords to read
        r = run_next!(K)
        if r === :end
            write(K.rep, K.reader.tail); empty!(K.reader.tail); K.run = nothing
            fvsSetRtnCode(ses, 2); return 2                                 # STOP (initre.f:138)
        elseif r === :skipped
            fvsSetRtnCode(ses, max(2, fvsGetICCode(ses))); return ses.fvsRtnCode
        end
        K.s.control.ev_x.api = ses.api
        run_schedule!(K)
        ses.api === nothing || api_stop!(ses.api::ApiCommon, K.s, 7)
        fvsStopPoint(ses, 7) && return 0
    end
    k > 0 && dbg_resume!(K.s, k)
    (k == 0 || k == 7) && run_start!(K)
    r = K.run::SumRun
    while r.c <= r.kw.ncyc
        if r.c == r.kw.ncyc && r.part == 1
            ses.api === nothing || api_stop!(ses.api::ApiCommon, K.s, -1)
            fvsStopPoint(ses, -1)
        end
        if r.part == 1 && r.c < r.kw.ncyc && dbg_any(K.s) && any(q -> any(_stops_due(ses, r.c, q)[2:3]), 1:2)
            _mrep(K.s).e[:stop12] = true
        end
        p = sum_advance!(r)
        (p > 0 && ses.api !== nothing) && api_stop!(ses.api::ApiCommon, K.s, p; ffe = r.kw.ffe_on, thinned = p == 3 && r.rem.tpa > 0f0)
        p < 0 && break
        p == 0 ? (r.c < r.kw.ncyc && (ses.restartcode = 0)) : fvsStopPoint(ses, p) && return 0
    end
    restart_ends!(ses)
    run_finish!(K) || fvsSetRtnCode(ses, fvsGetICCode(ses))
    return ses.fvsRtnCode
end

# ── main.f90 ─────────────────────────────────────────────────────────────────────────────────────────────────────────
fvsGetVersion() = string(strip(FVS_VERSION_STRING), " (FVSjl ", _FVSJL_VERSION, ")")
fvsGetBuildInfo() = string("Version: ", strip(FVS_VERSION_STRING), "\nOrg:     FVSjl\nRemote:  FVSjl\nBranch:  ", _FVSJL_VERSION, "\nCommit:  ", first(_BUILD_ID, 16),
                           "\nDate:    ", FVS_VERSION_DATE)
const _FVSJL_VERSION = let m = match(r"(?m)^version *= *\"([^\"]*)\"", read(joinpath(dirname(dirname(@__DIR__)), "Project.toml"), String)); String(m[1]); end

"""
    fvs_main(args; variant, ask) -> exit status

The program FVS (base/main.f90) with the arguments `args`. The exit status is ten times ICCODE, as with FVS, which also says `STOP 20` and the like.
"""
function fvs_main(args; variant::AbstractVariant = Southern(), ask::Union{Nothing,IO} = nothing)::Int
    if !isempty(args)
        a = rstrip(first(args[1], 32))
        a == "--version" && (println(fvsGetVersion()); return 0)
        a == "--build-info" && (println(fvsGetBuildInfo()); return 0)
    end
    ses = FvsSession(; variant = variant, ask = ask, api = false)
    try
        if fvsSetCmdLine(ses, fvs_join_args(args)) == 0
            while fvs_step!(ses) == 0; end
        end
    finally
        for io in (ses.jstash, ses.jdstash); io === nothing || close(io); end
    end
    i = fvsGetICCode(ses); i == 0 && return 0
    code = 1 <= i <= 5 ? 10i : 10
    println(stderr, "STOP ", code)
    return code
end
