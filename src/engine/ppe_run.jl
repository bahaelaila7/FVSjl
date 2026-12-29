# =============================================================================
# ppe_run.jl — the landscape program: FVS with the Parallel Processing Extension (PPE), ppbase/src/ppmain.f.
#
# Many stands are projected side by side, one master cycle at a time. Source: the parent of commit bc6e2377 of
# ForestVegetationSimulator (PPE was deleted there); file names below are of ppbase/src. The program is driven by the master
# keywords (ppe_keywords.jl); docs/design/PPE_PORT.md lists every keyword and routine.
#
# FVS keeps one stand in COMMON and swaps stands through direct access files (PUTSTD/GETSTD). Here each stand is its own
# `StandState` with its own `SumRun` (io/summary.jl), advanced by `sum_step!`, one call per stand cycle; the swapping
# routines have no counterpart. A new stand (automatic replication, split of a stand for a harvest target, alternative of an event)
# is a deep copy.
# =============================================================================

const PPE_MXSTND = 10000             # PPEPRM.F77
const PPE_MXNBS = PPE_MXSTND * 7
const PPE_MXHRVP = 10
const PPE_NSET = "\$*\$*"              # ppeblk.f NSET, NOTSET: "no selection"
const PPE_NOTSET = "\$*"^13

"The program ends here: GRSTOP, STOP, or an ERRGRO(.FALSE., n)."
struct PpeStop <: Exception end

"One decision of PPEVMI: which group, and what is in memory when the group is scheduled."
struct PpeChoice
    phase::Int
    group::Tuple{Int,Int}                        # event and group number; (0, 0) = the labels no group has
    events::Vector{Int}                          # the events of all alternatives
    rest::Vector{String}                         # RNLS
    rng::Any; vars::Dict{String,Float32}; xreg::Vector{Float32}     # COMMON as the alternative before left it
    genid::Dict{Symbol,IOBuffer}
    imgpts::Matrix{Int32}                        # IMGPTS: which activities each cycle finds (ppe_dates.jl)
    iseqdn::Int                                  # ISEQDN, the running number of what is scheduled or done: not in the template either
    again::Bool                                  # a new part of the stand: it enters GRINCR later, which starts with OPCSET
end

"One stand of the landscape run: PPE's per-stand arrays (PPCNTL.F77, PPHVCM.F77) and the stand itself."
mutable struct PpeStand
    s::StandState
    run::Any                         # SumRun
    stdid::String                    # STDIDS, 26 characters
    mgmid::String                    # MGMIDS, 4 characters
    cisn::String                     # CISNUM, 11 characters: stand number (I4), then one digit per branch or replication
    brchwt::Float32                  # BRCHWT
    area::Float32                    # AREAS
    samwt::Float32                   # SAMWTS
    phase::Int                       # ISNKEY(,4): the EVMON phase the stand was split in; 0 = none
    ipmode::Int                      # IPMODE: 1 = projected alone to the end of the master cycle, 2 = interacts
    labels::Union{Nothing,Vector{String}}    # SLSETS / LNSETS (`nothing` = -1)
    icyc::Int                        # ICYC
    incyc::Int                       # INCYC
    done::Bool                       # GROEND has run
    todo::Vector{PpeChoice}          # alternatives of events to take while a cycle is being repeated, those taken in this cycle,
    done_ev::Vector{PpeChoice}       #   and those a new branch has still to take (ppe_events.jl)
    replay::Any
    ihvsta::Vector{Int}              # IHVSTA(istnd, 1:MXHRVP)
    irecnt::Int                      # IRECNT when the stand was stored
    hv::Dict{Symbol,Any}             # other multistand policy values of the stand
    snap::Any                        # the stand and its SumRun at the start of the cycle
end
PpeStand(a...) = PpeStand(a..., nothing)

"What DISPLY would print for one stand and cycle (STOPRT's record)."
struct PpePrt
    istnd::Int; cisn::String; loc::Int; typ::Int; icyc::Int
    jyr::Int; ifint::Int; ioage::Int
    dist::Any; comp::Any; samp::Any; ontrem::Float32; before::Any; after::Any; ifst::Int
end

"The PPE COMMON blocks PPCNTL, PPEXCM, PPHVCM, PPSPLA, PPSPNB, PPSPRD, PPGPCM: the state of one landscape run."
mutable struct PpeRun
    kr::KeywordReader
    base::String
    variant::AbstractVariant
    faithful::Bool
    date::String
    time::String
    ms::StandState                   # carries the master's report (JOSTND); it is no stand of the run
    st::Vector{PpeStand}             # stands 1:NOSTND
    isnsrt::Vector{Int}              # ISNSRT
    istnd::Int
    prev::Union{Nothing,StandState}  # the stand read last: what stays in COMMON when the next one is read
    log::IOBuffer                    # the progress notes on the terminal
    files::Dict{Int,IOBuffer}        # what was written to each unit but the main report's
    joprt::Int                       # JOPPRT = JOSTND: 16, or the unit a DEBUG card names
    gen::Vector{IOBuffer}            # GENRPT's reports, shared by all stands and printed at the end of the run
    regt::IOBuffer                   # JOREGT, the regeneration output
    # keyword and schedule state (ppinit.f, ppeblk.f)
    lin1st::Bool; lrestr::Bool; lastin::Bool; leorun::Bool; pdebug::Bool
    lmint::Bool; lmcyc::Bool; lstyr::Bool
    miy::Vector{Int}                 # MIY(1:MAXCY1): lengths until MSTIME makes them years
    mncyc::Int; micyc::Int
    lpause::Vector{Bool}
    naurps::Int
    cautid::String; nautid::Int
    ltmpac::Bool; ltmpad::Bool
    template::Any                    # MSTRPT's option pattern (`nothing` = OPINIT's empty one)
    lareas::Bool
    # output options
    lcmps::Bool; lacts::Bool; lsum::Bool; lsndcp::Bool; lsmpt::Bool; lhist::Bool; lbwts::Bool
    jcpcmp::Int; jcpsum::Int; jlbwts::Int; johist::Int
    clbwid::String; cmpid::String
    nbygrp::Int
    mgm::NTuple{2,String}; sid::NTuple{2,String}; csisn::String; clisn::String; slsplb::Vector{String}; slhplb::String
    hist::Vector{Any}                # HISTRD's table
    prt::Vector{PpePrt}; navprt::Int # STOPRT's records and NAVPRT, the number of the last one used
    ptstv1::Vector{Float32}; lptst1::Bool    # PTSTV1, LPTST1: the policy variables of the event monitor
    lsystem::Bool                    # CALL SYSTEM is carried out
    # space (ppsp*.f), neighbours and multistand policies
    sp::Any
    hv::Any
    jexopt::Int
    pokl::Float32; povk::Float32     # POKILL(1), POVOLK(1) of the last FMPOFL (fmpphv.f)
    ffcom::Tuple{Int32,Float32}      # /FFCOM/ (ffert.f): not stored by stand
    # interaction
    gp::WwpbGP
    wwpb::Any                        # WwpbPpe, set by BMPPIN
    written::Set{String}             # files this run has begun (ppe_write_file!)
    wctx::Any                        # WwpbPpeCtx and the beetle's stand arrays
    svs_n::Int; svs_com::Any         # NIMAGE, and the stand whose SVS arrays are the common ones
    pause_file::String
    save::Union{Nothing,Vector{UInt8}}
    iopsrt::Vector{Int32}            # IOPSRT as the stands loaded so far have left it (ppe_dates.jl)
    crn::Vector{Tuple{Float32,Float32,Float32,Bool}}         # crown.f's CRNMLT, DLOW, DHI, ICFLG, which all stands share (crn_keep!)
    lists::Any                       # ListUnits: the files of TREELIST, CUTLIST, ATRTLIST, FVSSTAND and SNAGOUT (io/report_treelists.jl)
    nend::Int                        # stand cycles completed so far (GRCEND), and of the reports in `gen` with rows written there: where a row begins,
    ends::Dict{Int,Vector{NTuple{2,Int}}}    # and the number of the cycle that it closes (`ppe_row_end!`)
    evcod::Any; evlast::Any          # IEVCOD, the constants and TSTV5 as the stands loaded so far have left them, and the last of these stands
