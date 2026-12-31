# =============================================================================
# Douglas-fir Tussock Moth (DFTM) defoliator model — dftm/*.f
# =============================================================================
# A defoliator population model: an upper (regional) and a lower (tree class) module of coupled state equations, integrated over an outbreak
# of 5 years, give the percentage of branches defoliated; from that follow growth loss, top-kill and mortality of the tree records.
#
#   * DFTMIN  (dftmin.f)  the DFTM keyword block (keywds.f option 7): `kw_dftmin!`
#   * TMINIT  (tminit.f, tminit{ec,em,so}.f, tminittt.f) the defaults, which differ only in the grand fir code IGFCOD: `dftm_defaults!`
#   * TMRANN  (tmrann.f)  the model's own generator (seed 55329): `dftm_rand!`, `dftm_seed!`
#   * TMSCHD, DFTMGO, INSCYC, TMOTPR  schedule, decision, 5-year cycle and outbreak probability
#   * TMCOUP  (tmcoup.f, gradd.f:103) classes, egg masses, DFTMOD, damage: `dftm_cup!`
#   * DFTMOD with G0COMP, Z1COMP, GFCOMP, Y1COMP, Y0COMP, UV1, UV2, DFOLE8: `dftmod!`
#   * TMBMAS, TMBCHL  foliage biomass and egg masses; GARBEL, GRCLAS, GRPSUM, REDIST  classes (`garbel!` in insects.jl)
#
# No FVS program links the model since 2018, and today's sources cannot (inscyc.f calls a routine that is gone). It is compared
# with programs built from dftm/ with the repairs of docs/patches/insects_dftm.patch (docs/FVS_SOURCE_BUGS.md, "Insect models").
# =============================================================================

# -----------------------------------------------------------------------------
# TMINIT (tminit.f) DATA — the model-coefficient defaults (Blue-Mountains site).
# -----------------------------------------------------------------------------
# B0(66) /UPPER/, R0(18) /UPPER/, B1(36) /LOWER/ — the DFTMOD integrator's upper
# and lower module parameters. Transcribed in DATA order.
const DFTM_B0_DEFAULT = Float32[
    0.0,   0.0,        0.0,   0.0,   0.0,   0.0,
    0.0,   0.0,        0.0,   0.0,   0.001, 0.001,
    0.002, 0.003,      0.006, 0.013, 0.035, 0.028,
    0.025, 0.028,      0.031, 0.034, 0.035, 0.035,
    0.0,   0.0,        0.0,   0.0,   0.0,   0.0,
    0.0,   0.0,        0.0,   0.0,   0.001, 0.001,
    0.001, 0.002,      0.003, 0.010, 0.016, 0.042,
    0.005, 0.006,      0.007, 0.021, 0.033, 0.056,
    0.50,  0.62,       0.75,  0.80,  200.0, 200.0,
    150.0, 150.0,      0.0,   0.50,  0.60,  0.85,
    0.90,  0.25,       0.0,   0.0,   0.0,   0.0,
]
const DFTM_R0_DEFAULT = Float32[
    0.92, 0.60, 0.07, 0.0,  0.0,  0.0,
    0.95, 0.7,  0.1,  0.02, 0.0,  0.0,
    0.02, 0.02, 0.02, 0.02, 0.02, 0.02,
]
const DFTM_B1_DEFAULT = Float32[
    0.02,  0.02,        0.02,  0.02,   0.02,   0.02,
    5.4,   6.25,        6.25,  2.71,   2.27,   2.2,
    5.4,   6.25,        6.25,  3.69,   3.29,   3.2,
    1.19,  0.081,       0.1,   0.1147, 0.0886, 0.0625,
    0.197, 52.0626838,  0.02,  0.01,   0.0,    0.50,
    0.0,   0.0,         0.0,   0.0,    0.0,    0.0,
]

const DFTM_DEFAULT_SEED = 55329.0f0   # TMINIT: TMRNSD default seed (odd)

"""
    DftmState

Douglas-fir Tussock Moth model state — the FVS `TMCOM1`/`UPPER`/`LOWER`/`TMEGGS`
commons. Populated by `kw_dftmin!` and seeded with the `TMINIT` defaults by
`dftm_defaults!`. `active` mirrors "a DFTM keyword block was read" (LDFTM); the
future per-cycle engine seam is gated on it, so a stand without a DFTM block
projects byte-identically. `igfcod` is the variant's grand-fir species number.
"""
mutable struct DftmState <: AbstractDftmState
    active::Bool         # a DFTM block was read (engine seam gate)
    # --- host / classification (TMCOM1) ---
    ldf::Bool            # LDF    — simulate on Douglas-fir (default true)
    lgf::Bool            # LGF    — simulate on grand/white fir (default true)
    lredis::Bool         # LREDIS — larval redistribution on (default true)
    nclas::NTuple{2,Int32}  # NCLAS — requested DF/GF classes (default 20,20)
    tmpn1::Float32       # TMPN1  — proportion of classes by tree-difference (0.5)
    weight::NTuple{2,Float32}  # WEIGHT — %new-foliage / biomass weights (1,1)
    ibmtyp::Int32        # IBMTYP — biomass method 1..4 (default 4)
    idfcod::Int32        # IDFCOD — Douglas-fir species number (0: none, AK)
    igfcod::Int32        # IGFCOD — grand/white-fir species number (variant: 4/6/9/12)
    # --- outbreak timing (TMCOM1) ---
    itmsch::Int32        # ITMSCH — 1=MANSCHED (user dates) / 2=RANSCHED (auto)
    itmeth::Int32        # ITMETH — 1=MANSTART / 2=CRTSTART / 3=RANSTART (default 1)
    itmslv::Int32        # ITMSLV — >0: salvage survivors after each outbreak
    iprbmt::Int32        # IPRBMT — outbreak-probability method 1..3 (default 1)
    tmwait::Int32        # TMWAIT — RANSCHED min wait years (default 30)
    tmpast::Int32        # TMPAST — year of last recorded outbreak (default 1492)
    tmevnt::Float32      # TMEVNT — RANSCHED annual event probability (default 0.1)
    prbscl::Float32      # PRBSCL — outbreak-probability scaling factor (default 1)
    topo::Float32        # TOPO   — topographic position 1..3 (default 1)
    tmashd::Float32      # TMASHD — soil ash depth, inches (default 15.93)
    tmdefl::Float32      # TMDEFL — SALVAGE critical defoliation % (default 50)
    # --- report / debug (TMCOM1) ---
    itmrep::Int32        # ITMREP — report level 0/1/2 (default 2)
    tmdebu::Bool         # TMDEBU — DEBUG
    tmdtre::Bool         # TMDTRE — DEBUTREE
    lpunch::Bool         # LPUNCH — PUNCH parameter dump
    jotmdk::Int32        # JOTMDK — PUNCH unit
    lnpv2::Bool          # LNPV2  — NPV2 nucleopolyhedrosis-virus override
    lnpv3::Bool          # LNPV3  — NPV3 override
    lransd::Bool         # LRANSD — RANNSEED reseed applied
    ltmprm::Bool         # LTMPRM — a TMPARMS sub-model parameter was redefined
    lchem::Bool          # LCHEM  — CHEMICAL treatment applied
    # --- egg allocation (TMEGGS) ---
    iegtyp::Int32        # IEGTYP — 1=RANLARVA (REGG) / 2=DETLARVA (DEGG)
    dfegg::NTuple{3,Float32}   # DFEGG  — DETLARVA DF thirds (11,9,7)
    gfegg::NTuple{3,Float32}   # GFEGG  — DETLARVA GF thirds (15,10,7)
    dfregg::NTuple{3,Float32}  # DFREGG — RANLARVA DF mean/within/between (9,2,0)
    gfregg::NTuple{3,Float32}  # GFREGG — RANLARVA GF mean/within/between (11,3,0)
    # --- biomass (TMCOM1) ---
    dffbio::NTuple{2,Float32}  # DFFBIO — DF foliage biomass mean/sd (213.8,64.2)
    gffbio::NTuple{2,Float32}  # GFFBIO — GF foliage biomass mean/sd (227,63.7)
    dfpnew::NTuple{2,Float32}  # DFPNEW — DF %new-foliage mean/sd (26.9,12.6)
    gfpnew::NTuple{2,Float32}  # GFPNEW — GF %new-foliage mean/sd (35.2,7.3)
    # --- integrator coefficients (UPPER/LOWER) ---
    b0::Vector{Float32}  # B0(66)  /UPPER/ — upper-module params
    r0::Vector{Float32}  # R0(18)  /UPPER/ — upper-module rates
    b1::Vector{Float32}  # B1(36)  /LOWER/ — lower-module params
    # --- scheduling (TMCOM1) ---
    mansched_years::Vector{Int32}  # MANSCHED IDT dates (OPNEW 810)
    dated::Vector{Int32}           # TMYRS: the dates above 40 (dftmin.f:205-208), those of an event's cards too
    # --- TMRANN LCG state (COMMON in tmrann.f) ---
    rng_s0::Float64      # S0 — current generator state (double, exact mod)
    rng_ss::Float32      # SS — the reseed default (TMRNSD LSET=false resets to it)
    # --- the run ---
    acts::Vector{Tuple{Int,Int,Bool}}    # the 810 (MANSCHED) and 811 (RANSCHED) activities: year, code, done or deleted
    tmprb::Vector{Float32}       # TMPRB(cycle), TMYRS(cycle), TMWORK(cycle): outbreak probability, regional outbreak year, simulated?
    tmyrs::Vector{Int}
    tmwork::Vector{Bool}
    cyc_go::Bool                 # LTMGO
    naclas::NTuple{2,Int}        # NACLAS
    fbioms::Vector{Float32}      # FBIOMS, PCNEWF by record
    pcnewf::Vector{Float32}
    rseed::Float32               # RANNSEED as read
    cnt::NTuple{2,Float32}       # CNTDF, CNTGF
    out::InsectRpt               # JODFTM, copied into the main report by TMOUT, and DFTMECHO's file
end

"""
    dftm_defaults!(variant) -> DftmState

FVS `TMINIT` (tminit.f): the DFTM per-stand run-time defaults, with the variant's
`IGFCOD` grand-fir species number. Called when the first DFTM keyword is seen.
"""
function dftm_defaults!(variant)
    return DftmState(
        false,                                  # active
        true, true, true,                       # ldf, lgf, lredis
        (Int32(20), Int32(20)), 0.5f0,          # nclas, tmpn1
        (1.0f0, 1.0f0), Int32(4),               # weight, ibmtyp
        Int32(dftm_idfcod(variant)), Int32(dftm_igfcod(variant)),  # idfcod, igfcod
        Int32(1), Int32(1), Int32(0), Int32(1), # itmsch, itmeth, itmslv, iprbmt
        Int32(30), Int32(1492),                 # tmwait, tmpast
        0.1f0, 1.0f0, 1.0f0, 15.93f0, 50.0f0,   # tmevnt, prbscl, topo, tmashd, tmdefl
        Int32(2), false, false, false, Int32(0),# itmrep, tmdebu, tmdtre, lpunch, jotmdk
        false, false, false, false, false,      # lnpv2, lnpv3, lransd, ltmprm, lchem
        Int32(1),                               # iegtyp
        (11.0f0, 9.0f0, 7.0f0), (15.0f0, 10.0f0, 7.0f0),   # dfegg, gfegg
        (9.0f0, 2.0f0, 0.0f0), (11.0f0, 3.0f0, 0.0f0),     # dfregg, gfregg
        (213.8f0, 64.2f0), (227.0f0, 63.7f0),   # dffbio, gffbio
        (26.9f0, 12.6f0), (35.2f0, 7.3f0),      # dfpnew, gfpnew
        copy(DFTM_B0_DEFAULT), copy(DFTM_R0_DEFAULT), copy(DFTM_B1_DEFAULT),
        Int32[], Int32[],                       # mansched_years, dated
        Float64(DFTM_DEFAULT_SEED), DFTM_DEFAULT_SEED,     # rng_s0, rng_ss
        Tuple{Int,Int,Bool}[], zeros(Float32, MAXCYC), zeros(Int, MAXCYC), fill(false, MAXCYC),
        false, (0, 0), Float32[], Float32[], 0f0, (0f0, 0f0), InsectRpt(),
    )
