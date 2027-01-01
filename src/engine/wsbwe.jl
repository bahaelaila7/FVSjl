# =============================================================================
# Western Spruce Budworm (WSBWE) defoliation model — wsbwe/*.f
# =============================================================================
# The `WSBW … END` block (base option 8, BWEIN, 25 sub-keywords of its own) and what it does in a cycle: BWEGO (grincr.f:414), then at
# gradd.f:108 BWECUP with BWESIT, BWEDR, BWEEST, BWEPDM and BWEPRB. engine/insects.jl calls them at the FVS places. The defoliation comes
# from the user (DEFOL, activity 2151: no weather, no population) or from the population model BUDLITE (GENDEFOL), which is in
# wsbwe_budlite.jl. SETPRBIO (2153) and BWSPRAY (2157/2159) change a cycle; the other sub-keywords only choose data and reports.
#
# No FVS program links the model since 2018 (base/exbudl.f instead). It is compared with programs built from wsbwe/ with the repairs
# of docs/patches/insects_wsbwe.patch (docs/FVS_SOURCE_BUGS.md, "Insect models"), in the variants whose last program had it.
#
#   * BWERAN (bweran.f): the model's own generator, S1 = DMOD(16807·S0, 2147483647), SEL = REAL(S1/2^31), seed 55329; BWEBET and
#     BWERNP draw from it, OBSCHED and the weather from their own seeds.
#   * Hosts (IBWSPM, bwebk<v>.f): 1 WF, 2 DF, 3 GF, 4 AF, 5 ES, 6 WL, 7 not a host.
# =============================================================================

const WSBWE_SEED0 = 55329.0f0   # bweran.f DATA S0/55329D0/ (every bwebk<v>.f)

# -----------------------------------------------------------------------------
# Platform single-precision transcendentals (glibc). gfortran's ALOG/EXP/`**`
# (real exponent) resolve to glibc logf/expf/powf, which differ from Julia's
# native/openlibm Float32 math by ~1 ULP on ~20-30% of inputs. For BIT-EXACT
# parity with the relinked FVS oracle, WSBWE routes every transcendental through
# glibc via ccall. (Measured: 0/60000 mismatch vs gfortran; native Julia log/exp
# mismatched 16k/60k.) This is NOT an RNG FFI — the BWERAN LCG stays pure Julia.
# -----------------------------------------------------------------------------
const wsbwe_log = logf   # glibc (FMath single libm binding)
const wsbwe_exp = expf
const wsbwe_pow = powf
# gfortran real4 ** int4 (libgfortran pow_r4_i4): right-to-left binary exponentiation.
# Julia's `^`(Int) uses a different multiply order ⇒ 1-ULP drift; replicate exactly.
@inline function wsbwe_powi(base::Float32, n::Integer)::Float32
    x = base; e = Int(n); pw = 1.0f0
    while true
        (e & 1) != 0 && (pw *= x)
        e >>= 1
        e != 0 ? (x *= x) : break
    end
    return pw
end
@inline wsbwe_ifix(x::Float32) = trunc(Int, x)   # Fortran IFIX (truncate toward zero)

"The locals that keep their values between calls, in one process: bwep1.f, bwep3.f, BWENOR (bwewea.f)."
Base.@kwdef mutable struct BweRun
    head1::Bool = true; head3::Bool = true                                # HEADER
    lyrcur::Int = 0; lstage::Int = 0; lspec::Int = 0; lsize::Int = 0      # bwep1.f
    lastyr::Int = 0; iyr::Int = 0                                         # bwep3.f
    iset::Bool = false; gset::Float32 = 0f0                               # BWENOR
end

"The commons BWESTD, BWECOM, BWECM2 and BWEBOX as far as they live from cycle to cycle (bweint.f sets the start values)."
Base.@kwdef mutable struct BweCom
    run::BweRun = BweRun()
    # stand and foliage (BWESIT, BWEDR)
    folpot::Array{Float32,3} = zeros(Float32, 6, 9, 4); foladj::Array{Float32,3} = zeros(Float32, 6, 9, 4)
    fnew::Matrix{Float32} = zeros(Float32, 9, 6); fold1::Matrix{Float32} = zeros(Float32, 9, 6)
    fold2::Matrix{Float32} = zeros(Float32, 9, 6); frem::Matrix{Float32} = zeros(Float32, 9, 6)
    bwtpha::Matrix{Float32} = zeros(Float32, 7, 3); ifhost::Vector{Int} = zeros(Int, 7)
    pedds::Matrix{Float32} = zeros(Float32, 6, 3); pehtg::Matrix{Float32} = zeros(Float32, 6, 3)
    bwmxcd::Matrix{Float32} = zeros(Float32, 6, 3); avyrmx::Matrix{Float32} = zeros(Float32, 6, 3)
    cdef::Matrix{Float32} = zeros(Float32, 6, 3); wk4::Vector{Float32} = Float32[]
    hostst::Float32 = 0f0; bwfint::Float32 = 0f0; ibwyr1::Int = -999; ibwyr2::Int = -1
    sprayw::Vector{NTuple{3,Float32}} = NTuple{3,Float32}[]             # BWSPRAY 1: the date, stage and effect (activity 2157)
    sprays::Vector{Tuple{Int,Int,Float32}} = Tuple{Int,Int,Float32}[]   # ISPYR, SPINST, SPEFFS of this cycle
    # the larvae (BWELIT)
    actnew::Matrix{Float32} = zeros(Float32, 9, 6); bw::Matrix{Float32} = zeros(Float32, 9, 6); savkil::Matrix{Float32} = zeros(Float32, 9, 6)
    out1::Array{Float32,3} = zeros(Float32, 9, 6, 17); out3::Array{Float32,3} = zeros(Float32, 9, 6, 20)
    lspray::Bool = false; numapp::Int = 0; triggr::Float32 = 0f0; deflyr::Float32 = 0f0
    obphas::Matrix{Float32} = Float32[0 0; 0.13 0.375; 0.128 0.364]; foldvy::Vector{Float32} = Float32[1, 1, 1.1, 1.1]
    folwty::Vector{Float32} = Float32[1, 1, 0.9, 0.9]; ltemp1::Vector{Bool} = [false, true, true, true]
    # the weather (BWEWEA, BWERAWS)
    wobs::Float64 = 42917.0; wsd::Float64 = 25523.0; wseedr::Float32 = 25523f0; obseer::Float32 = 42917f0    # OBSEED, WSEED, their reports
    bweath::Matrix{Float32} = zeros(Float32, 10, 4); lines::Vector{String} = String[]; pos::Int = 0
    days::Vector{Float32} = zeros(Float32, 3); dflush::Float32 = 0f0; treedd::Float32 = 350f0
    whotf::Float32 = 1f0; wraind::Float32 = 1f0; wrain::Vector{Float32} = ones(Float32, 3)
    iwyr::Int = 0; iyrcnt::Int = 0; bwprms::Matrix{Float32} = zeros(Float32, 11, 50); iyrng::NTuple{2,Int} = (0, 0)
    iout6a::Vector{String} = fill("   ", 3)
    # the files
    ibudyr::Int = 0; idef::Matrix{Int} = zeros(Int, 100, 5); idefpr::Bool = false
    nevent::Int = 0; events::Vector{NTuple{5,Int}} = NTuple{5,Int}[]
    p::Vector{IOBuffer} = [IOBuffer() for _ in 1:7]; pname::Vector{String} = ["fort.$(40 + i)" for i in 1:7]
    wfile1::String = ""                                                   # TEMPNM: the state's file (IWSRC = 1)
    jowe::Int = 40                                                      # the weather file's unit
    closed::Vector{Tuple{String,String}} = Tuple{String,String}[]       # a table BWERAWS closed: its file and what it held
    title::String = "GENERAL DEFOLIATION MODEL"; jowsbw::IOBuffer = IOBuffer()
    dump::Any = nothing                                                 # BWESIT's local sums, while its DEBUG is on
end

"""
    WsbweState

Western Spruce Budworm model state (FVS `BWECOM`/`BWECM2`/`BWEBOX`). `active`
mirrors "a WSBW sub-keyword was read"; without a DEFOL activity it changes nothing.
"""
Base.@kwdef mutable struct BweinOnly
    s0::Float64 = 42917.0                                           # the generator's S0 while the keywords are read (bweint.f:85-93)
    iwyr_station::Int = 20; istnum::Int = 7; istnum4::Int = 7; ilobyr::Int = 1950                         # ITEMP(5), ISTNUM
    nemult::Matrix{Float32} = ones(Float32, 4, 3)
    lp::Vector{Bool} = fill(false, 7)                               # LP1 … LP7
    ispray::Int = 0; ispvar::Int = 0; instsp::Int = 1; speff::Float32 = 0f0; limits::Int = 1
end

mutable struct WsbweState <: AbstractWsbweState
    active::Bool                 # a WSBW block was entered
    ldefol::Bool                 # LDEFOL — user DEFOL manual defoliation (deterministic path)
    lbudl::Bool                  # LBUDL — GENDEFOL BUDLITE outbreak requested (stochastic)
    lbwdam::Bool                 # LBWDAM — DAMAGE output flag
    lbwpdm::Bool                 # LBWPDM — PERDAM periodic-damage output flag
    iobloc::Int32                # IOBLOC — outbreak geographic location (1=SW,2=NW,3=MT); default 2
    iwopt::Int32                 # IWOPT — weather option (1=incl. variation, 2=means only)
    iobopt::Int32                # IOBOPT — OBSCHED option (1..4)
    ipara::Int32                 # IPARA — PARASITE option
    dseed::Float32               # damage-model RNG seed (RANNSEED); default 55329
    obseed::Float32              # OUTBRLOC outbreak-timing RNG seed
    wseed::Float32               # WEATHER RNG seed
    mgmidb::String               # MGMTID — budworm management id tag
    # scheduled DEFOL activities (OPNEW act 2151): (idt, bwspecies, crown, new,1yr,2yr,remaining)
    defol_sched::Vector{NTuple{7,Float32}}
    # OBSCHED user outbreak windows (start,end) years (IOBOPT==3)
    obsched::Vector{Tuple{Int32,Int32}}
    rng_s0::Float64              # BWERAN COMMON S0 — NaN until first draw, then seeded to `dseed`.
    # --- GENDEFOL / BUDLITE ---
    iwsrc::Int32                 # IWSRC — weather source: 1=model, 2=user file, 3=RAWS
    iobact::Int32                # IOBACT (GENDEFOL field1) — 1=outbreak active this run
    iyrobl::Int32                # IYROBL/ILOBYR — year last regional outbreak started (GENDEFOL field2)
    wfname::String               # WEATHER trailing record — the weather stats file name (A40)
    # --- BUDLITE outbreak state machine (bwego.f/bwedr.f/bweob.f), persistent across cycles ---
    lfirst::Bool                 # LFIRST — next BWELIT call starts a new outbreak (seed EGGS)
    lrego::Bool                  # LREGO — a regional outbreak is active
    lcalbw::Bool                 # LCALBW — BUDLITE is called this cycle
    eggs::Float32                # EGGS — budworm eggs carried across years
    defyrs::Vector{Float32}      # DEFYRS(6) — years of >20% defol per host (this outbreak)
    iyrst::Int32                 # IYRST — year next/this regional outbreak starts
    iyrend::Int32                # IYREND — year it ends
    iyrecv::Int32                # IYRECV — year of full recovery
    iyrsrc::Int32                # IYRSRC — recovery years after outbreak (BWEINT=6)
    iobdur::Int32                # IOBDUR — duration counter of current outbreak
    lowyrs::Int32                # LOWYRS — consecutive low-defol years
    krecvr::Int32                # KRECVR — recovery-year counter
    nobdon::Int32                # NOBDON — number of scheduled outbreaks consumed (IOBOPT=3)
    # --- cycle state ---
    defol_now::Bool              # LDEFOL as BWEGO and BWESIT set it: a DEFOL falls in this cycle
    go::Bool                     # LBWEGO (BWEGO, grincr.f:426)
    com::BweCom                  # the model's other commons
    setprb::Vector{NTuple{6,Float32}}   # SETPRBIO (activity 2153): the date and its five parameters
    kw::BweinOnly                # what BWEIN stores and only its echo and BUDLITE's reports read
    # --- carried between cycles of one outbreak (BWESIT resets them when the last one ended before this cycle) ---
    iprbyr::Int32                # IPRBYR — the year PRBIO/POFPOT are good for
    prbio::Array{Float32,3}      # PRBIO(6,9,4) proportion of retained biomass
    pofpot::Array{Float32,3}     # POFPOT(6,9,4) adjusted / potential foliage
    rddsm1::Matrix{Float32}      # RDDSM1, RHTGM1 (6,3) last year's growth multipliers
    rhtgm1::Matrix{Float32}
    cumdef::Array{Float32,3}     # CUMDEF(6,3,5), APRBYR(6,3,2,5): the last five years
    aprbyr::Array{Float32,4}
    ncumyr::Int32
    icumyr::Int32
end

