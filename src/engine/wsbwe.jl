# =============================================================================
# Western Spruce Budworm (WSBWE) defoliation model — wsbwe/*.f
# =============================================================================
# Sixth insect/pathogen event-extension port (after DFB/DFTM/WPBR/WWPB/LPMPB).
# STAND-LEVEL (audit-confirmed: no PPE dependency in the reachable call graph —
# BWEGO is called from base GRINCR/GRADD exactly like DFB's DFBGO, and BWEINT
# from INITRE). Unlike PPE-gated WWPB, a stand oracle IS relinkable and runs
# (FVSem_wsbwe = FVSem .o − base/exbudl.o + wsbwe/*.o; off ≡ stock byte-identical).
#
# This file holds the RNG, the `WSBW … END` keyword block reader and the whole DEFOL path (BWEGO, BWESIT, BWEDR, BWEEST, BWEPDM, BWEPRB);
# engine/insects.jl calls it at the FVS places. GENDEFOL (BUDLITE) is ported but rejected by default, as its FVS code is defective.
#
# FVS structure (wsbwe/, 57 files, internal prefix `bwe`):
#   * BWEINT (bweint.f)  — one-time init of BWECOM/BWECM2/BWEBOX defaults
#                          (called unconditionally from INITRE:186). `wsbwe_defaults!`.
#   * BWEIN  (bwein.f)   — the `WSBW … END` block reader (base keywds.f option 8
#                          'WSBW' → initre.f:680 CALL BWEIN). 25 sub-keywords in
#                          the extension's own TABLE (loaded in bwebk<v>.f block
#                          data). Ported as `kw_wsbwe!`.
#   * BWEGO  (bwego.f)   — per-cycle outbreak gate (grincr.f:414 CALL BWEGO;
#                          gate consumed at gradd.f:108 IF (IPMODI==1 .AND.
#                          LBWEGO)). Fires when LDEFOL (manual DEFOL) OR
#                          LCALBW/LBUDL (BUDLITE regional outbreak scheduled this
#                          cycle). `wsbwe_go!`.
#   * BWEDR  (bwedr.f)   — the annual within-cycle driver (defoliation dynamics,
#                          BWEDEF/BWEDAM/BWEDIE growth-loss & top-kill & mortality).
#                          `wsbwe_feeder`.
#   * BWERAN (bweran.f)  — the model's OWN double-precision MINSTD LCG, seed 55329
#                          set DIRECTLY in every bwebk<v>.f block data (like LPMPB's
#                          MPRANN — NO +1128 offset): S1=DMOD(16807·S0,2147483647);
#                          SEL=REAL(S1/2^31); S0=S1. Entries BWERSD (reseed),
#                          BWERGT/BWERPT (get/put seed). `wsbwe_rand!`/`wsbwe_seed!`.
#                          Consumers (BUDLITE only): BWEBET (beta draws) + BWERNP
#                          (random defoliation given a mean). The MANUAL DEFOL path
#                          draws NO random numbers.
#   * bwebk<v>.f          — per-variant BLOCK DATA (BLOCK DATA BWEBK): host-species
#                          map IBWSPM, TABLE, seed, NEMULT, OBTABL, etc. bwebms<v>.f
#                          (SUBROUTINE BWEBMS): per-variant retained-biomass coeffs.
#                          Host variants with own coeffs: BC BM CI EC EM SO TT
#                          (+ generic bwebk.f/bwebms.f for others). Every FVS*_
#                          buildDir currently links the base/exbudl.f NO-OP stub —
#                          NO shipped binary has WSBWE active (mirrors WWPB).
#
# RNG identity — VALIDATED bit-exact (scratchpad/wsbwe/driver_bweran.f, gfortran-16,
# pristine wsbwe/bweran.f). Seed 55329, first 8 draws (Float32 hex):
#   3EDDB57A 3F5AB21B 3F630A07 3F2734C9 3EF4FB2C 3F4AF646 3F6E7B68 3F67EA59
# IDENTICAL to LPMPB(MPRANN)/DFTM(TMRANN)/WWPB(BMRANN) — same LCG + seed. BWERGT→
# BWERPT save/restore reproduces the stream exactly (validated: draw2 after
# get/put == draw2). Ported in Float64 modular arithmetic, Float32 uniform. NEVER FFI.
#
# ACTIVATION vs OUTPUT-ONLY (bwein.f) — the base keyword is 'WSBW'; the outbreak is
# turned on by a SUB-keyword:
#   ACTIVATION:
#     * DEFOL   (opt 8)  → LDEFOL=.TRUE.  — user-supplied annual defoliation, the
#                          DETERMINISTIC path (NO RNG, NO weather). OPNEW act 2151.
#     * GENDEFOL(opt 14) → LBUDL=.TRUE., IBWCHK=1 — the BUDLITE population model
#                          (STOCHASTIC: draws BWERAN; needs a weather source, else
#                          bwein.f:312 EOF on fort.40). OPNEW act 2150.
#     * SETPRBIO(opt 9)  → OPNEW act 2153 (recompute retained-biomass proportions).
#     * BWSPRAY (opt 24) → OPNEW act 2157/2159 (insecticide).
#     * OBSCHED (opt 25) → outbreak start/end schedule for BUDLITE.
#   OUTPUT-ONLY / CONFIG (no growth effect): OPEN CLOSE MGMTID RANNSEED STARTYR
#     COMMENT DAMAGE NODAMAGE PERDAM NOPERDAM OUTBRLOC RECOVERY WEATHER NEMULT
#     BWOUTPUT PARASITE FQUALDEV FQUALWT TITLE.
#
# HOST species (IBWSPM, per-variant) — budworm defoliation classes:
#   1=WF 2=DF 3=GF 4=AF(subalpine fir) 5=ES(Engelmann spruce) 6=WL(western larch)
#   7=NOT-A-HOST. EM (19 spp) IBWSPM = [7,6,2,7,7,7,7,5,4,7,7,7,7,7,7,7,7,7,7]
#   (WL→6, DF→2, ES→5, AF→4; NHOSTS=6). Other variants' IBWSPM live in their
#   bwebk<v>.f and must be extracted for the seam (see HANDOFF.md).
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

"""
    WsbweState

Western Spruce Budworm model state (FVS `BWECOM`/`BWECM2`/`BWEBOX`). `active`
mirrors "a WSBW sub-keyword was read"; without a DEFOL activity it changes nothing.
"""
Base.@kwdef mutable struct BweinOnly
    s0::Float64 = 42917.0                                           # the generator's S0 while the keywords are read (bweint.f:85-93)
    iwyr_station::Int = 20; istnum::Int = 7                         # ITEMP(5), ISTNUM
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
    # --- GENDEFOL / BUDLITE (chunk 1-2 weather VALIDATED bit-exact; chunk 3 BWELIT pending) ---
    iwsrc::Int32                 # IWSRC — weather source: 1=model, 2=user file, 3=RAWS
    iobact::Int32                # IOBACT (GENDEFOL field1) — 1=outbreak active this run
    iyrobl::Int32                # IYROBL/ILOBYR — year last regional outbreak started (GENDEFOL field2)
    wfname::String               # WEATHER trailing record — the weather stats file name (A40)
    bweath::Matrix{Float32}      # BWEATH(10,4) mean/sd/min/max for 10 phenology+precip params (bwein.f)
    # weather-read runtime cursor (bwewea.f IWSRC=2 cyclic read). NaN treedd sentinel = not-yet-read.
    wx_wlines::Vector{String}    # the weather file's raw lines (name + 10 stat rows), for cyclic reads
    wx_pos::Int32                # 0-based count of weather-file lines consumed (per-year read cursor)
    wx_days::NTuple{3,Float32}   # DAYS(1..3) — persist across years (BWEINT static 0; retain on err)
    wx_dflush::Float32           # DFLUSH — persist (BWEINT static 0)
    wx_treedd::Float32           # TREEDD — persist (BWEINT init 350.0, bweint.f:324)
    # --- BUDLITE outbreak state machine (bwego.f/bwedr.f/bweob.f), persistent across cycles ---
    ob_setup::Bool               # BWEOB has been run (first-outbreak schedule set)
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
    go::Bool                     # LBWEGO (BWEGO, grincr.f:426)
    grad_done::Bool              # FFERT and the gradd.f:79 DG scaling already ran this cycle, ahead of BWECUP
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
        zeros(Float32, 10, 4),   # bweath
        String[],       # wx_wlines
        Int32(0),       # wx_pos
        (0.0f0, 0.0f0, 0.0f0),   # wx_days  (BWEINT static-zero)
        0.0f0,          # wx_dflush (BWEINT static-zero)
        350.0f0,        # wx_treedd (BWEINT init 350.0)
        false,          # ob_setup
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
        false, false,   # go, grad_done
        BweinOnly(),
        Int32(0), ones(Float32, 6, 9, 4), ones(Float32, 6, 9, 4), ones(Float32, 6, 3), ones(Float32, 6, 3),
        zeros(Float32, 6, 3, 5), zeros(Float32, 6, 3, 2, 5), Int32(0), Int32(0),
    )