end
Base.deepcopy_internal(p::PpeRun, ::IdDict) = p        # a stand's link to the run stays the same when the stand is copied

"What a stand knows of the landscape run it belongs to (`control.ev_x.ppe`)."
mutable struct PpeLink
    P::PpeRun
    istnd::Int
    after::Int                       # a branch made in EVMON phase 1 or 2 is on its first cycle: the phase
    hook::Any                        # called after the event monitor of each phase, on trial copies (ppe_policy.jl)
    ippcl::Int                       # EVMON's IPPCL: 2 = a trial, events take their first alternative
    proj::Any                        # HVPROJ: a trial run goes on to the fire model, where this is called (ppe_external.jl)
    quiet::Bool                      # a trial, or a part of a cycle that is gone through again: no rows and no lists
end
PpeLink(P, i) = PpeLink(P, i, 0, nothing, 1, nothing, false)
ppe_link(s) = s.control.ev_x.ppe::Union{Nothing,PpeLink}
"PPBRPH (ppbrph.f): the phase in which a new branch was split off, 0 for a stand that starts its cycle in the ordinary way."
ppe_phase(s) = (l = ppe_link(s); t = l.P.st[l.istnd]; isempty(t.todo) ? 0 : t.todo[end].phase)

function PpeRun(kr::KeywordReader, base::AbstractString, variant::AbstractVariant; faithful::Bool, date, time, pause_file)
    ms = StandState(variant; faithful = faithful)
    m = MainReport(date, time); ms.control.ev_x.mrep = m
    m.e[:ppe] = true
    P = PpeRun(kr, String(base), variant, faithful, String(date), String(time), ms, PpeStand[], Int[], 0, nothing, IOBuffer(),
               Dict{Int,IOBuffer}(), 16, IOBuffer[], IOBuffer(),
               true, false, false, false, false, false, false, false, zeros(Int, MAXCY1), 0, 1, fill(false, MAXCYC), 1, "0000", 0,
               false, false, nothing, false,
               true, true, true, true, true, false, false, 0, 0, 16, 14, " LBW", PPE_NSET, 0,
               (PPE_NSET, PPE_NSET), (PPE_NOTSET, PPE_NOTSET), "-1", "-1", String[], "", Any[],
               PpePrt[], 0, zeros(Float32, 10), false, true, PpeSpace(), PpeHarvest(), -1, 0f0, 0f0, (Int32(-1), 0f0), WwpbGP(), nothing, Set{String}(), nothing, 0, nothing, String(pause_file), nothing, zeros(Int32, _OP_MAXACT), Tuple{Float32,Float32,Float32,Bool}[], delete_old_lists!(ListUnits(kr, String(base))), 0, Dict{Int,Vector{NTuple{2,Int}}}(), nothing, nothing)
    kr.rep_state = ms
    return P
end

# ── output ───────────────────────────────────────────────────────────────────────────────────────────────────
"The buffer of a Fortran output unit; 16 (or the unit DEBUG named) is the main report."
ppe_unit(P::PpeRun, u::Integer) = u == P.joprt ? _mrep(P.ms).out : get!(() -> IOBuffer(), P.files, Int(u))
ppo(P::PpeRun) = _mrep(P.ms).out                       # JOPPRT = JOSTND
pw(P::PpeRun, f::String, list...) = (ffmt(ppo(P), f, list...); nothing)
pnote(P::PpeRun, f::String, list...) = (ffmt(P.log, f, list...); nothing)

const _PPERR = Dict(
    1 => ("SPACE ON DIRECT ACCESS FILE IS DEPLETED.", 4),
    2 => ("GLOBAL ACTIVITY STORAGE IS FULL.  OPTION IS IGNORED.", 3),
    3 => ("GLOBAL OPTIONS ONLY USE REAL YEARS.", 3),
    4 => ("MAXIMUM NUMBER OF STANDS HAS BEEN EXCEEDED.", 3),
    5 => ("INVENTORY YEAR FOR CURRENT STAND IS PAST THE MASTER STARTING YEAR.", 3),
    6 => ("MAXIMUM NUMBER OF CYCLES EXCEEDED.", 3),
    7 => ("KEYWORD IS ILLEGAL WHEN IT FOLLOWS RESTART.", 3),
    8 => ("NO STANDS OR DATA TO PROCESS.", 2),
    9 => ("ILLEGAL ATTEMPT TO REDEFINE THE MASTER TIME INTERVALS, STARTING YEAR, OR NUMBER OF CYCLES.", 3),
    10 => ("MAXIMUM NUMBER OF: 1) STANDS*CYCLES, OR 2) UNIQUE INTERNAL STAND NUMBERS HAS BEEN EXCEEDED;", 3),
    11 => ("TOO MANY YEARS/HARVESTS; COMPOSITE YIELD TABLE CAN NOT BE COMPUTED.", 3),
    12 => ("PRINT-DATA ELEMENT DESCRIPTION WORD DOES NOT MATCH VALUE FOUND IN THE DATA BASE.", 4),
    13 => ("A BRANCH CAN NOT BE TRACED BACK TO THE BEGINNING OF THE PROJECTION.", 4),
    14 => ("MAXIMUM BRANCH NODES EXCEEDED.", 3),
    15 => ("ILLEGAL ATTEMPT TO CREATE A BRANCH BEFORE FIRST MASTER CYCLE; FIRST ALTERNATIVE IS SCHEDULED.", 3),
    16 => ("TOO MANY MULTISTAND POLICIES.  KEYWORD IGNORED.", 2))

"PPERRP (pperrp.f): PPE's error messages. `lretrn = false` stops the program."
function pperrp!(P::PpeRun, lretrn::Bool, n::Int)
    txt, sev = _PPERR[n]
    pw(P, "(/' ********   PPE',I2.2,' ERROR:  ',A)", n, txt)
    n == 10 && pw(P, "(T27,'STAND TABLES CAN NOT BE PROCESSED.')")
    rcdset!(P.ms, sev)
    lretrn || throw(PpeStop())
    return
end

# ── the stand list ─────────────────────────────────────────────────────────────────────────────────────────
nostnd(P::PpeRun) = length(P.st)
"C11SRT (c11srt.f) on CISNUM: the order the stands are processed in. The keys are unique, so any sort gives the same order."
ppe_sort!(P::PpeRun) = (P.isnsrt = sort(1:nostnd(P); by = i -> P.st[i].cisn); nothing)
"C26SRT (c26srt.f) on STDIDS, with its order of equal ids."
function ppe_idsort(P::PpeRun)
    ix = zeros(Int, nostnd(P)); ppe_index_qsort!(ix, [t.stdid for t in P.st]; lseq = true)
    return ix
end