"""
    wsbwe_defaults!() → WsbweState

FVS `BWEINT` + bwebk<v>.f block-data run-time defaults, set when the first WSBW
sub-keyword is seen.
"""
function wsbwe_defaults!()
    return WsbweState(
        false,          # active
        false,          # ldefol
        false,          # lbudl
        false,          # lbwdam
        false,          # lbwpdm
        Int32(2),       # iobloc (NW default)
        Int32(1),       # iwopt
        Int32(1),       # iobopt
        Int32(1),       # ipara
        WSBWE_SEED0,    # dseed (55329)
        42917f0,        # obseed (bweint.f:91)
        25523f0,        # wseed (bweint.f:88)
        "",             # mgmidb
        NTuple{7,Float32}[],
        Tuple{Int32,Int32}[],
        NaN,            # rng_s0
        Int32(1),       # iwsrc (bwein.f default 1 until WEATHER sets it)
        Int32(0),       # iobact
        Int32(1950),    # iyrobl (bweint.f:121 ILOBYR)
        "",             # wfname
        false,          # lfirst
        false,          # lrego
        false,          # lcalbw
        0.0f0,          # eggs
        zeros(Float32,6),  # defyrs
        Int32(0),       # iyrst
        Int32(0),       # iyrend
        Int32(1),       # iyrecv (BWEINT=1)
        Int32(6),       # iyrsrc (BWEINT=6)
        Int32(0),       # iobdur
        Int32(0),       # lowyrs
        Int32(0),       # krecvr
        Int32(0),       # nobdon
        false,          # defol_now
        false,          # go
        BweCom(), NTuple{6,Float32}[],
        BweinOnly(),
        Int32(0), ones(Float32, 6, 9, 4), ones(Float32, 6, 9, 4), ones(Float32, 6, 3), ones(Float32, 6, 3),
        zeros(Float32, 6, 3, 5), zeros(Float32, 6, 3, 2, 5), Int32(0), Int32(0),
    )
end

# -----------------------------------------------------------------------------
# BWERAN (bweran.f) — the WSBWE model's own double-precision MINSTD LCG. NEVER FFI.
"""
    wsbwe_rand!(w) -> Float32

FVS `BWERAN`: `S1=DMOD(16807·S0,2147483647)`; `SEL=REAL(S1/2147483648)`; `S0=S1`.
Double-precision modular step (exact); only the returned uniform is Float32.
Lazy-seeds `S0=dseed` (default 55329) the first time. VALIDATED bit-exact (8-draw
golden, seed 55329).
"""
@inline function wsbwe_rand!(w::WsbweState)::Float32
    isnan(w.rng_s0) && (w.rng_s0 = Float64(w.dseed))
    s1 = rem(16807.0 * w.rng_s0, 2147483647.0)
    w.rng_s0 = s1
    return Float32(s1 / 2147483648.0)
end

"""
    wsbwe_seed!(w, seed; lset=true)

FVS `BWERSD(LSET,SEED)`. `lset=true`: force the seed odd (`AMOD(SEED,2)==0 ⇒
SEED+1`) then store it as the stream start and current state. `lset=false`:
restart the stream from the stored start seed (`w.dseed`). Mirrors the RANNSEED
keyword's `BWERSD(LNOTBK(1),DSEEDR)` call.
"""
function wsbwe_seed!(w::WsbweState, seed::Real; lset::Bool=true)
    if lset
        s = Float32(seed)
        (s % 2.0f0 == 0.0f0) && (s += 1.0f0)
        w.dseed = s
        w.rng_s0 = Float64(s)
    else
        w.rng_s0 = Float64(w.dseed)
    end
    return nothing
end

# -----------------------------------------------------------------------------
# kw_wsbwe! (bwein.f) — the `WSBW … END` block reader (keywds.f option 8 'WSBW').
# -----------------------------------------------------------------------------
const BWEIN_TABLE = ["END", "OPEN", "CLOSE", "MGMTID", "RANNSEED", "STARTYR", "COMMENT", "DEFOL", "SETPRBIO", "DAMAGE", "NODAMAGE", "PERDAM",
                     "NOPERDAM", "GENDEFOL", "OUTBRLOC", "RECOVERY", "WEATHER", "NEMULT", "BWOUTPUT", "PARASITE", "FQUALDEV", "FQUALWT",
                     "TITLE", "BWSPRAY", "OBSCHED"]   # bwebk<v>.f DATA TABLE

"""
    kw_wsbwe!(s, rec, kr)

Parse the `WSBW … END` block (wsbwe/bwein.f). Sets the BWECOM/BWECM2-equivalent
state on `s.wsbwe` and consumes sub-keyword records up to `END`. `active` is set
true as soon as the block is entered.

Every record is echoed in the main report as BWEIN writes it, and the keywords file their activities (2150-2159).
"""
function kw_wsbwe!(s::StandState, rec, kr::KeywordReader)
    s.wsbwe === nothing && (s.wsbwe = wsbwe_defaults!())
    w = s.wsbwe; q = w.kw; c = w.com; gendefol = false
    kr.bwe_run === nothing && (kr.bwe_run = c.run); c.run = kr.bwe_run
    w.active = true
    e(n, l...) = xe(s, :bwein, n, l...)
    seed!(x) = (y = x % 2f0 == 0f0 ? x + 1f0 : x; q.s0 = Float64(y); y)        # BWERSD(.TRUE.,x), BWERGT
    host = wsbwe_ibwspm_for(s.variant)
    db = dbg(s, "BWEIN", 0); db && rptl(s, "ENTER BWEIN: ICYC = ", 0); num = 0
    while true
        r = bwe_read_keyword!(s, kr); r === nothing && break
        n = findfirst(==(strip(r.name)), BWEIN_TABLE)
        db && (num = _tr_bwein(s, r, num, n))
        if n === nothing
            _xon(s) && !db && rpt(s, "(/,'''',A8,''' :KEYWORD SPECIFIED')", r.name)     # bwefdk.f:85
            bweerr!(s, kr, 1); continue
        end
        v = r.values; p = r.present; nm = r.name
        rec80() = eof(kr.io) ? (bweerr!(s, kr, 2; stop = true); nothing) : rpad(readline(kr.io), 80)[1:80]   # READ(…,END=80)
        if n == 1                                                   # END
            e(220, nm); wsbwe_start!(s, w, gendefol); break
        elseif n == 2                                               # OPEN
            f = rec80(); f === nothing && break
            kr.record_count += 1
            v[1] > 0f0 || (bweerr!(s, kr, 4); continue)
            is = trunc(Int, v[3]) + 1
            1 <= is <= 4 || (bweerr!(s, kr, 4); continue)           # bwein.f:390 (bwe_open_status.patch)
            is == 4 && (is = 5)
            ok = myopen!(kr, _ifix(v[1]), String(rstrip(f[1:40])), is)
            e(340, nm, _ifix(v[1]), v[2] == 0f0 ? "ZERO" : "NULL", rpad(("UNKNOWN", "NEW", "OLD", "", "FRESH")[is], 7),
              v[4] > 0f0 ? trunc(Int, v[4]) : 80, f)
            ok || rpt(s, "(/,T12,'********   OPEN FAILED   ********')")
        elseif n == 3                                               # CLOSE
            v[1] <= 0f0 ? bweerr!(s, kr, 4) : (e(420, nm, trunc(Int, v[1])); close_unit!(kr, trunc(Int, v[1])))
        elseif n == 4                                               # MGMTID
            f = rec80(); f === nothing && break
            kr.record_count += 1; w.mgmidb = f[1:4]; e(520, nm, w.mgmidb)
        elseif n == 5                                               # RANNSEED: the damage model's seed; blank takes the generator's
            if !p[1] || v[1] == 0f0
                w.dseed = Float32(q.s0); e(610, nm, w.dseed)
            elseif v[1] <= 10000f0
                e(612, nm, v[1])
            else
                w.dseed = seed!(v[1]); e(614, nm, w.dseed)
            end
        elseif n == 6                                               # STARTYR
            e(710, nm, p[1] ? _ifix(v[1]) : 1)
        elseif n == 7                                               # COMMENT
            _xon(s) && rpt_echo(s) && rpt(s, "(/1X,A8)", nm)
            while true
                f = rec80(); f === nothing && break
                kr.record_count += 1
                fin = uppercase(f[1:4]) == "END "
                _xon(s) && rpt_echo(s) && (fin ? rpt(s, "(/' END')") : rpt(s, "(T13,A80)", f))
                fin && break
            end
            s.control.fatal && break
        elseif n == 8 || n == 9                                     # DEFOL, SETPRBIO
            n == 8 && (w.ldefol = true)
            idt = p[1] ? _ifix(v[1]) : 1
            is = something(_spdecd_field(s, r, 2), 0); is < 0 && (is = 0)
            if is > 0 && host !== nothing && host[is] == 7
                e(n == 8 ? 905 : 1005, nm, idt, _jsp4(s, is)); continue
            end
            a = Float32[is, v[3] > 15f0 ? 0f0 : v[3], v[4], v[5], v[6], v[7]]
            for i in 4:(n == 8 ? 7 : 6); p[i] || (a[i-1] = n == 8 ? 0f0 : 1f0); end
            n == 9 && pop!(a)
            op_new!(s, idt, n == 8 ? 2151 : 2153, a)
            n == 8 ? push!(w.defol_sched, (Float32(idt), a...)) : push!(w.setprb, (Float32(idt), a...))
            e(n == 8 ? 920 : 1020, nm, idt, spkard(s, r.fields[2], is, 4), view(a, 2:length(a))...)
        elseif n == 10; w.lbwdam = true;  e(1110, nm)               # DAMAGE
        elseif n == 11; w.lbwdam = false; e(1210, nm)               # NODAMAGE
        elseif n == 12; w.lbwpdm = true;  e(1310, nm)               # PERDAM
        elseif n == 13; w.lbwpdm = false; e(1410, nm)               # NOPERDAM
        elseif n == 14                                              # GENDEFOL
            gendefol = true; w.iobact = Int32(p[1] ? _ifix(v[1]) : 0); c.ltemp1[1] = w.iobact == 1
            p[2] && (q.ilobyr = _ifix(v[2]))
            w.iyrobl = Int32(q.ilobyr)
            w.lbudl = true
            op_new!(s, w.iobact, 2150)
            e(1550, nm, w.iobact, w.iyrobl)
        elseif n == 15                                              # OUTBRLOC
            w.iobloc = Int32(p[1] ? _ifix(v[1]) : 2)
            c.obseer = Float32(c.wobs); p[2] && (c.obseer = seed!(v[2]); c.wobs = q.s0)
            e(1620, nm, w.iobloc, rpad(get(("Northern New Mexico", "Blue Mountains (PNW)", "Montana"), Int(w.iobloc), ""), 20), c.obseer)
        elseif n == 16; e(1720, nm)                                 # RECOVERY
        elseif n == 17                                              # WEATHER
            db && rptl(s, "IN BWEIN: WSEED=", p[3] ? Float64(v[3] % 2f0 == 0f0 ? v[3] + 1f0 : v[3]) : c.wsd)
            w.iwopt = Int32(p[1] ? _ifix(v[1]) : 1); jowe = p[2] ? _ifix(v[2]) : 40; c.jowe = jowe
            p[4] && (w.iwsrc = Int32(_ifix(v[4]))); p[5] && (q.iwyr_station = _ifix(v[5])); p[6] && (q.istnum = _ifix(v[6]))
            c.iwyr = Int(cycle_year_at(s.control, 0))               # bwein.f:706 IWYR = IY(1) as it stands now: the first year record is the next year
            q.istnum4 = q.istnum; c.wseedr = Float32(c.wsd); p[3] && (c.wseedr = seed!(v[3]); c.wsd = q.s0)
            c.wfile1 = "c:/fvsbin/" * _BWE_STATES[clamp(q.istnum, 1, 10)][2]
            yrs = (nothing, nothing)
            if w.iwsrc == 1
                readline(kr.io); readline(kr.io)                    # bwein.f:751 FORMAT (1X,/,1X)
            elseif w.iwsrc == 2 || w.iwsrc == 3
                w.wfname = String(rstrip(first(readline(kr.io), 40)))
                w.iwsrc == 3 && (yrs = _rd_listread!(kr, 2))        # READ (IREAD,*) IYRNG
            end
            typ = w.iwopt == 1 ? "INCLUDES RANDOM VARIATION" : "BASED ON AVERAGE VALUES  "
            if w.iwsrc == 1
                st = clamp(q.istnum, 1, 10)
                e(1819, nm, typ, q.iwyr_station, _bwe_station(q.iwyr_station, st), rpad(_BWE_STATES[st][1], 12),
                  rpad("c:/fvsbin/" * _BWE_STATES[st][2], 40), c.wseedr)
            elseif w.iwsrc == 2
                e(1820, nm, typ, jowe, rpad(w.wfname, 40), c.wseedr)
            elseif w.iwsrc == 3
                e(1822, nm, jowe, rpad(w.wfname, 40))
                y = Tuple(trunc(Int, something(get(yrs, i, 0), 0)) for i in 1:2); c.iyrng = y
                y[1] >= 1900 && y[2] >= 1900 ? e(1823, y[1], y[2]) : e(1824)
            end
        elseif n == 18                                              # NEMULT
            ne = p[1] ? _ifix(v[1]) : -1
            if 1 <= ne <= 4
                for i in 1:3; p[i+1] && (q.nemult[ne, i] = v[i+1]); end
                e(1920, nm, ne, view(q.nemult, ne, :)...)
            else
                xw(s, :bwein, 1910, nm, ne)
            end
        elseif n == 19                                              # BWOUTPUT
            for i in 1:7; p[i] && v[i] == 1f0 && (q.lp[i] = true); end
            e(2005, nm, view(v, 1:7)...)
            for (i, f) in enumerate(("WITHIN", "CANOPY", "DEFSUM", "PARAMS", "ANNUAL", "DEFOL", "DYNAMICS"))
                q.lp[i] || continue
                c.pname[i] = rstrip(s.control.keyword_file) * "_" * f * ".TAB"; e(2010 + i, rpad(c.pname[i], 40)[1:40])
                i == 3 || continue                                  # repaired: the columns of the five hosts (IDEFSP) are on
                c.idefpr = true; c.ibudyr = 0; ffmt(c.p[3], "(I4,4X,I4,/,8X,5A8)", 1, 5, (rpad(x, 8) for x in WSBWE_TRESP[1:5])...)
            end
        elseif n == 20                                              # PARASITE
            w.ipara = Int32(p[1] ? _ifix(v[1]) : 1); e(w.ipara == 2 ? 2120 : 2140, nm)
            c.ltemp1[2] = w.ipara != 2; w.ipara == 2 && (c.obphas[:, 2] .= c.obphas[:, 1])
        elseif n == 21; e(p[1] && _ifix(v[1]) == 2 ? 2220 : 2240, nm)   # FQUALDEV
            c.ltemp1[3] = !(p[1] && _ifix(v[1]) == 2); c.ltemp1[3] || (c.foldvy[3:4] .= c.foldvy[1])
        elseif n == 22; e(p[1] && _ifix(v[1]) == 2 ? 2320 : 2340, nm)   # FQUALWT
            c.ltemp1[4] = !(p[1] && _ifix(v[1]) == 2); c.ltemp1[4] || (c.folwty[3:4] .= c.folwty[1])
        elseif n == 23                                              # TITLE (repaired: bwein.f:1034 counts its record in RECNT, which is never set)
            f = rec80(); f === nothing && break
            kr.record_count += 1; c.title = f[1:72]; e(2420, nm, c.title)
        elseif n == 24                                              # BWSPRAY
            p[1] && (q.ispray = _ifix(v[1])); p[2] && (q.ispvar = _ifix(v[2])); p[3] && (q.instsp = _ifix(v[3]))
            p[4] && (q.speff = v[4]); p[5] && (q.limits = _ifix(v[5]))
            stage = get(("FOURTH", "FIFTH ", "SIXTH "), q.instsp, "      ")
            if q.ispray == 1
                op_new!(s, q.ispvar, 2157, (v[3], v[4])); push!(c.sprayw, (Float32(q.ispvar), v[3], v[4]))
                e(2520, nm, q.ispvar, stage, q.speff)
            elseif q.ispray == 2
                op_new!(s, 0, 2159, (v[3], v[4])); c.triggr = Float32(q.ispvar)
                e(2540, nm, q.ispvar, stage, q.speff)
                q.limits == 1 && e(2550)
            end
        else                                                        # OBSCHED
            p[1] && (w.iobopt = Int32(_ifix(v[1])))
            w.iobopt in 1:4 || (xw(s, :bwein, 2678, nm); continue)
            e((2671, 2672, 2673, 2676)[w.iobopt], nm)
            if w.iobopt == 3
                empty!(w.obsched)
                for k in 2:2:6
                    st = p[k] ? _ifix(v[k]) : 0; en = p[k+1] ? _ifix(v[k+1]) : 0
                    (st == 0 || en == 0) && continue
                    push!(w.obsched, (Int32(st), Int32(en)))
                    e(2675, length(w.obsched), st, en)
                end
            end
        end
    end
    db && rptl(s, "EXIT  BWEIN: ICYC = ", 0)
    return nothing
