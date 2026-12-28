# =============================================================================
# Mountain Pine Beetle (LPMPB) impact model — lpmpb/*.f
# =============================================================================
# FVS structure (lpmpb/, 54 Fortran files) — the DEFAULT "rate of loss" path:
#   * MPBINT  (mpbint.f)  — one-time init of MPBCOM/COLCOM defaults + RNG seed
#                           55329 (MPRANN). Ported as `mpb_defaults!`.
#   * MPBIN   (mpbin.f)   — the `MPB … END` keyword-block reader (keywds.f 'MPB',
#                           40 sub-keywords). Ported as `kw_mpbin!`.
#   * MPBGO   (mpbgo.f)   — per-cycle outbreak gate (grincr → MPBCUP). Fires when
#                           MPBER minimum conditions are met AND an outbreak is
#                           scheduled this cycle (OPFIND activity 555) — the
#                           MANUAL/MPBSTART DETERMINISTIC path; RANSTART draws
#                           MPRANN < PROTBK (stochastic).
#   * MPBER   (mpber.f)   — DETERMINISTIC stand stats (CNTLP/BALPP/A45DBH/TLP45/
#                           PBALPP) + minimum-condition flag NOER. `mpb_er`.
#   * MPBCUP  (mpbcup.f)  — dispatch: LPOPDY ? MPBDRV : COLDRV. DEFAULT LPOPDY=F
#                           ⇒ COLDRV (Cole 1983 rate-of-loss model).
#   * COLDBH  (coldbh.f)  — DETERMINISTIC START[1..10] = LP trees/ac by DBH class.
#                           `mpb_coldbh_start`.
#   * COLIND  (colind.f)  — DBH → size class 1..10 (IFIX/2 + MOD). `mpb_colind`.
#   * COLMOD  (colmod.f)  — DETERMINISTIC epidemic loop over NUMYRS: initial
#                           DEAD=START·ZINMOR; then GREEN/DEAD recurse via the
#                           Q-value survival PRNOIN^DEAD. `mpb_colmod`. No RNG.
#   * COLMRT  (colmrt.f)  — PRKILL[i]=(START-GREEN(NUMYRS))/START; per LP record
#                           XT=PRKILL(colind(DBH))·PROB into WK2 (max-combine,
#                           PROB−1e-6 cap). `mpb_prkill` + `mpb_colmrt!`.
#   * MPRANN  (mprann.f)  — the model's OWN double-precision MINSTD LCG, seed
#                           55329 (identical algorithm to DFBRAN but seeded直接,
#                           NO +1128 reset): S1=DMOD(16807·S0,2147483647);
#                           SEL=S1/2^31. Entries MPRNSD/MPRNGT/MPRNPT. Only drawn
#                           in MPBGO's RANSTART branch. NEVER FFI'd. `mpb_rand!`.
#   * mpblkd<v>.f          — per-variant BLOCK DATA. IDXLP (FVS species # of
#                           lodgepole pine) = 7 for every lpmpb variant EXCEPT
#                           CR (=11). Variants linking real lpmpb: BM CI CR EC EM
#                           IE SO TT UT (+ generic). Every other variant links the
#                           base/exmpb.f NO-OP stub (LPMPB inert there).
#
# Compared with the program built from today's lpmpb/ (test/fixtures/insects/build_reference.sh); POPDYN with the repairs of
# docs/patches/insects_mpb_popdyn.patch. See docs/FVS_SOURCE_BUGS.md, "Insect models".
#
# Float32 discipline: LPMPB's Fortran is REAL. Every result here is Float32 so the
# port is bit-identical to the oracle (the 0.005454154 BAF, accumulation order,
# and IFIX truncation reproduced exactly).
# =============================================================================

const MPB_BAF = 0.005454154f0   # basal-area factor (mpber.f)

# MPBINT (mpbint.f) Cole rate-of-loss defaults — model constants, overridable by
# the INITMORT / QVALUES keywords.
const MPB_ZINMOR0 = Float32[0.0,0.0,0.0038,0.0128,0.0206,0.0353,0.0500,0.1429,0.1500,0.1500]  # XZIN
const MPB_PRNOIN0 = Float32[1.0,1.0,0.9935,0.982,0.965,0.909,0.743,0.309,0.285,0.285]         # XPRN
# IBOUSE=1 (Bousfield) bounds — only used on the NOPOPDYN <n≥1> branch (non-default).
const MPB_PMIN = Float32[.970,.950,.900,.800,.600,.500,.400,.150,.100,.050]
const MPB_PMAX = Float32[1.0,1.0,1.0,1.0,.990,.980,.970,.900,.800,.700]
const MPB_WAYNE = Float32[150.,100.,95.,66.,35.5,16.5,5.5,3.,1.5,.80]

"""
    MpbState

Mountain Pine Beetle model state (FVS `MPBCOM` + `COLCOM`). `active` mirrors
`LMPB1` (set true as soon as any MPB sub-keyword is read). The per-cycle engine
seam (`mpb_go!`/`mpb_cup!`) is gated on `active`, so a stand without an MPB block projects
byte-identically.
"""
Base.@kwdef mutable struct MpbinOnly
    ldam::Bool = true                                               # LDAM — INVMORT: write the damage code table
    better::Vector{Float32} = Float32[1, 4, 0, 0]
    amp1::Float32 = 1200f0; amp2::Float32 = 600f0
    critad::Float32 = 1.5f0
    strbug::Float32 = 500f0; hs::Float32 = 1f0; excon::Float32 = 640f0
    ng::Int = 2; dst::Vector{Float32} = Float32[3000, 500, 500]; strp::Float32 = 0.95f0
    incrs::Int = 10
    tafac::Float32 = 1.7f0; tamax::Float32 = 3f0; tamin::Float32 = 1.7f0; tatol::Float32 = 0.2f0
    nepiyr::Int = 0; lsadlp::Bool = false; graph::Bool = true       # NEPIYR, LSADLP, MPBGRF
    on::Set{Int} = Set{Int}()                                       # the options read (LPS, LDC, LAGG, LREP, .NOT.LCRES)
    yr::Dict{Int,Vector{Float32}} = Dict{Int,Vector{Float32}}()     # the thirty-year arrays (PSPF, DCPF, …) by option number