# GETSTD also brings back IRECNT, the count of keyword records, as it was when the stand was stored: the counts in messages after PROJECT
# and YIELDS go on from there.
ppe_getstd!(P::PpeRun, t::PpeStand) = (P.kr.record_count = t.irecnt; P.pdebug && _tr_econ(P, ppe_link(t.s).istnd, t.s, t.icyc, "ECNGET"); ppe_opsrt!(t.s, _opcom(t.s)); ppe_evcod!(P, t.s); nothing)
# It brings back ICOD-1 places of IEVCOD, the constants from ITOPRM on and ITST5 places of TSTV5 (getstd.f:301, :688, :747); an IF that did
# not compile can read behind them (`EvLeft`).
function ppe_evcod!(P::PpeRun, s::StandState)
    if P.evcod === nothing
        (P.prev === nothing || P.prev.control.ev_x.code === nothing) && return
        P.evcod = deepcopy(P.prev.control.ev_x.code)
    end
    q = P.evcod::EvCode; P.evlast === nothing || ev_tst5!(q, P.evlast)
    P.evlast = s; ev_tst5!(q, s); s.control.ev_x.code === nothing && return
    e = s.control.ev_x.code::EvCode; n = e.icod - 1; k = e.itoprm
    copyto!(q.cod, 1, e.cod, 1, n); copyto!(e.cod, n + 1, q.cod, n + 1, length(q.cod) - n)
    copyto!(q.con, k, e.con, k, length(q.con) - k + 1); copyto!(e.con, 1, q.con, 1, k - 1); copyto!(e.tst5, q.tst5)
    return
end

# PPWEIG (ppweig.f): the weight of a stand in the composites.
function ppweig(P::PpeRun, i::Int; tr::Bool = false)::Float32
    t = P.st[i]
    w = P.lareas ? t.area : t.samwt
    w <= 0f0 && (w = 1f0)
    tr && P.pdebug && _tr_ppweig(P, i, t.brchwt * w)
    return t.brchwt * w
end

"A copy of a stand and its projection. The report buffers and the run itself stay shared."
function ppe_clone(P::PpeRun, s::StandState, run)
    d = IdDict{Any,Any}()
    share!(x) = (d[x] = x)
    share!(ppo(P)); share!(P.regt); share!(P.gen); foreach(share!, P.gen); foreach(share!, values(P.files)); share!(s.variant)
    s2, r2 = Base.deepcopy_internal((s, run), d)
    s2.svs isa SVSState && svs_ppe_adopt!(s2.svs, P.svs_com)
    return s2::StandState, r2
end

# ── schedule (instnd.f, sched.f, inscyc.f, mstime.f) ───────────────────────────────────────────────────────────────
"INSCYC (inscyc.f): make `ibound` years after IY(ifrom) a cycle boundary. Returns (ISPOT, NCYC); ISPOT 0 = it was one already."
function ppe_inscyc!(iy::Vector{Int}, ncyc::Int, ifrom::Int, ibound::Int; tr = nothing)
    tr === nothing || return _tr_inscyc!(tr, iy, ncyc, ifrom, ibound)
    y = iy[ifrom] + ibound; ispot = 0; past = true
    for i in ifrom:ncyc+1
        ispot = i
        iy[i] > y && (past = false; break)
        iy[i] == y && return 0, ncyc
    end
    if past                                             # the last year is before `y`: it becomes `y` (label 100)
        iy[ncyc+1] = y
        return ispot, ncyc
    end
    ncyc += 1
    for k in ncyc+1:-1:ispot+1; iy[k] = iy[k-1]; end
    iy[ispot] = y
    return ispot, ncyc
end

# MSTIME (mstime.f): the master schedule, from the first stand where no master keyword gave it.
function ppe_mstime!(P::PpeRun, ncyc::Int, iy1::Int)::Int
    if !P.lmcyc
        P.mncyc = ncyc
        ncyc > 0 || (ncyc = 1; P.mncyc = 1; P.lmcyc = true)
    end
    P.lstyr || (P.lstyr = true; P.miy[1] = iy1)
    P.lmint = true
    for i in 2:MAXCY1; P.miy[i] += P.miy[i-1]; end
    P.pdebug && pw(P, "(/' IN MSTIME, MNCYC =',I3,'; MIY ='/((1X,20I5)))", P.mncyc, P.miy[1:P.mncyc+1])
    return ncyc
end

# INSTND from NCYC on, and SCHED: the cycle years of a stand, which include every master year. Returns (IY, NCYC, INCYC).
function ppe_schedule!(P::PpeRun, s::StandState)
    c = s.control; miy = P.miy
    ncyc = Int(c.ncycle)
    nostnd(P) == 1 && (ncyc = ppe_mstime!(P, ncyc, Int(c.cycle_year[1])))
    ncyc <= 0 && (ncyc = P.mncyc)
    ncyc > MAXCYC && (ncyc = MAXCYC)
    iy = zeros(Int, MAXCY1 + 1); iy[1] = Int(c.cycle_year[1])
    iy[1] > miy[1] && pperrp!(P, false, 5)
    if c.ev_x.timeint_all || any(>(0), @view c.cycle_lengths[2:MAXCY1])                     # TIMEINT: the years are the user's
        all = c.ev_x.timeint_all ? Int(c.year) : 10
        for i in 2:MAXCY1; iy[i] = iy[i-1] + (c.cycle_lengths[i] > 0 ? Int(c.cycle_lengths[i]) : all); end
    else
        ncyc = 1
        for j in 1:P.mncyc+1
            while iy[ncyc] < miy[j]
                ncyc += 1
                ncyc > MAXCYC && pperrp!(P, false, 6)
                iy[ncyc] = miy[j] - iy[ncyc-1] >= 16 ? iy[ncyc-1] + 10 : miy[j]
            end
        end
    end
    for yr in c.cycleat_years
        (yr <= iy[1] || yr >= iy[ncyc+1]) && continue
        for i in 1:ncyc
            iy[i] < yr < iy[i+1] || continue
            ncyc += 1; ncyc > MAXCYC && (ncyc = MAXCYC)
            for k in ncyc+1:-1:i+2; iy[k] = iy[k-1]; end
            iy[i+1] = Int(yr)
            break
        end
    end
    # SCHED
    nc2 = ncyc + 1; ic2 = 1; mc2 = P.mncyc + 1
    if P.pdebug                                                                           # sched.f:57
        pw(P, "(/' IN SCHED: MNCYC=',I3,'; NCYC=',I3,'; MICYC=',I3,'; INCYC= ',I3,'; ICYC= ',I3)", P.mncyc, ncyc, P.micyc, 0, 1)
        z = copy(iy); any(!=(0), @view z[ncyc+1:end]) || (z[ncyc+1:end] .= -1)            # an IY that INITRE left unset is -1
        pw(P, "(' MIY=',20I5)", P.miy[1:mc2]); pw(P, "('  IY=',20I5)", z[1:nc2])
    end
    for im2 in 1:mc2
        while true
            ic2 += 1                                                                      # 10
            ic2 > MAXCY1 && pperrp!(P, false, 6)
            nyrs = miy[im2] - iy[ic2-1]                                                   # 15
            while nyrs < 0
                ic2 -= 1; ic2 < 2 && throw(PpeStop())                                     # STOP 'ERROR IN SCHED'
                nyrs = miy[im2] - iy[ic2-1]
            end
            nyrs == 0 && break
            if ic2 > nc2
                nyrs > 16 ? (nyrs = 10) : nyrs > 12 && (nyrs = nyrs ÷ 2)
                iy[ic2] = iy[ic2-1] + nyrs
            end
            iy[ic2] == miy[im2] && break
            iy[ic2] < miy[im2] && continue
            _, ncyc = ppe_inscyc!(iy, ncyc, ic2 - 1, nyrs; tr = P.pdebug ? (P, 1, 10) : nothing)
            nc2 += 1
            break
        end
    end
    k = findfirst(==(miy[mc2]), @view iy[2:MAXCY1])
    ncyc = k === nothing ? MAXCY1 - 1 : k
    j = findfirst(==(miy[1]), @view iy[1:MAXCYC])
    P.pdebug && _tr_sched2(P, iy, ncyc, (j === nothing ? MAXCYC : j) - 1, 1, 1)
    return iy, ncyc, (j === nothing ? MAXCYC : j) - 1