end

# =============================================================================
# Growth loss (BWEDAM) and mortality (BWEPDM): the formulas
# -----------------------------------------------------------------------------

# BWEDAM host-indexed small-tree height-growth coeff (STHTGR, bwedam.f:52); classes
# 1=WF 2=DF 3=GF 4=AF 5=ES 6=WL. (Used by the small-tree Ferguson HTG branch.)
const WSBWE_STHTGR = Float32[-2.3661, -2.4757, -2.0008, -2.3661, -2.9171, 0.0]

"""
    wsbwe_rdds(avprbo_whole, rddsm1) -> Float32

FVS `BWEDAM` proportional diameter-growth (DDS) multiplier — Nichols (1984/88)
model (bwedam.f:184). `avprbo_whole` = average whole-tree proportion of retained
biomass; `rddsm1` = last-period RDDS carry (1.0 at outbreak start). Capped at 1.0.
Pure Float32.
"""
@inline function wsbwe_rdds(avprbo_whole::Float32, rddsm1::Float32)::Float32
    r = 0.083861f0 * wsbwe_pow(avprbo_whole * 100.0f0, 0.4725f0 + 0.07f0 * rddsm1) *
        wsbwe_pow(rddsm1, 0.3241f0)
    return r > 1.0f0 ? 1.0f0 : r
end

"""
    wsbwe_rhtg(avprbo_top, rhtgm1) -> Float32

FVS `BWEDAM` proportional height-growth multiplier for MEDIUM/LARGE trees — Nichols
model (bwedam.f:188). `avprbo_top` = average top-third proportion of retained
biomass; `rhtgm1` = last-period RHTG carry (1.0 at outbreak start). Capped at 1.0.
Pure Float32. (Small trees use the
Ferguson `exp(STHTGR*(1-AVPRBO_top))` branch instead — see WSBWE_STHTGR.)
"""
@inline function wsbwe_rhtg(avprbo_top::Float32, rhtgm1::Float32)::Float32
    r = 0.193013f0 * wsbwe_pow(avprbo_top * 100.0f0, 0.3814f0 - 0.0212f0 * rhtgm1) *
        wsbwe_pow(rhtgm1, 0.5509f0)
    return r > 1.0f0 ? 1.0f0 : r
end

# BWEPDM Marsden logistic MORTALITY coefficients (bwepdm.f B0..B7), host-indexed.
const WSBWE_B0 = Float32[46.27900, 57.75010, 46.27900, 46.27900, 57.75010, 57.75010]  # intercept
const WSBWE_B1 = Float32[-1.80810, -2.28210, -1.80810, -1.80810, -2.28210, -2.28210]  # elev
const WSBWE_B2 = Float32[0.01930, 0.02430, 0.01930, 0.01930, 0.02430, 0.02430]        # elev^2
const WSBWE_B3 = Float32[0.00550, 0.0, 0.00550, 0.00550, 0.0, 0.0]                     # point BA
const WSBWE_B4 = Float32[-0.00808, -0.00793, -0.00808, -0.00808, -0.00793, -0.00793]  # host BA
const WSBWE_B5 = Float32[0.57450, 0.92870, 0.57450, 0.57450, 0.92870, 0.92870]        # missing-fol top
const WSBWE_B6 = Float32[-0.24050, -0.22330, -0.24050, -0.24050, -0.22330, -0.22330]  # topkill cat
const WSBWE_B7 = Float32[-0.09640, -0.13180, -0.09640, -0.09640, -0.13180, -0.13180]  # MFT*MFM

"""
    wsbwe_mort_pr(ih, elev, pntba, pnthba, mft, mfm, ktk) -> Float32

FVS `BWEPDM` probability-of-mortality logistic (bwepdm.f:640) — Marsden analysis of
Hostetler's data. `ih`=host class 1..6; `elev`=stand elevation (hundred-ft, FVS
`ELEV`); `pntba`/`pnthba`=point total / host basal area; `mft`/`mfm`=missing-foliage
top/middle category (0..10, from PRBIO); `ktk`=topkill category (0..10). Returns 0
when either missing-foliage category is 0 (bwepdm.f:645 guard). Pure Float32.
This is the probability before the period-scaling `PR**IBWYR·(1-BASE)**FA` and the
background rate `max(BASE,PR)`, which `wsbwe_cup!` applies.
"""
@inline function wsbwe_mort_pr(ih::Integer, elev::Float32, pntba::Float32,
                               pnthba::Float32, mft::Float32, mfm::Float32,
                               ktk::Float32)::Float32
    (mft > 0.0f0 && mfm > 0.0f0) || return 0.0f0
    e = WSBWE_B0[ih] + (WSBWE_B1[ih] * elev) + (WSBWE_B2[ih] * elev * elev) +
        (WSBWE_B3[ih] * pntba) + (WSBWE_B4[ih] * pnthba) + (WSBWE_B5[ih] * mft) +
        (WSBWE_B6[ih] * ktk) + (WSBWE_B7[ih] * mft * mfm)
    e > 80f0 && return 0f0                       # docs/patches/insects_hosts.patch: from about 10,500 feet on, where EXP can overflow
    return 1.0f0 / (1.0f0 + wsbwe_exp(e))
end

# =============================================================================
# The chain of BWECUP: foliage, age, damage, then the tree records
# -----------------------------------------------------------------------------

# --- EM block data (bwebkem.f) ---
const WSBWE_IBWSPM_EM = Int[7,6,2,7,7,7,7,5,4,7,7,7,7,7,7,7,7,7,7]     # FVS EM sp → host class (7=nonhost)
const WSBWE_PRCRN3 = Float32[0.05,0.3,0.65,0.15,0.45,0.40,0.15,0.45,0.40]
# THEOFL(4,9), RELFX(4,9), RELFY(4,9): Fortran column-major (age fastest) ⇒ [age,crown]
const WSBWE_THEOFL = reshape(Float32[
 0.70,0.24,0.04,0.02, 0.45,0.30,0.20,0.05, 0.35,0.30,0.25,0.10,
 0.50,0.35,0.12,0.03, 0.30,0.25,0.20,0.25, 0.10,0.20,0.20,0.50,
 0.50,0.30,0.15,0.05, 0.30,0.25,0.20,0.25, 0.10,0.20,0.20,0.50], (4,9))
const WSBWE_RELFX = reshape(Float32[
 0.0,0.04,0.95,1.0, 0.0,0.04,0.95,1.0, 0.0,0.04,0.95,1.0,
 0.0,0.04,0.70,1.0, 0.0,0.12,0.80,1.0, 0.0,0.15,0.90,1.0,
 0.0,0.04,0.70,1.0, 0.0,0.12,0.80,1.0, 0.0,0.15,0.90,1.0], (4,9))
const WSBWE_RELFY = reshape(Float32[
 0.05,0.05,1.0,1.0, 0.05,0.05,1.0,1.0, 0.05,0.05,1.0,1.0,
 0.05,0.05,1.0,1.0, 0.15,0.15,1.0,1.0, 0.20,0.20,1.0,1.0,
 0.05,0.05,1.0,1.0, 0.15,0.15,1.0,1.0, 0.20,0.20,1.0,1.0], (4,9))
# BWEBMS EM (bwebmsem.f) — ICVOPT=2 (DDS model)
const WSBWE_IBIOMP_EM = Int[1,2,3,4,2,11,7,8,9,10,11,11,11,11,11,11,11,11,11]

# --- TT (Teton) block data (bwebktt.f / bwebmstt.f). TT MAXSP=18. Hosts (IBWSPM<7):
# sp3=DF(class2), sp8=ES(class5), sp9=AF(class4) — same host classes as EM. The host-
# class-indexed tables (PRCRN3/THEOFL/RELFX/RELFY) and the ICVOPT=2 biomass coeff arrays
# (BINT2/BINT12/BCL12/…) are IDENTICAL to EM (verified vs bwebmstt.f); only IBWSPM (species
# → host class) and IBIOMP (species → biomass eqn) differ per variant.
const WSBWE_IBWSPM_TT = Int[7,7,2,7,7,7,7,5,4,7,7,7,7,7,7,7,7,7]           # bwebktt.f DATA IBWSPM
const WSBWE_IBIOMP_TT = Int[1,4,3,11,8,11,7,8,9,10,11,11,11,11,11,11,11,11] # bwebmstt.f DATA IBIOMP

# --- BM (Blue Mountains) block data (bwebkbm.f / bwebmsbm.f). MAXSP=18. Hosts: sp3=DF(2),
# sp4=GF(3), sp8=ES(5), sp9=AF(4). Host-class tables (PRCRN3/THEOFL/RELFX/RELFY) AND the
# ICVOPT=2 biomass coeff arrays are IDENTICAL to EM (verified) — only IBWSPM/IBIOMP differ.
const WSBWE_IBWSPM_BM = Int[7,7,2,3,7,7,7,5,4,7,7,7,7,7,7,7,7,7]           # bwebkbm.f DATA IBWSPM
const WSBWE_IBIOMP_BM = Int[1,2,3,4,5,11,7,8,9,10,11,11,11,6,11,11,11,11]  # bwebmsbm.f DATA IBIOMP

# --- SO (SouthCentralOregon) block data (bwebkso.f / bwebmsso.f). MAXSP=33. Hosts:
# sp3=DF(2), sp4=WF(1), sp8=ES(5), sp12=GF(3), sp13=AF(4), sp17=WL(6) — adds WF (class 1)
# and WL (class 6). Host-class tables + biomass coeffs identical to EM (verified).
const WSBWE_IBWSPM_SO = Int[7,7,2,1,7,7,7,5,7,7,7,3,4,7,7,7,6,7,7,7,7,7,7,7,7,7,7,7,7,7,7,7,7]  # bwebkso.f
const WSBWE_IBIOMP_SO = Int[1,1,3,4,5,6,7,8,3,10,11,4,9,9,3,1,2,6,5,11,11,11,11,11,11,11,11,11,11,11,11,11,11] # bwebmsso.f

# CI (Central Idaho, MAXSP=19): sp3=DF(2), sp4=WF/GF(3), sp8=ES(5), sp9=AF(4). bwebkci.f/bwebmsci.f
# — the biomass coeffs (BINT11/BCL11/BINT12/BCL12/BINT2) + host-defol (PRCRN3) are byte-identical to
# EM (verified); only IBWSPM/IBIOMP differ ⇒ a clean host-class swap.
const WSBWE_IBWSPM_CI = Int[7,7,2,3,7,7,7,5,4,7,7,7,7,7,7,7,7,7,7]           # bwebkci.f DATA IBWSPM
const WSBWE_IBIOMP_CI = Int[1,2,3,4,5,6,7,8,9,10,1,11,11,11,11,4,11,11,11]   # bwebmsci.f DATA IBIOMP