end

"The points of POPDYN's plot (PT.F77 and unit 20), report_insects.jl."
Base.@kwdef mutable struct MpbPlot
    nvar::Int = 0; letters::String = "*\$BDAEXP"
    groups::Vector{Tuple{UnitRange{Int},Union{Nothing,Tuple{Float32,Float32}}}} = []
    rows::Vector{Tuple{Float32,Vector{Float32}}} = []
    old::Vector{Float32} = zeros(Float32, 10); oldx::Float32 = 0f0
    first::Int = 1                                                  # the first of `rows` since unit 20 was rewound
end

"The records of eight values (8F10.0) an MPBIN keyword takes, field 1 of them: each is echoed as it is read (mpbin.f, e.g. :131-145)."
function _mpb_years!(s, kr, r, m, n::Int, label::Int, x0::Float32)
    push!(m.kw.on, n)
    r.values[1] <= 0f0 && return
    xe(s, :mpbin, label, r.name)
    x = get!(() -> fill(x0, 30), m.kw.yr, n)
    for i in 1:_ifix(r.values[1])
        eof(kr.io) && (errgro_fatal!(s, 2; irecnt = kr.record_count); return)
        rec = rpad(read_raw_line!(kr), 80); i1 = (i - 1) * 8 + 1; i2 = min(i1 + 7, 30)
        for k in i1:i2; j = 10 * (k - i1); x[k] = _rd_fread(rec[j+1:j+10], 0); end
        xe(s, :mpbin, 1727, view(x, i1:max(i2, i1 - 1))...)
    end
end

const MPBIN_TABLE = ["END", "PSFOUND", "DCFOUND", "INVMORT", "MANSTART", "MPBSTART", "AGGPHERM", "REPPHERM", "DEBUG", "PRBSCALE", "RANNSEED",
                     "BETTER", "RANSTART", "NUMCLASS", "AMP", "ACTSRF", "CRITAD", "MPBECHO", "BEETLES", "HABSUIT", "MAXYEARS", "STNDSIZE",
                     "GENOTYPE", "STRONG", "EMERINC", "POPDYN", "NOPOPDYN", "AGGTHRES", "CURRMORT", "EPIPROB", "MPBGRF", "NODEBUG",
                     "QVALUES", "INITMORT", "NOMPBGRF", "PSDBHLIM", "PSPKILL", "DCPKILL", "LATITUDE", "PARTIAL"]   # mpbin.f DATA TABLE

mutable struct MpbState <: AbstractMpbState
    active::Bool            # LMPB1
    debug::Bool             # DEBUIN
    lpopdy::Bool            # LPOPDY — false=Cole rate-of-loss (default), true=the MPBDRV/MPBMOD epidemic (lpmpb_lpopdy.jl)
    ibouse::Int32           # IBOUSE — 0 (default) simple Q, 1 Bousfield-bounded Q
    nclass::Int32           # NCLASS — requested classes (default 10)
    mpmxyr::Int32           # MPMXYR — max years in projection (default 10)
    lranst::Bool            # LRANST — RANSTART stochastic inclusion
    istdt::Int32            # ISTDT  — RANSTART start cycle/year (default 1)
    lepi::Bool              # LEPI   — EPIPROB user probability set
    epiprb::Float32         # EPIPRB — specified outbreak probability (default 0.5)
    prbscl::Float32         # PRBSCL — probability scaling (default 1.0)
    forlat::Float32         # FORLAT — forest latitude (default 44.0)
    lcurmr::Bool            # LCURMR — CURRMORT current-mortality data present
    linvmr::Bool            # LINVMR — INVMORT use inventoried attack data
    mpbon::Int32            # MPBON  — a MANSTART/MPBSTART outbreak was requested
    orseed::Float32         # MPRANN seed (default 55329)
    zinmor::Vector{Float32} # ZINMOR — initial mortality by class (INITMORT)
    prnoin::Vector{Float32} # PRNOIN — Q survival by class (QVALUES)
    currmr::Vector{Float32} # CURRMR — current mortality by class (CURRMORT)
    # scheduled MANUAL/MPBSTART outbreak cycles/dates (OPNEW activity 555) — matched by mpb_outbreak_due.
    outbreak_years::Vector{Int32}
    rng_s0::Float64         # MPRANN COMMON S0 — NaN until first draw, then seeded to ORSEED.
    go::Bool                # LMPBGO — this cycle's outbreak decision (MPBGO, grincr.f:413)
    greinf::Vector{Float32} # GREINF — infested live trees by class (MPSDLP, INVMORT)
    kw::MpbinOnly           # what MPBIN stores and only its echo and the population-dynamics model read
    pop::Any                # the population-dynamics epidemic (MpbPop, lpmpb_lpopdy.jl)
    out::InsectRpt
end

"""
    mpb_defaults!() → MpbState

FVS `MPBINT` (mpbint.f): the LPMPB run-time defaults, set when the first MPB
keyword is seen.
"""
function mpb_defaults!()
    return MpbState(
        false,          # active (LMPB1)
        false,          # debug
        false,          # lpopdy (COL rate-of-loss default)
        Int32(0),       # ibouse
        Int32(10),      # nclass
        Int32(10),      # mpmxyr
        false,          # lranst
        Int32(1),       # istdt
        false,          # lepi
        0.5f0,          # epiprb
        1.0f0,          # prbscl
        44.0f0,         # forlat
        false,          # lcurmr
        false,          # linvmr
        Int32(0),       # mpbon
        55329.0f0,      # orseed
        copy(MPB_ZINMOR0),
        copy(MPB_PRNOIN0),
        zeros(Float32, 10),   # currmr
        Int32[],        # outbreak_years
        NaN,            # rng_s0 (MPRANN S0) — lazy-seeded to ORSEED on first draw
        false,          # go
        zeros(Float32, 10),   # greinf
        MpbinOnly(),
        MpbPop(),
        InsectRpt(),
    )
