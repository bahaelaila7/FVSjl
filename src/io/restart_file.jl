# =============================================================================
# restart_file.jl — restart files of the Fortran programs in the session (src/api/session.jl): PUTSTD, GETSTD and the file's header.
#
# FVSjl's own restart file (session.jl) is the default. A file that does not begin as one of those is read as the restart file of the Fortran program of the
# same variant (restart_layout.jl, restart_read.jl), and `--stopformat=fvs` makes `--stoppoint` write one (restart_state.jl). A stand read from one goes on
# with what the record has, as FVS does.
# =============================================================================

"What a session knows of restart files of the Fortran programs."
mutable struct FvsFile
    write::Bool                             # --stopformat=fvs
    reading::Bool                           # --restart= names one
    code::Int; variant::Union{Nothing,AbstractVariant}
    stumps::Vector{CutRecord}               # ISHOOT, DSTUMP, PRBREM, JSHAGE as the stands so far have left them
    biomass::Dict{Symbol,Float32}           # FIAVBC's totals of TSTV1 (_r_biomass!)
    nrpts::Int                              # reports of the stopped stands in the scratch file
end
FvsFile() = FvsFile(false, false, 0, nothing, CutRecord[], Dict{Symbol,Float32}(), 0)

"--stopformat="
function stop_format!(ses, val::AbstractString)::Bool
    f = lowercase(strip(val)); ses.fvsfile.write = f == "fvs"
    f in ("fvs", "fvsjl") && return true
    println(" --stopformat= is fvs or fvsjl, not ", val); ses.fvsRtnCode = 1; return false
end
"A run made from a file comes to stop point `code`. 4: EVMON has made the variables of after the thinning, see `getstd_fvs!`. 6: ESTUMP's list before ESUCKR takes it."
function restart_passed!(ses, code::Int)
    r = ses.fvsfile; r.reading || return
    code == 4 && (merge!(ses.run.s.control.ev_sumf, r.biomass); empty!(r.biomass); return)
    l = ses.run.s.control.cut_log; length(r.stumps) < length(l) && resize!(r.stumps, length(l)); copyto!(r.stumps, l); return
end
"Before the end of the stand: ESOUT and GENPRT print the scratch files and delete them."
function restart_ends!(ses)
    r = ses.fvsfile
    r.reading ? (restart_tables!(ses.run); _drop_scratch(ses.run)) : r.write && !ses.firstWrite && _take_scratch!(ses.run, r.nrpts)
    r.nrpts = 0; return
end

"Models with a state that PUTSTD does not store."
const _RST_LOST = (:dfb => "Douglas-fir beetle", :dftm => "Douglas-fir tussock moth", :mpb => "mountain pine beetle", :wsbwe => "western spruce budworm", :wwpb => "westwide pine beetle",
                   :wpbr => "white pine blister rust")

"PUTSTD: the stand of the session, stopped at `code`, for which `year` was asked."
function putstd_fvs!(ses, code::Int, year::Int)
    K = ses.run; io = ses.jstash; n = ses.fvsfile.nrpts
    ses.firstWrite && (write_header(io, RstHeader(code, year, ses.keywordfile)); ses.firstWrite = false)
    t = get!(() -> zeros(Int, 5), _mrep(K.s).e, :itable)                    # putstd.f:144
    t[2] == 0 && (t[2] = 1; println(" FVS turned off the example tree table output."))
    for (f, name) in _RST_LOST
        getfield(K.s, f) === nothing || println(" The restart file of FVS has no place for the ", name, " model: a run that goes on from it is without that model.")
    end
    c = K.s.control
    c.lsprut && any(!=(_NO_STUMP), c.cut_log) && println(" The restart file of FVS has no place for cut stumps: in a run that goes on from it those of this cycle do not sprout.")
    _flush_out!(ses)
    write_common(io, common_of(K, code, n)); flush(io); _put_scratch(K, K.base, n)
    ses.fvsfile.nrpts = n + length(get(_mrep(K.s).e, :gen, ()))
    return
end

"The header of the restart file `io` (cmdline.f:153-185). `false`: it is none."
function open_fvs!(ses, io::IO)::Bool
    seekstart(io); h = try; read_header(io); catch e; e isa Union{ArgumentError,EOFError} || rethrow(); return false; end
    r = ses.fvsfile; r.reading = true; r.code = h.code; at = position(io)
    ses.variant = r.variant = eof(io) ? ses.variant : _restart_variant(io, ses.variant); seek(io, at)
    ses.restartcode = h.code; ses.oldstopyr = h.year; ses.keywordfile = h.key
    return true
end
"The variant that wrote the file: the one the session has, or the one whose layout and VARACD the first stand has."
function _restart_variant(io::IO, variant::AbstractVariant)::AbstractVariant
    at = position(io); w = lowercase(variant_code(variant))
    for v in [w; filter(!=(w), _RST_VARIANTS)]
        seek(io, at)
        c = try; read_common(io, v); catch e; e isa Union{ArgumentError,EOFError,BoundsError,InexactError,OverflowError} || rethrow(); nothing; end
        c !== nothing && lowercase(fstr(c, :VARACD)) == v && return v == w ? variant : variant_from_code(uppercase(v))
    end
    return variant
end
const _RST_VARIANTS = split("ak bc bm ca ci cr cs ec em ie kt ls nc ne oc on op pn sn so tt ut wc ws")

"GETSTD: the run made from the next stand of the file, after the run `old`. `nothing` at the end; DSTASH takes a file that ends inside a stand for that, too."
function getstd_fvs!(ses, old)::Union{Nothing,KeyRun}
    io = ses.jdstash; r = ses.fvsfile; v = r.variant::AbstractVariant; key = String(lstrip(ses.keywordfile)); (stem, stem2) = String.(_kwd_stems(key))
    c = try; read_common(io, lowercase(variant_code(v))); catch e; e isa EOFError || rethrow(); return nothing; end
    (date, time) = _now(); (n, s) = old === nothing ? (1, nothing) : (old.case + 1, old.s)
    K = run_of(c, v, r.code, RestartRun(key, stem, stem2, date, time); case = n, prev = s, stumps = r.stumps)
    K.lists.fst_open = val(c, :FSTOPEN) != 0                              # FVSSTAND: the unit itself is not open any more, the rows go to fort.27 (fvsstd.f:113)
    r.code <= 2 && ffe_snapshot_hpct!(K.s)                                # FMSDIT ran before stop point 1
    empty!(r.biomass)                                                     # stop points 2 and 3: EVMON makes the variables of after the thinning with OAGBIOCUR, FVS_FIAVBC_Summary is of TSTV1
    x = (K.s::StandState).control; r.code in (2, 3) && x.fia_nvb && for f in FIAVBC_BIO_FIELDS; r.biomass[f] = x.ev_sumf[f]; x.ev_sumf[f] = s === nothing ? 0f0 : get(s.control.ev_sumf, f, 0f0); end
    _get_scratch!(K, c, stem)
    restart_svs!(K, c, r.code, stem)
    return K
end