# EC (East Cascades, MAXSP=32): sp3=DF(2), sp6=GF(3), sp8=ES(5), sp9=AF(4). biomass +
# host-defol coeffs byte-identical to EM (verified) ⇒ clean host-class swap.
const WSBWE_IBWSPM_EC = Int[7,7,2,7,7,3,7,5,4,7,7,7,7,7,7,7,7,7,7,7,7,7,7,7,7,7,7,7,7,7,7,7]  # bwebkec.f
const WSBWE_IBIOMP_EC = Int[1,2,3,4,6,4,7,8,9,10,5,5,11,1,3,4,2,6,11,11,11,11,11,11,11,11,11,11,11,11,11,11] # bwebmsec.f

const WSBWE_IBWSPM_BC = Int[7,6,2,3,7,7,7,5,4,7,7,7,7,2,7]
const WSBWE_IBIOMP_BC = Int[1,2,3,4,5,6,7,8,9,10,11,11,11,3,11]

const WSBWE_IBWSPM_KT = Int[7,7,2,3,7,7,7,5,4,7,7]                             # bwebk.f, written for NI, whose species KT has
const WSBWE_IBIOMP_KT = Int[1,2,3,4,5,6,7,8,9,10,11]                         # bwebms.f

# Per-variant host/biomass dispatch (mirrors the insect-model `mpb_idxlp`/`dfb_idfspc`
# per-variant dispatch). A variant is WSBWE-host-supported iff it returns non-nothing.
_wsbwe_hosts(v, f::Symbol)::Union{Nothing,Vector{Int}} = (h = insect_hosts(v); h === nothing || isempty(h.ibwspm) ? nothing : getfield(h, f))
wsbwe_ibwspm_for(v) = v isa EasternMontana    ? WSBWE_IBWSPM_EM :
                      v isa Teton             ? WSBWE_IBWSPM_TT :
                      v isa BlueMountains      ? WSBWE_IBWSPM_BM :
                      v isa CentralIdaho       ? WSBWE_IBWSPM_CI :
                      v isa EastCascades       ? WSBWE_IBWSPM_EC :
                      v isa BritishColumbia    ? WSBWE_IBWSPM_BC :
                      v isa Kootenai           ? WSBWE_IBWSPM_KT :
                      v isa SouthCentralOregon ? WSBWE_IBWSPM_SO : _wsbwe_hosts(v, :ibwspm)
wsbwe_ibiomp_for(v) = v isa EasternMontana    ? WSBWE_IBIOMP_EM :
                      v isa Teton             ? WSBWE_IBIOMP_TT :
                      v isa BlueMountains      ? WSBWE_IBIOMP_BM :
                      v isa CentralIdaho       ? WSBWE_IBIOMP_CI :
                      v isa EastCascades       ? WSBWE_IBIOMP_EC :
                      v isa BritishColumbia    ? WSBWE_IBIOMP_BC :
                      v isa Kootenai           ? WSBWE_IBIOMP_KT :
                      v isa SouthCentralOregon ? WSBWE_IBIOMP_SO : _wsbwe_hosts(v, :ibiomp)
const WSBWE_BINT2  = Float32[2.666072,1.756537,2.705866,3.115084,2.654572,3.059351,2.622505,3.300852,3.060169,2.452492,2.622505]
const WSBWE_BINT12 = Float32[-1.94951,-4.73762,-2.05828,-2.43200,-4.17456,-2.24876,-3.13488,-2.93508,-1.60998,-2.74410,-2.63387]
const WSBWE_BCL12  = Float32[1.22023,1.98479,1.25837,1.60270,2.00749,1.37600,1.62368,1.96125,1.32649,1.58171,1.35092]
# BWEAGE recovery curves + BWEPDM topkill coeffs
const WSBWE_RECRX = Float32[0.,.2,.8,1.]
const WSBWE_RECRY = Float32[.6,.6,0.,0.]
const WSBWE_RECHST = Float32[0.5,1.0,0.5,0.5,1.0,0.5]
const WSBWE_IFIR = Int[0,1,0,0,1,1]                                    # bwepdm.f IFIR (fir flag)
const WSBWE_TK0=Float32[21.89880,17.76920,21.89880,21.89880,17.76920,17.76920]
const WSBWE_TK1=Float32[-0.00714,-0.00535,-0.00714,-0.00714,-0.00535,-0.00535]
const WSBWE_TK2=Float32[6.99f-6,5.22f-6,6.99f-6,6.99f-6,5.22f-6,5.22f-6]
const WSBWE_TK3=Float32[0.0,-0.01270,0.0,0.0,-0.01270,-0.01270]
const WSBWE_TK4=Float32[-5.26520,-7.94630,-5.26520,-5.26520,-7.94630,-7.94630]
const WSBWE_TK5=Float32[-0.13630,-0.20360,-0.13630,-0.13630,-0.20360,-0.20360]
const WSBWE_TK6=Float32[0.28030,0.12690,0.28030,0.28030,0.12690,0.12690]
const WSBWE_TK7=Float32[0.14030,0.38010,0.14030,0.14030,0.38010,0.38010]
const WSBWE_TK8=Float32[-0.03770,-0.04120,-0.03770,-0.03770,-0.04120,-0.04120]

# --- BWEBET (Cheng 1978 rejection sampler): 2 BWERAN draws per pass. Returns (x,kode). ---
function wsbwe_bebet(w::WsbweState, a0::Float32, b0::Float32)
    (a0 <= 0.00001f0 || b0 <= 0.00001f0) && return (0.0f0, -1)
    kode = 0
    if min(a0,b0) > 1.0f0
        a = min(a0,b0); b = max(a0,b0)
        alf = a + b; bet = sqrt((alf-2.0f0)/(2.0f0*a*b-alf)); gam = a + (1.0f0/b)
        local w_
        while true
            kode += 1
            u1 = wsbwe_rand!(w); u2 = wsbwe_rand!(w)
            v = bet*wsbwe_log(u1/(1.0f0-u1)); v > 20.0f0 && (v = 20.0f0)
            w_ = a*wsbwe_exp(v); z = u1*u1*u2; rr = gam*v - 1.3862944f0; s = a + rr - w_
            s + 2.609438f0 >= 5.0f0*z && break
            t = wsbwe_log(z); s >= t && break
            rr + alf*wsbwe_log(alf/(b+w_)) < t && continue
            break
        end
        return ((a == a0) ? w_/(b+w_) : b/(b+w_), kode)
    else
        a = max(a0,b0); b = min(a0,b0)
        alf = a + b; bet = 1.0f0/b; del = 1.0f0 + a - b
        c1 = del*(0.0138889f0 + 0.0416667f0*b)/(a*bet - 0.777778f0)
        c2 = 0.25f0 + (0.5f0 + 0.25f0/del)*b
        local w_
        while true
            kode += 1
            u1 = wsbwe_rand!(w); u2 = wsbwe_rand!(w)
            if u1 >= 0.5f0
                z = u1*u1*u2
                if z <= 0.25f0
                    v = bet*wsbwe_log(u1/(1.0f0-u1)); v > 20.0f0 && (v = 20.0f0)
                    w_ = a*wsbwe_exp(v); break
                end
                z >= c2 && continue
                v = bet*wsbwe_log(u1/(1.0f0-u1)); v > 20.0f0 && (v = 20.0f0)
                w_ = a*wsbwe_exp(v)
                alf*(wsbwe_log(alf/(b+w_))+v) - 1.3862944f0 < wsbwe_log(z) && continue
                break
            else
                y = u1*u2; z = u1*y
                if 0.25f0*u2 + z - y >= c1
                    continue
                else
                    v = bet*wsbwe_log(u1/(1.0f0-u1)); v > 20.0f0 && (v = 20.0f0)
                    w_ = a*wsbwe_exp(v)
                    alf*(wsbwe_log(alf/(b+w_))+v) - 1.3862944f0 < wsbwe_log(z) && continue
                    break
                end
            end
        end
        return ((a == a0) ? w_/(b+w_) : b/(b+w_), kode)
    end
end

# --- BWERNP (bwernp.f): beta variate whose variance is a function of the mean. ---
const WSBWE_BC = 2.7f0
const WSBWE_BSC = 0.9304f0
function wsbwe_bernp(w::WsbweState, xmean::Float32, xmxvar::Float32)::Float32
    (xmean < 0.001f0 || xmean > 0.999f0) && return xmean
    xm = xmean > 0.5f0 ? (1.0f0 - xmean) : xmean
    var = (WSBWE_BSC*xmxvar)*(WSBWE_BC*wsbwe_pow(xm*(WSBWE_BC-1.0f0), WSBWE_BC-1.0f0)*
          wsbwe_exp(-wsbwe_pow((WSBWE_BC-1.0f0)*xm, WSBWE_BC)))
    ww = (xmean*(1.0f0-xmean)/var) - 1.0f0
    v = xmean*ww; ww = (1.0f0-xmean)*ww
    (x, kode) = wsbwe_bebet(w, v, ww)
    return kode < 0 ? xmean : x
end

# --- BWESLP linear interpolation (bweslp.f), BWECRC crown-class (bwecrc.f) ---
function wsbwe_bweslp(xx::Float32, x, y, n::Int)::Float32
    @inbounds for i in 1:n-1
        (xx < x[i] || xx > x[i+1]) && continue
        return y[i] + ((y[i+1]-y[i])/(x[i+1]-x[i]))*(xx-x[i])
    end
    r = y[n]; xx < x[1] && (r = y[1]); return r
end
@inline function wsbwe_bwecrc(xht::Float32)
    ihtc = 1
    if !(xht < 23.0f0); ihtc = 2; !(xht < 46.0f0) && (ihtc = 3); end
    (ihtc, ihtc*3-2, ihtc*3)
end

# =============================================================================
# BUDLITE population/defoliation core (bwelit.f + bwedie.f) — GENDEFOL path.
# =============================================================================
_g9(a,b,c) = Float32[a,b,c,a,b,c,a,b,c]
const WSBWE_PHENOL = reshape(Float32[.38,.31,.31, .42,.34,.24, .38,.31,.31, .38,.31,.31, .42,.34,.24, 0,0,0],(3,6))
const WSBWE_GMAX = reshape(vcat(_g9(79.10f0,67.94f0,60.96f0),_g9(93.77f0,76.07f0,58.49f0),_g9(79.10f0,67.94f0,60.96f0),_g9(79.10f0,67.94f0,60.96f0),_g9(93.77f0,76.07f0,58.49f0),fill(0.0f0,9)),(9,6))
const WSBWE_GMIN = reshape(vcat(_g9(1.66f0,2.00f0,1.36f0),_g9(5.71f0,5.95f0,6.11f0),_g9(1.66f0,2.00f0,1.36f0),_g9(1.66f0,2.00f0,1.36f0),_g9(5.71f0,5.95f0,6.11f0),fill(1.0f0,9)),(9,6))
const WSBWE_A1 = reshape(vcat(_g9(-77.484f0,-65.953f0,-59.639f0),_g9(-88.180f0,-70.158f0,-52.378f0),_g9(-77.484f0,-65.953f0,-59.639f0),_g9(-77.484f0,-65.953f0,-59.639f0),_g9(-88.180f0,-70.158f0,-52.378f0),fill(1.0f0,9)),(9,6))
const WSBWE_A2 = reshape(vcat(_g9(-7.663f0,-8.976f0,-7.345f0),_g9(-6.606f0,-7.549f0,-11.263f0),_g9(-7.663f0,-8.976f0,-7.345f0),_g9(-7.663f0,-8.976f0,-7.345f0),_g9(-6.606f0,-7.549f0,-11.263f0),fill(1.0f0,9)),(9,6))
const WSBWE_A3 = reshape(vcat(_g9(.02307f0,.02733f0,.02227f0),_g9(.01879f0,.02173f0,.03350f0),_g9(.02307f0,.02733f0,.02227f0),_g9(.02307f0,.02733f0,.02227f0),_g9(.01879f0,.02173f0,.03350f0),fill(1.0f0,9)),(9,6))
const WSBWE_A4 = reshape(vcat(_g9(79.105f0,67.944f0,60.965f0),_g9(93.768f0,76.070f0,58.492f0),_g9(79.105f0,67.944f0,60.965f0),_g9(79.105f0,67.944f0,60.965f0),_g9(93.768f0,76.070f0,58.492f0),fill(1.0f0,9)),(9,6))
const WSBWE_EATEN = reshape(Float32[.01066,.256, .0084,.2015, .00894,.2145, .00927,.2225, .0084,.2015, 0,0],(2,6))
const WSBWE_ECI   = reshape(Float32[.0583,.0437, .0878,.0659, .0583,.0437, .0640,.0480, .0878,.0659, 0,0],(2,6))
const WSBWE_WASTEDb = Float32[.1,.5]; const WSBWE_WASTO=0.6f0; const WSBWE_OLDMAX=0.30f0
const WSBWE_AVEAMT = Float32[.3320,.2551,.2760,.2610,.2551,0.0]
const WSBWE_EGG1 = Float32[2.144,1.868,2.144,2.144,2.144,0.0]
const WSBWE_EGG2 = Float32[-0.478,3.921,-0.478,-0.478,-0.478,0.0]
const WSBWE_FRESHC = Float32[4.02,3.54,4.02,3.59,3.84,0.0]
const WSBWE_FWSURV=0.29f0; const WSBWE_SRATIO=0.5f0; const WSBWE_PMATED=1.0f0
const WSBWE_EGGDEN=226.0f0; const WSBWE_GPERM2=398.0f0; const WSBWE_ADMORT=0.05f0; const WSBWE_EPMASS=41.7f0
const WSBWE_SYNCHX=Float32[0,13,16,19,22,35]; const WSBWE_SYNCHY=Float32[0.3,0.8,1.0,1.0,0.8,0.3]
const WSBWE_RPHEN=Float32[0.9,1.0,0.9,0.9,1.0,1.0]
const WSBWE_DISPXb=Float32[0.0,0.8,0.9,1.0]; const WSBWE_DISPYb=Float32[0.5,0.0,0.0,0.0]
const WSBWE_OLDXb=Float32[0.0,0.8,0.9,1.0]; const WSBWE_OLDYb=Float32[0.5,0.0,0.0,0.0]
const WSBWE_EWTX=Float32[0.0,1.0,1.1,1.2]; const WSBWE_EWTY=Float32[1.0,0.5,0.5,0.5]
const WSBWE_FOLWTXb=Float32[0.0,1.0,6.0,50.0]; const WSBWE_FOLWTY=Float32[1.0,1.0,0.9,0.9]
const WSBWE_FOLDVX=Float32[0.0,1.0,6.0,50.0]; const WSBWE_FOLDVY=Float32[1.0,1.0,1.1,1.1]
const WSBWE_DISPMX=Float32[1000.0,400.0,0.0,0.0]; const WSBWE_DISPMY=Float32[.20,.20,.40,.40]
const WSBWE_OBPHX=Float32[0.0,1.0,6.0,50.0]
const WSBWE_OBPHAS=reshape(Float32[0.0,0.13,0.128, 0.0,0.375,0.364],(3,2))
const WSBWE_DISPDR=Float32[.20,.15,.10,.08,.06,.04,.01,.01,.01]
const WSBWE_PRATE=Float32[-0.071,-0.071,-0.071,-0.039,-0.039,-0.071,-0.039,-0.039,-0.039]
const WSBWE_ANT_BD=Float32[.40,.60,.80,.10,.30,.60,.10,.10,.30]
const WSBWE_STARVX=reshape(Float32[0.0,0.0, 0.1,0.2, 0.15,0.8, 1.0,1.0],(2,4))
const WSBWE_STARVY=reshape(Float32[.85,0.4, 0.85,0.3, 0.85,0.1, 0.0,0.0],(2,4))
const WSBWE_DEVEL=0.373f0; const WSBWE_DEVELS=Float32[0.0,0.20,0.69]