end

# -----------------------------------------------------------------------------
# TMINIT variant IGFCOD (grand/white-fir species number) — tminit{,ec,em,so,tt}.f
# -----------------------------------------------------------------------------
"""
    dftm_igfcod(variant) -> Int

The FVS species number of grand/white fir for a DFTM-linked variant (the only
value that differs across `tminit{,ec,em,so,tt}.f`): base/IE/BM/UT/SO(base)=4,
EC=6, TT/EM=9, SO(tminitso)=12; the other variants from data/insect_hosts.csv, or the base default (4).
"""
function dftm_igfcod(variant)::Int
    variant isa EastCascades  && return 6
    (variant isa Teton || variant isa EasternMontana) && return 9
    variant isa SouthCentralOregon && return 12
    h = insect_hosts(variant)
    return h === nothing || h.igfcod == 0 ? 4 : h.igfcod
end

"IDFCOD: Douglas-fir is 3 in every tminit<v>.f. 0 in AK, where only the subalpine fir is a host (docs/patches/insects_hosts.patch)."
dftm_idfcod(variant)::Int = (h = insect_hosts(variant); h === nothing || h.igfcod == 0 ? 3 : h.idfcod)

# -----------------------------------------------------------------------------
# TMRANN (tmrann.f) — the DFTM model's own double-precision Lehmer/MINSTD LCG.
# -----------------------------------------------------------------------------
"""
    dftm_rand!(d) -> Float32

FVS `TMRANN`: `S1 = DMOD(16807·S0, 2147483647)`; `SEL = REAL(S1/2147483648)`; `S0 = S1`.
`S0`/`S1` are DOUBLE, so the modular step is exact integer arithmetic; only the
returned uniform `SEL` truncates to Float32. IDENTICAL to DFB's DFBRAN. Default
seed 55329. NEVER FFI'd.
"""
@inline function dftm_rand!(d::DftmState)::Float32
    s1 = rem(16807.0 * d.rng_s0, 2147483647.0)   # DMOD (exact, values < 2^31)
    d.rng_s0 = s1
    return Float32(s1 / 2147483648.0)            # SEL = REAL(S1 / 2^31)
end

"""
    dftm_seed!(d, seed, present)

FVS `TMRNSD(LSET, SEED)` (tmrann.f ENTRY). RANNSEED with a value (`present`):
force an ODD seed, store it as both the working state `S0` and the reseed default
`SS`. RANNSEED with no value (`present=false`): reset `S0` to the current `SS`.
"""
function dftm_seed!(d::DftmState, seed::Float32, present::Bool)
    if !present
        d.rng_s0 = Float64(d.rng_ss)             # LSET=false: SEED=SS; S0=SS
        return nothing
    end
    (seed % 2.0f0 == 0.0f0) && (seed += 1.0f0)   # AMOD(SEED,2)==0 → SEED+1 (odd)
    d.rng_ss = seed
    d.rng_s0 = Float64(seed)
    return nothing
end

# -----------------------------------------------------------------------------
# TMOTPR (tmotpr.f) — DETERMINISTIC stand-outbreak conditional probability.
# -----------------------------------------------------------------------------
"""
    dftm_otpr(iprbmt, topo, tmashd; elev, slope, aspect, relden, reldsp3, reldsp4,
              tprob, ba, pgfba, has_df) -> Float32 (PROTBK)

FVS `TMOTPR`: the conditional probability that a stand sustains a DFTM outbreak
given a regional one. Three `IPRBMT` methods:

* method 1 (Heller): a logistic in ELEV·100, SLOPE·100 (+aspect terms), TOPO,
  STDCLO (= min(100, RELDEN/150·100)), HOST (= (RELDSP3+RELDSP4)/RELDEN·100), and
  AVCRDI (= 2·√(435.6·(RELDEN/TPROB)/π)). Returns 0 when the stand has no DF
  (`has_df` false). `elev` is in hundreds of feet, `slope` scaled 0-1, `aspect`
  in radians — exactly the PLOT-common units.
* method 2 (Mika-Moore): logistic in (TOPO-1), TMASHD, PGFBA (proportion of BA in
  grand fir), ln(BA).
* method 3: like method 2 without the ash term.

`pgfba` is Σ(0.005454154·DBH²·PROB) over the grand-fir records / BA. Float32
throughout to mirror the REAL Fortran. DETERMINISTIC — no TMRANN draw.
"""
function dftm_otpr(iprbmt::Integer, topo::Float32, tmashd::Float32;
                   elev::Float32 = 0.0f0, slope::Float32 = 0.0f0, aspect::Float32 = 0.0f0,
                   relden::Float32 = 0.0f0, reldsp3::Float32 = 0.0f0, reldsp4::Float32 = 0.0f0,
                   tprob::Float32 = 1.0f0, ba::Float32 = 1.0f0, pgfba::Float32 = 0.0f0,
                   has_df::Bool = true)::Float32
    if iprbmt <= 1
        has_df || return 0.0f0
        stdclo = 100.0f0
        relden < 150.0f0 && (stdclo = (relden / 150.0f0) * 100.0f0)
        host = ((reldsp3 + reldsp4) / relden) * 100.0f0
        avcrdi = 2.0f0 * sqrt((435.6f0 * (relden / tprob)) / 3.141593f0)
        arg = -0.852926f0 -
              (0.00023762f0 * elev * 100.0f0) -
              (0.00052207f0 * slope * 100.0f0) +
              (0.00348125f0 * slope * 100.0f0 * fcos(aspect)) +
              (0.00733782f0 * slope * 100.0f0 * fsin(aspect)) -
              (0.375624f0 * topo) +
              (0.0204993f0 * stdclo) +
              (0.0186693f0 * host) +
              (0.0168552f0 * avcrdi)
        return 1.0f0 / (1.0f0 + fexp(-arg))
    elseif iprbmt == 2
        arg = -12.7746f0 - 1.4764f0 * (topo - 1.0f0) - 0.0992f0 * tmashd +
              4.8334f0 * pgfba + 2.5529f0 * flog(ba)
        return 1.0f0 / (1.0f0 + fexp(-arg))
    else
        arg = -12.3652f0 - 1.4050f0 * (topo - 1.0f0) +
              3.8230f0 * pgfba + 2.2426f0 * flog(ba)
        return 1.0f0 / (1.0f0 + fexp(-arg))
    end
end

# -----------------------------------------------------------------------------
# DFTMGO (dftmgo.f) — per-cycle outbreak host-threshold gate (deterministic).
# -----------------------------------------------------------------------------
"""
    dftm_go_gate(df_probs, gf_probs; ldf, lgf, nclas) -> NamedTuple

FVS `DFTMGO` host-presence gate (dftmgo.f, statements 60–210), the DETERMINISTIC
tail of the per-cycle outbreak decision that runs AFTER the ITMETH start test has
already committed to an outbreak. Given the DF and GF host `PROB` (trees/acre)
records — in FVS `IND1`/`ISCT` order — it decides whether the tussock-moth model
can actually run on each host and how many DFTM tree-classes to build:

* `IDF` = number of Douglas-fir records (`ISCT(IDFCOD,2)-ISCT(IDFCOD,1)+1`); 0 when
  the species is absent (`ISCT(IDFCOD,1)==0`).
* `CNTDF` = Σ`PROB` over the DF records (serial add in record order — bit-exact).
* `LDF` stays on only if it was requested (not `NODFRUN`), the species is present,
  `NCLAS(1)>0`, and `CNTDF ≥ 0.01`; otherwise it drops to `.FALSE.` (stmt 90).
* Grand fir mirrors this with `IGFCOD`/`NCLAS(2)`/`CNTGF`.
* `L = LDF .OR. LGF` — the overall go/no-go (a false `L` is the "outbreak can not
  be simulated" warning). `NACLAS(k) = MIN(count, NCLAS(k))` when host k is on.

No TMRANN draw.
"""
function dftm_go_gate(df_probs::AbstractVector{Float32}, gf_probs::AbstractVector{Float32};
                      ldf::Bool = true, lgf::Bool = true,
                      nclas::Tuple{<:Integer,<:Integer} = (20, 20))
    idf = 0; cntdf = 0.0f0; ldf_out = ldf
    if ldf
        if isempty(df_probs)                     # ISCT(IDFCOD,1) == 0
            ldf_out = false
        else
            idf = length(df_probs)               # I2 - I1 + 1
            if nclas[1] <= 0 || idf < 1
                ldf_out = false
            else
                @inbounds for p in df_probs; cntdf += p; end
                cntdf < 0.01f0 && (ldf_out = false)
            end
        end
    else
        ldf_out = false
    end
    igf = 0; cntgf = 0.0f0; lgf_out = lgf
    if lgf
        if isempty(gf_probs)
            lgf_out = false
        else
            igf = length(gf_probs)
            if nclas[2] <= 0 || igf < 1
                lgf_out = false
            else
                @inbounds for p in gf_probs; cntgf += p; end
                cntgf < 0.01f0 && (lgf_out = false)
            end
        end
    else
        lgf_out = false
    end
    l = ldf_out || lgf_out
    naclas1 = ldf_out ? min(idf, Int(nclas[1])) : 0
    naclas2 = lgf_out ? min(igf, Int(nclas[2])) : 0
    return (cntdf = cntdf, cntgf = cntgf, idf = idf, igf = igf,
            naclas = (naclas1, naclas2), ldf = ldf_out, lgf = lgf_out, l = l)
end

# -----------------------------------------------------------------------------
# INSCYC (inscyc.f) — force a TMBASE (5-yr) outbreak cycle into the schedule.
# -----------------------------------------------------------------------------
"""
    dftm_inscyc!(iy, ncyc, ifint, icyc, ibound; lchfnt = true) -> (ncyc', ifint', ispot)

FVS `INSCYC` (inscyc.f): insert a cycle boundary `ibound` years after the start of
cycle `icyc` (1-based, matching FVS `ICYC`), so the DFTM outbreak cycle is exactly
`TMBASE`(=`ibound`=5) years long. Mutates the 1-based year array `iy` (length ≥
`ncyc'+1`) IN PLACE and returns the new cycle count, the reset `ifint` (when
`lchfnt`, `= IY(ICYC+1)−IY(ICYC)`), and `ispot` (the inserted subscript, 0 when a
boundary already sat at the target year or the target lies at/beyond the last
cycle so nothing was inserted). The FVS `OPCYCL`/`OPCSET`/`PPECYC` option-scheduler
calls are omitted (PPECYC is the linked no-op stub `LOK=.TRUE.`; the jl schedule is
the `iy` array itself). Faithful line-by-line port of inscyc.f's STEP1-5.

Golden (dense.key, ICYC=2, IBOUND=5): IY 1990 2000 2010 2020 2030 2040 (ncyc 5) →
1990 2000 2005 2010 2020 2030 2040 (ncyc 6), ISPOT=3, IFINT 5.
"""
function dftm_inscyc!(iy::Vector{Int}, ncyc::Int, ifint::Int, icyc::Int, ibound::Int;
                      lchfnt::Bool = true)
    iylast = ncyc + 1
    target = iy[icyc] + ibound
    # STEP1: find ISPOT (the first cycle whose year exceeds the target).
    ispot = 0
    i = icyc
    branch = :insert                     # :insert (label 20) / :exists (200) / :extend (100)
    while i <= iylast
        ispot = i
        if iy[i] > target
            branch = :insert; break
        elseif iy[i] == target
            branch = :exists; break
        end
        i += 1
    end
    i > iylast && (branch = :extend)     # DO 10 fell through: target beyond the last cycle
    if branch == :exists                 # label 200 — boundary already present
        ispot = 0
    elseif branch == :extend             # label 100 — extend the last cycle to the target
        i1 = ncyc
        iy[i1 + 1] = iy[icyc] + ibound
    else                                 # label 20 — make room and insert
        ncyc += 1
        iylast = ncyc + 1
        # STEP3: shift the tail up one slot (DO 30, with the trailing post-loop copy).
        ii = 0
        while true
            i2 = (ncyc - ii) - 1
            iy[iylast - ii] = iy[iylast - ii - 1]
            ii += 1
            i2 >= ispot || break
        end
        iy[iylast - ii] = iy[iylast - ii - 1]
        # STEP4: drop in the inserted boundary.
        iy[ispot] = iy[icyc] + ibound
    end
    # STEP5: reset IFINT to the (possibly new) current cycle length.
    if lchfnt
        ifint = iy[icyc + 1] - iy[icyc]
    end
    return (ncyc, ifint, ispot)