end

# -----------------------------------------------------------------------------
# COLIND (colind.f) — DBH → LP size class 1..10 (deterministic). VALIDATED 18/18.
# -----------------------------------------------------------------------------
"""
    mpb_colind(dbh) -> Int

FVS `COLIND`: `IVAL=IFIX(DBH)`; `INDEX=IVAL/2 + MOD(IVAL,2)`, clamped [1,10].
"""
@inline function mpb_colind(dbh::Float32)::Int
    ival = trunc(Int, dbh)              # IFIX
    idx = div(ival, 2) + mod(ival, 2)
    idx > 10 && (idx = 10)
    idx < 1  && (idx = 1)
    return idx
end

# -----------------------------------------------------------------------------
# COLDBH (coldbh.f) — START[1..10] = LP trees/ac by size class. VALIDATED 10/10.
# -----------------------------------------------------------------------------
"""
    mpb_coldbh_start(lp_dbh, lp_tpa) -> Vector{Float32}(10)

FVS `COLDBH`: for every lodgepole record (in the stand's IND1 order), add its TPA
(PROB) to `START[mpb_colind(DBH)]`. Float32 accumulation, in order.
"""
function mpb_coldbh_start(lp_dbh::AbstractVector{Float32}, lp_tpa::AbstractVector{Float32})
    start = zeros(Float32, 10)
    @inbounds for i in eachindex(lp_dbh)
        start[mpb_colind(lp_dbh[i])] += lp_tpa[i]
    end
    return start
end

# -----------------------------------------------------------------------------
# COLMOD (colmod.f) — deterministic Cole epidemic loop. VALIDATED GREEN 10/10.
# -----------------------------------------------------------------------------
"""
    mpb_colmod(start, numyrs; ibouse, zinmor, prnoin, icyc, lcurmr, linvmr, currmr, greinf) -> GREEN::Matrix{Float32}(numyrs,10)

FVS `COLMOD` (default IBOUSE=0, single-cycle ELSE branch): initial
`DEAD(1,i)=START·ZINMOR(i)`, `GREEN(1,i)=START−DEAD(1,i)`. For K=2..NUMYRS (while
TDEAD(K-1)>5e-4 and TGREEN(K-1)>5e-4): `DEAD(K,J)=GREEN(K-1,J)·(1−PNEW^DEAD(K-1,J))`
with `PNEW=PRNOIN(J)` (IBOUSE=0). Returns the full GREEN(year,class) matrix.

The CURRMORT/INVMORT ICYC=1 branch (colmod.f:93-99, active when
`icyc==1 && (lcurmr||linvmr)`): DEAD(1,i)=GREINF(i)+CURRMR(i), GREEN(1,i)=START−GREINF(i)
where GREINF is bumped up to `START·ZINMOR−CURRMR` when the natural initial mortality
exceeds the observed infested+current, then capped at START. `greinf` is treated as
read-only (a local copy is mutated, mirroring the COLCOM array). CURRMR comes from the
CURRMORT keyword; GREINF comes from the treelist MPB damage codes (dampro.f→MPBDAM: a tree is
successfully attacked when any (agent,severity) pair == (2,3); mpsdlp.f sums live infested PROB
into GREINF by COLIND class). `mpb_go!`/`mpb_cup!` builds `greinf` from `t.damage` when `linvmr` — the
cycle-1 mortality delta matches the FVSie_lpmpb oracle (test_lpmpb_damage.jl). The
recent-mortality trees go to CURRMR there (mpsdlp.f:500); the CURRMORT keyword's `currmr` drives the other branch.
"""
mpb_colmod(start::Vector{Float32}, numyrs::Int; kw...) = mpb_colrun(start, numyrs; kw...).green

"The run behind `mpb_colmod`: GREEN, DEAD, TGREEN, TDEAD, DTOTAL and whether it reached NUMYRS (only then is MPBTPAK set)."
function mpb_colrun(start::Vector{Float32}, numyrs::Int; ibouse::Int=0,
                    zinmor::Vector{Float32}=MPB_ZINMOR0, prnoin::Vector{Float32}=MPB_PRNOIN0,
                    icyc::Int=0, lcurmr::Bool=false, linvmr::Bool=false,
                    currmr::Vector{Float32}=zeros(Float32,10),
                    greinf::Vector{Float32}=zeros(Float32,10), tr::Union{Nothing,Function}=nothing)
    tr === nothing || tr("IN COLMOD, STOTAL=", foldl(+, start; init = 0f0))
    numyrs < 1 && (numyrs = 1)
    dtotal = 0f0; done = true
    DEAD  = zeros(Float32, numyrs, 10)
    GREEN = zeros(Float32, numyrs, 10)
    TDEAD  = zeros(Float32, numyrs)
    TGREEN = zeros(Float32, numyrs)
    use_curr = (icyc == 1 && (lcurmr || linvmr))
    gi = use_curr ? copy(greinf) : greinf     # COLCOM GREINF is mutated in place
    @inbounds for i in 1:10
        if use_curr
            dtotal = dtotal + currmr[i]
            if start[i] * zinmor[i] > gi[i] + currmr[i]
                gi[i] = start[i] * zinmor[i] - currmr[i]
            end
            gi[i] > start[i] && (gi[i] = start[i])
            DEAD[1,i]  = gi[i] + currmr[i]
            GREEN[1,i] = start[i] - gi[i]
        else
            DEAD[1,i]  = start[i] * zinmor[i]
            GREEN[1,i] = start[i] - DEAD[1,i]
        end
        TDEAD[1]  += DEAD[1,i]
        TGREEN[1] += GREEN[1,i]
    end
    tr === nothing || (tr("IN COLMOD, TDEAD(1)=", TDEAD[1], " TGREEN(1)=", TGREEN[1], " DTOTAL=", dtotal);
                       tr("IN COLMOD, NUMYRS=", numyrs, " IBOUSE=", ibouse))
    @inbounds for k in 2:numyrs
        (TDEAD[k-1] <= 0.0005f0 || TGREEN[k-1] <= 0.0005f0) && (done = false; break)
        for j in 1:10
            pnew = prnoin[j]
            if ibouse == 1
                if GREEN[1,j] < 0.03f0
                    pnew = 0.0f0
                else
                    tr === nothing || tr("IN COLMOD, PRNOIN(", j, ")=", prnoin[j], " WAYNE=", MPB_WAYNE[j], " GREEN=", GREEN[1,j])
                    pnew = fpow(prnoin[j], MPB_WAYNE[j] / GREEN[1,j])     # colmod.f:148 REAL**REAL = powf
                end
                pnew < MPB_PMIN[j] && (pnew = MPB_PMIN[j])
                pnew > MPB_PMAX[j] && (pnew = MPB_PMAX[j])
            end
            tr === nothing || tr("IN COLMOD, PNEW=", pnew, " GREEN=", GREEN[k-1,j], " DEAD=", DEAD[k-1,j])
            DEAD[k,j]  = GREEN[k-1,j] * (1.0f0 - fpow(pnew, DEAD[k-1,j]))   # colmod.f:160
            TDEAD[k]  += DEAD[k,j]
            GREEN[k,j] = GREEN[k-1,j] - DEAD[k,j]
            TGREEN[k] += GREEN[k,j]
        end
        TDEAD[k] += TDEAD[k-1]
    end
    tr === nothing || !done || tr("IN COLMOD, CALL EVSET4, TDEAD(10)=", numyrs < 10 ? 0f0 : TDEAD[10])
    return (green = GREEN, dead = DEAD, tgreen = TGREEN, tdead = TDEAD, dtotal = dtotal, done = done)