# -----------------------------------------------------------------------------
# BWEGO gate + wsbwe_cup! seam (mirrors the DFB LDFBGO / MPB seam).
# -----------------------------------------------------------------------------
"""
    wsbwe_go!(s, fint)

FVS `BWEGO`: `w.go` when a DEFOL activity (2151) falls in this cycle, or with GENDEFOL (then LCALBW: the budworm is active in this cycle).
A DEFOL date below 1000 is a cycle number (OPCYCL).
"""
function wsbwe_go!(s::StandState, fint::Real)
    w = s.wsbwe
    (w === nothing || !(w::WsbweState).active) && return nothing
    w.go = false
    wsbwe_ibwspm_for(s.variant) === nothing && return nothing
    iy = cycle_year_at(s.control, Int(s.control.cycle))
    w.defol_now = w.ldefol && dfb_activity_due((trunc(Int, d[1]) for d in w.defol_sched), s)
    if w.defol_now
        w.lcalbw = false; w.go = true
        ev_unset4!(s, 5)                                   # bwego.f:95 EVUST4(5)
    elseif w.lcalbw || w.lbudl
        w.lcalbw = false; w.go = true
        if w.lrego
            if w.iyrend != -1
                w.lcalbw = iy <= w.iyrend
            elseif w.lowyrs < 3 || w.iobdur < 5
                w.lcalbw = true
            else
                w.iyrend = Int32(iy - 1)
                _bwe_event!(w, iy - 1, 7, 0, 2) && _bwe_p6gap!(s, w, iy)
            end
        elseif Float32(w.iyrst) < iy + Float32(fint) && w.iyrst != 0
            w.lrego = true; w.lcalbw = true
        end
    end
    return nothing
end

# DEFOL crown-index range (bwesin.f) for a crown code (0..15) → (icrc1,icrc2,step).
@inline function wsbwe_crown_range(crn::Int)
    crn <= 0 && return (1,9,1)
    crn <= 9 && return (crn,crn,1)
    crn == 10 && return (1,3,1)
    crn == 11 && return (4,6,1)
    crn == 12 && return (7,9,1)
    crn == 13 && return (1,7,3)
    crn == 14 && return (2,8,3)
    return (3,9,3)   # 15
end

"""
    wsbwe_est!(hist, aprbyr, ifhost, bwtpha, icumyr, iyr)

FVS `BWEEST`, called by BWECUP after BWEDR for every year: a year in which some host size class kept less than 90% of its whole-crown new
foliage goes into IBWHST (/ESWSBW/), the budworm windows the establishment model reads (`es_estime`) and the ESTAB keyword BUDWORM also
fills. The year extends the window that ended the year before, else it opens one (20 at most; then the window that ended first is
overwritten). A size class without trees does not count (bwe_empty_class_defoliated.patch).
"""
function wsbwe_est!(hist::Vector{NTuple{2,Int32}}, aprbyr::Array{Float32,4}, ifhost, bwtpha, icumyr::Int, iyr::Int)
    icumyr >= 1 || return nothing
    xxx = 1f0
    for ihost in 1:6
        ifhost[ihost] == 1 || continue
        for iszi in 1:3
            bwtpha[ihost, iszi] > 0f0 && (xxx = min(xxx, aprbyr[ihost, iszi, 2, icumyr]))
        end
    end
    xxx < 0.90f0 || return nothing
    any(h -> h[1] <= iyr <= h[2], hist) && return nothing
    y = Int32(iyr)
    k = findfirst(h -> y - h[2] == 1, hist)
    if k !== nothing
        hist[k] = (hist[k][1], y)
    elseif length(hist) < 20
        push!(hist, (y, y))
    else
        hist[argmin(map(last, hist))] = (y, y)
    end
    return nothing
end

"""
    wsbwe_sit!(s, w, prob, fint, ifint)

FVS `BWESIT` (bwesit.f, with BWEBMS and BWEADV): the activities of the cycle, then, in an outbreak (LREGO) or with a DEFOL, the hosts, their
trees and foliage by crown third. PRBIO, POFPOT and the five-year defoliation history persist in `w`; they are reset unless the outbreak ran
up to this cycle (IY(ICYC) ≤ IPRBYR). Without outbreak and DEFOL the commons keep what they had, and BWECUP goes on with that.
"""
function wsbwe_sit!(s::StandState, w::WsbweState, prob::AbstractVector{Float32}, fint::Float32, ifint::Int)
    dbg(s, "BWESIT") || return _wsbwe_sit!(s, w, prob, fint, ifint)
    icyc = Int(s.control.cycle) + 1; x = w.com.dump = Dict{Symbol,Any}(:wk6 => zeros(Float32, 3), :htt => zeros(Float32, 7, 3), :crt => zeros(Float32, 7, 3))
    rptl(s, "ENTER BWESIT: ICYC = ", icyc)
    _wsbwe_sit!(s, w, prob, fint, ifint)
    c = w.com; e = _mrep(s).e; f = get(x, :folnh, get(e, :tr_folnh, zeros(Float32, 9))); e[:tr_folnh] = f      # FOLNH: the last one computed
    rptl(s, "IN BWESIT: WK6=", x[:wk6], zeros(Float32, variant_maxtre(s.variant) - 3)); rptl(s, "IN BWESIT: FOLPOT=", c.folpot); rptl(s, "IN BWESIT: POFPOT=", w.pofpot)
    rptl(s, "IN BWESIT: FOLADJ=", c.foladj); rptl(s, "IN BWESIT: FOLNH=", f); rptl(s, "IN BWESIT: BWTPHA=", c.bwtpha)
    rptl(s, "IN BWESIT: HTT=", x[:htt]); rptl(s, "IN BWESIT: CRT=", x[:crt]); rptl(s, "EXIT BWESIT: ICYC = ", icyc)
    c.dump = nothing
    return nothing
end
function _wsbwe_sit!(s::StandState, w::WsbweState, prob::AbstractVector{Float32}, fint::Float32, ifint::Int)
    c = w.com; t = s.trees; ns = t.n; sp = t.species; ht = t.height; dbh = t.dbh; dg = t.diam_growth; icr = t.crown_pct
    ibwspm = wsbwe_ibwspm_for(s.variant); ibiomp = wsbwe_ibiomp_for(s.variant); oldtpa = s.plot.old_tpa; ormsqd = s.plot.old_qmd   # latch_itrn_grincr!
    icyc = Int(s.control.cycle); iy_start = cycle_year_at(s.control, icyc); PRBIO = w.prbio; POFPOT = w.pofpot
    fill!(c.bwtpha, 0f0); c.lspray = false; c.hostst = 0f0
    w.defol_now && (w.lrego = false; w.lcalbw = false)
    due(d) = dfb_activity_due((trunc(Int, d),), s); year(d) = act_year(s, trunc(Int, d))
    empty!(c.sprays)
    for d in sort(filter(d -> due(d[1]), c.sprayw); by = d -> year(d[1]), alg = MergeSort)
        push!(c.sprays, (act_card_date(s, 2157, Int(year(d[1])), d[2:3]), trunc(Int, d[2]), d[3]))      # ISPYR = IDT
    end
    lprbin = false
    for d in sort(filter(d -> due(d[1]), w.setprb); by = d -> year(d[1]), alg = MergeSort)      # SETPRBIO
        lprbin || fill!(PRBIO, 1f0)
        lprbin = true; w.iprbyr = Int32(iy_start)
        spc = trunc(Int, d[2]); is1 = spc <= 0 ? 1 : ibwspm[spc]; is2 = spc <= 0 ? 5 : is1
        is1 > 6 && continue
        (c1, c2, c3) = wsbwe_crown_range(trunc(Int, d[3]))
        for ic in c1:c3:c2, ih in is1:is2, ia in 2:4; PRBIO[ih, ic, ia] = d[ia+2]; end          # repaired: bwesit.f:210 reads WK3(IFAGE+2)
    end
    nact = op_find!(s, 2150, 2152, 2153, 2154, 2155, 2156, 2157, 2159)
    c.dump === nothing || rptl(s, "IN BWESIT: OPFIND NTODO=", nact)
    for i in 1:nact
        (k, idt, prm) = op_get(s, i)
        c.dump === nothing || rptl(s, "IN BWESIT: OPGET ITODO,IDT,IACTK,NP,WK3=", i, idt, k, length(prm), prm)      # (live goes on with the rest of WK3)
        if k == 2150
            y2 = cycle_year_at(s.control, icyc + 1); n = w.iyrend - y2 + 1
            w.defol_now ? op_del!(s, i) : n > 0 && (op_add!(s, y2, 2150, 0, (Float32(n),)); op_incr!(s, _op_iy(s), icyc + 1, _op_ncyc(s)))
        elseif k == 2153 && !isempty(prm) && prm[1] > 0f0 && ibwspm[trunc(Int, prm[1])] > 6
            op_del!(s, i)
        elseif k == 2157 || k == 2153
            op_done!(s, i, idt)
        end
    end
    if !(iy_start <= Int(w.iprbyr) && !lprbin)
        fill!(POFPOT, 1f0); fill!(w.rddsm1, 1f0); fill!(w.rhtgm1, 1f0); w.icumyr = Int32(0); w.ncumyr = Int32(0)
        lprbin || (fill!(PRBIO, 1f0); w.iprbyr = Int32(iy_start))
    end
    (w.lrego || w.defol_now) || return nothing
    for a in (c.pedds, c.pehtg, c.bwmxcd, c.avyrmx); fill!(a, 0f0); end
    fill!(c.folpot, 0f0); fill!(c.ifhost, 0)
    FOLPOT = c.folpot; FOLADJ = c.foladj; BWTPHA = c.bwtpha; IFHOST = c.ifhost; FNEW = c.fnew; FOLD1 = c.fold1; FOLD2 = c.fold2; FREM = c.frem
    # --- BWEBMS (ICVOPT=2) foliage biomass WK4 per tree ---
    alntpa = wsbwe_log(oldtpa)
    WK4 = zeros(Float32, ns)
    @inbounds for i in 1:ns
        D = dbh[i]; ispi = ibiomp[sp[i]]; H = ht[i]
        CL = (Float32(icr[i])*H)/100.0f0
        if D < 3.5f0
            WK4[i] = wsbwe_exp(WSBWE_BINT12[ispi] + WSBWE_BCL12[ispi]*wsbwe_log(CL) -
                     0.12975f0*alntpa + 0.40350f0*wsbwe_log(H)) * 1.13178f0
        else
            RD = D/ormsqd
            DDS = (2.0f0*D*dg[i] + dg[i]*dg[i])/fint
            WK4[i] = wsbwe_exp(WSBWE_BINT2[ispi] + 1.468547f0*wsbwe_log(D) +
                     0.308847f0*wsbwe_log(DDS) - 1.077047f0*wsbwe_log(H) +
                     0.690825f0*wsbwe_log(CL) - 0.142096f0*alntpa + 0.399244f0*wsbwe_log(RD))
        end
    end
    c.dump === nothing || rptl(s, "IN BWESIT: bwebms WK4=", WK4)          # (live goes on with the rest of WK4)
    @inbounds for i in 1:ns; IFHOST[ibwspm[sp[i]]] = 1; end
    c.dump === nothing || _tr_bwesit_trees!(s, c, prob, ibwspm, WK4)
    @inbounds for i in 1:ns
        (ihtc,icrc1,icrc2) = wsbwe_bwecrc(ht[i]); iszi = ihtc
        PROBI = prob[i]*2.47103f0
        ihost = ibwspm[sp[i]]
        BWTPHA[ihost,iszi] += PROBI
        BIO = WK4[i]*453.6f0*PROBI
        if ihost < 7
            for ic in icrc1:icrc2, ia in 1:4
                FOLPOT[ihost,ic,ia] += WSBWE_THEOFL[ia,ic]*WSBWE_PRCRN3[ic]*BIO
            end
        end   # nonhost FOLNH not needed downstream for the DEFOL apply
    end
    for ihost in 1:6
        IFHOST[ihost]==0 && continue
        for ic in 1:9
            iszi = div(ic+2,3); DIV = BWTPHA[ihost,iszi]
            for ia in 1:4
                FOLPOT[ihost,ic,ia] = DIV > 0.0f0 ? FOLPOT[ihost,ic,ia]/DIV : 0.0f0
            end
        end
    end
    for ihost in 1:6, ic in 1:9, ia in 1:4
        IFHOST[ihost]==0 && continue
        FOLADJ[ihost,ic,ia] = FOLPOT[ihost,ic,ia]*POFPOT[ihost,ic,ia]
    end
    for ihost in 1:6, iszi in 1:3; c.hostst = c.hostst + BWTPHA[ihost,iszi]*0.4047f0; end
    # --- BWEADV: larch only adds to the foliage of the nonhosts ---
    IFHOST[6] = 0
    for ihost in 1:6
        IFHOST[ihost]==0 && continue
        for ic in 1:9
            FNEW[ic,ihost]=FOLADJ[ihost,ic,1]; FOLD1[ic,ihost]=FOLADJ[ihost,ic,2]*PRBIO[ihost,ic,2]
            FOLD2[ic,ihost]=FOLADJ[ihost,ic,3]*PRBIO[ihost,ic,3]; FREM[ic,ihost]=FOLADJ[ihost,ic,4]*PRBIO[ihost,ic,4]
        end
    end
    c.wk4 = WK4; c.ibwyr1 = iy_start; c.ibwyr2 = iy_start + ifint - 1; c.bwfint = fint < 1.0f0 ? 1.0f0 : fint
    return nothing