end

# -----------------------------------------------------------------------------
# TMBMAS (tmbmas.f) IBMTYP=2 — DETERMINISTIC Hatch–Mika foliage-biomass regressions.
# -----------------------------------------------------------------------------
# Method 2 is the only fully deterministic IBMTYP (1/3/4 draw TMBCHL normal errors
# off the TMRANN stream). It assigns per host tree the nominal-branch foliage
# biomass FBIOMS (grams) and the %-new-foliage PCNEWF, feeding DFTMOD/TMCOUP.
# `dgi` = DG·SCALDG, the 10-yr-scaled diameter increment (SCALDG = 10/period);
# `cr` = ICR/100 (crown ratio 0–1); `pct` = the tree's BA percentile (PCT).
# Equations from Hatch & Mika (Univ. of Idaho, 1978). Float32 throughout.

"""
    dftm_bmas2_df(slope, aspect, ba, tprob, relden, dbh, ht, dgi, cr, pct) -> (fbioms, pcnewf)

Douglas-fir branch of `TMBMAS` method 2 (tmbmas.f, stmt 8). FBIOMS clamped to
[91,400] g; PCNEWF (×100) clamped to [11,42] %.
"""
@inline function dftm_bmas2_df(slope::Float32, aspect::Float32, ba::Float32,
        tprob::Float32, relden::Float32, dbh::Float32, ht::Float32,
        dgi::Float32, cr::Float32, pct::Float32)::NTuple{2,Float32}
    fb = 195.20482f0 -
         249.78151f0 * slope -
         99.368f0    * slope * fcos(aspect) -
         129.92132f0 * slope * fsin(aspect) +
         22.0528f0   * dbh -
         2.14018f0   * ht +
         79.4349f0   * cr -
         0.62932f0   * ba
    fb > 400.0f0 && (fb = 400.0f0)
    fb < 91.0f0  && (fb = 91.0f0)
    pn = 0.49738f0 +
         0.08057f0  * slope +
         0.27017f0  * slope * fcos(aspect) +
         0.32162f0  * slope * fsin(aspect) +
         0.03936f0  * flog(pct * (0.31830989f0 * fatan(((relden / 100.0f0) - 1.5f0) / 1.7f0) + 0.5f0)) -
         0.0043258f0 * ht +
         0.077044f0 * dgi -
         0.078413f0 * tprob / 100.0f0 +
         0.0048268f0 * (tprob * tprob / 10000.0f0)
    pn *= 100.0f0
    pn > 42.0f0 && (pn = 42.0f0)
    pn < 11.0f0 && (pn = 11.0f0)
    return (fb, pn)
end

"""
    dftm_bmas2_gf(slope, aspect, ba, tprob, relden, dbh, ht, dgi, cr, pct) -> (fbioms, pcnewf)

Grand/white-fir branch of `TMBMAS` method 2 (tmbmas.f, stmt 18). FBIOMS is an
exponential in DBH/HT/DGI clamped to [125,400] g; PCNEWF (×100) clamped to
[15,47] %. `ba`/`tprob` are unused here (kept for a uniform DF/GF signature). The
`exp` may carry a documented ≤1-ULP transcendental straddle vs gfortran's `expf`.
"""
@inline function dftm_bmas2_gf(slope::Float32, aspect::Float32, ba::Float32,
        tprob::Float32, relden::Float32, dbh::Float32, ht::Float32,
        dgi::Float32, cr::Float32, pct::Float32)::NTuple{2,Float32}
    fb = fexp(4.70244f0 + 0.15833f0 * dbh - 0.01429f0 * ht + 0.17778f0 * dgi)
    fb > 400.0f0 && (fb = 400.0f0)
    fb < 125.0f0 && (fb = 125.0f0)
    pn = 0.1269f0 -
         0.017636f0 * flog(pct * (0.31830989f0 * fatan(((relden / 100.0f0) - 1.5f0) / 1.7f0) + 0.5f0)) +
         0.037998f0 * dbh -
         0.0062929f0 * ht +
         0.49115f0  * cr -
         0.59622f0  * slope
    pn *= 100.0f0
    pn > 47.0f0 && (pn = 47.0f0)
    pn < 15.0f0 && (pn = 15.0f0)
    return (fb, pn)
end

# -----------------------------------------------------------------------------
# kw_dftmin! (dftmin.f) — DFTM keyword-block reader (keywds.f option 7).
# -----------------------------------------------------------------------------
"""
    kw_dftmin!(s, rec, kr)

DFTMIN (dftm/dftmin.f): the `DFTM … END` block into `s.dftm` (TMCOM1, UPPER, LOWER, TMEGGS), each record echoed in the main report;
MANSCHED files activity 810.
"""
function kw_dftmin!(s::StandState, rec, kr::KeywordReader)
    s.dftm === nothing && (s.dftm = dftm_defaults!(s.variant))
    d = s.dftm; d.active = true
    e(n, l...) = xe(s, :dftmin, n, l...)
    while true
        r = read_keyword!(kr; ldebug = false)
        blk_bad!(s, kr, r) && continue
        r.status == KW_EOF && break
        k = strip(r.name); v = r.values; p = r.present; nm = r.name
        four(a, i) = Float32[p[m] ? v[m] : a[m-i+1] for m in i:i+length(a)-1]        # fields i.. where given, else the old values
        bad() = (rpt_keydmp(s, kr, r); errgro!(s, 4))
        if k == "END"
            e(1010, nm); break
        elseif k == "REPORT"
            p[1] && (d.itmrep = Int32(_ifix(v[1]))); e(1220, nm, d.itmrep)
        elseif k == "DATELIST"
            e(2, nm); xw(s, :dftmin, 1300)                                             # TMDTLS
        elseif k == "NODFRUN"; d.ldf = false; e(1410, nm)
        elseif k == "NOGFRUN"; d.lgf = false; e(1510, nm)
        elseif k == "MANSCHED"
            idt = p[1] ? _ifix(v[1]) : 1
            d.itmsch = Int32(1); push!(d.mansched_years, Int32(idt)); op_new!(s, idt, 810)
            idt > MAXCYC && push!(d.dated, Int32(idt))
            e(1610, nm, idt)
        elseif k == "DEBUG"                                                            # the report goes straight to the main output
            d.tmdebu = true; d.itmrep = Int32(2); e(900, nm)
        elseif k == "RANNSEED"
            d.lransd = true; dftm_seed!(d, v[1], p[1]); d.rseed = d.rng_ss; e(1810, nm, d.rseed)
        elseif k == "WEIGHT"
            d.weight = Tuple(four(d.weight, 1)); e(1920, nm, d.weight...)
        elseif k == "NUMCLASS"
            i1 = p[1] ? _ifix(v[1]) : Int(d.nclas[1]); i2 = p[2] ? _ifix(v[2]) : Int(d.nclas[2])
            i1 + i2 <= 100 || (bad(); continue)
            d.nclas = (Int32(i1), Int32(i2)); p[3] && (d.tmpn1 = v[3])
            e(2020, nm, i1, i2, d.tmpn1)
        elseif k == "RANLARVA" || k == "DETLARVA"
            isp = _ifix(v[1]); ran = k == "RANLARVA"
            1 <= isp <= 2 || (bad(); continue)
            d.iegtyp = Int32(ran ? 1 : 2)
            f = ran ? (isp == 1 ? :dfregg : :gfregg) : (isp == 1 ? :dfegg : :gfegg)
            x = Tuple(four(getfield(d, f), 2)); setfield!(d, f, x)
            e(ran ? 2130 : 2230, nm, isp, isp == 1 ? " (DF" : " (GF", x...)
        elseif k == "DFTMECHO"
            f = eof(kr.io) ? "" : readline(kr.io)
            d.out.xpath = isempty(strip(f)) ? "DFTMOUT" : String(strip(f)); d.out.xio = IOBuffer()
            e(2330, nm, rpad(first(isempty(strip(f)) ? "DFTMOUT" : f, 80), 80))
        elseif k == "REDIST" || k == "NOREDIST"
            k == "REDIST" ? p[1] && (d.b0[62] = v[1]) : (d.b0[62] = 0f0)
            e(2410, nm, d.b0[62])
        elseif k == "NPV2" || k == "NPV3"
            i = k == "NPV2" ? 9 : 15
            i == 9 ? (d.lnpv2 = true) : (d.lnpv3 = true)
            d.b0[i:i+3] = four(Float32[0.036, 0.039, 0.042, 0.072], 1)
            e(3010, nm, Iterators.flatten((" B0(", m, d.b0[m]) for m in i:i+3)...)
        elseif k == "TMPARMS"                                                          # one parameter by its record and column
            i = _ifix(v[1]); j = _ifix(v[2])
            given = p[1] && p[2] && p[3]; given && (d.ltmprm = true)
            (typ, vec, i0) = 2 <= i <= 12 ? (" B0(", d.b0, 2) : 19 <= i <= 21 ? (" R0(", d.r0, 19) : (" B1(", d.b1, 21)
            if !(given && 1 <= j <= 6 && (2 <= i <= 12 || 19 <= i <= 25))
                e(3605, i, j, v[3]); bad(); continue
            end
            k1 = (i - i0) * 6 + j; vec[k1] = v[3]
            e(3060, nm, i, j, typ, k1, v[3])
        elseif k == "CHEMICAL"
            d.lchem = true
            iph = 1 <= _ifix(v[1]) <= 4 ? _ifix(v[1]) : 3; instar = 1 <= _ifix(v[2]) <= 6 ? _ifix(v[2]) : 4
            effic = p[3] && 0f0 <= v[3] <= 1f0 ? v[3] : 0.95f0
            k1 = (iph - 1) * 6 + instar; k2 = k1 + 24
            d.b0[k2] = 1.0f0 - (fpow(1.0f0 - effic, 0.1f0) / ((1.0f0 - d.r0[instar+12]) * (1.0f0 - d.b0[k1])))
            e(3750, nm, iph, instar, effic, k2, d.b0[k2])
        elseif k == "DEBUTREE"; d.tmdtre = true; e(900, nm)
        elseif k == "PUNCH"
            jo = _ifix(v[1]); d.jotmdk = Int32(jo); d.lpunch = jo > 0
            jo > 0 || (bad(); continue)
            e(4010, nm, jo)
        elseif k == "BIOMASS"
            1 <= _ifix(v[1]) <= 4 && (d.ibmtyp = Int32(_ifix(v[1]))); e(4214 + Int(d.ibmtyp), nm)
        elseif k == "DFBIOMAS" || k == "GFBIOMAS"
            (b, q) = k == "DFBIOMAS" ? (:dffbio, :dfpnew) : (:gffbio, :gfpnew)
            x = Tuple(four(getfield(d, b), 1)); y = Tuple(four(getfield(d, q), 3))
            setfield!(d, b, x); setfield!(d, q, y); e(4310, nm, x..., y...)
        elseif k == "RANSCHED"
            d.itmsch = Int32(2)
            p[1] && (d.tmwait = Int32(_ifix(v[1]))); p[2] && (d.tmevnt = v[2]); p[3] && (d.tmpast = Int32(_ifix(v[3])))
            e(4610, nm, d.tmwait, d.tmevnt, d.tmpast)
        elseif k == "MANSTART"; d.itmeth = Int32(1); e(4710, nm)
        elseif k == "ASHDEPTH"; p[1] && (d.tmashd = v[1]); e(4910, nm, d.tmashd)
        elseif k == "CRTSTART"; d.itmeth = Int32(2); e(900, nm)
        elseif k == "RANSTART"; d.itmeth = Int32(3); e(5110, nm)
        elseif k == "PROBMETH"
            0 < _ifix(v[1]) <= 3 && (d.iprbmt = Int32(_ifix(v[1]))); p[2] && (d.prbscl = v[2])
            e(5230, nm); e(5233 + Int(d.iprbmt)); e(5260, d.prbscl)
        elseif k == "TOPO"
            p[1] && v[1] <= 3f0 && (d.topo = v[1]); e(5310, nm, d.topo)
        elseif k == "SALVAGE"
            d.itmslv = Int32(1); p[1] && (d.tmdefl = v[1]); e(5510, nm, d.tmdefl)
        else
            xnokey!(s, r, kr)
        end
    end
    return nothing