end

# -----------------------------------------------------------------------------
# COLMRT (colmrt.f) — PRKILL + per-record WK2 mortality. VALIDATED PRKILL/XT.
# -----------------------------------------------------------------------------
"""
    mpb_prkill(start, green_final) -> Vector{Float32}(10)

FVS `COLMRT` proportion killed by class: `PRKILL(i)=(START-GREEN(NUMYRS))/START`
(0 when START≤0). `green_final` = GREEN(NUMYRS,·). VALIDATED 10/10.
"""
function mpb_prkill(start::Vector{Float32}, green_final::AbstractVector{Float32})
    prkill = zeros(Float32, 10)
    @inbounds for i in 1:10
        prkill[i] = start[i] <= 0.0f0 ? 0.0f0 : (start[i] - green_final[i]) / start[i]
    end
    return prkill
end

"""
    mpb_colmrt!(wk2, prob, dbh, lpidx, prkill)

FVS `COLMRT` per record: `XT = PRKILL(class)·PROB`; `WK2 = max(WK2, XT)`, at most `PROB−1e-6`.
"""
function mpb_colmrt!(wk2::AbstractVector{Float32}, prob::AbstractVector{Float32}, dbh::AbstractVector{Float32},
                     lpidx::AbstractVector{<:Integer}, prkill::Vector{Float32})
    @inbounds for j in lpidx
        xt = prkill[mpb_colind(dbh[j])] * prob[j]
        xt > wk2[j] && (wk2[j] = xt)
        prob[j] - wk2[j] < 1.0f-6 && (wk2[j] = prob[j] - 1.0f-6)
    end
    return nothing
end

# -----------------------------------------------------------------------------
# MPBER (mpber.f) — LP stand stats + minimum-outbreak-condition flag. Deterministic.
# -----------------------------------------------------------------------------
"""
    mpb_er(lp_dbh, lp_tpa, ba) -> (cntlp, balpp, a45dbh, tlp45, pbalpp, noer)

FVS `MPBER`. `lp_*` = lodgepole records in IND1 order; `ba` = stand basal area
(PLOT BA). NOER (minimum conditions met) = there is ≥1 LP record, CNTLP≥0.01, and
TLP45≥1 (≥1 TPA of LP ≥4.5″). All Float32, accumulation in order.
"""
function mpb_er(lp_dbh::AbstractVector{Float32}, lp_tpa::AbstractVector{Float32}, ba::Float32)
    cntlp = 0.0f0; balpp = 0.0f0; a45dbh = 0.0f0; tlp45 = 0.0f0
    isempty(lp_dbh) && return (cntlp=cntlp, balpp=balpp, a45dbh=a45dbh, tlp45=tlp45, pbalpp=0.0f0, noer=false)
    @inbounds for ii in eachindex(lp_dbh)
        p = lp_tpa[ii]; d = lp_dbh[ii]
        cntlp += p
        balpp += MPB_BAF * d * d * p
        if d >= 4.5f0
            tlp45  += p
            a45dbh += d * p
        end
    end
    (cntlp < 0.01f0 || tlp45 < 1.0f0) && return (cntlp=cntlp, balpp=balpp, a45dbh=a45dbh, tlp45=tlp45, pbalpp=0.0f0, noer=false)
    pbalpp = balpp / ba
    a45dbh = a45dbh / tlp45
    return (cntlp=cntlp, balpp=balpp, a45dbh=a45dbh, tlp45=tlp45, pbalpp=pbalpp, noer=true)
end

# -----------------------------------------------------------------------------
# MPRANN (mprann.f) — the LPMPB model's own double-precision MINSTD LCG. NEVER FFI.
# -----------------------------------------------------------------------------
"""
    mpb_rand!(m) -> Float32

FVS `MPRANN`: `S1=DMOD(16807·S0,2147483647)`; `SEL=REAL(S1/2147483648)`; `S0=S1`.
Double-precision modular step (exact); only the returned uniform is Float32.
Lazy-seeds `S0=ORSEED` (default 55329) the first time — MPBINT seeds it directly
(no DFBSCH +1128). Only consumed by the RANSTART branch of MPBGO.
"""
@inline function mpb_rand!(m::MpbState)::Float32
    isnan(m.rng_s0) && (m.rng_s0 = Float64(m.orseed))
    s1 = rem(16807.0 * m.rng_s0, 2147483647.0)
    m.rng_s0 = s1
    return Float32(s1 / 2147483648.0)
end