end

"""
    wsbwe_dr!(s, w, IYRCUR)

FVS `BWEDR` (bwedr.f): one year. The foliage before feeding, then the DEFOL activities (BWEDEF) or the larvae (BWELIT), BWEAGE and BWEDAM.
"""
function wsbwe_dr!(s::StandState, w::WsbweState, IYRCUR::Int)
    db = dbg(s, "BWEDR"); icyc = Int(s.control.cycle) + 1
    if db
        rptl(s, "ENTER BWEDR: NPLT,ICYC=", rpad(first(s.plot.stand_id, 8), 8), icyc)
        rptl(s, " LCALBW=", w.lcalbw, " LDEFOL =", w.defol_now, " LREGO  =", w.lrego, " IYRCUR =", IYRCUR, " IYRST =", w.iyrst, " IYREND =", w.iyrend,
             " IYRECV =", w.iyrecv)
    end
    c = w.com; ibwspm = wsbwe_ibwspm_for(s.variant); PRBIO = w.prbio
    FOLPOT = c.folpot; FOLADJ = c.foladj; BWTPHA = c.bwtpha; IFHOST = c.ifhost; FNEW = c.fnew; FOLD1 = c.fold1; FOLD2 = c.fold2; FREM = c.frem
    TOTP=zeros(Float32,6,3)
    for ihost in 1:6
        IFHOST[ihost]==0 && continue
        for ic in 1:9
            iszi=div(ic+2,3)
            for ia in 1:3
                TOTP[ihost,iszi]=(TOTP[ihost,iszi]+FOLPOT[ihost,ic,ia]*0.6f0)+FOLADJ[ihost,ic,ia]*0.4f0
            end
            TOTP[ihost,iszi]+=FREM[ic,ihost]
        end
    end
    if w.defol_now
        db && rptl(s, "IN BWEDR: CALL BWEDEF")
        dbg(s, "BWEDE") && _tr_bwedef(s, w, IYRCUR)
        for i in 1:op_find!(s, 2151)                                    # BWEDEF
            (_, idt, prm) = op_get(s, i)
            idt < IYRCUR || (idt == IYRCUR && !isempty(prm) && prm[1] > 0f0 && ibwspm[trunc(Int, prm[1])] > 6) ? op_del!(s, i) : idt == IYRCUR && op_done!(s, i, IYRCUR)
        end
        for d in w.defol_sched
            act_year(s, trunc(Int, d[1])) == IYRCUR || continue
            spc = trunc(Int, d[2]); is1 = spc <= 0 ? 1 : ibwspm[spc]; is2 = spc <= 0 ? 5 : is1
            is1 > 6 && continue
            (c1,c2,c3) = wsbwe_crown_range(trunc(Int, d[3]))
            for ih in is1:is2
                IFHOST[ih]==0 && continue
                for ic in c1:c3:c2
                    FNEW[ic,ih]  *= (1.0f0-(d[4]/100.0f0)); FOLD1[ic,ih] *= (1.0f0-(d[5]/100.0f0))
                    FOLD2[ic,ih] *= (1.0f0-(d[6]/100.0f0)); FREM[ic,ih]  *= (1.0f0-(d[7]/100.0f0))
                end
            end
        end
    elseif w.lrego
        kend = false
        db && rptl(s, "IN BWEDR: KRECVR= ", w.krecvr, " IYRCUR, IYRST, IYREND= ", IYRCUR, w.iyrst, w.iyrend)
        if IYRCUR > w.iyrend && w.iyrend > 0
            kend = true; w.lcalbw = false
        elseif w.iyrend == -1 && w.lowyrs >= 3 && w.iobdur > 5 && IYRCUR >= w.iyrst
            kend = true; w.iyrend = Int32(IYRCUR - 1); w.lcalbw = false
        elseif IYRCUR >= w.iyrst && w.iyrst > 0                         # repaired: IYRST = 0 is "no more outbreaks" (OBSCHED 3)
            db && rptl(s, "IN BWEDR: CALL BWELIT")
            wsbwe_bwelit!(s, w, IYRCUR); w.iobdur += Int32(1)
        end
        if kend
            w.kw.lp[5] && ffmt(c.p[5], "(4X,6('----------'))")
            _bwe_event!(w, Int(w.iyrend), 7, 0, 2); _bwe_p6gap!(s, w, IYRCUR)
            db && rptl(s, "IN BWEDR: CALL BWEOB")
            wsbwe_bweob!(s, w)
            soon() = w.iyrst > 0 && Float32(w.iyrst) < cycle_year_at(s.control, Int(s.control.cycle)) + c.bwfint
            soon() && (w.lrego = true; w.lcalbw = true)
            w.krecvr += Int32(1)
            w.krecvr > w.iyrsrc && (w.lrego = IYRCUR >= w.iyrst || Float32(w.iyrst) < cycle_year_at(s.control, Int(s.control.cycle)) + c.bwfint; w.krecvr = Int32(0))
        end
    end
    db && rptl(s, "IN BWEDR: CALL BWEAGE")
    # BWEAGE
    TOTR=zeros(Float32,6,3)
    for ihost in 1:6
        IFHOST[ihost]==0 && continue
        for ic in 1:9
            iszi=div(ic+2,3)
            DIV=FOLADJ[ihost,ic,1]; PRBIO[ihost,ic,1]=0.0f0
            FNEW[ic,ihost]<0.00001f0 && (FNEW[ic,ihost]=0.0f0)
            DIV>0.00001f0 && (PRBIO[ihost,ic,1]=FNEW[ic,ihost]/DIV)
            DIV=FOLADJ[ihost,ic,2]; PRBIO[ihost,ic,2]=0.0f0
            FOLD1[ic,ihost]<0.00001f0 && (FOLD1[ic,ihost]=0.0f0)
            DIV>0.00001f0 && (PRBIO[ihost,ic,2]=FOLD1[ic,ihost]/DIV)
            DIV=FOLADJ[ihost,ic,3]; PRBIO[ihost,ic,3]=0.0f0
            FOLD2[ic,ihost]<0.00001f0 && (FOLD2[ic,ihost]=0.0f0)
            DIV>0.00001f0 && (PRBIO[ihost,ic,3]=FOLD2[ic,ihost]/DIV)
            DIV=FOLADJ[ihost,ic,4]; PRBIO[ihost,ic,4]=0.0f0
            FREM[ic,ihost]<0.00001f0 && (FREM[ic,ihost]=0.0f0)
            DIV>0.00001f0 && (PRBIO[ihost,ic,4]=FREM[ic,ihost]/DIV)
            if BWTPHA[ihost,iszi]>0.0f0
                TOTR[ihost,iszi]=(((TOTR[ihost,iszi]+FNEW[ic,ihost])+FOLD1[ic,ihost])+FOLD2[ic,ihost])+FREM[ic,ihost]
            end
        end
    end
    for ihost in 1:6
        IFHOST[ihost]==0 && continue
        for ic in 1:9
            IREM=1; PRB=PRBIO[ihost,ic,1]
            if PRB < 0.80f0
                IREM=2; iszi=div(ic+2,3)
                if w.ncumyr>0
                    ICMYR=Int(w.ncumyr); w.icumyr>0 && (ICMYR=Int(w.icumyr))
                    CUM = ICMYR>0 ? w.cumdef[ihost,iszi,ICMYR] : 0.0f0
                    CUM>=40.0f0 && (IREM=3)
                end
            end
            FR=FREM[ic,ihost]; PR=FOLPOT[ihost,ic,4]; PRALL=PR
            for ia in 1:3; PRALL+=FOLPOT[ihost,ic,ia]; end
            XMULT=0.0f0; DIV=FOLPOT[ihost,ic,3]
            DIV>0.000001f0 && (XMULT=FOLPOT[ihost,ic,4]/DIV)
            FA=FOLD2[ic,ihost]*XMULT
            if IREM==1
                DIF=FR-PR
                if DIF>=0.0f0
                    FA=PR; (DIF/PR>0.10f0) && (FA=FR-(DIF*0.40f0)); FR=FA
                else
                    FR=FR+FA; FR>PR && (FR=PR)
                end
            elseif IREM==2
                FR=FR+FA*wsbwe_bweslp(PRB,WSBWE_RECRX,WSBWE_RECRY,4)*WSBWE_RECHST[ihost]
                FR>PRALL && (FR=PRALL)
            else
                FR=(FR+FA*wsbwe_bweslp(PRB,WSBWE_RECRX,WSBWE_RECRY,4))*0.85f0
                FR>PRALL && (FR=PRALL)
            end
            FREM[ic,ihost]=FR
            XMULT=0.0f0; DIV=FOLPOT[ihost,ic,2]
            DIV>0.00001f0 && (XMULT=FOLPOT[ihost,ic,3]/DIV)
            FOLD2[ic,ihost]=FOLD1[ic,ihost]*XMULT
            XMULT=0.0f0; DIV=FOLPOT[ihost,ic,1]
            DIV>0.00001f0 && (XMULT=FOLPOT[ihost,ic,2]/DIV)
            FOLD1[ic,ihost]=FNEW[ic,ihost]*XMULT
            XMULT=0.0f0; DIV=FOLPOT[ihost,ic,2]
            DIV>0.00001f0 && (XMULT=FOLD1[ic,ihost]/DIV)
            FNEW[ic,ihost]=FOLPOT[ihost,ic,1]*wsbwe_bweslp((PRBIO[ihost,ic,2]*0.6f0)+(XMULT*0.4f0),
                view(WSBWE_RELFX,:,ic), view(WSBWE_RELFY,:,ic), 4)
            FAa=FOLADJ[ihost,ic,4]+FOLADJ[ihost,ic,3]
            PRp=FOLPOT[ihost,ic,4]; FAa>PRp && (FAa=PRp)
            FRp=FREM[ic,ihost]; FAa<FRp && (FAa=FRp)
            FOLADJ[ihost,ic,4]=FAa
            for ii in 1:2
                ia=4-ii; XMULT=0.0f0; DIV=FOLPOT[ihost,ic,ia-1]
                DIV>0.00001f0 && (XMULT=FOLPOT[ihost,ic,ia]/DIV)
                FOLADJ[ihost,ic,ia]=FOLADJ[ihost,ic,ia-1]*XMULT
            end
            FOLADJ[ihost,ic,1]=FNEW[ic,ihost]
        end
    end
    fill!(c.cdef, 0f0)
    db && rptl(s, "IN BWEDR: CALL BWEDAM")
    wsbwe_dam!(s, w, IYRCUR, TOTP, TOTR)
    if !w.defol_now && w.lcalbw && IYRCUR >= w.iyrst                    # bwedr.f:253: the budworm's years in the activity list
        db && rptl(s, "IN BWEDR: OPNEW 2150 YR=", IYRCUR)
        i = op_new!(s, IYRCUR, 2150); i > 0 && (_opcom(s).iact[i, 4] = IYRCUR)
    elseif db && !w.defol_now && w.krecvr != 0
        rptl(s, "IN BWEDR: OPNEW 2154 YR=", IYRCUR)
    end
    db && rptl(s, "EXIT BWEDR: ICYC= ", icyc)
    return nothing
end