end

# =============================================================================
# DFTMOD (dftmod.f) — the Douglas-fir Tussock Moth population-dynamics integrator.
# =============================================================================
# VALIDATION STATUS (dump-replay vs instrumented FVSie_dftm, dense.key):
#   * DFTMOD → DPCENT  — BIT-EXACT (0 ULP), 17 non-empty classes + the empty-GF
#                        class NaN reset.  Test: test_dftm.jl "DFTMOD integrator".
#   * dftm_tree_defol / dftm_mortality / dftm_dgloss / dftm_htgloss_notopkill /
#     dftm_topkill (K1 leader; K2 crown PCKILL/HTGLOS) — BIT-EXACT (0 ULP).
#       Test: test_dftm.jl "TMCOUP damage functions".
#   * dftm_garbel/_grclas/_grpsum/_iqrsrt classification — BIT-EXACT (0 ULP): the
#     RDPSRT-sorted pointer, the ISC sector pointers (incl. the empty class 11,9
#     and the cross-block sector underflow 10,11), and Z4/Z2/Z3, all 18 classes.
#       Test: test_dftm.jl "GARBEL/GRCLAS classification".
#   * dftm_tmbchl / dftm_alloc_eggs + the full TMRANN-stream ordering — BIT-EXACT
#     (0 ULP): TMBCHL vs the pristine driver; the RANLARVA egg X7 in JCLAS2 order
#     (draws 1-78); and the DO-380 per-tree PRTOPK + K≥2 RANDOM continuation
#     (draws 79-98).  Test: test_dftm.jl "TMRANN stream".
#   * dftm_inscyc! (inscyc.f) cycle-forcing transform — VALIDATED (golden IY
#     schedule 1990 2000 2005 2010 2020 2030 2040, ISPOT/IFINT).
#       Test: test_dftm.jl "INSCYC cycle-forcing".
# =============================================================================
# The upper (regional, module S(0)) + lower (per tree-class, module S(1)) coupled
# G/F/Y state equations of Overton–Colbert–White, integrated over the FVS 5-year
# outbreak base period in three phases K(3)=1..3, ten occasions KP=0..9 each. The
# per-class % branch defoliation DPCENT(I,1)=Phase-II, DPCENT(I,2)=Phase-III feeds
# TMCOUP. A faithful line-by-line port of dftmod.f + its kernels (g0comp/z1comp/
# gfcomp/y0comp/y1comp/dfole8/redist/uv1/uv2). Float32 throughout.
#
# STATIC-LOCAL FIDELITY: FVS is compiled `-fno-automatic`, so three GFCOMP locals
# are STATIC (persist across the KP-occasion calls, zero-initialised at run start):
#   * G19TOT — reset when KP==0, accumulated over KP=1..6  (→ G1(19)).
#   * G17TOT — reset when KP==0 or KP==9, accumulated       (→ G1(9)).
#   * PHI    — assigned only when (G1(4)+G1(18))>0; otherwise it LEAKS its prior
#              value into G1(13)=X1(4)·(exp(10·G1(12)·PHI)−1). Carried across the
#              whole integration, initialised 0 (matches -fno-automatic zero-init).
#
# NaN-RESET GUARD (dftmod.f DO 6): after X1(IX)+=F1(IX), `IF (X1(IX).GE.0.0) …`
# is FALSE for NaN, so a NaN state is "RESET TO 0.0" exactly like a negative. An
# empty GF class (PROB 0 ⇒ Z3=FBIOMS=0) drives 0/0 NaNs at KP=8 (G1(1) has 2·Z1(2)
# =2·Z3=0 in a denominator) and a NaN DPCENT=100·(1−X6/Z3)=100·(1−0/0). Both are
# reproduced bit-exactly by feeding Z3=0 for that class; DPCENT there = NaN.
# =============================================================================

"""
    DftmInteg

Mutable working state of the DFTMOD integrator — the FVS `ICOND`/`GPASS`/`DFOL`/
`UPPER`/`LOWER`/`LIMITS` commons, plus the three persistent GFCOMP static locals.
`n` = IFIN (number of DFTM tree classes). Built by `dftm_integ` and advanced in
place; `dpcent[:,1]`/`dpcent[:,2]` hold the Phase-II/III % branch defoliation.
"""
mutable struct DftmInteg
    n::Int
    # ICOND (per class 1..n)
    iz6::Vector{Int}
    z4::Vector{Float32}; z5::Vector{Float32}
    z2::Vector{Float32}; z3::Vector{Float32}
    x5::Vector{Float32}; x6::Vector{Float32}; x7::Vector{Float32}
    g19::Vector{Float32}
    # GPASS
    g2::Vector{Float32}; g3::Vector{Float32}
    # DFOL
    dpcent::Matrix{Float32}; g19out::Matrix{Float32}
    # UPPER
    x0::Vector{Float32}; b0::Vector{Float32}; r0::Vector{Float32}
    # LOWER
    x1::Vector{Float32}; z1::Vector{Float32}; b1::Vector{Float32}; r1::Vector{Float32}
    g1::Vector{Float32}; f1::Vector{Float32}; y1::Vector{Float32}
    # LIMITS
    kk::Vector{Int}; kp::Int; ic::Vector{Int}; icount::Int
    # persistent GFCOMP static locals
    phi::Float32; g19tot::Float32; g17tot::Float32
end

"""
    dftm_integ(iz6, z2, z3, x5, x6, x7, z4, z5, b0, r0, b1) -> DftmInteg

Assemble the DFTMOD working state for `n = length(iz6)` classes from the ICOND
class arrays (IZ6 species 1/2, Z2 %new-foliage, Z3 FBIOMS, X5 new biomass, X6 old
biomass, X7 eggs, Z4 PROB, Z5) and the UPPER/LOWER coefficient arrays B0(66)/
R0(18)/B1(36). Inputs are copied (the integrator mutates X5/X6/X7/B1).
"""
function dftm_integ(iz6, z2, z3, x5, x6, x7, z4, z5,
                    b0::AbstractVector{Float32}, r0::AbstractVector{Float32},
                    b1::AbstractVector{Float32})
    n = length(iz6)
    DftmInteg(n,
        Int[Int(v) for v in iz6], Float32.(z4), Float32.(z5),
        Float32.(z2), Float32.(z3), Float32.(x5), Float32.(x6), Float32.(x7),
        zeros(Float32, n),                       # g19
        zeros(Float32, n), zeros(Float32, n),    # g2, g3
        zeros(Float32, n, 2), zeros(Float32, n, 2),
        zeros(Float32, 4), collect(Float32, b0), collect(Float32, r0),
        zeros(Float32, 4), zeros(Float32, 4), collect(Float32, b1), zeros(Float32, 18),
        zeros(Float32, 19), zeros(Float32, 4), zeros(Float32, 3),
        Int[0, 0, 0], 0, Int[0, 0, 0], 0,
        0.0f0, 0.0f0, 0.0f0)
end

# REDIST (redist.f): egg redistribution over the stand → X0(kp), G2(j).
@inline function _dftm_redist!(g::DftmInteg, kp::Int, inum::Int)
    sumegg = 0.0f0; tstem = 0.0f0
    @inbounds for j in 1:inum
        sumegg += g.x7[j] * g.z4[j] * g.z5[j]
        tstem  += g.z4[j] * g.z5[j]
    end
    g.x0[kp] = sumegg / tstem
    b062 = g.b0[62]
    @inbounds for j in 1:inum
        g.g2[j] = g.x7[j] + b062 * (g.x0[kp] - g.x7[j])
    end
    return nothing
end

# G0COMP (g0comp.f): upper-module G functions; no-op in phase 1.
@inline function _dftm_g0comp!(g::DftmInteg)
    g.kk[3] == g.kk[1] && return nothing         # K(3)==K(1)
    inum = g.ic[2] - g.ic[1] + 1
    kp = g.kk[3] - 1
    _dftm_redist!(g, kp, inum)
    @inbounds for j in 1:inum
        g.g3[j] = min((1.0f0 - g.z2[j] / 100.0f0) * g.z3[j], g.x6[j])   # AMIN1
    end
    kpp = g.kk[3] + 56
    @inbounds for i in 1:inum
        g.x6[i] = g.g3[i]
        g.x7[i] = (1.0f0 - g.b0[kpp]) * g.g2[i]
    end
    return nothing
end

# Z1COMP (z1comp.f): load the Z/X vectors + phase-specific B1/R1 for class ICOUNT.
@inline function _dftm_z1comp!(g::DftmInteg)
    c = g.icount
    k3 = g.kk[3]
    g.z1[3] = Float32(k3)
    ip = k3
    g.z1[1] = g.z2[c]; g.z1[2] = g.z3[c]
    g.x1[1] = g.x5[c]; g.x1[2] = g.x6[c]; g.x1[3] = g.x7[c]
    g.z1[4] = Float32(g.iz6[c]); g.x1[4] = 0.0f0
    g.b1[29] = g.z1[3]
    g.b1[34] = g.b0[ip + 48]
    g.b1[35] = g.b0[ip + 52]
    g.b1[36] = g.b0[ip + 62]
    izc = g.iz6[c]
    @inbounds for j in 1:6
        i1 = j + (ip - 1) * 6
        i2 = j + (ip + 3) * 6
        i3 = j + (izc - 1) * 6
        g.b1[j]      = g.r0[j + 12]
        g.r1[j]      = g.b0[i1]
        g.r1[j + 6]  = g.b0[i2]
        g.r1[j + 12] = g.r0[i3]
    end
    return nothing
end

# UV1 (uv1.f): lower-module upper-integral kernel.
@inline function _dftm_uv1(kp::Int, x1::Vector{Float32}, b1::Vector{Float32},
                           alpha::Float32, g1::Vector{Float32})::Float32
    g1[12] <= 0.000001f0 && return 0.0f0
    (kp == 0 || kp > 6) && return 0.0f0
    u = x1[3] * x1[4]
    i = kp + 6
    eg = fexp(g1[12])
    t = u
    t *= (b1[19] + b1[20] / g1[12])
    t *= (eg - 1.0f0)
    t *= 0.001f0
    t /= b1[21]
    t *= b1[i]
    t *= (1.0f0 - fpow(g1[6] * eg, alpha))
    t /= (1.0f0 - g1[6] * eg)
    return t
end

# UV2 (uv2.f): lower-module cross-integral kernel.
@inline function _dftm_uv2(g1::Vector{Float32}, kp::Int, x1::Vector{Float32},
                           b1::Vector{Float32}, alpha::Float32, eta::Float32)::Float32
    g1[12] <= 0.000001f0 && return 0.0f0
    (kp == 0 || kp > 6) && return 0.0f0
    u = x1[3] * x1[4]
    i = kp + 12
    (g1[7] == 0.0f0 && eta == 0.0f0) && return 0.0f0
    eg = fexp(g1[12])
    t = u
    t *= (b1[19] + b1[20] / g1[12])
    t *= (eg - 1.0f0)
    t *= 0.001f0
    t /= b1[21]
    t *= b1[i]
    t *= fpow(g1[6], alpha)
    t *= fexp(alpha * g1[12])
    t *= (1.0f0 - fpow(g1[6] * g1[7] * eg, eta))
    t /= (1.0f0 - g1[6] * g1[7] * eg)
    return t
end