# -----------------------------------------------------------------------------
# MPOTPR (mpotpr.f) — deterministic MPB outbreak PROBABILITY (RANSTART path).
# -----------------------------------------------------------------------------
# glibc single-precision expf — matches gfortran REAL EXP() bit-exact. The Fortran
# MPOTPR expression is all-REAL, so the transcendental is expf, not exp(::Float64).
const _mpb_expf = expf   # glibc expf (FMath) — the bare ccall(:expf) resolved to openlibm (PROTBK 1 ULP off live)

"""
    mpb_mpotpr(pbalpp, relden, reldsp_lp, a45dbh, cntlp, istdt, icyc, iy) -> Float32

FVS `MPOTPR`: the probability of a mountain-pine-beetle outbreak, used only by the
RANSTART branch of MPBGO. `PROTBK=0` unless ALL minimum conditions hold (at/after the
RANSTART start date; average DBH of ≥4.5″ LP ≥6.0; ≥25% of stand BA is LP; ≥20% of
stand relative-density (CCF) is LP; ≥40 LP TPA). Otherwise the logistic
`1/(1+exp(9.583 − 0.08967·(X·RELDEN)))` with `X=min(PBALPP,0.8)` and `RELDEN` the
stand relative density (total CCF). `icyc` is the 1-based FVS cycle, `iy` its calendar
year, `istdt` the RANSTART start date (≤40 ⇒ cycle number, >40 ⇒ calendar year).
VALIDATED bit-exact (Float32) 5/5 vs FVSie_lpmpb dump-replay.
"""
function mpb_mpotpr(pbalpp::Float32, relden::Float32, reldsp_lp::Float32,
                    a45dbh::Float32, cntlp::Float32, istdt::Int, icyc::Int, iy::Int)::Float32
    protbk = 0.0f0
    if (istdt <= 40 && icyc < istdt) || (istdt > 40 && iy < istdt)
        return protbk
    end
    a45dbh < 6.0f0 && return protbk
    pbalpp < 0.25f0 && return protbk
    relden <= 0.0f0 && return protbk                 # guard the RELDSP/RELDEN divide
    (reldsp_lp / relden) < 0.20f0 && return protbk
    cntlp < 40.0f0 && return protbk
    x = pbalpp
    x > 0.8f0 && (x = 0.8f0)
    protbk = 1.0f0 / (1.0f0 + _mpb_expf(9.583f0 - 0.08967f0 * (x * relden)))
    return protbk
end

"""
    mpb_lp_ccf(s, idxlp) -> Float32

Lodgepole share of the stand relative density (FVS `RELDSP(IDXLP)`): the same per-tree
crown-competition factor `stand_ccf` sums for `RELDEN`, summed over lodgepole records
only. Used for the MPOTPR ≥20%-LP minimum-condition gate. Dispatches to the variant's
per-tree CCF exactly as `stand_ccf` does (CR via the crown-width→area path).
"""
function mpb_lp_ccf(s::StandState, idxlp::Int)::Float32
    t = s.trees; ccf = 0.0f0
    @inbounds for i in 1:t.n
        Int(t.species[i]) == idxlp || continue
        d = t.dbh[i]; p = t.tpa[i]
        c = if s.variant isa InlandEmpire;          ie_tree_ccf(idxlp, d)
            elseif s.variant isa Kootenai;           kt_tree_ccf(idxlp, d)
            elseif s.variant isa EasternMontana;     em_tree_ccf(idxlp, d)
            elseif s.variant isa Utah;               ut_tree_ccf(idxlp, d)
            elseif s.variant isa BlueMountains;      bm_tree_ccf(idxlp, d)
            elseif s.variant isa CentralIdaho;       ci_tree_ccf(idxlp, d)
            elseif s.variant isa Teton;              tt_tree_ccf(idxlp, d)
            elseif s.variant isa EastCascades;       ec_tree_ccf(idxlp, d)
            elseif s.variant isa SouthCentralOregon; so_tree_ccf(idxlp, d, t.height[i]; ifor = Int(s.plot.forest_idx))
            elseif s.variant isa CentralRockies
                cr_tree_ccf(idxlp, d, Int(s.plot.model_type))   # cr/ccfcal.f CCFT (not 0.001803·CRWDTH²)
            else
                ccf += _tree_ccfp(s, i); continue
            end
        ccf += c * p
    end
    return ccf
end

# -----------------------------------------------------------------------------
# IDXLP — the FVS species number of lodgepole pine for a lpmpb-linked variant.
# -----------------------------------------------------------------------------
"""
    mpb_idxlp(variant) -> Int

`mpblkd<v>.f` `IDXLP`: 7 for every lpmpb variant (BM/CI/EC/EM/IE/KT/SO/TT/UT +
generic) EXCEPT CentralRockies (=11); the variants without a file from data/insect_hosts.csv.
`0` (no lodgepole pine) keeps the LPMPB seam inert.
"""
function mpb_idxlp(variant)::Int
    variant isa CentralRockies && return 11
    (variant isa BlueMountains || variant isa CentralIdaho || variant isa EastCascades ||
     variant isa EasternMontana || variant isa InlandEmpire || variant isa Kootenai || variant isa SouthCentralOregon ||
     variant isa Teton || variant isa Utah) && return 7
    h = insect_hosts(variant)
    return h === nothing ? 0 : h.idxlp
end

# -----------------------------------------------------------------------------
# MPBGO outbreak gate (mpbgo.f) — MANUAL/MPBSTART deterministic path (OPFIND 555).
# -----------------------------------------------------------------------------
"""
    mpb_outbreak_due(m, s) -> Bool

Whether a MANUAL/MPBSTART regional outbreak (OPNEW activity 555 at date IDT,
mpbin.f opt 5/6) is due this cycle — the OPFIND(555) test in MPBGO. Mirrors the
OPNEW/OPCYCL date matching (`act_due`). In the COL path MPBYR stays 0,
so the outbreak fires purely on this scheduled test. (RANSTART's stochastic branch —
the MPRANN < PROTBK draw — is handled separately in `mpb_go!`/`mpb_cup!`, not here.)
"""
mpb_outbreak_due(m::MpbState, s::StandState)::Bool = dfb_activity_due(m.outbreak_years, s)