"FVS `BWEDAM` (bwedam.f): the growth of the hosts after a year's defoliation; DAMAGE reports the period."
function wsbwe_dam!(s::StandState, w::WsbweState, IYRCUR::Int, TOTP, TOTR)
    AVPRBO = zeros(Float32, 6, 3, 2)
    dbg(s, "BWEDAM") || return _wsbwe_dam!(s, w, IYRCUR, TOTP, TOTR, AVPRBO)
    icyc = Int(s.control.cycle) + 1
    rptl(s, "ENTER BWEDAM: ICYC = ", icyc); rptl(s, "IN BWEDAM: TOTP = ", TOTP); rptl(s, "IN BWEDAM: TOTR = ", TOTR); rptl(s, "IN BWEDAM: AVPRBO = ", AVPRBO)
    _wsbwe_dam!(s, w, IYRCUR, TOTP, TOTR, AVPRBO)
    rptl(s, "IN BWEDAM: AVYRMX = ", w.com.avyrmx); rptl(s, "IN BWEDAM: AVPRBO = ", AVPRBO); rptl(s, "EXIT BWEDAM: ICYC= ", icyc)
    return
end
function _wsbwe_dam!(s::StandState, w::WsbweState, IYRCUR::Int, TOTP, TOTR, AVPRBO::Array{Float32,3})
    c = w.com; PRBIO = w.prbio; CUMDEF = w.cumdef; APRBYR = w.aprbyr; RDDSM1 = w.rddsm1; RHTGM1 = w.rhtgm1; BWTPHA = c.bwtpha; IFHOST = c.ifhost
    CDEF = c.cdef; PEDDS = c.pedds; PEHTG = c.pehtg; BWMXCD = c.bwmxcd; AVYRMX = c.avyrmx; BWFINT = c.bwfint
    NCUMYR = Int(w.ncumyr); ICUMYR = Int(w.icumyr)
    STREES=0.0f0
    for ihost in 1:6
        IFHOST[ihost]!=1 && continue
        for iszi in 1:3; STREES+=BWTPHA[ihost,iszi]; end
    end
    STREES==0.0f0 && return
    if NCUMYR<5; NCUMYR+=1; ICUMYR=NCUMYR else; ICUMYR+=1; ICUMYR>5 && (ICUMYR=1) end
    w.ncumyr = Int32(NCUMYR); w.icumyr = Int32(ICUMYR)
    for ihost in 1:6
        IFHOST[ihost]==0 && continue
        for iszi in 1:3
            BWTPHA[ihost,iszi]<=0.0f0 && continue
            DIV=TOTP[ihost,iszi]; CU=0.0f0
            DIV>0.00001f0 && (CU=100.0f0-((TOTR[ihost,iszi]/DIV)*100.0f0))
            CU<0.0f0 && (CU=0.0f0)
            CUMDEF[ihost,iszi,ICUMYR]=CU
            APRBYR[ihost,iszi,1,ICUMYR]=PRBIO[ihost,3*iszi-2,1]
            APRBYR[ihost,iszi,2,ICUMYR]=0.0f0
        end
        for ic in 1:9
            iszi=div(ic+2,3); BWTPHA[ihost,iszi]<=0.0f0 && continue
            APRBYR[ihost,iszi,2,ICUMYR]+=PRBIO[ihost,ic,1]*0.3333333f0
        end
    end
    for ihost in 1:6
        IFHOST[ihost]==0 && continue
        for iszi in 1:3
            BWTPHA[ihost,iszi]<=0.0f0 && continue
            XMULT=1.0f0/Float32(NCUMYR)
            for i in 1:NCUMYR
                CDEF[ihost,iszi]+=CUMDEF[ihost,iszi,i]
                for it in 1:2; AVPRBO[ihost,iszi,it]+=APRBYR[ihost,iszi,it,i]*XMULT; end
            end
        end
    end
    if NCUMYR>=4
        for ihost in 1:6
            IFHOST[ihost]==0 && continue
            for iszi in 1:3
                BWTPHA[ihost,iszi]<=0.0f0 && continue
                AVYRMX[ihost,iszi] < 1.0f0-AVPRBO[ihost,iszi,1] && (AVYRMX[ihost,iszi]=1.0f0-AVPRBO[ihost,iszi,1])
            end
        end
    end
    XFIFTH=0.0f0; INRUN=IYRCUR-c.ibwyr1+1; IFIFTH=INRUN%5
    IFIFTH==0 && (XFIFTH=5.0f0/BWFINT)
    (IFIFTH!=0 && IYRCUR==c.ibwyr2) && (XFIFTH=Float32(IFIFTH)/BWFINT)
    for ihost in 1:6
        IFHOST[ihost]==0 && continue
        for iszi in 1:3
            BWTPHA[ihost,iszi]<=0.0f0 && continue
            RDDS=wsbwe_rdds(AVPRBO[ihost,iszi,2], RDDSM1[ihost,iszi]); RDDSM1[ihost,iszi]=RDDS
            RHTG=wsbwe_rhtg(AVPRBO[ihost,iszi,1], RHTGM1[ihost,iszi]); RHTGM1[ihost,iszi]=RHTG
            PEDDS[ihost,iszi]+=RDDS/BWFINT
            if iszi>1
                PEHTG[ihost,iszi]+=RHTG/BWFINT
            else
                RHTGs=1.0f0
                AVPRBO[ihost,iszi,2]<0.98f0 && (RHTGs=wsbwe_exp(WSBWE_STHTGR[ihost]*(1.0f0-AVPRBO[ihost,iszi,1])))
                PEHTG[ihost,iszi]+=RHTGs*XFIFTH
            end
            if INRUN>=5 || IYRCUR==c.ibwyr2
                BWMXCD[ihost,iszi]<CDEF[ihost,iszi] && (BWMXCD[ihost,iszi]=CDEF[ihost,iszi])
            end
        end
    end
    (w.lbwdam && (IFIFTH == 0 || IYRCUR == c.ibwyr2)) || return
    ffmt(c.jowsbw, "(/'DAMAGE: ',I4,'; ',A26,'; PERIOD LENGTH TO DATE: ',I2,'-YEARS'/,47('-'),'  NEW-FOLIAGE DEFOLIATION'/T13,'PROPORTION OF EXPECTED',T50," *
         "'PERIOD AVERAGE  5-YR MAX'/T13,'PERIODIC GROWTH',T37,'MAXIMUM',T50,14('-'),'  AVERAGE'/T7,'TREE  ',22('-'),T37,'CUMULATIVE',T50,'TOP',T59,'WHOLE',T66,'TOP'/" *
         "' HOST  SIZE  DIAMETER',T29,'HEIGHT  DEFOLIATION',T50,'THIRD',T59,'TREE   THIRD'/'----  ----  --------',T29,'------  -----------  -------  -----  --------')",
         IYRCUR, _bwe_npl(s), INRUN)
    XMULT = BWFINT / Float32(INRUN)
    for ih in 1:6, iz in 1:3
        (IFHOST[ih] == 0 || BWTPHA[ih,iz] <= 0f0) && continue
        ffmt(c.jowsbw, "(1X,A2,3X,A4,T14,F6.3,T29,F6.3,T38,F7.1,T49,F6.3,T58,F6.3,T66,F6.3)", ("WF", "DF", "GF", "AF", "ES", "WL")[ih], ("SMAL", "MED ", "LARG")[iz],
             PEDDS[ih,iz] * XMULT, PEHTG[ih,iz] * XMULT, BWMXCD[ih,iz], 1f0 - AVPRBO[ih,iz,1], 1f0 - AVPRBO[ih,iz,2], AVYRMX[ih,iz])
    end
    return
end

"""
    wsbwe_prb!(w, w.com, IFHOST, ns, sp, ht, htg, prob, ibwspm, iy_end)

FVS `BWEPRB`: PRBIO and POFPOT for the next cycle, at the end of BWECUP. Trees whose height grows into the next height class carry their foliage
into its crown thirds. Good for the cycle starting at `iy_end` (IPRBYR = IBWYR2 + 1).
"""
function wsbwe_prb!(w::WsbweState, sit::BweCom, IFHOST, ns::Int, sp, ht, htg, prob, ibwspm, iy_end::Int)
    FOLPOT = sit.folpot; FOLADJ = sit.foladj; FNEW = sit.fnew; FOLD1 = sit.fold1; FOLD2 = sit.fold2; FREM = sit.frem; BWTPHA = sit.bwtpha; WK4 = sit.wk4
    PRBIO = w.prbio; POFPOT = w.pofpot
    w.iprbyr = Int32(iy_end)
    iy_end == 0 && return nothing                          # no outbreak in this cycle: BWESIT resets both at the next one
    fol = (FNEW, FOLD1, FOLD2, FREM)
    @inbounds for ih in 1:6
        IFHOST[ih] == 0 && continue
        for ic in 1:9, ia in 1:4
            dv = FOLADJ[ih,ic,ia]
            PRBIO[ih,ic,ia] = dv > 0.00001f0 ? fol[ia][ic,ih] / dv : 0f0
            dv = FOLPOT[ih,ic,ia]
            POFPOT[ih,ic,ia] = dv > 0.00001f0 ? FOLADJ[ih,ic,ia] / dv : 1f0
        end
    end
    tr = zeros(Float32, 6, 9, 4, 3)                        # TRNSFL
    ltolg = false; ltomd = false
    @inbounds for i in 1:ns
        ih = ibwspm[sp[i]]; ih >= 7 && continue
        isz = wsbwe_bwecrc(ht[i])[1]; isn = wsbwe_bwecrc(ht[i] + htg[i])[1]
        isz == isn && continue
        it = isz == 1 && isn == 2 ? 1 : isz == 2 && isn == 3 ? 2 : 3
        it >= 2 ? (ltolg = true) : (ltomd = true)
        bio = WK4[i] * prob[i] * 1120.85921f0
        it == 2 && (BWTPHA[ih,isz] = BWTPHA[ih,isz] - (prob[i] * 2.47103f0))
        for ia in 1:4, ic in 1:9
            tr[ih,ic,ia,it] = tr[ih,ic,ia,it] + (WSBWE_THEOFL[ia,ic] * WSBWE_PRCRN3[ic] * bio)
        end
    end
    @inbounds for ih in 1:6
        IFHOST[ih] == 0 && continue
        for ia in 1:4
            if ltolg
                for ic in 7:9
                    baswt = FOLPOT[ih,ic,ia] * BWTPHA[ih,3]
                    for a in (PRBIO, POFPOT)
                        a[ih,ic,ia] = ((a[ih,ic,ia] * baswt) + (tr[ih,ic,ia,2] * a[ih,ic-3,ia])) + (tr[ih,ic,ia,3] * a[ih,ic-6,ia])
                    end
                    dv = (tr[ih,ic,ia,2] + baswt) + tr[ih,ic,ia,3]
                    for a in (PRBIO, POFPOT); a[ih,ic,ia] = dv <= 0.00001f0 ? 1f0 : a[ih,ic,ia] / dv; end
                end
            end
            if ltomd
                for ic in 4:6
                    baswt = FOLPOT[ih,ic,ia] * BWTPHA[ih,2]
                    for a in (PRBIO, POFPOT)
                        a[ih,ic,ia] = (a[ih,ic,ia] * baswt) + (tr[ih,ic,ia,1] * a[ih,ic-3,ia])
                    end
                    dv = tr[ih,ic,ia,1] + baswt
                    for a in (PRBIO, POFPOT); a[ih,ic,ia] = dv <= 0.00001f0 ? 1f0 : a[ih,ic,ia] / dv; end
                end
            end
        end
    end
    return nothing
end