end

# -----------------------------------------------------------------------------
# BWERAN (bweran.f) — the WSBWE model's own double-precision MINSTD LCG. NEVER FFI.
# -----------------------------------------------------------------------------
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

# =============================================================================
# GENDEFOL / BUDLITE weather read (bwein.f BWEATH + bwewea.f per-year) — VALIDATED
# BIT-EXACT (594/594 values, hex-identical) vs FVSem_wsbwe on gd3.key (staged
# scratchpad/wsbwe/gendefol/staged/wxtest.jl). Only `synwx.txt` is SYNTHETIC; this
# read is a FAITHFUL port. IWSRC=2 path (user weather-stats file).
# -----------------------------------------------------------------------------

# gfortran F7.1 field parse in BN blank mode (blanks ignored) with implied decimal
# (no '.' in field ⇒ integer / 10). Returns (value, ok); ok=false on a non-numeric
# field (letters) — which is how line-1 "SYNTHETIC WX STN" produces the ios=5010 read
# error that makes bwewea RETAIN the prior year's values.
@inline function wsbwe_f71(fld::AbstractString)
    s = replace(fld, " " => "")
    isempty(s) && return (0.0f0, true)
    if occursin('.', s)
        v = tryparse(Float32, s); v === nothing && return (0.0f0, false)
        return (v, true)
    else
        iv = tryparse(Int, s); iv === nothing && return (0.0f0, false)
        return (Float32(iv) / 10.0f0, true)   # implied .1 scale
    end
end

# read one FORMAT(5X,10F7.1) record → (vals[10], ok). ok=false stops at the first bad
# field (gfortran assigns no items on a conversion error).
function wsbwe_read_rec(line::AbstractString)
    L = rpad(line, 75)
    vals = zeros(Float32, 10)
    @inbounds for i in 1:10
        c1 = 5 + (i-1)*7 + 1
        (v, ok) = wsbwe_f71(L[c1:c1+6])
        ok || return (vals, false)
        vals[i] = v
    end
    return (vals, true)
end

"""
    wsbwe_read_bweath!(w, wlines)

FVS `bwein.f:322-327` (IWSRC=2): consume the weather file's name line (A20) + 10 rows of
`4F8.3` into `BWEATH(10,4)`. Stores the raw lines for the later cyclic per-year read and
positions the cursor past them (EOF). VALIDATED bit-exact (10×4). `wlines` = the file's
lines (`readlines(wfname)`); on this fixture = `synwx.txt`.
"""
function wsbwe_read_bweath!(w::WsbweState, wlines::Vector{String})
    w.wx_wlines = wlines
    nrow = min(10, length(wlines) - 1)
    @inbounds for i in 1:nrow
        line = rpad(wlines[i+1], 32)      # FORMAT(4F8.3): 4 fields × 8 cols
        for j in 1:4
            c1 = (j-1)*8 + 1
            fld = replace(line[c1:c1+7], " " => "")
            v = isempty(fld) ? 0.0f0 : (something(tryparse(Float32, fld), 0.0f0))
            w.bweath[i, j] = v
        end
    end
    w.wx_pos = Int32(length(wlines))       # cursor at EOF ⇒ first per-year read rewinds
    return nothing
end

"""
    wsbwe_weather_step!(w) -> (DAYS::NTuple{3,Float32}, DFLUSH, TREEDD, WHOTF, WRAIND, WCOLDW)

FVS `bwewea.f` for ONE budworm year, IWSRC=2 branch. Advances the cyclic
`FORMAT(5X,10F7.1)` read of the weather file (`REWIND` on EOF), retaining prior values on
a line-1 conversion error (ios=5010). The predation multipliers (WHOTF/WRAIND/WCOLDW and
WRAINA/B/1/2/3) are all 1.0 on the EM host (block-data means/sd = 0 ⇒ BWEMUL AMULT=1).
VALIDATED bit-exact (594/594 values incl. the year-1990 error-leftover TREEDD=350).
"""
function wsbwe_weather_step!(w::WsbweState)
    if w.wx_pos >= length(w.wx_wlines)
        w.wx_pos = Int32(0)               # REWIND
    end
    w.wx_pos += Int32(1)
    (vals, ok) = wsbwe_read_rec(w.wx_wlines[w.wx_pos])
    if ok
        w.wx_days   = (vals[1], vals[2], vals[3])
        w.wx_dflush = vals[5]
        w.wx_treedd = vals[6]
    end   # else: retain prior wx_days/wx_dflush/wx_treedd (line-1 error)
    return (w.wx_days, w.wx_dflush, w.wx_treedd, 1.0f0, 1.0f0, 1.0f0)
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
true as soon as the block is entered. DEFOL runs in the projection; GENDEFOL and SETPRBIO are
rejected outside `with_disabled_insects` (docs/FVS_SOURCE_BUGS.md, "Insect models").