# -----------------------------------------------------------------------------
# MPSDLP (fvs.f:173), MPBGO (grincr.f:413, before growth) and MPBCUP (gradd.f:63, after TRIPLE).
# -----------------------------------------------------------------------------
"""
    mpb_sdlp!(s)

FVS `MPSDLP`: the surface of the dead lodgepole records and of the records carrying damage 2 with severity 3 (MPBDAM: any species) goes to
SADLPP unless PARTIAL gave it; with INVMORT those damaged records set GREINF (live, PROB) and CURRMR (dead, `(PROB/GROSPC)/(FINT/FINTM)`)
by size class and are listed. No damaged record leaves both alone.
"""
function mpb_sdlp!(s::StandState)
    m = s.mpb
    (m === nothing || !m.active) && return nothing
    t = s.trees; prob(i) = i > t.n ? dead_prob(s, i, t.n) : t.tpa[i]
    dead = t.n+t.ndead:-1:t.n+1                       # IREC2..MAXTRE: the last record read first
    hit = Int[i for i in Iterators.flatten((1:t.n, dead)) if any(k -> t.damage[k, i] == 2 && t.damage[k+1, i] == 3, (1, 3, 5))]
    if !m.kw.lsadlp
        e = m.pop; lp = mpb_idxlp(s.variant)
        for i in dead; t.species[i] == lp && (e.sadlpp = e.sadlpp + mpb_surflp(t.dbh[i]) * prob(i)); end
        for i in hit; e.sadlpp = e.sadlpp + mpb_surflp(t.dbh[i]) * prob(i); end
    end
    (!m.linvmr || isempty(hit)) && return nothing
    fill!(m.currmr, 0f0); fill!(m.greinf, 0f0)
    rows = Tuple{Int,Float32,Int,Float32,String}[]
    @inbounds for i in hit
        k = mpb_colind(t.dbh[i])
        if i > t.n
            p = (prob(i) / s.plot.gross_space) / (s.control.growth_fint / s.control.growth_fintm)
            m.currmr[k] += p
            push!(rows, (t.tree_id[i], t.dbh[i], k, p, "DEAD"))
        else
            m.greinf[k] += t.tpa[i]
            push!(rows, (t.tree_id[i], t.dbh[i], k, t.tpa[i], "INFEST"))
        end
    end
    m.kw.ldam && mpb_damage_table!(s, m, rows)
    return nothing
end

"""
    mpb_go!(s)

FVS `MPBGO` on the cycle-start list: MPBER's minimum conditions, the outbreak probability (MPBPROB, EVSET4(6)), then the decision `m.go`:
an outbreak scheduled this cycle (activity 555), an epidemic of POPDYN going on, or, with RANSTART, an MPRANN draw below the probability.
Reads the IND1/ISCT of the caller's `species_sort!`.
"""
function mpb_go!(s::StandState)
    m = s.mpb
    (m === nothing || !m.active) && return nothing
    m.go = false
    idxlp = mpb_idxlp(s.variant)
    idxlp == 0 && return nothing
    r = m.out; e = m.pop; icyc = Int(s.control.cycle) + 1; yr = Int(cycle_year_at(s.control, icyc - 1))
    r.prob[icyc] = m.lepi ? m.epiprb : 0f0
    m.debug && _mpb_go_debug(s, m, icyc)
    ev_unset4!(s, 4)                                       # mpbgo.f:65 EVUST4(4)
    t = s.trees
    lpidx = insect_sp_records(s, idxlp)
    er = mpb_er(t.dbh[lpidx], t.tpa[lpidx], s.plot.basal_area)
    due = mpb_outbreak_due(m, s)
    if !er.noer
        due && ins_w(s, r, m.debug, "(/,'********   WARNING:  A REQUESTED MOUNTAIN PINE BEETLE OUTBREAK CAN NOT BE SIMULATED.')")
        e.yr > 0 && m.kw.graph && mpb_plot_report!(s, m)
        return nothing
    end
    due && op_find!(s, 555) > 0 && op_done!(s, 1, yr)
    e.nlp = length(lpidx); m.lpopdy && (e.tprob = s.density.tprob)
    m.lepi || (r.prob[icyc] = mpb_mpotpr(er.pbalpp, s.plot.relative_density, mpb_lp_ccf(s, idxlp), er.a45dbh, er.cntlp,
                                         Int(m.istdt), icyc, yr) * m.prbscl)
    m.debug && !m.lepi && rpt(s, "(/,'ALL LPP/ACRE= ',E13.3,'; >4.5 LPP/ACRE= ',E13.3,'; AVE >4.5 DBH= ',E13.3,'; TOT BA= ',E13.3,//,'BALPP= ',E13.3," *
                                  "'; PBALPP= ',E13.3,'; LPP-CCF= ',E13.3,'; TOT CCF= ',E13.3,'; PROB OUTBREAK= ',E13.3)", er.cntlp, er.tlp45, er.a45dbh,
                              s.plot.basal_area, er.balpp, er.pbalpp, mpb_lp_ccf(s, idxlp), s.plot.relative_density,
                              mpb_mpotpr(er.pbalpp, s.plot.relative_density, mpb_lp_ccf(s, idxlp), er.a45dbh, er.cntlp, Int(m.istdt), icyc, yr))      # mpotpr.f:93
    protbk = r.prob[icyc]
    ev_set4!(s, 6, protbk)
    if due || e.yr > 0
        m.go = true
    elseif m.lranst && mpb_rand!(m) < protbk
        m.go = true
        op_add!(s, yr, 555, yr)
    end
    r.work[icyc] = m.go
    m.debug && rpt(s, "(/,'DUMP OF CONTROLING VARIABLES:',/T14,'TREES/ACRE  NUMBER OF TREE  NUMBER OF CLASSES',/,T29," *
                      "'RECORDS      ACTUAL    REQUESTED'/'LODGEPOLE:   ',F10.3,I11,2I13,/,/,'T=SIMULATION WILL GO; F=NO GO   \" ',L1,' \"')",
                   er.cntlp, e.nlp, min(e.nlp, Int(m.nclass)), m.nclass, m.go)                                       # mpbgo.f:150
    m.go && (m.lpopdy || m.debug) && mpb_svdg!(s)          # mpbgo.f:164; without POPDYN only its DEBUG line matters
    return nothing