# GFCOMP (gfcomp.f): the S(1) lower-module G/F kernel, one KP occasion.
function _dftm_gfcomp!(g::DftmInteg)
    kp = g.kp
    x1 = g.x1; z1 = g.z1; b1 = g.b1; r1 = g.r1; g1 = g.g1; f1 = g.f1
    inrange = (kp > 0 && kp <= 6)

    g1[6] = inrange ? (1.0f0 - r1[kp]) * (1.0f0 - r1[kp+6]) * (1.0f0 - b1[kp]) : 0.0f0
    g1[7] = inrange ? (1.0f0 - r1[kp+12]) : 0.0f0
    g1[12] = 0.0f0
    if kp >= 1 && kp < 4
        g1[12] = b1[22]
    elseif kp == 4
        g1[12] = b1[23]
    elseif kp > 4 && kp <= 6
        g1[12] = b1[24]
    end
    g1[14] = max(2.0f0 * x1[4] / b1[26] - 1.0f0, 0.0f0)   # AMAX1

    # G1(15): the alpha search (label 10/15/20)
    if !(kp == 0 || kp > 6) && !(x1[1] <= 0.0f0)
        for ii in 1:11
            alpha = Float32(11 - ii)
            g1[15] = alpha
            _dftm_uv1(kp, x1, b1, alpha, g1) < x1[1] && break   # GOTO 20
        end
    else
        g1[15] = 0.0f0
    end

    # G1(16) (label 20/30)
    g1[16] = 0.0f0
    if !(kp == 0 || kp > 6)
        alpha = min(g1[15] + 1.0f0, 10.0f0)
        x1[1] > 0.0f0 && (g1[16] = _dftm_uv1(kp, x1, b1, alpha, g1))
    end

    # G1(17) (label 30/910/915/920/40)
    if (x1[1] + x1[2]) <= 0.0f0 || (kp == 0 || kp > 6)
        g1[17] = 0.0f0
    else
        g1[17] = 10.0f0 - g1[15]
        alpha = g1[15]
        nn = trunc(Int, 10.0f0 - g1[15]) + 1          # N = IFIX(10-G1(15)); NN=N+1
        for ii in 1:nn
            eta = Float32(ii - 1)
            etapls = eta + 1.0f0
            if (_dftm_uv2(g1, kp, x1, b1, alpha, etapls) -
                (x1[1] - _dftm_uv1(kp, x1, b1, alpha, g1))) > x1[2]
                g1[17] = eta                            # GOTO 915
                break
            end
        end
    end

    # G1(18) (label 40/50)
    g1[18] = 0.0f0
    if !(kp == 0 || kp > 6)
        alpha = g1[15]
        eta = 10.0f0 - alpha
        g1[18] = _dftm_uv2(g1, kp, x1, b1, alpha, eta) -
                 (x1[1] - _dftm_uv1(kp, x1, b1, alpha, g1))
        g1[18] < 0.0f0 && (g1[18] = 0.0f0)
    end

    # G1(19) via the STATIC G19TOT (reset at KP==0)
    kp == 0 && (g.g19tot = 0.0f0)
    inrange && (g.g19tot += (10.0f0 - (g1[15] + g1[17])))
    g1[19] = g.g19tot

    g1[1] = 0.0f0
    if kp == 8
        g1[1] = (z1[2] * z1[1] / 100.0f0) *
                ((x1[1] + x1[2] + z1[2]) / (2.0f0 * z1[2]) - g1[19] * b1[27])
    end
    g1[3] = kp == 8 ? x1[1] : 0.0f0
    g1[4] = inrange ? min(g1[16], x1[1]) : 0.0f0
    g1[5] = (kp >= 1 && kp <= 6) ? min(g1[18], x1[2]) : 0.0f0

    g1[8] = 0.0f0
    if !(kp == 0 || kp > 6)
        g1[8] = fpow(g1[6], 10.0f0) - 1.0f0
        if g1[15] != 10.0f0 && g1[7] != 0.0f0
            g1[8] = fpow(g1[6], 10.0f0) * fpow(g1[7], 10.0f0 - g1[15]) - 1.0f0
        end
        if g1[7] == 0.0f0 && g1[15] != 10.0f0
            g1[8] = -1.0f0
        end
    end

    # G1(9) via the STATIC G17TOT (reset at KP==0 or KP==9)
    (kp == 0 || kp == 9) && (g.g17tot = 0.0f0)
    g.g17tot += g1[17]
    g1[9] = g.g17tot

    g1[10] = 0.0f0
    kp == 0 && (g1[10] = -b1[36])
    kp == 5 && (g1[10] = -(1.0f0 + g1[8]) * b1[30])
    kp == 7 && (g1[10] = -b1[34])
    kp == 8 && (g1[10] = (b1[35] * g1[14] * (1.0f0 - b1[28] * g1[9]) - 1.0f0))

    g1[11] = (g1[8] + g1[10]) * x1[3]

    g1[13] = kp == 0 ? b1[25] : 0.0f0
    if (g1[4] + g1[18]) > 0.0f0
        g.phi = (g1[4] + g1[5]) / (g1[4] + g1[18])           # STATIC PHI (else leaks)
    end
    (x1[3] <= 0.0f0 || (x1[1] + x1[2]) <= 0.0f0) && (g1[12] = 0.0f0)
    inrange && (g1[13] = x1[4] * (fexp(10.0f0 * g1[12] * g.phi) - 1.0f0))

    f1[1] = g1[1] - g1[4] - g1[3]
    f1[2] = g1[3] - g1[5]
    f1[3] = g1[11]
    f1[4] = g1[13]
    return nothing
end

# Y1COMP (y1comp.f): write the S(1) states back to the class arrays.
@inline function _dftm_y1comp!(g::DftmInteg)
    c = g.icount
    g.y1[1] = g.x1[1]; g.y1[2] = g.x1[2]; g.y1[3] = g.x1[3]
    g.x5[c] = g.y1[1]; g.x6[c] = g.y1[2]; g.x7[c] = g.y1[3]
    g.g19[c] = g.g1[19]
    return nothing
end

# Y0COMP (y0comp.f): final S(0) redistribution (output X0(4) unused downstream).
@inline function _dftm_y0comp!(g::DftmInteg)
    inum = g.ic[2] - g.ic[1] + 1
    _dftm_redist!(g, 4, inum)
    return nothing
end

# DFOLE8 (dfole8.f): fill DPCENT(:,II) = 100·(1 − X6/Z3) at end of phase II/III.
@inline function _dftm_dfole8!(g::DftmInteg)
    ii = g.kk[3] - 1
    @inbounds for i in 1:g.icount
        g.g19out[i, ii] = g.g19[i]
        g.dpcent[i, ii] = 100.0f0 * (1.0f0 - g.x6[i] / g.z3[i])
    end
    return nothing
end

"""
    dftmod!(g::DftmInteg) -> g

FVS `DFTMOD(1, IFIN)`: run the full three-phase, ten-occasion integration over all
`g.n` tree classes, filling `g.dpcent`. Mirrors dftmod.f exactly (G0COMP per phase,
the Z1COMP→10×GFCOMP→Y1COMP class loop with the DO-6 NaN/negative reset, DFOLE8 at
the end of phases 2 & 3, and Y0COMP). `g.b0[57]` is set to ICOUNT as the Fortran does.
"""
function dftmod!(g::DftmInteg; tr::Union{Nothing,Function} = nothing)
    g.kk[1] = 1; g.kk[2] = 3
    g.ic[1] = 1; g.ic[2] = g.n
    g.icount = g.ic[2] - g.ic[1] + 1
    g.b0[57] = Float32(g.icount)          # B0(57)=ICOUNT (redistribution-suppression slot)
    @inbounds for i in 1:g.n
        g.dpcent[i, 1] = 0.0f0; g.dpcent[i, 2] = 0.0f0
    end
    k1 = g.kk[1]; k2 = g.kk[2]; ic1 = g.ic[1]; ic2 = g.ic[2]
    for k3 in k1:k2
        g.kk[3] = k3
        _dftm_g0comp!(g)
        for ic3 in ic1:ic2
            g.ic[3] = ic3
            g.icount = ic3 - ic1 + 1
            _dftm_z1comp!(g)
            for i in 1:10
                g.kp = i - 1
                _dftm_gfcomp!(g)
                @inbounds for ix in 1:4
                    g.x1[ix] = g.x1[ix] + g.f1[ix]
                    g.x1[ix] >= 0.0f0 && continue
                    tr === nothing || tr(ix, g.x1[ix], i, ic3, k3)
                    g.x1[ix] = 0.0f0                          # NaN or negative → RESET TO 0.0
                end
            end
            _dftm_y1comp!(g)
        end
        (k3 == 2 || k3 == 3) && _dftm_dfole8!(g)
    end
    _dftm_y0comp!(g)
    return g
end

# =============================================================================
# TMCOUP damage (tmcoup.f) — % branch defoliation → tree defoliation class →
# diameter-growth loss, height-growth loss, top-kill, and mortality.
# =============================================================================
# AMORT(14,9): rows = the 14 tree-defoliation classes (1–7 DF, 8–14 GF), columns
# 1=primary-mortality %, 2=secondary-mortality %, 3=top-kill probability test,
# 5–9=cumulative top-kill-class probabilities. Transcribed COLUMN-MAJOR from the
# tmcoup.f DATA statement. RGLOSS(14) = the static per-class diameter-growth-loss
# fractions. TKBOT/TKTOP = the top-kill-class crown thresholds.
const DFTM_AMORT = permutedims(reshape(Float32[
    # col1 primary mortality
    0.0,0.0,0.0090,0.0280,0.1730,0.4770,0.9230, 0.0,0.0,0.0090,0.0280,0.1730,0.4770,0.9230,
    # col2 secondary mortality
    0.0760,0.0760,0.0760,0.1075,0.1999,0.1144,0.0168, 0.0442,0.0428,0.0452,0.0587,0.0926,0.0778,0.0114,
    # col3 top-kill probability test
    0.1158,0.2081,0.4163,0.4820,0.2888,0.2005,0.0295, 0.0559,0.1271,0.2703,0.3838,0.3441,0.2149,0.0316,
    # col4 (unused)
    0.7570,0.6562,0.4736,0.3825,0.3383,0.2081,0.0306, 0.9000,0.8301,0.6755,0.5295,0.3903,0.2303,0.0339,
    # col5..9 cumulative top-kill class probabilities
    0.0694,0.1360,0.1800,0.2376,0.1376,0.1532,0.0226, 0.0341,0.0877,0.1332,0.1733,0.1933,0.0963,0.0142,
    0.0464,0.0696,0.2125,0.1606,0.0599,0.0384,0.0057, 0.0123,0.0293,0.0891,0.1021,0.0587,0.0401,0.0059,
    0.0,0.0,0.0,0.0,0.0,0.0,0.0, 0.0039,0.0078,0.0317,0.0434,0.0225,0.0274,0.0040,
    0.0,0.0,0.0238,0.0838,0.0775,0.0,0.0, 0.0038,0.0019,0.0122,0.0479,0.0157,0.0,0.0,
    0.0,0.0026,0.0,0.0,0.0138,0.0089,0.0013, 0.0018,0.0005,0.0040,0.0172,0.0539,0.0511,0.0075,
], 14, 9), (1, 2))   # → DFTM_AMORT[itab, col]
const DFTM_RGLOSS = Float32[0.846,0.716,0.648,0.610,0.569,0.388,0.388,
                            0.785,0.693,0.628,0.596,0.559,0.455,0.455]
const DFTM_TKBOT = Float32[0.0, 0.0, 0.10, 0.25, 0.50]
const DFTM_TKTOP = Float32[0.0, 0.10, 0.25, 0.50, 0.99]
# The crown-defoliation equation parameters (tmcoup.f P1/P2/P3).
const DFTM_P1 = -22.579678f0
const DFTM_P2 = -22.996253f0
const DFTM_P3 = -598181961.0f0