end

# SCHED2 (sched.f): INCYC, the stand cycle that ends with the master cycle. In mode 2 the master cycle holds one stand cycle only.
function ppe_sched2!(P::PpeRun, t::PpeStand)
    s = t.s; c = s.control
    iy = Int.(c.cycle_year); push!(iy, 0); ncyc = Int(c.ncycle_eff); n0 = ncyc
    myr = P.miy[P.micyc]
    ispot, ncyc = ppe_inscyc!(iy, ncyc, t.icyc, myr - iy[t.icyc]; tr = P.pdebug ? (P, t.icyc, t.icyc > 1 ? iy[t.icyc] - iy[t.icyc-1] : 10) : nothing)
    if ispot == 0
        j = findfirst(i -> iy[i] == myr, t.icyc:MAXCYC)
        ispot = j === nothing ? MAXCYC : t.icyc + j - 1
    end
    t.incyc = ispot - 1
    idel = ispot - t.icyc - 1
    if t.ipmode > 1 && idel > 0
        ncyc -= idel
        for i in t.icyc:ncyc; iy[i+1] = iy[i+idel+1]; end
        pw(P, "(/' NOTE:',I3,' CYCLE(S) WAS(WERE) DELETED FROM INTERNAL',' STAND NUMBER ',A11,'; STAND ID: ',A26,'  MGMTID: ',A4/T9," *
              "'MASTER CYCLE NUMBER',I3,' COVERS YEARS',I5,' TO',I5)", idel, t.cisn, t.stdid, t.mgmid, P.micyc, P.miy[P.micyc-1], myr)
        # (INCYC is not reset: it counts the deleted cycles too, but mode 2 grows the stand by exactly one cycle)
        P.pdebug && _tr_sched2(P, iy, ncyc, t.incyc, t.icyc, t.ipmode)
        t.incyc = t.icyc
    elseif P.pdebug
        _tr_sched2(P, iy, ncyc, t.incyc, t.icyc, t.ipmode)
    end
    if ncyc != n0 || any(iy[i] != c.cycle_year[i] for i in 1:MAXCY1)
        ppe_set_years!(s, iy, ncyc)
        t.run.kw = merge(t.run.kw, (ncyc = ncyc,))
        o = _opcom(s); o === nothing || _op_cycl!(o, ncyc, _op_iy(s))
        op_cset!(s, t.icyc)
    end
    return
end

function ppe_set_years!(s::StandState, iy::Vector{Int}, ncyc::Int)
    c = s.control
    c.ev_x.ppe_iy = Int32.(iy[1:MAXCY1]); copyto!(c.cycle_year, c.ev_x.ppe_iy)
    c.ncycle_eff = Int32(ncyc); c.ncycle = Int32(ncyc)
    return
end

# ── one stand is read (instnd.f) ───────────────────────────────────────────────────────────────────────────
function ppe_instnd!(P::PpeRun)
    kr = P.kr; prev = P.prev
    nostnd(P) + 1 > PPE_MXSTND && pperrp!(P, false, 4)
    ist = P.istnd = nostnd(P) + 1
    gp_adsd!(P.gp, ist)
    P.pdebug && pw(P, "(/' IN INSTND, CALLING INITRE, ISTND =',I4)", ist)
    s = StandState(P.variant; faithful = P.faithful); c = s.control
    if prev !== nothing
        c.ak_forfound = prev.control.ak_forfound; c.dbs_out_file = prev.control.dbs_out_file; c.dbs_inited = prev.control.dbs_inited
        s.variant isa BritishColumbia && (c.bc_crlnccf = bc_crlnccf_left(prev))
    end
    m = MainReport(P.date, P.time); m.out = ppo(P); c.ev_x.mrep = m
    prev === nothing || (m.e[:ipvec] = prev.control.ipvec; m.e[:imodty] = Int(prev.plot.model_type))    # still in COMMON, as in next_stand!
    m.e[:ppe] = true; m.e[:gen] = P.gen; m.e[:regt] = P.regt
    c.ev_x.ppe = PpeLink(P, ist); c.es_iprint = Int32(0)                  # esinit.f:50: PPE prints no regeneration tables by default
    kr.rep_state = s
    tm = P.ltmpac ? ppe_template_load!(P, s) : nothing
    prev === nothing || copyto!(c.ipvec, prev.control.ipvec)             # IPVEC, as in read_stand
    d = kr.dbstk::Union{Nothing,DbStack}                                 # GRINIT: DBINIT; each stand keeps its own /DBSTK/ (putstd.f, chput.f)
    d === nothing || (kr.dbstk = DbStack(copy(d.subnam), 0, d.wk4, d.sdi, d.ieqn, d.itodo, d.saved))      # the SAVEd locals are the program's
    reason = initialize!(s, kr, P.base; inherited_format = prev === nothing ? "" : prev.control.tree_format,
                         inherited_seed = prev === nothing ? nothing : prev.rng.ss, inherited_jsp = prev === nothing ? nothing : prev.coef.code_alpha)
    ppe_template_merge!(s, tm)
    rcdset!(P.ms, Int(c.error_code))
    kr.rep_state = P.ms
    if reason !== :process
        reason === :eof && errgro!(s, 2; irecnt = kr.record_count)
        throw(PpeStop())
    end
    prev === nothing || ppe_carry_commons!(s, prev)
    P.prev = s
    t = PpeStand(s, nothing, rpad(first(strip(s.plot.stand_id), 26), 26), rpad(first(strip(s.plot.mgmt_id), 4), 4), "", 1f0, 0f0, 0f0, 0, 1,
                 c.lbsets ? copy(something(c.stand_labels, String[])) : nothing, 1, 0, false, PpeChoice[], PpeChoice[], nothing, zeros(Int, PPE_MXHRVP), kr.record_count,
                 Dict{Symbol,Any}())
    push!(P.st, t); push!(P.isnsrt, ist)
    P.ltmpad && ppe_template_store!(P, s)
    P.ltmpad = false
    iy, ncyc, t.incyc = ppe_schedule!(P, s)
    ppe_set_years!(s, iy, ncyc)
    notre!(s); setup_growth!(s); compute_volumes!(s)
    crn_keep!(P, s, Int(cycle_year_at(c, 0)), true)
    t.cisn = lpad(ist, 4) * "0000000"
    t.samwt = s.plot.sample_weight
    if c.svs_on                                                         # SVSTART
        stem = isempty(c.svs_keystem) ? P.base : c.svs_keystem
        svs_start!(s, stem; nimage0 = P.svs_n, new_index = P.svs_com === nothing, common = P.svs_com)
        P.svs_com === nothing && (P.svs_com = s.svs)
        ppe_svs_put!(P, t)
    end
    ppe_begin!(P, t)
    P.kr.heading_done = true
    return t