end

"""
    mpb_cup!(s, prob, wk2, fint)

FVS `MPBCUP` on the post-TRIPLE list at full PROB: COLDRV (COLDBH, COLMOD, COLMRT), the Cole rate-of-loss model, or with POPDYN the
population-dynamics model MPBDRV.
"""
function mpb_cup!(s::StandState, prob::AbstractVector{Float32}, wk2::AbstractVector{Float32}, fint::Real)
    m = s.mpb::MpbState
    m.lpopdy && (ev_set4!(s, 4, mpb_drv!(s, prob, wk2)); return nothing)          # mpbmod.f:688-698 MPBTPAK
    t = s.trees
    lpidx = insect_sp_records(s, mpb_idxlp(s.variant))
    start = mpb_coldbh_start(t.dbh[lpidx], prob[lpidx])
    numyrs = max(1, min(Int(m.mpmxyr), round(Int, fint), 10))
    m.debug && rpt(s, "('ENTER COLMOD (MPB), IYEAR=',I4,'; NPLT=',A26)", cycle_year_at(s.control, Int(s.control.cycle)), rpad(String(s.plot.stand_id), 26))
    k = mpb_colrun(start, numyrs; ibouse = Int(m.ibouse), zinmor = m.zinmor, prnoin = m.prnoin,
                   icyc = Int(s.control.cycle) + 1, lcurmr = m.lcurmr, linvmr = m.linvmr, currmr = m.currmr, greinf = m.greinf,
                   tr = m.debug && rpt_on(s) ? (x...) -> rptl(s, x...) : nothing)
    k.done && ev_set4!(s, 4, numyrs < 10 ? 0f0 : k.tdead[10])                      # colmod.f:176 EVSET4(4,TDEAD(10)) — MPBTPAK
    prkill = mpb_prkill(start, @view k.green[numyrs, :])
    if rpt_on(s) || m.out.xio !== nothing
        vol = zeros(Float32, 10)
        for j in lpidx; c = mpb_colind(t.dbh[j]); vol[c] = vol[c] + prkill[c] * prob[j] * t.cuft_vol[j]; end
        mpb_col_tables!(s, m, prob, start, k, numyrs, vol)
        m.debug && _mpb_col_debug(s, k, numyrs)
    end
    mpb_colmrt!(wk2, prob, t.dbh, lpidx, prkill)
    return nothing
end

"""
    mpb_trailing_record!(kr, x)

The supplemental record of CURRMORT, QVALUES and INITMORT (mpbin.f:539/598/618, `(3F10.0,T1,3A10)`): classes 8-10 of `x`, a blank field
leaves the class alone.
"""
function mpb_trailing_record!(s, kr::KeywordReader, x::Vector{Float32})::Bool
    eof(kr.io) && (errgro_fatal!(s, 2; irecnt = kr.record_count); return false)
    rec = rpad(read_raw_line!(kr), 30)
    for i in 1:3
        fld = rec[10i-9:10i]
        isempty(strip(fld)) || (x[7+i] = _rd_fread(fld, 0))
    end
    return true
end