"""
    wsbwe_cup!(s, prob, wk2, fint)

FVS `BWECUP` (gradd.f:108, after MISTOE) on the post-TRIPLE list at full PROB: the foliage model over the years of the cycle
(`wsbwe_feeder`: BWESIT, BWEDR), then BWEPDM's top-kill, diameter and height growth loss and mortality per host tree, drawing BWERAN in
ISCT/IND1 order, then BWEPRB. Nothing happens on a stand without a host species.
"""
function wsbwe_cup!(s::StandState, prob::AbstractVector{Float32}, wk2::AbstractVector{Float32}, fint)
    ww = s.wsbwe::WsbweState; c = ww.com
    ibwspm = wsbwe_ibwspm_for(s.variant)
    t = s.trees; ns = t.n; elev = s.plot.elevation
    db = dbg(s, "BWECUP"); icyc = Int(s.control.cycle) + 1
    host = any(i -> ibwspm[t.species[i]] < 7, 1:ns); db && _tr_bwecup(s, ibwspm, icyc, host)
    host || return nothing
    db && rptl(s, "IN BWECUP: CALL BWESIT")
    ifint  = round(Int, Float64(fint))
    iy_st  = cycle_year_at(s.control, Int(s.control.cycle))
    wsbwe_sit!(s, ww, prob, Float32(fint), ifint)
    nsp = 1
    db && (rptl(s, "IN BWECUP: RETURN FROM BWESIT"); rptl(s, "IN BWECUP: LASTYR = ", iy_st + ifint - 1))
    for yr in iy_st:iy_st+ifint-1
        c.lspray = false
        db && rptl(s, "IN BWECUP: IYEAR,IYRCUR= ", yr - iy_st + 1, yr)
        if nsp <= length(c.sprays) && c.sprays[nsp][1] == yr            # BWSPRAY 1
            (_, ww.kw.instsp, ww.kw.speff) = c.sprays[nsp]; c.lspray = true; nsp += 1
            db && rptl(s, "IN BWECUP: LSPRAY,NSPYR,SPEFF=", true, nsp, ww.kw.speff)
            ww.kw.lp[4] && _bwe_event!(ww, yr, 7, 0, 11)
        end
        db && rptl(s, "IN BWECUP: CALL BWEDR")
        wsbwe_dr!(s, ww, yr)
        db && rptl(s, "IN BWECUP: CALL BWEEST")
        wsbwe_est!(s.estab.bw_hist, ww.aprbyr, c.ifhost, c.bwtpha, Int(ww.icumyr), yr)
    end
    PRBIO = ww.prbio; PEDDS = c.pedds; PEHTG = c.pehtg; AVYRMX = c.avyrmx; IFHOST = c.ifhost
    # bwepdm.f:719-736: SDEF = Σ CDEF·BWTPHA / Σ BWTPHA over the hosts with IFHOST = 1 (0 when ≤ 0.0001 trees): EVSET4(5,SDEF), BW%STND
    strees = 0f0; sdef = 0f0
    for ihost in 1:6
        IFHOST[ihost] == 1 || continue
        for itree in 1:3
            strees = strees + c.bwtpha[ihost, itree]; sdef = sdef + c.cdef[ihost, itree] * c.bwtpha[ihost, itree]
        end
    end
    sdef = strees > 0.0001f0 ? sdef / strees : 0f0
    ev_set4!(s, 5, sdef)
    # NOBWYR/IBWYR/FA: an outbreak or a DEFOL covers the whole cycle (IBWYR2 is its last year), so FA = 0
    IBWYR = ifint; NOBWYR = 0; FA = 0.0f0
    db && rptl(s, "IN BWECUP: CALL BWEPDM")
    dp = dbg(s, "BWEPDM")
    if dp
        rptl(s, "ENTER BWEPDM: ICYC = ", icyc); rptl(s, "IN BWEPDM: IBWYR=", IBWYR, " IBWYR2=", c.ibwyr2, " NOBWYR=", NOBWYR, " FA=", FA)
        rptl(s, "IN BWEPDM: PEDDS=", PEDDS); rptl(s, "IN BWEPDM: PEHTG=", PEHTG)
    end
    done() = (dp && (rptl(s, "IN BWEPDM: CALL EVSET4; SDEF=", sdef); rptl(s, "EXIT BWEPDM: ICYC= ", icyc));
              db && (rptl(s, "IN BWECUP: CALL BWEPRB"); rptl(s, "EXIT BWECUP: ICYC= ", icyc)); nothing)
    ww.lbwpdm && ffmt(c.jowsbw, "(/'PERDAM: ',I4,'; ',A26,'; ',A4,' MORTALITY',T51,'DBH GROWTH',T65,'HT GROWTH',T79,'PROB',T86,'TOP'/'TREE',T14,'DBH  ORG HT',T27,'TREES',T35,'BASE'," *
        "T44,'USED',T51,'BASE',T58,'USED',T65,'BASE',T72,'USED',T78,'OF TOP',T86,'KILL'/ ' NO.',T7,'SP.',T13,'(IN)',T20,'(FT)',T27,'/ACRE',T34,'(/ACRE)'," *
        "T42,'(/ACRE)',T51,'(IN)',T58,'(IN)',T65,'(FT)',T72,'(FT)',T79,'KILL',T86,'(FT)'/'----  --- ',2(' ------'),3(' -------'),6(' ------'))",
        cycle_year_at(s.control, Int(s.control.cycle) + 1) - 1, _bwe_npl(s), rpad(s.plot.mgmt_id, 4)[1:4])
    if c.ibwyr2 == -1                                                   # no outbreak and no DEFOL (BWESIT stopped early)
        ww.iprbyr = Int32(0)
        return done()
    end
    # --- point basal areas (PNTBA all, PNTHBA host≥? bwepdm sums all; host uses IBWSPM<6) ---
    npt = Int(s.plot.points_inv)                        # IPTINV
    PNTBA = zeros(Float32, max(npt,1)); PNTHBA = zeros(Float32, max(npt,1))
    @inbounds for i in 1:ns
        p = Int(t.plot_id[i]); d = t.dbh[i]
        PNTBA[p] += d*d*0.005454154f0
        ibwspm[t.species[i]] < 6 && (PNTHBA[p] += d*d*0.005454154f0)
    end
    # --- BWEPDM per-tree, in FVS ISCT/IND1 order (damage seed restored to w.rng_s0) ---
    isnan(ww.rng_s0) && (ww.rng_s0 = Float64(ww.dseed))   # BWERPT(DSEEDD)
    isct = s.control.sp_count_tab; ind1 = s.scratch.idx1
    MAXSP = length(ibwspm)
    @inbounds for ispi in 1:MAXSP
        isct[ispi,1] == 0 && continue
        ihost = ibwspm[ispi]
        dp && rptl(s, "IN BWEPDM: IHOST=", ihost)
        ihost >= 6 && continue                 # nonhost or larch bypass
        for ii in isct[ispi,1]:isct[ispi,2]
            i = Int(ind1[ii])
            H = t.height[i]; DBH = t.dbh[i]; DGI = t.diam_growth[i]; HTGI = t.ht_growth[i]
            BARK = variant_bratio(s, ispi, DBH, H)
            (ihtc, ICRC1, _) = wsbwe_bwecrc(H); ISZI = ihtc
            IC2 = ICRC1 + 1
            MFT = 10.0f0 - Float32(wsbwe_ifix((((PRBIO[ihost,ICRC1,1]*0.25f0)+(PRBIO[ihost,ICRC1,2]*0.25f0)+
                    (PRBIO[ihost,ICRC1,3]*0.25f0)+(PRBIO[ihost,ICRC1,4]*0.25f0))*10.0f0)+0.5f0))
            MFM = 10.0f0 - Float32(wsbwe_ifix((((PRBIO[ihost,IC2,1]*0.25f0)+(PRBIO[ihost,IC2,2]*0.25f0)+
                    (PRBIO[ihost,IC2,3]*0.25f0)+(PRBIO[ihost,IC2,4]*0.25f0))*10.0f0)+0.5f0))
            ITR = Int(t.trunc[i]); NRM = Int(t.norm_ht[i])
            PCTK = ITR > 0 && NRM > 0 ? 1.0f0 - Float32(ITR) / Float32(NRM) : 0.0f0    # the share of the height lost before (bwe_earlier_topkill.patch)
            if dp
                rptl(s, "IN BWEPDM: ICRC1=", ICRC1); rptl(s, "IN BWEPDM: MFT=", MFT, " PRBIO=", PRBIO[ihost, ICRC1, :])
                rptl(s, "IN BWEPDM: MFM=", MFM, " PRBIO=", PRBIO[ihost, IC2, :]); rptl(s, "IN BWEPDM: CURRENT PCTK=", PCTK, " LTOPK=", true)
            end
            IMC0 = Int(t.mort_code[i]); ICR0 = Int(t.crown_pct[i])
            HTG = HTGI; HNEW = H; FTK = 0f0                # HT(I); H stays the height at entry
            # --- topkill (LTOPK is always on) ---
            AVDEF = wsbwe_bernp(ww, AVYRMX[ihost,ISZI], 0.06f0)
            if ISZI == 1
                X = H > 10.0f0 ? 10.0f0 : H
                PRTOPK = 1.0f0/(1.0f0+wsbwe_exp(-(-2.5817f0 - 0.027635f0*Float32(ICR0) +
                          3.709f0*sqrt(AVDEF) + 0.0488f0*X)))
            else
                PRTOPK = WSBWE_IFIR[ihost]==0 ?
                    0.96f0*(1.0f0-wsbwe_exp(-(wsbwe_pow(0.65f0*(AVDEF+1.0f0),14.0f0)))) :
                    0.90f0*(1.0f0-wsbwe_exp(-(wsbwe_pow(0.60f0*(AVDEF+1.0f0),11.0f0))))
            end
            Xr = wsbwe_rand!(ww)
            dp && rptl(s, "IN BWEPDM: I=", i, " HT=", H, " HTG=", HTGI, " ICR=", ICR0, " ISZI=", ISZI, " CRC1=", ICRC1, " CRC2=", wsbwe_bwecrc(H)[3],
                       " AVDEF=", AVDEF, " PRTOPK=", PRTOPK, " RANX=", Xr)
            if Xr < PRTOPK
                PART = (MFT>0.0f0 && MFM>0.0f0) ?
                    1.0f0/(1.0f0+wsbwe_exp(WSBWE_TK0[ihost]+WSBWE_TK1[ihost]*elev+WSBWE_TK2[ihost]*elev*elev+
                        WSBWE_TK3[ihost]*Float32(t.dmr[i])+WSBWE_TK4[ihost]*PCTK+WSBWE_TK5[ihost]*MFT+
                        WSBWE_TK6[ihost]*MFM+WSBWE_TK7[ihost]*MFM*PCTK+WSBWE_TK8[ihost]*MFT*MFM)) : 0.0f0
                dp && rptl(s, "IN BWEPDM: PART=", PART)
                PART > 0.9f0 && (PART = 0.9f0)
                if PART > 0.0f0
                    FTKILL = H*PART; TOPH = H - FTKILL; FTK = FTKILL
                    ITRC2 = wsbwe_ifix(TOPH*100.0f0+0.5f0)
                    if ITR > 0
                        ITR > ITRC2 && (ITR = ITRC2)
                        HNEW = TOPH
                    else
                        D = DBH*BARK
                        if H >= 25.0f0 && D >= 6.0f0
                            AFv = t.cuft_vol[i]/(0.00545415f0*D*D*H)
                            AFv = 0.44244f0 - (0.99167f0/AFv) - (1.43237f0*wsbwe_log(AFv)) +
                                  (1.68581f0*sqrt(AFv)) - (0.13611f0*AFv*AFv)
                            DTK = FTKILL/H; DTK = (DTK/((AFv*DTK)+(1.0f0-AFv)))*D
                            if DTK > 4.0f0
                                ITR = ITRC2; NRM = wsbwe_ifix(H*100.0f0+0.5f0); IMC0 = 3
                            elseif DTK > 2.0f0 && IMC0 < 2
                                IMC0 = 2
                            end
                        end
                        HNEW = TOPH
                        if ICR0 >= 0
                            CN = (Float32(ICR0)/100.0f0*H) - H + TOPH
                            NEW = wsbwe_ifix(CN/TOPH*100.0f0+0.5f0); NEW < 5 && (NEW = 5)
                            ICR0 = -NEW
                        end
                    end
                end
                HTG = 0.0f0
                dp && rptl(s, "IN BWEPDM: -TOPKILL- I=", i, " ISP=", ispi, " H=", H, " HT=", HNEW, " NORMHT=", NRM, " ITRUNC=", ITR, " DBH=", DBH,
                           " BARK=", BARK, " PART=", PART, " FTKILL=", FTK)
            end
            # --- DG reduction ---
            DDS = DGI*(2.0f0*BARK*DBH+DGI)
            XD = wsbwe_bernp(ww, PEDDS[ihost,ISZI], 0.03f0)
            DDS *= XD
            DGn = sqrt((DBH*BARK)^2 + DDS) - BARK*DBH
            DGn < 0.0f0 && (DGn = 0.0f0)
            dp && rptl(s, "IN BWEPDM: DG(OLD)=", DGI, "  DG(NEW)=", DGn)
            # --- HTG reduction ---
            if HTG > 0.0f0
                if PEDDS[ihost,ISZI] < 0.99f0
                    XH = PEHTG[ihost,ISZI]+((1.0f0-PEHTG[ihost,ISZI])/(1.0f0-PEDDS[ihost,ISZI])*(XD-PEDDS[ihost,ISZI]))
                else
                    XH = wsbwe_bernp(ww, PEHTG[ihost,ISZI], 0.03f0)
                end
                HTG *= XH; HTG < 0.0f0 && (HTG = 0.0f0)
            end
            dp && rptl(s, "IN BWEPDM: I=", i, " ISP=", ispi, " DBH,DG=", DBH, DGn, " HT,HTG=", HNEW, HTG)
            # --- mortality (Marsden) ---
            KTK = (ITR==0 || NRM==0) ? 0.0f0 :
                  10.0f0 - Float32(wsbwe_ifix(Float32(ITR)/Float32(NRM)*10.0f0 + 0.5f0))
            PR = wsbwe_mort_pr(ihost, elev, PNTBA[Int(t.plot_id[i])], PNTHBA[Int(t.plot_id[i])], MFT, MFM, KTK)
            dp && rptl(s, "IN BWEPDM: KTK=", KTK, " ITRUNC=", ITR, " NORMHT=", NRM, " MFT=", MFT, " MFM=", MFM, " PR=", PR)
            BASE = wk2[i]/prob[i]
            PR = 1.0f0 - PR
            dp && rptl(s, "IN BWEPDM: BASE=", BASE, " NOBWYR=", NOBWYR, " IBWYR=", IBWYR, " FA=", FA, " PR=", PR)
            PR = NOBWYR > 0 ? wsbwe_powi(PR, IBWYR)*wsbwe_pow(1.0f0-BASE, FA) : wsbwe_powi(PR, IBWYR)
            dp && rptl(s, "IN BWEPDM: PR=", PR)
            PR = 1.0f0 - PR
            BASE > PR || (wk2[i] = prob[i]*min(PR, 0.98f0))
            # write back growth / topkill state
            t.diam_growth[i] = DGn
            t.ht_growth[i]   = HTG
            t.height[i]      = HNEW
            t.crown_pct[i]   = Int32(ICR0)
            t.trunc[i]       = Int32(ITR)
            t.norm_ht[i]     = Int32(NRM)
            t.mort_code[i]   = Int32(IMC0)
            ww.lbwpdm && ffmt(c.jowsbw, "(I4,2X,A3,1X,2F7.2,3F8.3,5F7.3,F7.1)", i, _nsp(s, ispi, IMC0), DBH, H, prob[i], FA, wk2[i], DGI, DGn, HTGI, HTG, PRTOPK, FTK)
        end
    end
    wsbwe_prb!(ww, c, IFHOST, ns, t.species, t.height, t.ht_growth, prob, ibwspm, c.ibwyr2 + 1)
    c.ibwyr2 = -1
    return done()
end

include("wsbwe_budlite.jl")