end

# What INITRE does not reset between two stands that are read one after the other (the same carries as run_keyfile's).
function ppe_carry_commons!(s::StandState, prev::StandState)
    c = s.control; pc = prev.control
    c.cr_ispmap13_bh |= pc.cr_ispmap13_bh
    ev_carry!(s, prev); c.ev_x.sql_rval = pc.ev_x.sql_rval
    copyto!(c.fm_tcwd, pc.fm_tcwd); cfim_carry!(c.cfim, pc.cfim, s.variant)
    carry_tree_slots!(s.trees, prev.trees; own_tail = c.intree_tail >= 0)
    op_carry_iseq!(s, prev)
    carry_intree_commons!(s, prev)
    s.calib.organon_com = [copy(v) for v in prev.calib.organon_com]
    append!(empty!(s.estab.es_xstore), prev.estab.es_xstore)
    pak = prev.estab.ak_state
    pak === nothing || copyto!(_ak_es_state(s).xstore, pak.xstore)
    if s.variant isa BritishColumbia
        pcb = prev.calib
        copyto!(s.calib.atten, pcb.atten); copyto!(s.calib.bc_dg_ip, pcb.bc_dg_ip)
        copyto!(s.calib.bc_stg_ip, pcb.bc_stg_ip); s.calib.bc_dgf_dds = pcb.bc_dgf_dds
    end
    return
end

# The projection of one stand, ready for its first step.
function ppe_begin!(P::PpeRun, t::PpeStand)
    s = t.s
    ffe = s.fire !== nothing && s.fire.active
    db = _ppe_dbs_wanted(s)
    dbg_inventory!(s)
    if P.pdebug                                                          # instnd.f:307-328
        pw(P, "(' CALLING CVBROW, CYCLE=',I2)", 0); pw(P, "(' CALLING CVCNOP, CYCLE =',I2)", 0); pw(P, "(' CALLING STATS, CYCLE=',I2)", 0)
        pw(P, "(/' CALLING LDSUM & STOPRT FROM INSTND.')"); _tr_stoprt(P, "INITIAL", 2)
    end
    col = stand_collect!(s, inventory_stats(s); case = P.istnd, keypath = P.base, date = P.date, time = P.time, has_db = db,
                         all_pf = P.hv.ihvext == 1)                      # external selection wants FMPOFL's kill also without the report
    t.run = sum_begin(devnull, s; period = 10, stand_id = String(strip(s.plot.stand_id)), mgmt_id = String(strip(s.plot.mgmt_id)),
                      variant = variant_code(s.variant), date = P.date, time = P.time, header = false, col.kw...)
    return
end

# ── DATABASE tables of a landscape run ───────────────────────────────────────────────────────────────────────────────────
"INSTND's DBSCASE(0): the stand has a case when a DATABASE card asked for a table or named the output file. A warning makes one too (errgro.f:651)."
_ppe_dbs_wanted(s::StandState) = (c = s.control; c.dbs_caseid_set || (s.econ !== nothing && s.econ.calc !== nothing && s.econ.calc.dbs_econ > 0) ||
    any(f -> startswith(String(f), "dbs_") && !(f in (:dbs_caseid_set, :dbs_inited)) && fieldtype(typeof(c), f) === Bool && getfield(c, f), fieldnames(typeof(c))))
# A trial and the part of a cycle that a new branch goes through again write their rows to nowhere: FVS has written them already, or never does.
const _PPE_NODB = ":memory:"
function ppe_dbs_path!(s::StandState, run, path::String)
    ppe_link(s) === nothing || (ppe_link(s).quiet = path == _PPE_NODB)
    o = run === nothing ? nothing : run.kw.dbs_out
    old = s.control.dbs_out_file
    o === nothing || (o.path = path)
    isempty(old) || (s.control.dbs_out_file = path)
    return old
end
"BMOUT's rows for FVS_BM_Main, _Tree, _BKP and _Vol (JBMDB): `k` = 1 to 4; true = the table only, the text file is left out."
function ppe_dbs_bm!(P::PpeRun, k::Int, ist::Int, iyr::Int, r)
    t = P.st[ist]
    return wwpb_dbs_row!(t.s, t.run, k, iyr, r)
end
function wwpb_dbs_row!(s::StandState, run, k::Int, iyr::Int, r)
    o = run.kw.dbs_out; c = s.control
    (o === nothing || !((c.dbs_bm_main, c.dbs_bm_tree, c.dbs_bm_bkp, c.dbs_bm_vol)[k])) && return false
    (write_dbs_bm_main!, write_dbs_bm_tree!, write_dbs_bm_bkp!, write_dbs_bm_vol!)[k](o.path, o.caseid, o.sid, [(iyr, r)])
    return mr_dbonly(s, ("PPBMMAIN", "PPBMTREE", "PPBMBKP", "PPBMVOL")[k])
end
"DBSSUMRY (SUMOUT) and DBSCMPU (OPLIST) from YIELDS: the rows of a stand each time its yields are printed."
function ppe_dbs_yields!(P::PpeRun, t::PpeStand, rows)
    o = t.run.kw.dbs_out; o === nothing && return
    v = t.s.variant
    if o.sum_on && !isempty(rows)
        rows = SummaryRow[r for r in rows]
        o.met ? write_dbs_summary_metric!(o.path, o.caseid, o.sid, rows; east = o.east) :
                write_dbs_summary!(o.path, o.caseid, o.sid, rows; mgmt_id = String(strip(t.s.plot.mgmt_id)), variant = variant_code(v))
    end
    (P.lacts && o.cp_on) && write_dbs_compute!(o.path, o.caseid, o.sid, t.s.control.compute_names, o.cp)
    return
end

# ── a stand is grown (grstnd.f, grcend.f, groend.f, tregro.f) ─────────────────────────────────────────────────────────────
"PUTSTD and GETSTD of the SVS arrays, and NIMAGE, the picture number, which runs on through all stands."
function ppe_svs_put!(P::PpeRun, t::PpeStand)
    sv = t.s.svs; sv isa SVSState || return
    P.svs_n = sv.nimage; t.hv[:svs] = svs_ppe_putstd(sv)
    return
end
function ppe_svs_get!(P::PpeRun, t::PpeStand; load_only::Bool = false)
    sv = t.s.svs; (sv isa SVSState && haskey(t.hv, :svs)) || return
    svs_ppe_getstd!(sv, t.hv[:svs]); load_only || (sv.nimage = P.svs_n)
    return
end
"One stand cycle: GRINCR, GRADD, and GRCEND after it. `seam` = the rendezvous of a mode 2 cycle (the pine beetle)."
function ppe_cycle!(P::PpeRun, t::PpeStand; seam = nothing)
    ppe_step!(P, t, t.icyc - 1; seam)
    if P.pdebug                                                          # grcend.f:33, stoprt.f:95
        pw(P, "(/,' IN GRCEND, CALLING LDSUM & STOPRT, CYCLE = ',I4,'; CISNUM=',A10)", t.icyc, t.cisn)
        _tr_stoprt(P, "NORMAL", _mrep(t.s).ontrem > 0f0 ? 4 : 2)
    end
    t.hv[:iend] = (P.nend += 1)                                          # GRCEND
    crn_keep!(P, t.s, Int(cycle_year_at(t.s.control, t.icyc - 1)), false)
    ppe_fmpofl!(P, t)
    _ppe_flush_reports!(P, t.s)
    t.phase = 0                                                          # ISNKEY(,4)=0
    P.hv.lhvall && delete!(t.s.control.ev_x.tstv4, 9)                  # EVUST4(9): SELECTED is undefined
    t.icyc += 1
    ppe_cycle_lists!(P, t)
    return