# -----------------------------------------------------------------------------
# kw_mpbin! (mpbin.f) — MPB keyword-block reader (keywds.f 'MPB', 40 sub-keywords)
# -----------------------------------------------------------------------------
"""
    kw_mpbin!(s, rec, kr)

Parse the `MPB … END` block (lpmpb/mpbin.f). Sets the MPBCOM/COLCOM-equivalent
state on `s.mpb` and consumes sub-keyword records up to `END`. `LMPB1` (active) is
set true as soon as the block is entered. The gated `mpb_go!`/`mpb_cup!` seam realizes the
deterministic COL mortality; the reader is otherwise faithful to MPBIN.

Every record is echoed in the main report as MPBIN writes it, and MANSTART/MPBSTART/CURRMORT file activity 555. The spray, pheromone and
population-dynamics keywords have no effect on the Cole rate-of-loss mortality.
"""
function kw_mpbin!(s::StandState, rec, kr::KeywordReader)
    s.mpb === nothing && (s.mpb = mpb_defaults!())
    m = s.mpb; q = m.kw
    m.out.note = !kr.insect_note; kr.insect_note = true            # mpbin.f:59 TXNOTE
    set4!(x, r) = for i in 1:7; r.present[i] && (x[i] = r.values[i]); end
    e(n, l...) = xe(s, :mpbin, n, l...)
    while true
        r = read_keyword!(kr; ldebug = false)
        m.debug && r.status == KW_OK && rpt_keydmp(s, kr, r)        # keyrdr.f:168 LDEBUG
        blk_bad!(s, kr, r) && continue
        r.status == KW_EOF && break
        n = findfirst(==(strip(r.name)), MPBIN_TABLE)
        n === nothing && (xnokey!(s, r, kr); s.control.fatal = true; break)   # ERRGRO (.FALSE.,1)
        m.active = true                                             # mpbin.f:99 LMPB1
        v = r.values; p = r.present; nm = r.name
        if n == 1                                                   # END
            e(1020, nm); break
        elseif n == 2;  _mpb_years!(s, kr, r, m, n, 1220, 0f0)      # PSFOUND
        elseif n == 3;  _mpb_years!(s, kr, r, m, n, 1320, 0f0)      # DCFOUND
        elseif n == 4                                               # INVMORT
            m.linvmr = true; m.lcurmr = false
            p[1] && (q.ldam = false)
            e(1410, nm); e(q.ldam ? 1411 : 1412)
        elseif n == 5 || n == 6                                     # MANSTART, MPBSTART
            m.mpbon = Int32(1)
            idt = p[1] ? _ifix(v[1]) : 1
            push!(m.outbreak_years, Int32(idt))
            op_new!(s, idt, 555)
            e(1540, nm, idt)
        elseif n == 7;  _mpb_years!(s, kr, r, m, n, 1720, 0.9f0)    # AGGPHERM
        elseif n == 8;  _mpb_years!(s, kr, r, m, n, 1820, 0.9f0)    # REPPHERM
        elseif n == 9                                               # DEBUG
            e(1920, nm); m.debug = true
        elseif n == 10                                              # PRBSCALE
            p[1] && (m.prbscl = v[1]); e(2040, nm, m.prbscl)
        elseif n == 11                                              # RANNSEED: MPRNSD makes the seed odd; blank restarts the old one
            p[1] && (m.orseed = v[1] % 2f0 == 0f0 ? v[1] + 1f0 : v[1])
            e(2110, nm, m.orseed)
        elseif n == 12                                              # BETTER
            for i in 1:4; p[i] && (q.better[i] = v[i]); end
            e(2260, nm, q.better[1], q.better[2])                   # NATR = 2
        elseif n == 13                                              # RANSTART
            m.lranst = true; p[1] && (m.istdt = Int32(_ifix(v[1])))
            e(2310, nm, m.istdt)
        elseif n == 14                                              # NUMCLASS
            1f0 <= v[1] <= 30f0 && (m.nclass = Int32(_ifix(v[1])))
            e(2440, nm, m.nclass)
        elseif n == 15                                              # AMP
            p[1] && (q.amp1 = v[1]); p[2] && (q.amp2 = v[2]); e(2540, nm, q.amp1, q.amp2)
        elseif n == 16; _mpb_years!(s, kr, r, m, n, 2620, 0f0)      # ACTSRF
        elseif n == 17; p[1] && (q.critad = v[1]); e(2760, nm, q.critad)
        elseif n == 18                                              # MPBECHO: a file-name record
            f = eof(kr.io) ? "" : readline(kr.io)
            m.out.xio = IOBuffer(); m.out.xpath = isempty(strip(f)) ? "MPBOUT" : String(strip(f))
            e(2830, nm, rpad(isempty(strip(f)) ? "MPBOUT" : f, 80)[1:80])
        elseif n == 19; p[1] && (q.strbug = v[1]); e(2940, nm, q.strbug)
        elseif n == 20; p[1] && (q.hs = v[1]); e(3040, nm, q.hs)
        elseif n == 21                                              # MAXYEARS
            1f0 <= v[1] <= 30f0 && (m.mpmxyr = Int32(_ifix(v[1])))
            e(3140, nm, m.mpmxyr)
        elseif n == 22; p[1] && (q.excon = v[1]); e(3240, nm, q.excon)
        elseif n == 23                                              # GENOTYPE
            1f0 <= v[1] <= 3f0 && (q.ng = _ifix(v[1]))
            for i in 1:3; p[i+1] && (q.dst[i] = v[i+1]); end
            e(3340, nm, q.ng, view(q.dst, 1:q.ng)...)
        elseif n == 24; p[1] && (q.strp = v[1]); e(3440, nm, q.strp)
        elseif n == 25; p[1] && (q.incrs = _ifix(v[1])); e(3540, nm, q.incrs)
        elseif n == 26                                              # POPDYN
            e(3640, nm); m.lpopdy = true
        elseif n == 27                                              # NOPOPDYN
            e(3740, nm)
            p[1] && (m.ibouse = Int32(_ifix(v[1])))
            m.ibouse = m.ibouse >= 1 ? Int32(1) : Int32(0)
            e(m.ibouse == 1 ? 3741 : 3742)
            m.lpopdy = false
        elseif n == 28                                              # AGGTHRES
            p[1] ? push!(q.on, 28) : delete!(q.on, 28)              # LCRES
            p[1] && (q.tafac = v[1]); p[2] && (q.tamax = v[2]); p[3] && (q.tamin = v[3]); p[4] && (q.tatol = v[4])
            e(3840, nm, q.tafac, q.tamax, q.tamin, q.tatol)
        elseif n == 29                                              # CURRMORT
            set4!(m.currmr, r)
            mpb_trailing_record!(s, kr, m.currmr) || break
            e(3920, nm, m.currmr...)
            m.lcurmr = true; m.linvmr = false
            push!(m.outbreak_years, Int32(1))
            op_new!(s, 1, 555)
        elseif n == 30                                              # EPIPROB: a blank field is 0
            0f0 <= v[1] <= 1f0 || continue
            m.lepi = true; m.epiprb = v[1]; e(4040, nm, m.epiprb)
        elseif n == 31; e(4140, nm); q.graph = true                                 # MPBGRF
        elseif n == 32; e(4240, nm); m.debug = false                # NODEBUG
        elseif n == 33                                              # QVALUES
            set4!(m.prnoin, r)
            mpb_trailing_record!(s, kr, m.prnoin) || break
            e(4320, nm, m.prnoin...)
        elseif n == 34                                              # INITMORT
            set4!(m.zinmor, r)
            mpb_trailing_record!(s, kr, m.zinmor) || break
            e(4420, nm, m.zinmor...)
        elseif n == 35; e(4540, nm); q.graph = false                                 # NOMPBGRF
        elseif n == 36; _mpb_years!(s, kr, r, m, n, 4620, 10f0)     # PSDBHLIM
        elseif n == 37; _mpb_years!(s, kr, r, m, n, 4720, 0f0)      # PSPKILL
        elseif n == 38; _mpb_years!(s, kr, r, m, n, 4820, 0f0)      # DCPKILL
        elseif n == 39; p[1] && (m.forlat = v[1]); e(4940, nm, m.forlat)
        elseif n == 40                                              # PARTIAL
            p[1] && (q.nepiyr = _ifix(v[1]))
            q.lsadlp = q.nepiyr > 0 && p[2]; q.lsadlp && (m.pop.sadlpp = v[2])
            e(5040, nm, q.nepiyr)
            q.nepiyr > 0 && p[2] ? e(5060, v[2]) : e(5080)
        end
    end
    return nothing
end