"""
    dftm_tree_defol(dpmax, g19max, iz6) -> (t, itab)

FVS `TMCOUP` percent-total-tree-defoliation `T` and AMORT-row index `ITAB` for a
tree class. `T` from the maximum food-shortage days `g19max` (≥5 ⇒ 100%; >0.001 ⇒
linear) else the crown-defoliation logistic in the max branch defoliation `dpmax`.
`ITAB` bins T (1–7), +7 for grand fir (`iz6==2`). A NaN `dpmax` still yields a
finite ITAB via the G19 branch (the empty class ⇒ G19MAX>0 ⇒ T=100 ⇒ ITAB 7/14).
"""
@inline function dftm_tree_defol(dpmax::Float32, g19max::Float32, iz6::Integer)
    local t::Float32
    if g19max > 0.001f0
        t = 97.7911f0 + (g19max / 5.0f0) * 2.2089f0
        g19max >= 5.0f0 && (t = 100.0f0)
    else
        t = (DFTM_P1 / (DFTM_P2 + DFTM_P3 * fexp(DFTM_P1 * dpmax / 100.0f0))) * 100.0f0
    end
    itab = 1
    (t > 15.0f0 && t <= 35.0f0) && (itab = 2)
    (t > 35.0f0 && t <= 65.0f0) && (itab = 3)
    (t > 65.0f0 && t <= 85.0f0) && (itab = 4)
    (t > 85.0f0 && t <= 95.0f0) && (itab = 5)
    (t > 95.0f0 && t <= 99.5f0) && (itab = 6)
    t > 99.5f0 && (itab = 7)
    iz6 == 2 && (itab += 7)
    return (t, itab)
end

"""
    dftm_mortality(itab, dpmax, prob, wk2_bg) -> wk2

FVS `TMCOUP` DO-320 mortality: `PRMORT = AMORT(ITAB,1)+AMORT(ITAB,2)`, floored at the
normal rate `PRNORM = WK2/PROB`; for the lightest classes (ITAB 1 or 8) interpolated
back toward PRNORM by `(1 − DPMAX/68.03)`. Returns the DFTM mortality `WK2 = PROB·PRMORT`.
Deterministic (no RNG). `wk2_bg` is the pre-DFTM background periodic mortality.
"""
@inline function dftm_mortality(itab::Int, dpmax::Float32, prob::Float32, wk2_bg::Float32)::Float32
    prmort = DFTM_AMORT[itab, 1] + DFTM_AMORT[itab, 2]
    prnorm = wk2_bg / prob
    prmort < prnorm && (prmort = prnorm)
    if itab == 1 || itab == 8
        delta = (prmort - prnorm) * (1.0f0 - (dpmax / 68.03f0))
        delta >= 0.0f0 && (prmort = prmort - delta)
    end
    return prob * prmort
end

"""
    dftm_dgloss(itab, dg) -> (dg_new, dgloss)

FVS `TMCOUP` diameter-growth loss: `DGLOSS = DG·(1 − RGLOSS(ITAB))` capped at `DG`;
`DG_new = DG − DGLOSS`. Deterministic (no RNG).
"""
@inline function dftm_dgloss(itab::Int, dg::Float32)::NTuple{2,Float32}
    dgloss = dg * (1.0f0 - DFTM_RGLOSS[itab])
    dgloss > dg && (dgloss = dg)
    return (dg - dgloss, dgloss)
end

"""
    dftm_htgloss_notopkill(dpmax, htg, fint) -> (htg_new, htgloss)

FVS `TMCOUP` height-growth loss on the NO-top-kill branch: `HTGLOS = HTG·DPMAX/100·(1/FINT)`;
`HTG_new = HTG − HTGLOS` (then floored at 0 by the caller). Deterministic. The top-kill
branch (`PRTOPK < AMORT(ITAB,3)`) is stochastic — one `TMRANN` draw per tree — and is NOT
covered here; the caller applies it when the RNG stream is threaded through.
"""
@inline function dftm_htgloss_notopkill(dpmax::Float32, htg::Float32, fint::Float32)::NTuple{2,Float32}
    htgloss = htg * dpmax / 100.0f0 * (1.0f0 / fint)
    return (htg - htgloss, htgloss)
end

# -----------------------------------------------------------------------------
# TMBCHL (tmbchl.f) — Batchelor composite-rejection normal draw over TMRANN.
# -----------------------------------------------------------------------------
"""
    dftm_tmbchl!(d, xbar, stdev) -> Float32

FVS `TMBCHL(XBAR,STDEV)`: a normal random variate from N(XBAR,STDEV) by the
Batchelor composite-rejection method, consuming three `TMRANN` uniforms per
attempt (`U`, `R1`, `R2`) and redrawing all three on rejection (`Y = −ln(R1) ≤ Z`).
`U ≤ 2/3` uses the uniform branch (`X = 1.5U`, no transcendental in the returned
value); `U > 2/3` the negative-exponential branch. The sign is `sign(0.5 − R2)`.
Float32 throughout to mirror the REAL Fortran; drives the RANLARVA egg allocation
(and, when reached, the between-outbreak larval-density draws) off the DFTM stream.
"""
function dftm_tmbchl!(d::DftmState, xbar::Float32, stdev::Float32)::Float32
    @inbounds while true
        u  = dftm_rand!(d)
        r1 = dftm_rand!(d)
        r2 = dftm_rand!(d)
        local x::Float32, z::Float32
        if u <= (2.0f0 / 3.0f0)
            x = 1.5f0 * u
            z = 0.5f0 * x * x
        else
            x = 1.0f0 - 0.5f0 * flog(3.0f0 * u - 2.0f0)   # ALOG
            z = 0.5f0 * (x - 2.0f0)^2
        end
        y = -flog(r1)                                     # −ALOG(R1)
        y <= z && continue                               # reject → GOTO 10 (redraw all three)
        a = 0.5f0 - r2
        signx = a / abs(a)                               # +1 if R2<0.5, −1 if R2>0.5
        x = x * signx
        return x * stdev + xbar
    end
end

"""
    dftm_alloc_eggs!(d, iz6, jclas2, dfmean, dfsd, gfmean, gfsd) -> x7

FVS `TMCOUP` DO-170 RANLARVA egg allocation (`IEGTYP==1`): in the `JCLAS2`
(descending-DBH) class order, draw `TMBCHL(DFMEAN,DFREGG(2))` for Douglas-fir
classes (`IZ6==1`) and `TMBCHL(GFMEAN,GFREGG(2))` for grand-fir classes,
flooring negatives at 0, and store the result at the class index `I=JCLAS2(II)`.
Returns the per-class egg vector `X7`. Threads the DFTM `TMRANN` stream through `d`.
"""
function dftm_alloc_eggs!(d::DftmState, iz6::AbstractVector{<:Integer},
                          jclas2::AbstractVector{<:Integer}, dfmean::Float32, dfsd::Float32,
                          gfmean::Float32, gfsd::Float32)
    n = length(iz6)
    x7 = zeros(Float32, n)
    @inbounds for ii in 1:n
        i = Int(jclas2[ii])
        if iz6[i] == 1
            x7[i] = dftm_tmbchl!(d, dfmean, dfsd)
        else
            x7[i] = dftm_tmbchl!(d, gfmean, gfsd)
        end
        x7[i] < 0.0f0 && (x7[i] = 0.0f0)
    end
    return x7
end

"""
    dftm_topkill!(d, itab, dpmax, ht, htg, icr, normht, itrunc, fint)
        -> (ht_new, htg_new, icr_new, normht_new, itrunc_new, jtrunk, pckill, tkill, htgloss)

FVS `TMCOUP` DO-380 per-tree height/top-kill damage. Draws `PRTOPK` (one TMRANN);
if `PRTOPK < AMORT(ITAB,3)` and `DPMAX > 0.0001`, a top-kill occurs: the cumulative
`AMORT(ITAB,5..9)` picks the top-kill class `K` — `K==1` kills one year of leader
growth (`HTGLOS = HTG/FINT`); `K>1` draws a second uniform `RANDOM`, computes
`PCKILL = TKBOT(K)+RANDOM·(TKTOP(K)−TKBOT(K))`, truncates the crown (setting
`NORMHT`/`ITRUNC` when `JTRUNK==1`), and lowers `HT`/`HTG`. Otherwise the no-top-kill
reduction `HTGLOS = HTG·DPMAX/100/FINT` applies. Threads the TMRANN stream through `d`.
`icr`/`normht`/`itrunc` are the tree's pre-damage crown-ratio %/NORMHT/ITRUNC. Returns
the updated geometry (HTG floored at 0 by the caller as in the Fortran).
"""
function dftm_topkill!(d::DftmState, itab::Int, dpmax::Float32, ht::Float32, htg::Float32,
                       icr::Int, normht::Int, itrunc::Int, fint::Float32)
    icri = icr < 0 ? -icr : icr
    cbase = ht * Float32(100 - icri) / 100.0f0
    crown = ht - cbase
    jtrunk = 0; pckill = 0.0f0; tkill = 0.0f0; htgloss = 0.0f0
    prtopk = dftm_rand!(d)
    if prtopk < DFTM_AMORT[itab, 3] && dpmax > 0.0001f0
        prsum = 0.0f0
        for k in 1:5
            prsum += DFTM_AMORT[itab, 4 + k]
            if prtopk <= prsum
                if k == 1
                    htgloss = htg * (1.0f0 / fint)
                    htg = htg - htgloss
                else
                    random = dftm_rand!(d)
                    pckill = DFTM_TKBOT[k] + random * (DFTM_TKTOP[k] - DFTM_TKBOT[k])
                    htgloss = crown * pckill
                    tkill = htgloss
                    htrunc = ht - htgloss
                    jtrunk = 0
                    (htgloss > 5.0f0 && ht > 20.0f0) && (jtrunk = 1)
                    (Float32(itrunc) / 100.0f0 < htrunc && itrunc > 0) && (jtrunk = 0)
                    if jtrunk == 1
                        normht = trunc(Int, ht * 100.0f0 + 0.5f0)     # IFIX(HT*100+0.5)
                        itrunc = trunc(Int, htrunc * 100.0f0 + 0.5f0)
                    end
                    ht = htrunc
                    htg = htg - htgloss
                end
                break
            end
        end
    else
        htgloss = htg * dpmax / 100.0f0 * (1.0f0 / fint)
        htg = htg - htgloss
    end
    return (ht, htg, icri, normht, itrunc, jtrunk, pckill, tkill, htgloss)
end

# =============================================================================
# The outbreaks in the projection: TMOPS / TMSCHD before it, DFTMGO + TMBMAS in GRINCR, TMCOUP in GRADD (called from insects.jl).
# Checked against the Fortran of docs/patches/insects_dftm.patch: stock FVS stops or reads unset values in this model
# (docs/FVS_SOURCE_BUGS.md, "Insect models"). The reports are in src/io/report_dftm.jl.
# =============================================================================
const DFTM_TMBASE = 5                     # years the model describes

"INSCYC (inscyc.f) on this stand's IY and NCYC: a cycle boundary `ibound` years after cycle `ifrom` (1-based) starts. Returns ISPOT."
function _dftm_insert_cycle!(s::StandState, ifrom::Int, ibound::Int; inrun::Bool)
    c = s.control
    iy = vcat(Int.(c.cycle_year), 0, 0); ncyc = Int(c.ncycle_eff)
    d = s.dftm; db = d.tmdebu && rpt_on(s); inscyc5(n) = rpt(s, "(/,' INSCYC:IY= ',20I6,/,6X,21I6)", iy[1:n]...)
    db && inscyc5(ncyc + 1)
    (nc, _, ispot) = dftm_inscyc!(iy, ncyc, 0, ifrom, ibound)
    if db                                                              # inscyc.f:137: IFINT is the new one only in the run
        k = Int(c.cycle) + 1
        rpt(s, "(' INSCYC: BEFORE RETURN:',/,' IFROM    IBOUND     ISPOT     LCHFNT     ICYC     NCYC      IFINT     LMORE',/,I5,2I10,L10,3I10,L10)",
            ifrom, ibound, ispot, inrun, inrun ? k : 0, nc, inrun ? iy[k+1] - iy[k] : inventory_ifint(s), !inrun)
        inscyc5(nc + 1)
    end
    nc > MAXCYC && (errgro!(s, 19); return 0)
    if inrun
        set_cycles!(s, iy, nc)
    else
        c.cycle_year .= iy[1:MAXCY1]; c.ncycle_eff = nc
    end
    return ispot