end
"""
    ppe_cycle_lists!(P, t)

PRTRLS(1) and FVSSTD(1) at the end of a cycle (grcend.f) or at the inventory. `sum_step!` writes them when the next cycle begins; by then a policy may
have split the stand, and its parts would list the same trees again under their new numbers. So they are written now, from a copy that takes that step.
"""
function ppe_cycle_lists!(P::PpeRun, t::PpeStand)
    e = _mrep(t.s).e; due = get(e, :lists_due, nothing); inv = t.icyc == 1     # the inventory's requests are looked up in the step itself
    inv || (due !== nothing && !(isempty(due[1]) && !due[3])) || return
    s2, r2 = _ppe_quiet_copy(P, t); ppe_link(s2).quiet = false
    r2.kw = merge(r2.kw, (ncyc = t.icyc - 1,))
    sum_step!(r2, t.icyc - 1)
    inv ? (e[:inv_lists_out] = true) : mr_lists_written!(t.s)
    return
end
"A copy of the stand whose reports and rows go nowhere."
function _ppe_quiet_copy(P::PpeRun, t::PpeStand)
    s2, r2 = ppe_clone(P, t.s, t.run); ppe_dbs_path!(s2, r2, _PPE_NODB)
    m = _mrep(s2); m.out = IOBuffer(); m.e[:gen] = IOBuffer[]; m.e[:genid] = Dict{Symbol,IOBuffer}(k => IOBuffer() for k in keys(_genids(t.s)))
    m.e[:regt] = IOBuffer(); m.e[:prt_off] = true
    return s2, r2
end
function ppe_grstnd!(P::PpeRun, t::PpeStand)
    ppe_svs_get!(P, t)
    tr() = P.pdebug && pw(P, "(/' IN GRSTND: CYCLE = ',I2,' INCYC=',I2)", t.icyc, t.incyc)
    tr()
    while t.icyc <= t.incyc
        P.pdebug && pw(P, "(/' IN GRSTND, CALLING TREGRO, LTRIP=',L2)", t.s.control.tripling)
        ppe_cycle!(P, t); tr()
    end
    ppe_svs_put!(P, t)
    return
end
"GROEND: the stand's last summary line and the end of its reports."
function ppe_groend!(P::PpeRun, t::PpeStand)
    t.run.kw = merge(t.run.kw, (ncyc = t.icyc - 1,))
    sum_step!(t.run, t.icyc - 1)
    dbs_write!(t.run.kw.dbs_out, filter(k -> !(k in (:summary, :compute)), _DBS_ALL); final = true)     # those two come from YIELDS
    t.done = true
    P.pdebug && _tr_stoprt(P, "FINAL", 1)
    cheapo_vols!(t.s, :last); cheapo_label!(t.s)
    _tr_putstd(P, P.istnd, t)
    _ppe_flush_reports!(P, t.s)
    (t.s.wpbr isa WpbrState && t.s.wpbr.active) && br_write_lists(t.s.wpbr)
    if !P.kr.heading_done; else
        pw(P, "(/1X,130('-'))"); P.kr.heading_done = false
    end
    return
end

"""
    ppe_rows(P, t) -> Vector

IOSUM of the stand up to now, one `SummaryRow` per cycle start. While the projection is not finished, the row of the current year is
made on a copy of the stand (LDSUM(3) of an unfinished run, ppmain.f); `cut = true` clears what LDSUM(2) has not yet loaded (yields.f).
"""
function ppe_rows(P::PpeRun, t::PpeStand; cut::Bool = false)
    t.done && return _mrep(t.s).sumrows
    s2, r2 = _ppe_quiet_copy(P, t); m = _mrep(s2)
    t.icyc == 1 || (s2.control.ev_x.ppe = nothing)
    r2.kw = merge(r2.kw, (ncyc = t.icyc - 1,))
    sum_step!(r2, t.icyc - 1)
    rows = m.sumrows
    r = rows[end]
    cut && ppe_clear_row!(r)
    (t.icyc == 1 || cut) && (r.mai = 0)                                  # BCYMAI is still GRINIT's 0
    return rows
end

# ── replications (pparps.f) and automatic management ids (ppauid.f) ─────────────────────────────────────────────────────
function ppe_pparps!(P::PpeRun, t::PpeStand)
    P.naurps <= 1 && return
    if P.naurps > 729 || P.naurps + nostnd(P) > PPE_MXSTND
        i = min(PPE_MXSTND - nostnd(P) + 1, 729)
        pw(P, "(/' ******** WARNING: REQUESTED AUTO REPS REQUESTED=',I4,' HAS BEEN SET=',I4)", P.naurps, i)
        P.naurps = i
        i == 1 && return
    end
    n = P.naurps; ist = P.istnd
    t.brchwt = 1f0 / Float32(n)
    nc = n > 81 ? 3 : n > 9 ? 2 : 1
    col = [ic <= nc ? 1 : 0 for ic in 1:3]
    isn() = lpad(ist, 4) * join(col) * "0000"
    t.cisn = isn()
    P.pdebug && _tr_pparps(P, ist)
    rn2 = deepcopy(t.s.rng)            # both random number streams run on from one replication to the next, so that each has its own
    for _ in 1:n-1
        P.istnd += 1
        col[nc] += 1
        for ic in nc:-1:2; col[ic] >= 10 && (col[ic] = 1; col[ic-1] += 1); end
        esrann!(rn2); rann!(rn2)
        u = ppe_copy_stand(P, t); u.cisn = isn(); u.s.control.ev_x.ppe.istnd = P.istnd
        u.s.rng = deepcopy(rn2)
        push!(P.st, u); push!(P.isnsrt, P.istnd)
        _tr_putstd(P, P.istnd, u)
        P.pdebug && _tr_pparps(P, P.istnd)
    end
    return
end

function ppe_copy_stand(P::PpeRun, t::PpeStand)
    s2, r2 = ppe_clone(P, t.s, t.run); ppe_dbs_path!(s2, r2, _PPE_NODB)
    ppe_link(s2).quiet = false                                           # its text lists are written
    return PpeStand(s2, r2, t.stdid, t.mgmid, t.cisn, t.brchwt, t.area, t.samwt, t.phase, t.ipmode, t.labels === nothing ? nothing : copy(t.labels),
                    t.icyc, t.incyc, t.done, PpeChoice[], PpeChoice[], nothing, copy(t.ihvsta), t.irecnt, _ppe_hvcopy(t.hv))
end

"PPAUID (ppauid.f): the next automatic management id, or `nothing` with NOAUTOID."
function ppauid!(P::PpeRun)::Union{Nothing,String}
    P.nautid == 0 && return nothing
    P.nautid <= 1 && (P.nautid = 2; return P.cautid)
    c = P.cautid
    il = 0
    for i in 4:-1:1; isdigit(c[i]) || break; il += 1; end
    if il < 1                                                          # no number at the end: the last character becomes 0
        P.cautid = c[1:3] * "0"; return P.cautid
    end
    v = parse(Int, c[5-il:4]) + 1
    nl = il
    if v >= 10000; v = 0
    elseif v >= 1000; nl = 4
    elseif v >= 100; nl = 3
    elseif v >= 10; nl = 2
    end
    P.cautid = c[1:4-nl] * lpad(v, nl, '0')
    return P.cautid