Every record is echoed in the main report as BWEIN writes it, and the keywords file their activities (2150-2159). The report files of
OPEN and BWOUTPUT are not written.
"""
function kw_wsbwe!(s::StandState, rec, kr::KeywordReader)
    s.wsbwe === nothing && (s.wsbwe = wsbwe_defaults!())
    w = s.wsbwe; q = w.kw
    w.active = true
    e(n, l...) = xe(s, :bwein, n, l...)
    seed!(x) = (y = x % 2f0 == 0f0 ? x + 1f0 : x; q.s0 = Float64(y); y)        # BWERSD(.TRUE.,x), BWERGT
    host = wsbwe_ibwspm_for(s.variant)
    while true
        r = bwe_read_keyword!(s, kr); r === nothing && break
        n = findfirst(==(strip(r.name)), BWEIN_TABLE)
        if n === nothing
            _xon(s) && rpt(s, "(/,'''',A8,''' :KEYWORD SPECIFIED')", r.name)     # bwefdk.f:85
            bweerr!(s, kr, 1); continue
        end
        v = r.values; p = r.present; nm = r.name
        rec80() = eof(kr.io) ? (bweerr!(s, kr, 2; stop = true); nothing) : rpad(readline(kr.io), 80)[1:80]   # READ(…,END=80)
        if n == 1                                                   # END
            e(220, nm); break
        elseif n == 2                                               # OPEN
            f = rec80(); f === nothing && break
            kr.record_count += 1
            v[1] > 0f0 || (bweerr!(s, kr, 4); continue)
            is = trunc(Int, v[3]) + 1                               # bwein.f:390 tests IS.GE.0.OR.IS.LE.3: never an error
            e(340, nm, _ifix(v[1]), v[2] == 0f0 ? "ZERO" : "NULL", rpad(get(("UNKNOWN", "NEW", "OLD", "FRESH"), is, ""), 7),
              v[4] > 0f0 ? trunc(Int, v[4]) : 80, f)
        elseif n == 3                                               # CLOSE
            v[1] <= 0f0 ? bweerr!(s, kr, 4) : e(420, nm, trunc(Int, v[1]))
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
            n == 9 && !s.control.insects_all && (errgro!(s, 11); continue)   # rejected: disabled_insect_keywords
            n == 8 && (w.ldefol = true)
            idt = p[1] ? _ifix(v[1]) : 1
            is = something(_spdecd_field(s, r, 2), 0); is < 0 && (is = 0)
            if is > 0 && host !== nothing && host[is] == 7
                e(n == 8 ? 905 : 1005, nm, idt, rpad(s.species.alpha[is], 4)); continue
            end
            a = Float32[is, v[3] > 15f0 ? 0f0 : v[3], v[4], v[5], v[6], v[7]]
            for i in 4:(n == 8 ? 7 : 6); p[i] || (a[i-1] = n == 8 ? 0f0 : 1f0); end
            n == 9 && pop!(a)
            op_new!(s, idt, n == 8 ? 2151 : 2153, a)
            n == 8 && push!(w.defol_sched, (Float32(idt), a...))
            e(n == 8 ? 920 : 1020, nm, idt, spkard(s, r.fields[2], is, 4), view(a, 2:length(a))...)
        elseif n == 10; w.lbwdam = true;  e(1110, nm)               # DAMAGE
        elseif n == 11; w.lbwdam = false; e(1210, nm)               # NODAMAGE
        elseif n == 12; w.lbwpdm = true;  e(1310, nm)               # PERDAM
        elseif n == 13; w.lbwpdm = false; e(1410, nm)               # NOPERDAM
        elseif n == 14                                              # GENDEFOL
            s.control.insects_all || (errgro!(s, 11); continue)     # rejected: disabled_insect_keywords
            w.iobact = Int32(p[1] ? _ifix(v[1]) : 0)
            p[2] && (w.iyrobl = Int32(_ifix(v[2])))
            w.lbudl = true
            op_new!(s, w.iobact, 2150)
            e(1550, nm, w.iobact, w.iyrobl)
        elseif n == 15                                              # OUTBRLOC
            w.iobloc = Int32(p[1] ? _ifix(v[1]) : 2)
            p[2] && (w.obseed = seed!(v[2]))
            e(1620, nm, w.iobloc, rpad(get(("Northern New Mexico", "Blue Mountains (PNW)", "Montana"), Int(w.iobloc), ""), 20), w.obseed)
        elseif n == 16; e(1720, nm)                                 # RECOVERY
        elseif n == 17                                              # WEATHER
            w.iwopt = Int32(p[1] ? _ifix(v[1]) : 1); jowe = p[2] ? _ifix(v[2]) : 40
            p[4] && (w.iwsrc = Int32(_ifix(v[4]))); p[5] && (q.iwyr_station = _ifix(v[5])); p[6] && (q.istnum = _ifix(v[6]))
            p[3] && (w.wseed = seed!(v[3]))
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
                  rpad("c:/fvsbin/" * _BWE_STATES[st][2], 40), w.wseed)
            elseif w.iwsrc == 2
                e(1820, nm, typ, jowe, rpad(w.wfname, 40), w.wseed)
            elseif w.iwsrc == 3
                e(1822, nm, jowe, rpad(w.wfname, 40))
                y = Tuple(trunc(Int, something(get(yrs, i, 0), 0)) for i in 1:2)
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
                q.lp[i] && e(2010 + i, rpad(rstrip(s.control.keyword_file) * "_" * f * ".TAB", 40)[1:40])
            end
        elseif n == 20                                              # PARASITE
            w.ipara = Int32(p[1] ? _ifix(v[1]) : 1); e(w.ipara == 2 ? 2120 : 2140, nm)
        elseif n == 21; e(p[1] && _ifix(v[1]) == 2 ? 2220 : 2240, nm)   # FQUALDEV
        elseif n == 22; e(p[1] && _ifix(v[1]) == 2 ? 2320 : 2340, nm)   # FQUALWT
        elseif n == 23                                              # TITLE: counted in RECNT, not IRECNT (bwein.f:1032)
            f = rec80(); f === nothing && break
            e(2420, nm, f[1:72])
        elseif n == 24                                              # BWSPRAY
            p[1] && (q.ispray = _ifix(v[1])); p[2] && (q.ispvar = _ifix(v[2])); p[3] && (q.instsp = _ifix(v[3]))
            p[4] && (q.speff = v[4]); p[5] && (q.limits = _ifix(v[5]))
            stage = get(("FOURTH", "FIFTH ", "SIXTH "), q.instsp, "      ")
            if q.ispray == 1
                op_new!(s, q.ispvar, 2157, (v[3], v[4]))
                e(2520, nm, q.ispvar, stage, q.speff)
            elseif q.ispray == 2
                op_new!(s, 0, 2159, (v[3], v[4]))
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
    return nothing
end

# =============================================================================
# DEFOLIATION EFFECT KERNEL (deterministic payload math) — DUMP-REPLAY VALIDATED
# bit-exact vs the instrumented live oracle FVSem_wsbwe (single-.o swap of bwedam/
# bwepdm, Float32-hex TRANSFER dump; instrumented .sum byte-identical to the clean
# relink). Host stand = DF/ES/AF-relabelled emt01, sustained 85/80/70/60% DEFOL
# 1990-1999 (crashes TPA 536→52 by 2000). See scratchpad/wsbwe/GOLDENS.md.
#
# These two kernels are the arithmetic core of the DEFOL path's growth-loss and
# mortality. They are pure Float32 and reproduce gfortran's `**`/EXP bit-exactly.
# The SURROUNDING chain that feeds them — BWESIT foliage biomass (BWEBMS/BWEADV),
# BWEAGE aging + PRBIO, BWEDAM AVPRBO/CUMDEF accumulation, and BWEPDM's per-tree
# application (which draws the damage RNG via BWERNP/BWEBET + topkill) — follows below.
# -----------------------------------------------------------------------------

# BWEDAM host-indexed small-tree height-growth coeff (STHTGR, bwedam.f:52); classes
# 1=WF 2=DF 3=GF 4=AF 5=ES 6=WL. (Used by the small-tree Ferguson HTG branch.)
const WSBWE_STHTGR = Float32[-2.3661, -2.4757, -2.0008, -2.3661, -2.9171, 0.0]

"""
    wsbwe_rdds(avprbo_whole, rddsm1) -> Float32