end

"""
    dftm_ops!(s)

TMOPS (dftmin.f) after the keywords: TMSCHD (tmschd.f) makes sure a cycle starts within 2 years of each MANSCHED year, or draws the
regional outbreaks of RANSCHED; then the option table. The outbreak activities are kept as OPEXPN leaves them, (year, code, done).
"""
function dftm_ops!(s::StandState)
    d = s.dftm
    (d === nothing || !d.active) && return
    c = s.control; years = Int[y for y in d.dated]; sort!(years)       # TMYRS, IQRSRT
    acts = Tuple{Int,Int}[(Int(y), 810) for y in d.mansched_years]
    invyr = Int(c.cycle_year[1]); last = Int(c.cycle_year[Int(c.ncycle_eff)+1]); i1 = 1; ipast = Int(d.tmpast); m = 0
    n0 = Int(c.ncycle_eff)
    while true
        iylast = Int(c.ncycle_eff) + 1
        if d.itmsch == 1
            m += 1; m > length(years) && break
            next = years[m]
        else
            nyr = 0
            while !(dftm_rand!(d) <= d.tmevnt); nyr += 1; nyr < 300 || break; end
            nyr < 300 || (rpt(s, "(//,'***** WARNING:  TUSSOCK MOTH EVENT PROBABILITY EQUALS:',E13.7,'.  NO OUTBREAKS SCHEDULED.')", d.tmevnt); break)
            next = ipast + Int(d.tmwait) + nyr
        end
        next >= last - 2 && break
        next < invyr && (next = invyr)
        ipast = next
        iyi = 0; idiff = 9999
        for i in i1:iylast
            abs(Int(c.cycle_year[i]) - next) > abs(idiff) && continue
            idiff = next - Int(c.cycle_year[i]); iyi = i
        end
        if abs(idiff) > 2                                              # no cycle starts near it: insert one
            iyi >= 40 && break
            if idiff < 0
                ibound = Int(c.cycle_year[iyi]) - Int(c.cycle_year[iyi-1]) - DFTM_TMBASE
                -idiff > DFTM_TMBASE + 2 && (ibound = Int(c.cycle_year[iyi]) - Int(c.cycle_year[iyi-1]) + idiff)
                iyi -= 1
            else
                ibound = idiff
                abs(Int(c.cycle_year[iyi+1]) - next - DFTM_TMBASE) <= 2 && (ibound = Int(c.cycle_year[iyi+1]) - DFTM_TMBASE - Int(c.cycle_year[iyi]))
            end
            iyi = _dftm_insert_cycle!(s, iyi, ibound; inrun = false)
            iyi <= 0 && break
        end
        d.itmsch == 1 && continue
        op_new!(s, next, 811); push!(acts, (next, 811))
        i1 = iyi
    end
    Int(c.ncycle_eff) == n0 || (c.iy_expn = vcat(c.cycle_year, c.ncycle_eff))          # (kept as they are: build_cycle_schedule!)
    ncyc = Int(c.ncycle_eff)
    dated = Tuple{Int,Int,Bool}[(expn_date(c, y), code, false) for (y, code) in acts if y > 0]
    for ic in 1:ncyc, (y, code) in acts; y <= 0 && push!(dated, (Int(c.cycle_year[ic]), code, false)); end
    d.acts = sort!(dated; by = first, alg = MergeSort)
    dftm_option_table!(s, d)
    return
end

"TMOTPR (tmotpr.f) for the stand `s`; its DEBUG lines go to the report of `o`."
function _dftm_stand_prob(s::StandState, d::DftmState, o::StandState = s)::Float32
    p = s.plot; idf = Int(d.idfcod); igf = Int(d.igfcod); t = s.trees; db = d.tmdebu && rpt_on(o)
    if d.iprbmt == 1
        isempty(_dftm_go_records(s, idf)) && return 0f0
        if db                                                          # tmotpr.f:90
            a = mpb_lp_ccf(s, idf); b = mpb_lp_ccf(s, igf); r = p.relative_density
            rpt(o, "(//,' SUBROUTINE TMOTPR:  ELEV     SLOPE     ASPECT    TOPO      HOST      AVCRDI    TPROB     RELDEN   RELDSP(DF)RELDSP(GF)'" *
                   ",/,T17,10F10.4)", p.elevation, p.slope, p.aspect, d.topo, ((a + b) / r) * 100f0,
                2f0 * sqrt((435.6f0 * (r / s.density.tprob)) / 3.141593f0), s.density.tprob, r, a, b)
        end
        return dftm_otpr(1, d.topo, d.tmashd; elev = p.elevation, slope = p.slope, aspect = p.aspect, relden = p.relative_density,
                         reldsp3 = mpb_lp_ccf(s, idf), reldsp4 = mpb_lp_ccf(s, igf), tprob = s.density.tprob)
    end
    p.basal_area <= 0f0 && return 0f0
    pgfba = 0f0
    for i in _dftm_go_records(s, igf); pgfba = pgfba + 0.005454154f0 * t.dbh[i]^2 * t.tpa[i]; end
    pr = dftm_otpr(d.iprbmt, d.topo, d.tmashd; ba = p.basal_area, pgfba = pgfba / p.basal_area)
    db && rpt(o, "(//,' SUBROUTINE TMOTPR:  PROTBK   IPRBMT    TOPO      TMASHD    PGFBA     BA',/,T17,F10.4,I10,4F10.4)", pr, d.iprbmt,
              d.topo, d.tmashd, pgfba / p.basal_area, p.basal_area)
    return pr
end

# DFTMGO comes after COMCUP (grincr.f:391), which `grow_cycle!` runs later: the records that COMCUP will delete do not count.
_dftm_go_records(s::StandState, sp::Int) = filter!(i -> s.trees.tpa[i] > 1f-5, insect_sp_records(s, sp))

"""
    _dftm_comcup(s) -> StandState

The stand as DFTMGO sees it (grincr.f:391, 415): COMCUP has deleted the records of 1E-5 trees or less, carried out COMPRESS and, if it did
either, computed the density again. `grow_cycle!` does this later, so it is done here on a copy; `s` itself when COMCUP changes nothing.
"""
function _dftm_comcup(s::StandState)
    t = s.trees; del = any(<=(1f-5), view(t.tpa, 1:Int(t.n)))
    due = any(a -> a.icflag == Int32(250) && act_due(s, a.year) && unsafe_trunc(Int, a.params[1]) < Int(t.n), s.control.schedule)
    (del || due) || return s
    q = deepcopy(s); q.control.ev_x.mrep = nothing; q.svs = nothing
    comcup!(q.trees); apply_compress!(q); compute_density!(q)
    return q
end

"""
    dftm_go!(s)

DFTMGO (dftmgo.f), after the cuts of the cycle (called by `write_sum_file`, which then takes over the new cycle years): is there a tussock moth outbreak in this cycle? If so the cycle becomes `TMBASE` years long: INSCYC adds a boundary, or
shorter cycles are cancelled.
"""
function dftm_go!(s::StandState)
    d = s.dftm; d.cyc_go = false
    c = s.control; icyc = Int(c.cycle) + 1; iy = Int(c.cycle_year[icyc])
    species_sort!(s)
    db = d.tmdebu; db && rptl(s, "*** IN SUBROUTINE DFTMGO ")
    q = _dftm_comcup(s); prob = _dftm_stand_prob(q, d, s)
    k = something(findfirst(a -> !a[3] && a[2] == 810 && iy - 2 <= a[1] <= iy + 2, d.acts),
                  findfirst(a -> !a[3] && a[2] == 811 && iy - 2 <= a[1] <= iy + 2, d.acts), 0)          # OPGET2
    prob = prob * d.prbscl
    d.tmprb[icyc] = prob
    k == 0 && return db ? rptl(s, "*** LEAVING SUBROUTINE DFTMGO;  NO OUTBREAK SCHEDULED") : nothing
    (idt, code, _) = d.acts[k]
    d.tmyrs[icyc] = idt
    done(year) = (d.acts[k] = (idt, code, true); op_dated!(s, code, idt, (), year); nothing)
    if (d.itmeth == 2 && prob <= 0.5f0) || (d.itmeth == 3 && dftm_rand!(d) >= prob)
        db && rptl(s, "*** LEAVING SUBROUTINE DFTMGO")
        return done(-1)
    end
    count(sp) = (r = _dftm_go_records(q, sp); (length(r), foldl((x, i) -> x + q.trees.tpa[i], r; init = 0f0)))
    (idf, cntdf) = d.ldf ? count(Int(d.idfcod)) : (0, 0f0)
    d.ldf && (d.ldf = idf >= 1 && d.nclas[1] > 0 && cntdf >= 0.01f0)
    (igf, cntgf) = d.lgf ? count(Int(d.igfcod)) : (0, 0f0)
    d.lgf && (d.lgf = igf >= 1 && d.nclas[2] > 0 && cntgf >= 0.01f0)
    d.naclas = (d.ldf ? min(idf, Int(d.nclas[1])) : 0, d.lgf ? min(igf, Int(d.nclas[2])) : 0)
    d.cnt = (cntdf, cntgf)
    go = d.ldf || d.lgf
    if !go || db
        go || _dftm_w(s, d, "(/,'***** WARNING:  A REQUESTED OR PREDICTED TUSSOCK MOTH OUTBREAK CAN NOT BE SIMULATED.')")
        _dftm_w(s, d, "(/,'DUMP OF CONTROLING VARIABLES:',//,T14,'TREES/ACRE  NUMBER OF TREE  NUMBER OF CLASSES      T=GO',/,T29," *
                "'RECORDS      ACTUAL    REQUESTED    F=NO GO',//' DOUGLAS FIR:',T13,F10.3,I11,2I13,L8,//,' GRAND FIR:',T13,F10.3,I11,2I13,L8)",
                cntdf, idf, d.naclas[1], d.nclas[1], d.ldf, cntgf, igf, d.naclas[2], d.nclas[2], d.lgf)
        go || (_dftm_go_end(s, d, false); return done(-1))
    end
    d.tmwork[icyc] = true; d.cyc_go = true
    done(iy)
    ifint = Int(c.cycle_year[icyc+1]) - iy
    (d.itmsch == 1 && abs(ifint - DFTM_TMBASE) <= 1) && return _dftm_go_end(s, d, true)
    ispot = _dftm_insert_cycle!(s, icyc, DFTM_TMBASE; inrun = true)
    ispot == 0 || _dftm_w(s, d, "(/'***** WARNING:  TO INSURE A',I2,' YEAR TUSSOCK MOTH CYCLE LENGTH A CYCLE WAS INSERTED AT YEAR',I5,'.')",
                          DFTM_TMBASE, c.cycle_year[ispot])
    while Int(c.cycle_year[icyc+1]) - iy < DFTM_TMBASE
        _dftm_w(s, d, "(/'***** WARNING:  TO INSURE A',I2,' YEAR TUSSOCK MOTH CYCLE LENGTH, THE CYCLE SCHEDULED TO BEGIN IN',I5,' WAS CANCELED.')",
                DFTM_TMBASE, c.cycle_year[icyc+1])
        y = vcat(Int.(c.cycle_year), 0); deleteat!(y, icyc + 1)
        set_cycles!(s, y, Int(c.ncycle_eff) - 1)
    end
    return _dftm_go_end(s, d, true)
end
"The last DEBUG lines of DFTMGO (dftmgo.f:255)."
function _dftm_go_end(s, d::DftmState, go::Bool)
    d.tmdebu || return
    rpt(s, "(/,'T=SIMULATION WILL GO; F=NO GO   \" ',L1,' \"')", go); rptl(s, "*** LEAVING SUBROUTINE DFTMGO")
    return
end