end

# LDAREA (ldarea.f): AREAS from the AREALOCS file.
function ppe_ldarea!(P::PpeRun)
    P.pdebug && pw(P, "(/' IN LDAREA, LAREAS=',L2)", P.lareas)
    P.lareas && return
    P.isnsrt = ppe_idsort(P)
    irc = ppe_splaex!(P.sp, [t.stdid for t in P.st], P.isnsrt)
    P.pdebug && pw(P, "(/' IN LDAREA, IRC FROM SPLAEX=',I2,' NOSTND=',I5)", irc, nostnd(P))
    irc == 2 && return
    n = 0
    for (i, t) in enumerate(P.st)
        a = ppe_splaar(P.sp, i)
        a === nothing && (n += 1; a = 1f0)
        t.area = a
    end
    n > 0 && pw(P, "(/' ********   WARNING:  ','AREAS FOR ',I5,' STANDS HAVE BEEN DEFAULTED TO 1.0')", n)
    P.lareas = true
    return
end

# ── the program (ppmain.f) ─────────────────────────────────────────────────────────────────────────────────
function ppe_main!(P::PpeRun)
    while true
        what = ppin!(P)                                                  # 20
        P.pdebug && pw(P, "(/' IN MAIN: LRESTR=',L2,'; LASTIN=',L2,'; ISTND=',I6)", P.lrestr, P.lastin, P.istnd)
        if what === :stand
            t = ppe_instnd!(P)
            ppe_cycle_lists!(P, t)
            ppe_grstnd!(P, t)
            rows = ppe_rows(P, t)                                         # (keeps STOPRT's inventory record of INSTND, too)
            _tr_putstd(P, P.istnd, t)
            ppe_pparps!(P, t)
            pw(P, "(//' SUMMARY UP TO MASTER STARTING YEAR:')")
            ppe_sumout!(P, t, rows; title = t.s.control.title)
            P.kr.heading_done = false                                    # LFLAG=.TRUE.
            pnote(P, "(' Note: Stand',I7,' (ID: ',A,') completed initial processing.')", nostnd(P), rstrip(t.stdid))
            continue
        end
        what === :project && P.pdebug && pw(P, "(/' IN MAIN, LPAUSE=',40L2)", P.lpause)
        what === :project && (gp_clos!(P.gp, 0); gp_cset!(P.gp, P.miy, P.mncyc))      # ALINIT
        while true
            ppe_ldarea!(P)                                               # 40
            P.micyc += 1                                                 # PPMCLK
            P.leorun = P.micyc > P.mncyc
            pnote(P, "(/' Note: Starting master cycle',I3,' of ',I3)", P.micyc - 1, P.mncyc)
            ppe_master_cycle!(P)
            P.pdebug && pw(P, "(/' IN MAIN AT 209, LEORUN=',L2)", P.leorun)
            P.leorun && break
            P.pdebug && pw(P, "(/' IN MAIN AT 210, MICYC=',I4,' LPAUSE(MICYC-1)=',L2)", P.micyc, P.lpause[P.micyc-1])
            P.lrestr = P.lpause[P.micyc-1]
            P.lrestr && break
        end
        if P.leorun
            _ppe_end_reports!(P)
        else
            ppause!(P)
        end
    end
end

function ppe_master_cycle!(P::PpeRun)
    # ALSTD1: the modes of the stands (GPLOAD) and the harvest policies
    for t in P.st; t.ipmode = 1; end
    gp_cycl!(P.gp, P.miy[P.micyc-1], P.miy[P.micyc])
    for i in P.gp.cur, j in P.gp.lists[i].stands; 1 <= j <= nostnd(P) && (P.st[j].ipmode = 2); end      # the entry 10000 (MXSTND) of a landscape option is no stand, nor is 0, a name that was not found
    ppe_bmsetp!(P)
    P.hv.lhvall && hvaloc!(P)
    P.isnsrt = sort(P.isnsrt; by = i -> P.st[i].cisn)
    k = 0; mode2 = Int[]
    while (k += 1) <= nostnd(P)                                          # the list can grow while it is worked through
        ist = P.istnd = P.isnsrt[k]; t = P.st[ist]
        P.pdebug && (_tr_ppmain55(P, k); pw(P, "(/' IN MAIN, CALLING GETSTD, CISNUM(',I6,')= ',A11)", ist, t.cisn))
        ppe_getstd!(P, t)
        if P.hv.lhvall
            v4 = t.s.control.ev_x.tstv4; old = get(v4, 9, nothing)
            hvreps!(P, t)
            # A stand split off in this master cycle was stored behind its event (PPEVMI), so HVREPS finds IHVSTA=1 and undefines SELECTED only for
            # what comes later. Here it repeats the cycle: SELECTED keeps its value up to that event (ppevmi! sets the new one).
            t.replay === nothing || (t.hv[:selected] = get(v4, 9, nothing); old === nothing ? delete!(v4, 9) : (v4[9] = old))
        end
        ppe_oprdat!(P, t)
        ppe_mode!(P, t)                                                  # PPINTR
        P.pdebug && pw(P, "(' IN PPINTR: ISTND,IPMODI= ',2I5)", ist, t.ipmode)
        _ppe_note_stand(P, k, t, 1)
        ppe_sched2!(P, t)
        if t.ipmode >= 2
            ppe_phase1!(P, t); push!(mode2, ist); _tr_putstd(P, ist, t)
            continue
        end
        ppe_grstnd!(P, t)
        P.hv.lhvall && hvfxlb!(P, ist)
        P.leorun ? ppe_groend!(P, t) : _tr_putstd(P, ist, t)
    end
    P.pdebug && (_tr_ppmain55(P, k); pw(P, "(/' IN MAIN (ALSTD2) NOSTND=',I5,'; IMDSUM= ',I8)", nostnd(P), count(t -> t.ipmode > 1, P.st)))
    isempty(mode2) || ppe_interact!(P)
    return
end
_ppe_note_stand(P, k, t, ph; mode = t.ipmode) = pnote(P, "(' Note: Cycle',I3,' of',I3,'; Stand:',I7,' (ID: ',A,') of',I7,'; Phase',I2,' of',I2)",
                                     P.micyc - 1, P.mncyc, k, rstrip(t.stdid), nostnd(P), ph, mode)

# PPINTR (ppintr.f): an activity 850 or 851 keeps a stand in mode 1. No keyword schedules either; only an external program can (OPRDAT).
function ppe_mode!(P::PpeRun, t::PpeStand)
    t.ipmode == 1 && return
    o = _mrep(t.s).op; y1 = P.miy[P.micyc-1]; y2 = P.miy[P.micyc]
    any(i -> o.iact[i, 1] in (850, 851) && o.iact[i, 4] == 0 && y1 <= o.idate[i] <= y2, 1:o.imgl-1) && (t.ipmode = 1)
    return
end

"The reports of extensions that are printed at the end of the run (ESOUT … GENPRT, ppmain.f)."
# GRCEND writes its reports (MISPRT, grcend.f:53) when a stand's cycle is complete; here they are written when the stand's next cycle starts, or at its
# end. That is the same for one stand, but the parts of a split stand share a report: its rows are put in the order in which the cycles were completed.
"The next row of the report `key` is one that GRCEND writes."
function ppe_row_end!(s::StandState, key::Symbol)
    l = ppe_link(s); (l === nothing || !gen_has(s, key)) && return
    b = gen_open!(s, key); i = findfirst(x -> x === b, l.P.gen); i === nothing && return
    push!(get!(() -> NTuple{2,Int}[], l.P.ends, i), (position(b) + 1, get(l.P.st[l.istnd].hv, :iend, 0)))
    return