FVS `BWEDAM` proportional diameter-growth (DDS) multiplier — Nichols (1984/88)
model (bwedam.f:184). `avprbo_whole` = average whole-tree proportion of retained
biomass; `rddsm1` = last-period RDDS carry (1.0 at outbreak start). Capped at 1.0.
Pure Float32. VALIDATED 90/90 bit-exact vs FVSem_wsbwe (bwedam dump-replay).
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
Pure Float32. VALIDATED 90/90 bit-exact vs FVSem_wsbwe. (Small trees use the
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
VALIDATED 81/81 bit-exact vs FVSem_wsbwe (bwepdm dump-replay). This is the SURVIVAL/
mortality probability BEFORE the period-scaling `PR**IBWYR·(1-BASE)**FA` and the
background-rate `max(BASE,PR)` composition (both deterministic; ported in the next
chunk with the per-tree WK2 application).
"""
@inline function wsbwe_mort_pr(ih::Integer, elev::Float32, pntba::Float32,
                               pnthba::Float32, mft::Float32, mfm::Float32,
                               ktk::Float32)::Float32
    (mft > 0.0f0 && mfm > 0.0f0) || return 0.0f0
    e = WSBWE_B0[ih] + (WSBWE_B1[ih] * elev) + (WSBWE_B2[ih] * elev * elev) +
        (WSBWE_B3[ih] * pntba) + (WSBWE_B4[ih] * pnthba) + (WSBWE_B5[ih] * mft) +
        (WSBWE_B6[ih] * ktk) + (WSBWE_B7[ih] * mft * mfm)
    return 1.0f0 / (1.0f0 + wsbwe_exp(e))
end

# =============================================================================
# DEFOLIATION EFFECT PATH — the live BWECUP chain (feeder + per-tree apply).
# Dump-replay VALIDATED bit-exact vs instrumented FVSem_wsbwe on host_defol.key:
#   * BWEBMS  WK4 per-tree foliage biomass ...... 81/81 bit-exact
#   * BWESIT  FOLPOT/FOLADJ/BWTPHA/FNEW/FOLD1/FOLD2/FREM/HOSTST .... bit-exact
#   * BWEAGE/BWEDAM per-year PRBIO/TOTR/AVPRBO/PEDDS/PEHTG/AVYRMX/CDEF . bit-exact
#   * BWEPDM  per-tree topkill+DG+HTG+WK2 + BWERNP/BWEBET RNG ... 81/81 trees,
#             519/519 damage draws bit-exact (draw ORDER exact).
# EM host coefficients (bwebkem.f/bwebmsem.f). Other host variants (BC BM CI EC SO
# TT + generic) need their own IBWSPM/IBIOMP/BWEBMS coeffs — see HANDOFF.md.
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

# Per-variant host/biomass dispatch (mirrors the insect-model `mpb_idxlp`/`dfb_idfspc`
# per-variant dispatch). A variant is WSBWE-host-supported iff it returns non-nothing.
wsbwe_ibwspm_for(v) = v isa EasternMontana    ? WSBWE_IBWSPM_EM :
                      v isa Teton             ? WSBWE_IBWSPM_TT :
                      v isa BlueMountains      ? WSBWE_IBWSPM_BM :
                      v isa CentralIdaho       ? WSBWE_IBWSPM_CI :
                      v isa EastCascades       ? WSBWE_IBWSPM_EC :
                      v isa BritishColumbia    ? WSBWE_IBWSPM_BC :
                      v isa SouthCentralOregon ? WSBWE_IBWSPM_SO : nothing
wsbwe_ibiomp_for(v) = v isa EasternMontana    ? WSBWE_IBIOMP_EM :
                      v isa Teton             ? WSBWE_IBIOMP_TT :
                      v isa BlueMountains      ? WSBWE_IBIOMP_BM :
                      v isa CentralIdaho       ? WSBWE_IBIOMP_CI :
                      v isa EastCascades       ? WSBWE_IBIOMP_EC :
                      v isa BritishColumbia    ? WSBWE_IBIOMP_BC :
                      v isa SouthCentralOregon ? WSBWE_IBIOMP_SO : nothing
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
# VALIDATED BIT-EXACT (dump-replay vs FVSem_wsbwe on gd3.key): all 5 outbreak
# years (1990/1991/1992/2007/2008) reproduce FNEW/FOLD1/FOLD2/FREM (216 cells),
# EGGS, and DEFLYR hex-identical. Block data transcribed verbatim from bwebkem.f /
# bweint.f (EM). All Float32 transcendentals via glibc (wsbwe_exp/wsbwe_log).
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

# BWELIT per-year mutable scratch (carries the Fortran-static SAVKIL across BWEDIE calls).
mutable struct WsbweLitCtx
    BW::Matrix{Float32}; ACTNEW::Matrix{Float32}; SAVKIL::Matrix{Float32}
    DEFYRS::Vector{Float32}; DAYS::NTuple{3,Float32}
end

# BWEDIE (bwedie.f): survival for small(1)/large(2) larvae and pupae(3). Mutates ctx.BW;
# returns (EATFOL, TOTDIE, out14=starvation-deaths). GODISP reset to 0 at entry (faithful).
function wsbwe_bwedie!(ctx::WsbweLitCtx, istage::Int, ic::Int, ih::Int)
    BW=ctx.BW; ACTNEW=ctx.ACTNEW
    STARV=0.0f0; EATFOL=0.0f0; GODISP=0.0f0
    BW[ic,ih] < 1.0f0 && return (0.0f0,0.0f0,0.0f0)
    if istage != 3
        if ACTNEW[ic,ih] < 1.0f0
            STARV = WSBWE_STARVY[istage,1]
        else
            POTCLP = BW[ic,ih]*WSBWE_EATEN[istage,ih]/(1.0f0-WSBWE_WASTEDb[istage])
            if POTCLP > ACTNEW[ic,ih]
                BWNEW = ACTNEW[ic,ih]*(1.0f0-WSBWE_WASTEDb[istage])/WSBWE_EATEN[istage,ih]
                RATIO = 1.0f0; BW[ic,ih]>1.0f0 && (RATIO=BWNEW/BW[ic,ih])
                sx=Float32[WSBWE_STARVX[istage,k] for k in 1:4]; sy=Float32[WSBWE_STARVY[istage,k] for k in 1:4]
                STARV = wsbwe_bweslp(RATIO,sx,sy,4)
                EATFOL = (POTCLP-ACTNEW[ic,ih])*0.5f0
                EATMAX = ACTNEW[ic,ih]*0.85f0
                EATFOL>EATMAX && (EATFOL=EATMAX)
            end
        end
    end
    X=1.0f0
    FOLQL = wsbwe_bweslp(ctx.DEFYRS[ih],WSBWE_FOLDVX,WSBWE_FOLDVY,4)
    local Y
    if istage==1
        Y=wsbwe_exp(WSBWE_PRATE[ic]*(ctx.DAYS[1]*0.333f0*FOLQL))
    elseif istage==2
        Y=wsbwe_exp(WSBWE_PRATE[ic]*ctx.DAYS[2]*FOLQL); ctx.SAVKIL[ic,ih]=Y
    else
        Y=wsbwe_exp(WSBWE_PRATE[ic]*(ctx.DAYS[2]+ctx.DAYS[3])); X=ctx.SAVKIL[ic,ih]
    end
    PREDKL=BW[ic,ih]*(X-Y)
    ANTS = PREDKL*WSBWE_ANT_BD[ic]/BW[ic,ih]
    BIRDS= PREDKL*(1.0f0-WSBWE_ANT_BD[ic])/BW[ic,ih]
    PARAS=0.0f0
    if istage != 1
        OBPHY=Float32[WSBWE_OBPHAS[istage,1],WSBWE_OBPHAS[istage,1],WSBWE_OBPHAS[istage,2],WSBWE_OBPHAS[istage,2]]
        PARAS=wsbwe_bweslp(ctx.DEFYRS[ih],WSBWE_OBPHX,OBPHY,4)
    end
    GODISP=GODISP/BW[ic,ih]      # bwedie.f:217 (=0, arg ignored)
    STARV>0.99f0 && (STARV=0.99f0); ANTS>0.99f0 && (ANTS=0.99f0)
    BIRDS>0.99f0 && (BIRDS=0.99f0); PARAS>0.99f0 && (PARAS=0.99f0)
    GODISP>0.99f0 && (GODISP=0.99f0)
    DISPI=-wsbwe_log(1.0f0-GODISP); STARVI=-wsbwe_log(1.0f0-STARV)
    ANTSI=-wsbwe_log(1.0f0-ANTS); BIRDSI=-wsbwe_log(1.0f0-BIRDS); PARASI=-wsbwe_log(1.0f0-PARAS)
    TOTIR=DISPI+STARVI+ANTSI+BIRDSI+PARASI
    TOTAM=1.0f0-wsbwe_exp(-TOTIR)
    TOTDIE=TOTAM*BW[ic,ih]
    BW[ic,ih]=BW[ic,ih]-TOTDIE
    out14 = TOTIR>0.0f0 ? TOTDIE*STARVI/TOTIR : 0.0f0
    return (EATFOL,TOTDIE,out14)
end

"""
    wsbwe_bwelit!(FNEW,FOLD1,FOLD2,FREM, EGGS, HOSTST, TREEDD, DFLUSH, DAYS, DEFYRS) -> (EGGSout, DEFLYR, ran)

FVS `BWELIT` (bwelit.f) — one budworm year of BUDLITE population dynamics + defoliation.
Mutates the foliage arrays FNEW/FOLD1/FOLD2/FREM (9 crown-cells × 6 hosts) in place and
returns next-year EGGS, the stand-weighted %defoliation DEFLYR, and whether the model ran
(false = early return: no foliage, or <1 L2 survivor). DEFYRS is mutated in place (host
outbreak-year counter). VALIDATED bit-exact (216 cells + EGGS + DEFLYR, 5 years).
"""
function wsbwe_bwelit!(FNEW,FOLD1,FOLD2,FREM, EGGS::Float32, HOSTST::Float32,
                       TREEDD::Float32, DFLUSH0::Float32, DAYS::NTuple{3,Float32}, DEFYRS::Vector{Float32};
                       lfirst::Bool=false)
    OLDFOL=zeros(Float32,9,6); POTNEW=zeros(Float32,9,6); PEXPAN=zeros(Float32,9,6)
    ACTNEW=zeros(Float32,9,6); BW=zeros(Float32,9,6)
    RATNEW=ones(Float32,9,6); FEDOLD=zeros(Float32,9,6); EARLYP=zeros(Float32,9,6)
    IDONE=zeros(Int,6); SYNCH=zeros(Float32,6); SPOTN=zeros(Float32,6); SACTN=zeros(Float32,6)
    SAVKIL=zeros(Float32,9,6)
    DFLUSH=DFLUSH0
    TOTALO=0.0f0; TOTALN=0.0f0; WTNFOL=0.0f0
    for ic in 1:9
        icrown=mod(ic,3); icrown==0 && (icrown=3)
        for ih in 1:6
            OLDFOL[ic,ih]=FOLD1[ic,ih]+FOLD2[ic,ih]+FREM[ic,ih]
            POTNEW[ic,ih]=FNEW[ic,ih]
            TOTALN+=FNEW[ic,ih]; TOTALO+=OLDFOL[ic,ih]
            WTNFOL+=POTNEW[ic,ih]*WSBWE_PHENOL[icrown,ih]
        end
    end
    (TOTALN<1.0f0 && TOTALO<1.0f0) && return (EGGS,0.0f0,false)
    WTNFOL<1.0f0 && return (EGGS,0.0f0,false)
    # bwelit.f:294 LFIRST — first outbreak year: seed EGGS from foliage + egg density.
    lfirst && (EGGS = WSBWE_EGGDEN*(TOTALN+TOTALO)/WSBWE_GPERM2)
    TOTL2S=EGGS*WSBWE_FWSURV     # *WCOLDW(=1)
    TOTL2S<1.0f0 && return (EGGS,0.0f0,false)
    ctx=WsbweLitCtx(BW,ACTNEW,SAVKIL,DEFYRS,DAYS)
    # ---- small larvae (bwelit.f loop 100) ----
    for ic in 1:9
        icrown=mod(ic,3); icrown==0 && (icrown=3)
        for ih in 1:6
            POTNEW[ic,ih]<1.0f0 && continue
            POTBW=TOTL2S*(POTNEW[ic,ih]*WSBWE_PHENOL[icrown,ih]/WTNFOL)
            if IDONE[ih]==0
                IDONE[ih]=1; DFLUSH=DFLUSH*WSBWE_RPHEN[ih]
                SYNCH[ih]=wsbwe_bweslp(DFLUSH,WSBWE_SYNCHX,WSBWE_SYNCHY,6)
            end
            BW[ic,ih]=POTBW*SYNCH[ih]      # *WRAIND*WHOTF (=1)
            if ic>=4
                SHOOTL=WSBWE_A4[ic,ih]+(WSBWE_A1[ic,ih]/(1.0f0+wsbwe_exp(WSBWE_A2[ic,ih]+(WSBWE_A3[ic,ih]*TREEDD))))
            else
                Xx=TREEDD*1.1f0
                SHOOTL=WSBWE_A4[ic,ih]+(WSBWE_A1[ic,ih]/(1.0f0+wsbwe_exp(WSBWE_A2[ic,ih]+(WSBWE_A3[ic,ih]*Xx))))
            end
            PEXPAN[ic,ih]=((SHOOTL-WSBWE_GMIN[ic,ih])/(WSBWE_GMAX[ic,ih]-WSBWE_GMIN[ic,ih]))
            ACTNEW[ic,ih]=POTNEW[ic,ih]*PEXPAN[ic,ih]
            (EATFOL,DEADL,OUT14)=wsbwe_bwedie!(ctx,1,ic,ih)
            POTCLP=(BW[ic,ih]*WSBWE_EATEN[1,ih]/(1.0f0-WSBWE_WASTEDb[1]))+EATFOL
            if POTCLP<=ACTNEW[ic,ih]
                ACTNEW[ic,ih]-=POTCLP
            elseif BW[ic,ih]<1.0f0
                ACTNEW[ic,ih]-=EATFOL; ACTNEW[ic,ih]<0.0f0 && (ACTNEW[ic,ih]=0.0f0)
            else
                PRSTRV=OUT14/(OUT14+BW[ic,ih])
                EATFOL>(ACTNEW[ic,ih]*0.9f0) && (EATFOL=EATFOL*PRSTRV)
                BWNEW=(ACTNEW[ic,ih]-EATFOL)*(1.0f0-WSBWE_WASTEDb[1])/WSBWE_EATEN[1,ih]
                BWNEW<0.0f0 && (BWNEW=0.0f0)
                BW[ic,ih]=BWNEW; ACTNEW[ic,ih]=0.0f0
            end
        end
    end
    # ---- large-larvae dispersal (loop 120) ----
    TOTFN=0.0f0; TOTFOL=0.0f0; BWDISP=0.0f0
    for ic in 1:9, ih in 1:6
        POTNEW[ic,ih]<1.0f0 && continue
        ACTNEW[ic,ih]+=((1.0f0-PEXPAN[ic,ih])*POTNEW[ic,ih])
        POTCLP=BW[ic,ih]*WSBWE_EATEN[2,ih]/(1.0f0-WSBWE_WASTEDb[2])
        TOTFN+=ACTNEW[ic,ih]*WSBWE_DISPDR[ic]
        TOTFOL+=(ACTNEW[ic,ih]+OLDFOL[ic,ih])*WSBWE_DISPDR[ic]
        if POTCLP>ACTNEW[ic,ih]
            BWNEW=ACTNEW[ic,ih]*(1.0f0-WSBWE_WASTEDb[2])/WSBWE_EATEN[2,ih]
            RATIO=1.0f0; BW[ic,ih]>=1.0f0 && (RATIO=BWNEW/BW[ic,ih])
            PDISP=wsbwe_bweslp(RATIO,WSBWE_DISPXb,WSBWE_DISPYb,2)
            if PDISP>0.0f0
                d=BW[ic,ih]*PDISP; BWDISP+=d; BW[ic,ih]-=d
            end
        end
    end
    DISPMR = HOSTST==0.0f0 ? 1.0f0 : wsbwe_bweslp(HOSTST,WSBWE_DISPMX,WSBWE_DISPMY,4)
    # ---- redistribute + large feeding + defol (loop 140) ----
    for ic in 1:9, ih in 1:6
        RATNEW[ic,ih]=1.0f0; FEDOLD[ic,ih]=0.0f0; EARLYP[ic,ih]=0.0f0
        POTNEW[ic,ih]<1.0f0 && continue
        if BWDISP>0.0f0
            DISPIN = TOTFN>1.0f0 ? BWDISP*ACTNEW[ic,ih]*WSBWE_DISPDR[ic]/TOTFN :
                     (TOTFOL>1.0f0 ? BWDISP*(ACTNEW[ic,ih]+OLDFOL[ic,ih])*WSBWE_DISPDR[ic]/TOTFOL : 0.0f0)
            BW[ic,ih]+=(DISPIN*(1.0f0-DISPMR))
        end
        BW[ic,ih] < 1.0f0 && continue          # bwelit.f:647 GO TO 140 (skip defol)
        (EATFOL,DEADL,_)=wsbwe_bwedie!(ctx,2,ic,ih)
        if BW[ic,ih]>=1.0f0                     # bwelit.f:663 GO TO 130 if BW<1 (skip feeding)
            DEDEAT=(WSBWE_DEVEL*DEADL)*WSBWE_EATEN[2,ih]/(1.0f0-WSBWE_WASTEDb[2])   # SPRDIE=0
            PRSTRV=DEADL/(DEADL+BW[ic,ih])
            DEDEAT>(ACTNEW[ic,ih]*0.9f0) && (DEDEAT=DEDEAT*PRSTRV)
            POTCLP=(BW[ic,ih]*WSBWE_EATEN[2,ih]/(1.0f0-WSBWE_WASTEDb[2]))+DEDEAT
            if ACTNEW[ic,ih]>POTCLP
                ACTNEW[ic,ih]-=POTCLP
            else
                BWNEW=(ACTNEW[ic,ih]-DEDEAT)*(1.0f0-WSBWE_WASTEDb[2])/WSBWE_EATEN[2,ih]
                BWNEW<0.0f0 && (BWNEW=0.0f0)
                ACTNEW[ic,ih]=0.0f0
                RATNEW[ic,ih]=BWNEW/BW[ic,ih]; RATNEW[ic,ih]>1.0f0 && (RATNEW[ic,ih]=1.0f0)
                FEDOLD[ic,ih]=wsbwe_bweslp(RATNEW[ic,ih],WSBWE_OLDXb,WSBWE_OLDYb,3)
                EARLYP[ic,ih]=1.0f0-RATNEW[ic,ih]-FEDOLD[ic,ih]
                Xn=RATNEW[ic,ih]+EARLYP[ic,ih]+FEDOLD[ic,ih]
                if Xn!=1.0f0
                    RATNEW[ic,ih]-=(RATNEW[ic,ih]*(Xn-1.0f0)/Xn)
                    EARLYP[ic,ih]-=(EARLYP[ic,ih]*(Xn-1.0f0)/Xn)
                    FEDOLD[ic,ih]-=(FEDOLD[ic,ih]*(Xn-1.0f0)/Xn)
                end
            end
        end
        # label 130 — defoliation
        DEFNEW=100.0f0*(1.0f0-(ACTNEW[ic,ih]/POTNEW[ic,ih]))
        FNEW[ic,ih]=FNEW[ic,ih]*(1.0f0-(DEFNEW/100.0f0))
        if FEDOLD[ic,ih]!=0.0f0
            AMOUNT=BW[ic,ih]*FEDOLD[ic,ih]*WSBWE_EATEN[2,ih]/(1.0f0-WSBWE_WASTO)
            AVAILO=OLDFOL[ic,ih]*WSBWE_OLDMAX
            local DEFOLD
            if AMOUNT>=AVAILO
                BWOLD=AVAILO*(1.0f0-WSBWE_WASTO)/WSBWE_EATEN[2,ih]
                OLDFOL[ic,ih]=OLDFOL[ic,ih]*(1.0f0-WSBWE_OLDMAX)
                DEFOLD=100.0f0*WSBWE_OLDMAX
                Xx=BW[ic,ih]-BWOLD; Xx<0.0f0 && (Xx=BW[ic,ih]); BW[ic,ih]-=Xx
            else
                DEFOLD=100.0f0*AMOUNT/OLDFOL[ic,ih]; OLDFOL[ic,ih]-=AMOUNT
            end
            FOLD1[ic,ih]*=(1.0f0-(DEFOLD/100.0f0)); FOLD2[ic,ih]*=(1.0f0-(DEFOLD/100.0f0)); FREM[ic,ih]*=(1.0f0-(DEFOLD/100.0f0))
        end
        SACTN[ih]+=ACTNEW[ic,ih]; SPOTN[ih]+=POTNEW[ic,ih]
    end
    # ---- %defol / DEFYRS / DEFLYR (loop 145) ----
    SUMPOT=0.0f0; DEFLYR=0.0f0
    for ih in 1:5
        DEFOL=0.0f0
        SPOTN[ih]>0.0f0 && (DEFOL=100.0f0*(SPOTN[ih]-SACTN[ih])/SPOTN[ih])
        DEFOL>20.0f0 && (DEFYRS[ih]+=1.0f0)
        SUMPOT+=SPOTN[ih]; DEFLYR+=(DEFOL*SPOTN[ih])
    end
    DEFLYR = SUMPOT>0.0f0 ? DEFLYR/SUMPOT : 0.0f0
    # ---- egg production (loop 160) ----
    EGGSout=0.0f0
    for ic in 1:9, ih in 1:6
        BW[ic,ih]<1.0f0 && continue
        wsbwe_bwedie!(ctx,3,ic,ih)
        FOLQL=wsbwe_bweslp(DEFYRS[ih],WSBWE_FOLWTXb,WSBWE_FOLWTY,4)
        EPINDX=wsbwe_bweslp(EARLYP[ic,ih],WSBWE_EWTX,WSBWE_EWTY,4)
        DRYWT=(RATNEW[ic,ih]*WSBWE_AVEAMT[ih]*WSBWE_ECI[1,ih])+(FEDOLD[ic,ih]*WSBWE_AVEAMT[ih]*WSBWE_ECI[2,ih])+(EARLYP[ic,ih]*WSBWE_AVEAMT[ih]*WSBWE_ECI[1,ih]*EPINDX)
        PUPAWT=DRYWT*WSBWE_FRESHC[ih]*1000.0f0*FOLQL
        FEMS=BW[ic,ih]*WSBWE_SRATIO*WSBWE_PMATED
        EGGFEM=(PUPAWT*WSBWE_EGG1[ih])+WSBWE_EGG2[ih]
        EGGNEW=FEMS*EGGFEM*(1.0f0-WSBWE_ADMORT)
        EGSTAY=FEMS*(1.0f0-WSBWE_ADMORT)*WSBWE_EPMASS
        EGGSout+=EGSTAY; EGGSout+=(EGGNEW-EGSTAY)
    end
    return (EGGSout, DEFLYR, true)
end

# -----------------------------------------------------------------------------
# BWEGO gate + wsbwe_cup! seam (mirrors the DFB LDFBGO / MPB seam).
# -----------------------------------------------------------------------------
"""
    wsbwe_go!(s, fint)

FVS `BWEGO`: `w.go` when a DEFOL activity (2151) falls in this cycle, or with GENDEFOL (rejected by default). A DEFOL date below 1000 is a
cycle number (OPCYCL).
"""
function wsbwe_go!(s::StandState, fint::Real)
    w = s.wsbwe
    (w === nothing || !(w::WsbweState).active) && return nothing
    w.go = false; w.grad_done = false
    wsbwe_ibwspm_for(s.variant) === nothing && return nothing
    if w.ldefol && dfb_activity_due((trunc(Int, d[1]) for d in w.defol_sched), s)
        ev_unset4!(s, 5)                                   # bwego.f:95 EVUST4(5)
        w.go = true
    else
        w.go = w.lbudl
    end
    return nothing
end

"""True, once, when `insect_gradd!` already ran FFERT and the DG scaling this cycle."""
function wsbwe_grad_done!(s::StandState)::Bool
    w = s.wsbwe
    w === nothing && return false
    done = (w::WsbweState).grad_done; w.grad_done = false
    return done
end

# BWEOB (bweob.f) — schedule the outbreak. Only the IOBOPT=3 (user start/end) branch is
# needed for the GENDEFOL fixture; it draws NO random numbers (the 2 BWERAN calls are the
# IOBOPT≠3 branches). Sets the first scheduled window and the LFIRST/counters for a new outbreak.
function wsbwe_bweob!(w::WsbweState)
    if w.iobopt == 3
        if Int(w.nobdon) < length(w.obsched)
            w.nobdon += Int32(1)
            (st, en) = w.obsched[Int(w.nobdon)]
            w.iyrst = st; w.iyrend = en
        else
            w.iyrst = Int32(0); w.iyrend = Int32(0); w.iyrecv = Int32(0)
        end
    end
    w.iyrobl = w.iyrst
    w.iyrecv = w.iobopt == 3 ? (w.iyrend + w.iyrsrc) : w.iyrecv
    w.lfirst = true; w.iobdur = Int32(0); w.lowyrs = Int32(0)
    fill!(w.defyrs, 0.0f0)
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
    wsbwe_est!(hist, aprbyr, ifhost, icumyr, iyr)

FVS `BWEEST`, called by BWECUP after BWEDR for every year: a year in which some host size class kept less than 90% of its whole-crown new
foliage goes into IBWHST (/ESWSBW/), the budworm windows the establishment model reads (`es_estime`) and the ESTAB keyword BUDWORM also
fills. The year extends the window that ended the year before, else it opens one (20 at most; then the window that ended first is
overwritten). A size class without trees has APRBYR = 0 (BWEINT), so a host missing from one of the three classes always counts.
"""
function wsbwe_est!(hist::Vector{NTuple{2,Int32}}, aprbyr::Array{Float32,4}, ifhost, icumyr::Int, iyr::Int)
    icumyr >= 1 || return nothing
    xxx = 1f0
    for ihost in 1:6
        ifhost[ihost] == 1 || continue
        for iszi in 1:3
            xxx = min(xxx, aprbyr[ihost, iszi, 2, icumyr])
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
    wsbwe_feeder(w, ns, sp, ht, dbh, dg, icr, prob, ibwspm, ibiomp,
                 elev, oldtpa, ormsqd, fint, ifint, iy_start) -> (PRBIO, PEDDS, PEHTG, AVYRMX, IFHOST)

The full BWESIT→BWEBMS→BWEADV→[year loop: BWEDR/BWEDEF/BWEAGE/BWEDAM] feeder for the
manual-DEFOL single-outbreak path. Pure — takes the FVS tree list + stand scalars,
returns the arrays that feed BWEPDM and BWEPRB. PRBIO, POFPOT and the
five-year defoliation history persist in `w`; BWESIT resets them unless the outbreak ran up to this cycle (IY(ICYC) ≤ IPRBYR).
"""
function wsbwe_feeder(w::WsbweState, ns::Int, sp, ht, dbh, dg, icr, prob,
                      ibwspm, ibiomp, elev::Float32, oldtpa::Float32, ormsqd::Float32,
                      fint::Float32, ifint::Int, iy_start::Int, bw_hist::Vector{NTuple{2,Int32}}; budlite::Bool=false,
                      defol_year = d -> trunc(Int, d[1]))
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
    # --- BWESIT: carry-over (LSKBIO) ---
    PRBIO = w.prbio; POFPOT = w.pofpot; RDDSM1 = w.rddsm1; RHTGM1 = w.rhtgm1; CUMDEF = w.cumdef; APRBYR = w.aprbyr
    if iy_start > Int(w.iprbyr)
        fill!(PRBIO, 1f0); fill!(POFPOT, 1f0); fill!(RDDSM1, 1f0); fill!(RHTGM1, 1f0)
        w.icumyr = Int32(0); w.ncumyr = Int32(0); w.iprbyr = Int32(iy_start)
    end
    NCUMYR = Int(w.ncumyr); ICUMYR = Int(w.icumyr)
    # --- BWESIT accumulation ---
    FOLPOT = zeros(Float32,6,9,4); FOLADJ = zeros(Float32,6,9,4)
    BWTPHA = zeros(Float32,7,3);  IFHOST = zeros(Int,7)
    @inbounds for i in 1:ns; IFHOST[ibwspm[sp[i]]] = 1; end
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
    IFHOST[6] = 0   # BWEADV folds larch into nonhost then drops it as a host
    # HOSTST (bwesit.f:418) — host trees/acre = Σ BWTPHA(host,sz)·0.4047 (BUDLITE dispersal mort).
    HOSTST = 0.0f0
    if budlite
        for ihost in 1:6, iszi in 1:3
            HOSTST += BWTPHA[ihost,iszi]*0.4047f0
        end
    end
    FNEW=zeros(Float32,9,6); FOLD1=zeros(Float32,9,6); FOLD2=zeros(Float32,9,6); FREM=zeros(Float32,9,6)
    for ihost in 1:6
        IFHOST[ihost]==0 && continue
        for ic in 1:9
            FNEW[ic,ihost]=FOLADJ[ihost,ic,1]; FOLD1[ic,ihost]=FOLADJ[ihost,ic,2]*PRBIO[ihost,ic,2]
            FOLD2[ic,ihost]=FOLADJ[ihost,ic,3]*PRBIO[ihost,ic,3]; FREM[ic,ihost]=FOLADJ[ihost,ic,4]*PRBIO[ihost,ic,4]
        end
    end
    # --- year loop ---
    PEDDS=zeros(Float32,6,3); PEHTG=zeros(Float32,6,3)
    AVYRMX=zeros(Float32,6,3); BWMXCD=zeros(Float32,6,3)
    CDEF=zeros(Float32,6,3)
    BWFINT = fint < 1.0f0 ? 1.0f0 : fint
    IBWYR1=iy_start; IBWYR2=iy_start+ifint-1
    for IYRCUR in iy_start:(iy_start+ifint-1)
        # BWEDR TOTP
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
        if budlite
            # BWEDR BUDLITE branch (bwedr.f:145-232). LREGO active this cycle (set by BWEGO).
            if w.lrego
                if IYRCUR > Int(w.iyrend) && Int(w.iyrend) > 0
                    w.lcalbw = false                       # outbreak ended (KEND=1)
                elseif Int(w.iyrend) == -1 && Int(w.lowyrs) >= 3 && Int(w.iobdur) > 5 && IYRCUR >= Int(w.iyrst)
                    w.lcalbw = false; w.iyrend = Int32(IYRCUR-1)
                elseif IYRCUR >= Int(w.iyrst)
                    # BWEWEA advances the weather cursor each outbreak year (bwelit.f:308).
                    (days, dflush, treedd, _, _, _) = wsbwe_weather_step!(w)
                    (eggs2, deflyr, ran) = wsbwe_bwelit!(FNEW,FOLD1,FOLD2,FREM, w.eggs,
                        HOSTST, treedd, dflush, days, w.defyrs; lfirst=w.lfirst)
                    w.eggs = eggs2; w.lfirst = false; w.iobdur += Int32(1)
                    # LOWYRS update (bwelit.f:786) — only when BWELIT actually ran.
                    ran && (deflyr <= 10.0f0 ? (w.lowyrs += Int32(1)) : (w.lowyrs = Int32(0)))
                end
            end
        else
            # BWEDEF (scheduled manual DEFOLs firing this year)
            for d in w.defol_sched
                defol_year(d) == IYRCUR || continue
                spc = Int(trunc(d[2]))
                is1 = spc <= 0 ? 1 : ibwspm[spc]
                is2 = spc <= 0 ? 5 : is1
                is1 > 6 && continue
                (c1,c2,c3) = wsbwe_crown_range(Int(trunc(d[3])))
                pnew=d[4]; p1=d[5]; p2=d[6]; prem=d[7]
                for ih in is1:is2
                    IFHOST[ih]==0 && continue
                    for ic in c1:c3:c2
                        FNEW[ic,ih]  *= (1.0f0-(pnew/100.0f0))
                        FOLD1[ic,ih] *= (1.0f0-(p1/100.0f0))
                        FOLD2[ic,ih] *= (1.0f0-(p2/100.0f0))
                        FREM[ic,ih]  *= (1.0f0-(prem/100.0f0))
                    end
                end
            end
        end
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
                    if NCUMYR>0
                        ICMYR=NCUMYR; ICUMYR>0 && (ICMYR=ICUMYR)
                        CUM = ICMYR>0 ? CUMDEF[ihost,iszi,ICMYR] : 0.0f0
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
        # BWEDAM
        AVPRBO=zeros(Float32,6,3,2); CDEF.=0.0f0
        STREES=0.0f0
        for ihost in 1:6
            IFHOST[ihost]!=1 && continue
            for iszi in 1:3; STREES+=BWTPHA[ihost,iszi]; end
        end
        if STREES==0.0f0
            wsbwe_est!(bw_hist, APRBYR, IFHOST, ICUMYR, IYRCUR); continue
        end
        if NCUMYR<5; NCUMYR+=1; ICUMYR=NCUMYR else; ICUMYR+=1; ICUMYR>5 && (ICUMYR=1) end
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
        XFIFTH=0.0f0; INRUN=IYRCUR-IBWYR1+1; IFIFTH=INRUN%5
        IFIFTH==0 && (XFIFTH=5.0f0/BWFINT)
        (IFIFTH!=0 && IYRCUR==IBWYR2) && (XFIFTH=Float32(IFIFTH)/BWFINT)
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
                if INRUN>=5 || IYRCUR==IBWYR2
                    BWMXCD[ihost,iszi]<CDEF[ihost,iszi] && (BWMXCD[ihost,iszi]=CDEF[ihost,iszi])
                end
            end
        end
        wsbwe_est!(bw_hist, APRBYR, IFHOST, ICUMYR, IYRCUR)
    end
    # bwepdm.f:719-736: SDEF = Σ CDEF·BWTPHA / Σ BWTPHA over the hosts with IFHOST = 1 (0 when ≤ 0.0001 trees) —
    # BWEPDM's EVSET4(5,SDEF), BW%STND
    strees = 0f0; sdef = 0f0
    for ihost in 1:6
        IFHOST[ihost] == 1 || continue
        for itree in 1:3
            strees = strees + BWTPHA[ihost, itree]
            sdef = sdef + CDEF[ihost, itree] * BWTPHA[ihost, itree]
        end
    end
    sdef = strees > 0.0001f0 ? sdef / strees : 0f0
    w.ncumyr = Int32(NCUMYR); w.icumyr = Int32(ICUMYR)
    return (PRBIO, PEDDS, PEHTG, AVYRMX, IFHOST, sdef, (; FOLPOT, FOLADJ, FNEW, FOLD1, FOLD2, FREM, BWTPHA, WK4))
end

"""
    wsbwe_prb!(w, sit, IFHOST, ns, sp, ht, htg, prob, ibwspm, iy_end)

FVS `BWEPRB`: PRBIO and POFPOT for the next cycle, at the end of BWECUP. Trees whose height grows into the next height class carry their foliage
into its crown thirds. Good for the cycle starting at `iy_end` (IPRBYR = IBWYR2 + 1).
"""
function wsbwe_prb!(w::WsbweState, sit::NamedTuple, IFHOST, ns::Int, sp, ht, htg, prob, ibwspm, iy_end::Int)
    (; FOLPOT, FOLADJ, FNEW, FOLD1, FOLD2, FREM, BWTPHA, WK4) = sit
    PRBIO = w.prbio; POFPOT = w.pofpot
    w.iprbyr = Int32(iy_end)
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
    ww = s.wsbwe::WsbweState
    ibwspm = wsbwe_ibwspm_for(s.variant); ibiomp = wsbwe_ibiomp_for(s.variant)
    t = s.trees; ns = t.n
    any(i -> ibwspm[t.species[i]] < 7, 1:ns) || return nothing
    elev    = s.plot.elevation
    oldtpaS = s.plot.old_tpa; ormsqd = s.plot.old_qmd   # latch_itrn_grincr!
    fintf  = Float32(fint)
    ifint  = round(Int, Float64(fint))
    iy_st  = Int(cycle_year_at(s.control, Int(s.control.cycle)))
    if ww.lbudl
        # ================= BUDLITE / GENDEFOL branch =================
        # One-time setup (mirrors bwein.f END: read the weather stats file, CALL BWEOB).
        if !ww.ob_setup
            if isempty(ww.wx_wlines) && !isempty(ww.wfname) && isfile(ww.wfname)
                wsbwe_read_bweath!(ww, readlines(ww.wfname))
            end
            wsbwe_bweob!(ww)                 # schedule outbreak (IOBOPT=3: no RNG)
            ww.ob_setup = true
        end
        # BWEGO (bwego.f) LBUDL branch, per cycle: set LREGO/LCALBW. LBWEGO is effectively always
        # true once LBUDL is set, so BWECUP (the feeder) runs every cycle; BWELIT itself is gated
        # per-year inside the feeder by LREGO + [IYRST,IYREND].
        ww.lcalbw = false
        if ww.lrego
            if Int(ww.iyrend) != -1
                ww.lcalbw = (iy_st <= Int(ww.iyrend))
            else
                ww.lcalbw = (Int(ww.lowyrs) < 3 || Int(ww.iobdur) < 5)
            end
        elseif Int(ww.iyrst) < (iy_st + ifint) && Int(ww.iyrst) != 0
            ww.lrego = true; ww.lcalbw = true
        end
        (PRBIO, PEDDS, PEHTG, AVYRMX, IFHOST, sdef, sit) = wsbwe_feeder(ww, ns,
            t.species, t.height, t.dbh, t.diam_growth, t.crown_pct, prob,
            ibwspm, ibiomp, elev, oldtpaS, ormsqd, fintf, ifint, iy_st, s.estab.bw_hist; budlite=true)
        ev_set4!(s, 5, sdef)                                         # bwepdm.f:738 EVSET4(5,SDEF) — BW%STND
        IBWYR = ifint; NOBWYR = 0; FA = 0.0f0
    else
        # ================= manual DEFOL branch =================
        (PRBIO, PEDDS, PEHTG, AVYRMX, IFHOST, sdef, sit) = wsbwe_feeder(ww, ns,
            t.species, t.height, t.dbh, t.diam_growth, t.crown_pct, prob,
            ibwspm, ibiomp, elev, oldtpaS, ormsqd, fintf, ifint, iy_st, s.estab.bw_hist;
            defol_year = d -> dfb_activity_year(trunc(Int, d[1]), s))
        ev_set4!(s, 5, sdef)                                         # bwepdm.f:738 EVSET4(5,SDEF) — BW%STND
        # NOBWYR/IBWYR/FA — the outbreak spans the whole cycle on the DEFOL path (FA=0)
        IBWYR = ifint; NOBWYR = 0; FA = 0.0f0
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
            PCTK = ITR > 0 ? Float32(ITR ÷ NRM) : 0.0f0    # PCTK = ITRUNC(I)/NORMHT(I), an integer division
            IMC0 = Int(t.mort_code[i]); ICR0 = Int(t.crown_pct[i])
            HTG = HTGI; HNEW = H                           # HT(I); H stays the height at entry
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
            if Xr < PRTOPK
                PART = (MFT>0.0f0 && MFM>0.0f0) ?
                    1.0f0/(1.0f0+wsbwe_exp(WSBWE_TK0[ihost]+WSBWE_TK1[ihost]*elev+WSBWE_TK2[ihost]*elev*elev+
                        WSBWE_TK3[ihost]*Float32(t.dmr[i])+WSBWE_TK4[ihost]*PCTK+WSBWE_TK5[ihost]*MFT+
                        WSBWE_TK6[ihost]*MFM+WSBWE_TK7[ihost]*MFM*PCTK+WSBWE_TK8[ihost]*MFT*MFM)) : 0.0f0
                PART > 0.9f0 && (PART = 0.9f0)
                if PART > 0.0f0
                    FTKILL = H*PART; TOPH = H - FTKILL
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
            end
            # --- DG reduction ---
            DDS = DGI*(2.0f0*BARK*DBH+DGI)
            XD = wsbwe_bernp(ww, PEDDS[ihost,ISZI], 0.03f0)
            DDS *= XD
            DGn = sqrt((DBH*BARK)^2 + DDS) - BARK*DBH
            DGn < 0.0f0 && (DGn = 0.0f0)
            # --- HTG reduction ---
            if HTG > 0.0f0
                if PEDDS[ihost,ISZI] < 0.99f0
                    XH = PEHTG[ihost,ISZI]+((1.0f0-PEHTG[ihost,ISZI])/(1.0f0-PEDDS[ihost,ISZI])*(XD-PEDDS[ihost,ISZI]))
                else
                    XH = wsbwe_bernp(ww, PEHTG[ihost,ISZI], 0.03f0)
                end
                HTG *= XH; HTG < 0.0f0 && (HTG = 0.0f0)
            end
            # --- mortality (Marsden) ---
            KTK = (ITR==0 || NRM==0) ? 0.0f0 :
                  10.0f0 - Float32(wsbwe_ifix(Float32(ITR)/Float32(NRM)*10.0f0 + 0.5f0))
            PR = wsbwe_mort_pr(ihost, elev, PNTBA[Int(t.plot_id[i])], PNTHBA[Int(t.plot_id[i])], MFT, MFM, KTK)
            BASE = wk2[i]/prob[i]
            PR = 1.0f0 - PR
            PR = NOBWYR > 0 ? wsbwe_powi(PR, IBWYR)*wsbwe_pow(1.0f0-BASE, FA) : wsbwe_powi(PR, IBWYR)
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
        end
    end
    wsbwe_prb!(ww, sit, IFHOST, ns, t.species, t.height, t.ht_growth, prob, ibwspm, iy_st + ifint)
    return nothing
end