"""
    dftm_biomass!(s, ltrip)

TMBMAS (tmbmas.f): foliage biomass and percent new foliage of the nominal branch, FBIOMS and PCNEWF, for each host record and — before the
list is tripled — its two copies. `t.wk1` is DG(I) as DGDRIV finds it.
"""
function dftm_biomass!(s::StandState, ltrip::Bool)
    d = s.dftm; t = s.trees; p = s.plot; n = Int(t.n); c = s.control
    d.naclas = (min(d.naclas[1], length(insect_sp_records(s, Int(d.idfcod)))), min(d.naclas[2], length(insect_sp_records(s, Int(d.igfcod)))))
    fb = d.fbioms = zeros(Float32, ltrip ? 3n : n); pn = d.pcnewf = zeros(Float32, length(fb))
    cyc = Int(c.cycle)
    scaldg = 10.0f0 / Float32(cyc > 0 ? c.cycle_year[cyc+1] - c.cycle_year[cyc] : inventory_ifint(s))
    copies = ltrip ? 3 : 1; m = Int(d.ibmtyp); tprob = m == 2 ? s.density.tprob : 0f0
    dftm_dump_head!(s, d, m, n)
    for (on, sp, df) in ((d.ldf, Int(d.idfcod), true), (d.lgf, Int(d.igfcod), false))
        on || continue
        ipt = insect_sp_records(s, sp)
        m == 4 && rdpsrt!(length(ipt), t.dbh, ipt, false)
        i0 = Int(c.sp_count_tab[sp, 1]) - 1
        (blo, bhi, plo, phi) = df ? (91f0, 400f0, 11f0, 42f0) : (125f0, 400f0, 15f0, 47f0)
        for (k, ik) in enumerate(ipt), j in 1:copies
            is = j == 1 ? ik : n + 2ik + j - 3
            if m == 1
                (fm, pm) = df ? (d.dffbio, d.dfpnew) : (d.gffbio, d.gfpnew)
                pn[is] = dftm_tmbchl!(d, pm[1], pm[2]); fb[is] = dftm_tmbchl!(d, fm[1], fm[2])
                dftm_dump_row!(s, d, i0 + k, is, ik, 0f0, 0f0)
                continue
            elseif m == 2
                cr = Float32(t.crown_pct[ik]) / 100.0f0; dgi = t.wk1[ik] * scaldg
                (fb[is], pn[is]) = (df ? dftm_bmas2_df : dftm_bmas2_gf)(p.slope, p.aspect, p.basal_area, tprob, p.relative_density,
                                                                       t.dbh[ik], t.height[ik], dgi, cr, t.crown_ratio[ik])
                d.tmdtre && _dftm_w(s, d, "(2I5,F7.3,11F10.3,I3)", i0 + k, is, p.slope, p.aspect, p.basal_area, tprob, p.relative_density, t.dbh[ik],
                                    t.height[ik], t.wk1[ik], cr, t.crown_ratio[ik], fb[is], pn[is], t.species[ik])
                continue
            end
            ferr = m == 4 ? dftm_tmbchl!(d, 0f0, df ? 56.885f0 : 57.590f0) : 0f0
            perr = m == 4 ? dftm_tmbchl!(d, 0f0, df ? 10.970f0 : 7.229f0) : 0f0
            pct = t.crown_ratio[ik]                                    # PCT, the basal area percentile
            f = df ? 154.3661f0 + 1.3706f0 * pct + ferr : 174.7162f0 + 1.3794f0 * pct + ferr
            q = df ? 100.0f0 * (0.168298f0 + 0.002634f0 * pct) + perr : 100.0f0 * (0.324830f0 + 0.000723f0 * pct) + perr
            fb[is] = f > bhi ? bhi : f < blo ? blo : f; pn[is] = q > phi ? phi : q < plo ? plo : q
            dftm_dump_row!(s, d, i0 + k, is, ik, ferr, perr)
        end
    end
    return
end

"""
    dftm_cup!(s, prob, wk2, fint)

TMCOUP (tmcoup.f): the outbreak on the (tripled) list at full PROB. The hosts are grouped into classes of like foliage, DFTMOD gives the
defoliation of each class, and that raises WK2 and cuts DG, HTG and, by top-kill, HT.
"""
function dftm_cup!(s::StandState, prob::Vector{Float32}, wk2::Vector{Float32}, fint::Float32)
    d = s.dftm; t = s.trees; c = s.control; icyc = Int(c.cycle) + 1
    ndf = d.naclas[1]; ngf = d.naclas[2]; ifin = ndf + ngf
    dftm_outbreak_head!(s, d, icyc); db = d.tmdebu && rpt_on(s)
    db && _dftm_cup_debug(s, d, prob)
    df = d.ldf ? insect_sp_records(s, Int(d.idfcod)) : Int[]; gf = d.lgf ? insect_sp_records(s, Int(d.igfcod)) : Int[]
    recs = Vector{Vector{Int}}(undef, ifin); iz6 = Int[i <= ndf ? 1 : 2 for i in 1:ifin]
    z4 = zeros(Float32, ifin); z2 = zeros(Float32, ifin); z3 = zeros(Float32, ifin)
    for (ipt, off, nc) in ((df, 0, ndf), (gf, ndf, ngf))
        nc > 0 || continue
        db && rpt(s, off == 0 && ipt === df ? "('CALLING GARBEL (DF)')" : "('CALLING GARBEL (GF)')")
        (z, m1, m2, lo, hi) = garbel!(ipt, prob, (d.pcnewf, d.fbioms), (d.weight[1], d.weight[2]), nc, d.tmpn1)
        for i in 1:nc
            recs[off+i] = ipt[lo[i]:hi[i]]; z4[off+i] = z[i]; z2[off+i] = m1[i]; z3[off+i] = m2[i]
        end
    end
    # JCLAS2: the classes of each host by falling mean DBH
    wk3 = zeros(Float32, ifin); jclas2 = collect(1:ifin)
    for i in 1:ifin
        adbh = 0f0; sprob = 0f0
        for ip in recs[i]; adbh = adbh + t.dbh[ip] * prob[ip]; sprob = sprob + prob[ip]; end
        wk3[i] = adbh / sprob
    end
    rdpsrt!(ndf, wk3, view(jclas2, 1:ndf), false); rdpsrt!(ngf, wk3, view(jclas2, ndf+1:ifin), false)
    # the outbreak's larval density
    dfmean = d.dfregg[1]; gfmean = d.gfregg[1]; zz1 = 0f0
    if d.dfregg[3] >= 0.001f0
        while true
            zz1 = dftm_tmbchl!(d, 0f0, 1f0); dfmean = d.dfregg[1] + d.dfregg[3] * zz1
            dfmean < 0.001f0 || break
        end
    end
    if d.gfregg[3] >= 0.001f0
        d.dfregg[3] < 0.001f0 && (zz1 = dftm_tmbchl!(d, 0f0, 1f0))
        zz2 = dftm_tmbchl!(d, 0f0, 0.1f0); gfmean = d.gfregg[1] + d.gfregg[3] * (zz1 + zz2)
        gfmean < 0.001f0 && (gfmean = 0f0)
    end
    x5 = Float32[z2[i] * z3[i] / 100.0f0 for i in 1:ifin]; x6 = Float32[z3[i] - x5[i] for i in 1:ifin]
    eggs = zeros(Float32, ifin)
    if d.iegtyp == 2                                                   # by thirds of the DBH range
        for (ii, i) in enumerate(jclas2)
            left = iz6[i] == 2 ? ii - ndf : ii; nacl = iz6[i] == 2 ? ngf : ndf
            eggs[i] = (iz6[i] == 2 ? d.gfegg : d.dfegg)[(left * 3 - 1) ÷ nacl + 1]
        end
    else
        eggs = dftm_alloc_eggs!(d, iz6, jclas2, dfmean, d.dfregg[2], gfmean, d.gfregg[2])
    end
    g = dftm_integ(iz6, z2, z3, x5, x6, eggs, z4, ones(Float32, ifin), d.b0, d.r0, d.b1)
    db && _dftm_class_debug(s, d, df, gf, recs, iz6, z4, z2, z3, x5, x6, eggs)
    dftm_punch!(s, d, g)
    db && rpt(s, "(//,9('*'),' CALLING DFTMOD')")
    dftmod!(g; tr = !db ? nothing : (x...) ->
            rpt(s, "('0X(',I1,')=',F14.6,' AT OCCASION ',I2,' FOR TREE CLASS',I3,' IN PHASE',I2/' RESET TO 0.0')", x...))
    if db                                                              # dftmod.f:151
        rpt(s, "('0   ***PERCENT BRANCH  DEFOLIATION FROM DFTMOD***'//'     JCLASS       IZ6   DPCENT1   DPCENT2'//)")
        for i in 1:ifin; rpt(s, "(1X,2I10,2F10.4)", i, iz6[i], g.dpcent[i, 1], g.dpcent[i, 2]); end
        rpt(s, "(//,9('*'),' RETURN FROM DFTMOD')")
    end
    copyto!(d.b0, g.b0); copyto!(d.b1, g.b1)               # /UPPER/, /LOWER/: the next outbreak's PUNCH shows what this one leaves
    itabs = zeros(Int, ifin); defol = zeros(Float32, ifin); dpm = zeros(Float32, ifin)
    for i in 1:ifin
        dpm[i] = max(g.dpcent[i, 1], g.dpcent[i, 2])
        (defol[i], itabs[i]) = dftm_tree_defol(dpm[i], max(g.g19out[i, 1], g.g19out[i, 2]), iz6[i])
        for ip in recs[i]; wk2[ip] = dftm_mortality(itabs[i], dpm[i], prob[ip], wk2[ip]); end
    end
    if d.itmslv == 1                                                   # SALVAGE: activity 229 takes the marked survivors next cycle
        y = cycle_year_at(c, icyc)
        push!(c.schedule, ScheduledActivity(run_dated(y), 9, (c.cut_eff, 73f0, 0f0, 0f0, 0f0, 0f0)))
        op_add!(s, y, 229, 0, (c.cut_eff, 73f0)); op_incr!(s, _op_iy(s), icyc, _op_ncyc(s))
    end
    dftm_class_head!(s, d)
    sums = zeros(Float32, 18, 3)                                       # WDBH … WPMORT
    for i in 1:ifin
        a = zeros(Float32, 10); prmort = 0f0; dpmax = dpm[i]; itab = itabs[i]
        for ip in recs[i]
            pr = prob[ip]; icri = abs(Int(t.crown_pct[ip]))
            cbase = t.height[ip] * Float32(100 - icri) / 100.0f0
            prmort = wk2[ip] / pr
            a[1] = a[1] + t.dbh[ip] * pr; a[2] = a[2] + t.height[ip] * pr; a[3] = a[3] + Float32(icri) / 100.0f0 * pr
            (h, htg, _, nh, it, jtrunk, pckill, tkill, htgloss) =
                dftm_topkill!(d, itab, dpmax, t.height[ip], t.ht_growth[ip], icri, Int(t.norm_ht[ip]), Int(t.trunc[ip]), fint)
            t.height[ip] = h; t.norm_ht[ip] = nh; t.trunc[ip] = it
            (t.diam_growth[ip], dgloss) = dftm_dgloss(itab, t.diam_growth[ip])
            cr = (1.0f0 - (cbase / h)) * 100.0f0; icri = trunc(Int, cr + 0.5f0)
            (0 < it < 1700 || icri < 5) && (t.mort_code[ip] = 3)
            icri = max(icri, 5)
            t.crown_pct[ip] = jtrunk == 1 ? -icri : icri                # negative: CROWN leaves it alone
            a[4] = a[4] + t.diam_growth[ip] * pr; a[5] = a[5] + htg * pr; a[6] = a[6] + dgloss * pr
            a[7] = a[7] + htgloss * pr; a[8] = a[8] + pckill * pr; a[9] = a[9] + tkill * pr; a[10] = a[10] + cbase * pr
            t.ht_growth[ip] = htg < 0f0 ? 0f0 : htg
            (d.itmslv == 1 && defol[i] >= d.tmdefl) && (t.cut_code[ip] = 73)
        end
        dftm_class_row!(s, d, sums, i, iz6, length(recs[i]), z4[i], z2[i], z3[i], eggs[i], dpmax, defol[i], prmort, a)
    end
    dftm_host_rows!(s, d, sums)
    d.lpunch && unit_w!(s, d.jotmdk, "('END OF PUNCH OUTPUT')")
    dftm_dump_trees!(s, d, df, gf, prob, wk2)
    d.cyc_go = false
    return
end