end
function _ppe_in_order(b::Vector{UInt8}, ends)
    ends === nothing && return b
    out = b[1:ends[1][1]-1]
    for k in sortperm(ends; by = last, alg = MergeSort)
        append!(out, view(b, ends[k][1]:(k < length(ends) ? ends[k+1][1] - 1 : length(b))))
    end
    return out
end
function _ppe_end_reports!(P::PpeRun)
    s = isempty(P.st) ? P.ms : P.st[P.isnsrt[end]].s
    m = _mrep(s)
    b = take!(P.regt)
    if !isempty(b) && s.control.es_iprint != 0
        for l in eachline(IOBuffer(b)); println(m.out, rstrip(first(l, 132))); end
    elseif haskey(P.files, _joregt(s))                                    # CHEAPO on this unit without OUTPUT: FVS deletes the file unread
        write(P.files[_joregt(s)], b)
    end
    for (i, b) in enumerate(P.gen), l in eachline(IOBuffer(_ppe_in_order(take!(b), get(P.ends, i, nothing)))); println(m.out, rstrip(first(l, 140))); end
    empty!(P.gen); empty!(P.ends)
    return
end

# ── pause and restore (ppause.f, ppeget.f) ─────────────────────────────────────────────────────────────────────
"PPAUSE: the whole run goes to `P.pause_file` (Julia's Serialization format; it can be read back by the same Julia version only)."
function ppause!(P::PpeRun)
    P.lhist = false
    P.lrestr && pw(P, "(/' NOTE:  PROCESSING PAUSE AT THE END OF MASTER CYCLE',I3)", P.micyc)
    keep = (P.kr, P.ms, P.files, P.log, P.save, P.lists); m = _mrep(P.ms); out = m.out
    # the reader, the report written so far and the other output units belong to the program that stops here
    io = IOBuffer()
    shared = IOBuffer()
    for t in P.st; _mrep(t.s).out = shared; end
    P.kr = KeywordReader(IOBuffer()); P.ms = StandState(P.variant); P.files = Dict{Int,IOBuffer}(); P.log = IOBuffer(); P.save = nothing; P.lists = nothing
    try
        Serialization.serialize(io, P)
    finally
        (P.kr, P.ms, P.files, P.log, P.save, P.lists) = keep
        for t in P.st; _mrep(t.s).out = out; end
    end
    write(P.pause_file, take!(io))
    return
end

"PPEGET: take over the state of a paused run. The reader, the report and the open units stay those of this program."
function ppeget!(P::PpeRun)
    Q = open(Serialization.deserialize, P.pause_file)::PpeRun
    keep = (:kr, :base, :date, :time, :ms, :files, :log, :pause_file, :save, :lin1st, :lists, :crn)
    for f in fieldnames(PpeRun); f in keep || setfield!(P, f, getfield(Q, f)); end
    out = ppo(P)
    for t in P.st
        _mrep(t.s).out = out
        t.s.control.ev_x.ppe.P = P
    end
    return
end

# ── entry point ──────────────────────────────────────────────────────────────────────────────────────────
"The run of a master keyword file, before its first keyword is read."
function ppe_open(keypath::AbstractString; variant::Union{AbstractVariant,Nothing} = nothing, faithful::Bool = true,
                  date::AbstractString = "", time::AbstractString = "", pause_file::AbstractString = "", system::Bool = true)
    isempty(date) && (date = Base.Libc.strftime("%m-%d-%Y", Base.time()))
    isempty(time) && (time = Base.Libc.strftime("%H:%M:%S", Base.time()))
    variant = _resolve_variant(keypath, variant)
    kr, base = _keyword_reader(abspath(keypath)); kr.name = _ckeyfn(basename(keypath))
    isempty(pause_file) && (pause_file = first(splitext(abspath(keypath))) * ".ppe")
    P = PpeRun(kr, base, variant; faithful, date, time, pause_file = abspath(pause_file)); P.lsystem = system
    return P
end

"""
    run_landscape(keypath; variant, faithful = true, date, time, pause_file, system = true) -> NamedTuple

Run a PPE master keyword file (ADDSTAND … PROJECT … YIELDS), from the folder it is in. Returns

  * `out` — the main report; `sum` — the summary file (unit 4: COPYSUM, COPYCOMP); `units` — every other unit written to; `bml`, `bmc` — the pine beetle's
    landscape tables, also written next to the keyword file;
  * `notes` — the progress notes FVS shows on the terminal; `status` — the program's exit status; `run` — the `PpeRun` itself.

A unit the keyword file opened with OPEN is also written to that file. `pause_file` takes the place of FVS's direct access file: PAUSE
writes it, RESTORE reads it. SYSTEM cards and external stand selection run programs, as FVS does; `system = false` leaves them out.
"""
function run_landscape(keypath::AbstractString; variant::Union{AbstractVariant,Nothing} = nothing, faithful::Bool = true,
                       date::AbstractString = "", time::AbstractString = "", pause_file::AbstractString = "", system::Bool = true)
    P = ppe_open(keypath; variant, faithful, date, time, pause_file, system); kr = P.kr
    cd(dirname(abspath(keypath))) do
        try
            ppe_main!(P)
        catch e
            e isa PpeStop || rethrow()
        end
        for (u, b) in P.files
            haskey(kr.units, u) && write(kr.units[u], copy(b).data[1:b.size])
        end
    end
    str(b) = String(take!(copy(b)))
    bml, bmc = P.wctx === nothing ? ("", "") : (str(P.wctx.ctx.bml), str(P.wctx.ctx.bmc))         # bmout.f: <keyword file>.bml and .bmc
    stem = first(splitext(abspath(keypath)))
    isempty(bml) || write(stem * ".bml", bml); isempty(bmc) || write(stem * ".bmc", bmc)
    bmt = P.wctx === nothing ? fill("", 4) : str.(P.wctx.ctx.bo_tab)                              # the tables of BMIN: .bmm, .bmt, .bmb, .bmv
    for (x, b) in zip((".bmm", ".bmt", ".bmb", ".bmv"), bmt); isempty(b) || write(stem * x, b); end
    code = maximum(t -> Int(t.s.control.error_code), P.st; init = Int(P.ms.control.error_code))
    return (; out = str(ppo(P)), sum = haskey(P.files, 4) ? str(P.files[4]) : "",
            units = Dict(u => str(b) for (u, b) in P.files if u != 4), notes = str(P.log), bml, bmc, bmt, status = fvs_exit_status(code), run = P)
end

"""
    run_landscape_files(keypath; kwargs...) -> exit status

`run_landscape`, with its texts written next to the keyword file as the FVS program does: `<stem>.out`, `<stem>.sum`, and `<stem>.fort.<unit>` for a unit
that no OPEN card named. The progress notes go to the terminal.
"""
function run_landscape_files(keypath::AbstractString; kwargs...)
    r = run_landscape(keypath; kwargs...); stem = first(splitext(abspath(keypath)))
    write(stem * ".out", r.out); isempty(r.sum) || write(stem * ".sum", r.sum)
    for (u, x) in r.units; (isempty(x) || haskey(r.run.kr.units, u)) || write("$stem.fort.$u", x); end
    print(r.notes)
    return r.status
end
