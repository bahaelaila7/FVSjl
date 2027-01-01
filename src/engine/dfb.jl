# =============================================================================
# Douglas-fir Beetle (DFB) impact model — dfb/*.f
# =============================================================================
# FVS structure (dfb/, 29 Fortran files):
#   * DFBINT  (dfbint.f)  — one-time init of the DFBCOM defaults + RNG seed
#                           (called from INITRE); ported here as `dfb_defaults!`.
#   * DFBIN   (dfbin.f)   — the DFBEETLE keyword-block reader (initre option 100,
#                           analogous to RDIN option 101); ported as `kw_dfbin!`.
#   * DFBGO   (dfbgo.f)   — per-cycle "does an outbreak fire in this stand this
#                           cycle" gate (grincr.f). STOCHASTIC unless MANSTART.
#   * DFBDRV  (dfbdrv.f)  — cycle driver: DFBDBH → DFBMOD → DFBMRT (gradd.f).
#   * DFBDBH  (dfbdbh.f)  — DETERMINISTIC: build START[] = DF trees/ac per size
#                           class. Ported as `dfb_dbh_start`.
#   * DFBER   (dfber.f)   — DETERMINISTIC: stand statistics BA9/BADF9/A45DBH/
#                           PBADF4 and the min-condition flag. Ported as `dfb_er`.
#   * DFBPRB  (dfbprb.f)  — DETERMINISTIC: stand-outbreak probability PROTBK.
#                           Ported as `dfb_prb`.
#   * DFBIND  (dfbind.f)  — DETERMINISTIC: DBH → size class 1..20. `dfb_ind`.
#   * DFBMOD  (dfbmod.f)  — STOCHASTIC: DFKILL = BACHLO(EXPCTD,EXSTDV,DFBRAN)*…
#                           (a normal draw) + the CUROUTBK/LINPRG in-progress branch. `dfb_mod`.
#   * DFBMRT  (dfbmrt.f)  — applies DFKILL to WK2 (mortality). Depends on DFBMOD.
#   * DFBSCH  (dfbsch.f)  — RANSCHED regional-outbreak auto-scheduler. `dfb_schedule!`.
#   * DFBWIN  (dfbwin.f)  — WINDTHR windthrow mortality + OKILL feed. `dfb_win!`/`dfb_win_kernel!`.
#   * DFBINV  (dfbinv.f)  — CUROUTBK pre-killed-DF count from the treelist. `dfb_inv!`.
#   * DFBRAN  (dfbran.f)  — the model's OWN Lehmer/MINSTD LCG (NOT the FVS ZRAND
#                           stream): S1 = mod(16807·S0, 2147483647); u = S1/2^31.
#                           seed default ORSEED = 55329. Entries DFBNSD/DFBGSD/
#                           DFBCSD. Reimplemented in Julia when DFBMOD is ported;
#                           NEVER FFI'd.
#   * dfblkd<v>.f          — per-variant BLOCK DATA (WINSUC windthrow suscept.,
#                           IFVSSP crosswalk, PERDD, ROWDOM, IDFSPC = FVS species
#                           number of Douglas-fir). Variants with real dfb: BC,
#                           BM, CI, CR, EC, IE, PN, TT, UT (+ generic dfblkd.f).
#                           Every other variant links the base/exdfb.f NO-OP stub.
#
# Compared with the program built from today's dfb/ (test/fixtures/insects/build_reference.sh); see docs/FVS_SOURCE_BUGS.md, "Insect models".
#
# Float32 discipline: DFB's Fortran is REAL (Float32). Every arithmetic result
# here is Float32 so the port is bit-identical to the oracle. The 0.005454154
# basal-area-factor constant, the accumulation order, and IFIX truncation are
# reproduced exactly.
# =============================================================================

const DFB_BAF = 0.005454154f0   # basal-area factor: BA = DFB_BAF·DBH²·TPA (dfber.f/dfbmrt.f)
# PERDD (dfblkd*.f) — cumulative fraction of the 4-year outbreak's kill realized by outbreak-year
# IYOUT. Identical across every DFB-linked variant (a model constant, not variant data). Used by the
# CUROUTBK/LINPRG in-progress-outbreak branch of DFBMOD (1-based; IYOUT ∈ 1..4).
const DFB_PERDD = (0.30f0, 0.80f0, 0.95f0, 1.00f0)

"What DFB and LPMPB keep for their text reports (DFBCOM and MPBCOM: PRBDFB/PRBMPB, WORKIN, IDFBYR, LXNOTE) and the reports so far."
Base.@kwdef mutable struct InsectRpt
    io::IOBuffer = IOBuffer()                      # JODFB / JOMPB: a scratch unit copied to the main report at the end
    xio::Union{Nothing,IOBuffer} = nothing         # JODFBX / JOMPBX: the file of DFBECHO / MPBECHO
    xpath::String = ""
    note::Bool = false                             # LXNOTE: this model's first heading carries the note on combined models
    prob::Vector{Float32} = zeros(Float32, MAXCYC)
    work::Vector{Bool} = fill(false, MAXCYC + 1)
    year::Vector{Int} = zeros(Int, MAXCYC)         # IDFBYR
end

"""
    DfbState

Douglas-fir Beetle model state (FVS `DFBCOM`). Populated by `kw_dfbin!` and
seeded with the `DFBINT` defaults by `dfb_defaults!`. `active` mirrors `LDFBON`
(set true as soon as any DFB sub-keyword is read). The per-cycle engine seams
(`dfb_go!`/`dfb_win!`/`dfb_drv!`) and the pre-loop `dfb_setup!` are gated on `active`, so
a stand without a DFB block projects byte-identically.
"""
mutable struct DfbState <: AbstractDfbState
    active::Bool        # LDFBON  — DFB model is in use
    debug::Bool         # DEBUIN  — DEBUG keyword
    lbamod::Bool        # LBAMOD  — mortality distribution: false=DBH (default), true=BA (MORTDIS)
    ismeth::Int32       # ISMETH  — 1=MANSTART, 2=RANSTART (default 2)
    idbsch::Int32       # IDBSCH  — 1=MANSCHED, 2=RANSCHED (default 2)
    ilenth::Int32       # ILENTH  — outbreak length, years (default 4)
    iwait::Int32        # IWAIT   — min wait between regional outbreaks (default 10)
    ipast::Int32        # IPAST   — year of last recorded outbreak (default 1950)
    iyout::Int32        # IYOUT   — CUROUTBK: years an in-progress outbreak has run
    expctd::Float32     # EXPCTD  — expected DF trees killed per outbreak year (default 6.0)
    exstdv::Float32     # EXSTDV  — std-dev for the DFKILL normal draw (default 2.0)
    epiprb::Float32     # EPIPRB  — STOPROB user-specified inclusion probability (default 0.5)
    lepi::Bool          # LEPI    — STOPROB set
    prpwin::Float32     # PRPWIN  — WINDTHR proportion (default 0.8)
    minden::Float32     # MINDEN  — WINDTHR min stems/ac (default 0.0)
    mwinht::Float32     # MWINHT  — WINDTHR min tree height (default 20.0)
    okill::Float32      # OKILL   — extra windthrow mortality carried into DFB (default 0.0)
    orseed::Float32     # ORSEED  — DFBRAN seed (default 55329)
    dbevnt::Float32     # DBEVNT  — annual regional-outbreak probability (default 0.05)
    prekll::Float32     # PREKLL  — TPA already killed before model start (CUROUTBK/treelist)
    linprg::Bool        # LINPRG  — CUROUTBK: outbreak in progress at start
    linv::Bool          # LINV    — mortality-in-progress data comes from the treelist
    # scheduled manual outbreaks (MANSCHED IDT, OPNEW activity 2209) — matched by dfb_outbreak_due.
    mansched_years::Vector{Int32}
    ndated::Int                    # IDFBYR(41): MANSCHED dates above 40 read so far, those of an event's cards too
    windthr::Vector{Tuple{Int32,Float32,Float32}}   # WINDTHR activities 2210: (IDT, PRPWIN, MINDEN), each with its own parameters
    go::Bool                       # LDFBGO — this cycle's outbreak decision (DFBGO, grincr.f:418; DFBWIN may still set it)
    badf9::Float32                 # BADF9 / BA9 as DFBER left them at the DFBGO call (DFBMOD and DFBMRT read them after growth)
    ba9::Float32
    # RANSCHED (IDBSCH=2): the auto-scheduled regional-outbreak cycles (1-based FVS ICYC),
    # computed once before the cycle loop by DFBSCH (dfbsch.f) from the DFBRAN stream seeded at
    # ORSEED (NOT +1128). Empty on the MANSCHED path (mansched_years is used instead).
    scheduled_cycles::Vector{Int}
    scheduled::Bool                # DFBSCH has run for this stand (idempotent guard)
    # DFBRAN Lehmer/MINSTD state (dfbran.f COMMON /DFRCOM/ S0). NaN until the first draw, when it is
    # seeded to ORSEED+1128 — the DFBSCH end-of-routine reset (dfbsch.f:180, TSEED=ORSEED+1128D0;
    # DFBCSD) that FVS applies once before the cycle loop. On the MANSTART/MANSCHED path DFBMOD's
    # BACHLO is the only DFBRAN consumer, so lazy-seeding at first draw is stream-identical.
    rng_s0::Float64
    out::InsectRpt
end

"""
    dfb_defaults!(...) → DfbState

FVS `DFBINT` (dfbint.f): the DFB run-time defaults. Called when the first
DFBEETLE keyword is seen.
"""
function dfb_defaults!()
    return DfbState(
        false,          # active (LDFBON)
        false,          # debug
        false,          # lbamod
        Int32(2),       # ismeth  (RANSTART)
        Int32(2),       # idbsch  (RANSCHED)
        Int32(4),       # ilenth
        Int32(10),      # iwait
        Int32(1950),    # ipast
        Int32(0),       # iyout
        6.0f0,          # expctd
        2.0f0,          # exstdv
        0.5f0,          # epiprb
        false,          # lepi
        0.8f0,          # prpwin
        0.0f0,          # minden
        20.0f0,         # mwinht
        0.0f0,          # okill
        55329.0f0,      # orseed
        0.05f0,         # dbevnt
        0.0f0,          # prekll
        false,          # linprg
        false,          # linv
        Int32[],        # mansched_years
        0,              # ndated
        Tuple{Int32,Float32,Float32}[],   # windthr
        false,          # go
        0.0f0,          # badf9
        0.0f0,          # ba9
        Int[],          # scheduled_cycles (RANSCHED)
        false,          # scheduled
        NaN,            # rng_s0 (DFBRAN S0) — lazy-seeded to ORSEED+1128 on first draw
        InsectRpt(),
    )
end

# -----------------------------------------------------------------------------
# DFBIND (dfbind.f) — map a tree DBH to a DFB size class 1..20 (deterministic)
# -----------------------------------------------------------------------------
"""
    dfb_ind(dbh) -> Int

FVS `DFBIND`: `IVAL = IFIX(DBH)`; `SZNDX = IVAL/2 + MOD(IVAL,2)`, clamped to
[1,20]. `IFIX` truncates toward zero (matches Fortran on the non-negative DBH
this model ever sees).
"""
@inline function dfb_ind(dbh::Float32)::Int
    ival = trunc(Int, dbh)          # IFIX — truncate toward zero
    szndx = div(ival, 2) + mod(ival, 2)
    szndx > 20 && (szndx = 20)
    szndx < 1  && (szndx = 1)
    return szndx
end

# -----------------------------------------------------------------------------
# DFBDBH (dfbdbh.f) — START[] = DF trees/ac binned by DFB size class
# -----------------------------------------------------------------------------
"""
    dfb_dbh_start(df_dbh, df_tpa) -> Vector{Float32}(20)

FVS `DFBDBH`: for every Douglas-fir record (in the stand's species-sorted IND1
order), add its TPA (PROB) to `START[dfb_ind(dbh)]`. `df_dbh`/`df_tpa` are the
DF records already in IND1 order. Float32 accumulation, in order.
"""
function dfb_dbh_start(df_dbh::AbstractVector{Float32}, df_tpa::AbstractVector{Float32})
    start = zeros(Float32, 20)
    @inbounds for i in eachindex(df_dbh)
        i3 = dfb_ind(df_dbh[i])
        start[i3] += df_tpa[i]
    end
    return start
end

# -----------------------------------------------------------------------------
# DFBER (dfber.f) — stand statistics + minimum-outbreak-condition flag
# -----------------------------------------------------------------------------
"""
    dfb_er(all_dbh, all_tpa, df_dbh, df_tpa, ba) -> (ba9, badf9, a45dbh, pbadf4, lmin)

FVS `DFBER`. `all_*` are every ITRN tree record (for BA9 = stand basal area in
stems ≥9″); `df_*` are the Douglas-fir records in IND1 order; `ba` is the stand
basal area (PLOT `BA`). Returns the stand statistics and `lmin` (NOER: minimum
conditions met = at least 1 TPA of DF ≥4.5″). All Float32, accumulation in order.
"""
function dfb_er(all_dbh::AbstractVector{Float32}, all_tpa::AbstractVector{Float32},
                df_dbh::AbstractVector{Float32}, df_tpa::AbstractVector{Float32},
                ba::Float32)
    ba9    = 0.0f0
    badf45 = 0.0f0
    badf9  = 0.0f0
    a45dbh = 0.0f0
    tdf45  = 0.0f0
    pbadf4 = 0.0f0

    # BA9: basal area of ALL stand trees with DBH ≥ 9.0
    @inbounds for ii in eachindex(all_dbh)
        if all_dbh[ii] >= 9.0f0
            ba9 += DFB_BAF * all_dbh[ii] * all_dbh[ii] * all_tpa[ii]
        end
    end

    lmin = true
    if isempty(df_dbh)
        return (ba9 = ba9, badf9 = badf9, a45dbh = a45dbh, pbadf4 = pbadf4, lmin = false)
    end

    @inbounds for ii in eachindex(df_dbh)
        p = df_tpa[ii]
        d = df_dbh[ii]
        badf = DFB_BAF * d * d * p
        if d >= 4.5f0
            tdf45  += p
            a45dbh += d * p
            badf45 += badf
        end
        if d >= 9.0f0
            badf9 += badf
        end
    end

    if tdf45 < 1.0f0
        # not enough DF for an outbreak
        return (ba9 = ba9, badf9 = badf9, a45dbh = a45dbh, pbadf4 = pbadf4, lmin = false)
    end

    pbadf4 = badf45 / ba
    a45dbh = a45dbh / tdf45
    return (ba9 = ba9, badf9 = badf9, a45dbh = a45dbh, pbadf4 = pbadf4, lmin = lmin)
end

# -----------------------------------------------------------------------------
# DFBPRB (dfbprb.f) — stand-outbreak probability
# -----------------------------------------------------------------------------
"""
    dfb_prb(a45dbh, pbadf4, badf9, ba9) -> Float32

FVS `DFBPRB`: 0 unless A45DBH ≥ 9 and PBADF4 ≥ 0.25; then BADF9/BA9, capped 0.9.
"""
function dfb_prb(a45dbh::Float32, pbadf4::Float32, badf9::Float32, ba9::Float32)::Float32
    protbk = 0.0f0
    a45dbh < 9.0f0  && return protbk
    pbadf4 < 0.25f0 && return protbk
    protbk = badf9 / ba9
    protbk > 0.9f0 && (protbk = 0.9f0)
    return protbk
end

# -----------------------------------------------------------------------------
# DFBRAN (dfbran.f) — the DFB model's own double-precision Lehmer/MINSTD LCG.
# -----------------------------------------------------------------------------
"""
    dfb_rand!(d) -> Float32

FVS `DFBRAN`: `S1 = DMOD(16807·S0, 2147483647)`; `SEL = REAL(S1 / 2147483648)`; `S0 = S1`.
`S0`/`S1` are DOUBLE (COMMON /DFRCOM/), so the modular step is exact integer arithmetic; only
the returned uniform `SEL` is truncated to Float32. Lazy-seeds `S0 = ORSEED + 1128` the first
time (the DFBSCH end reset, dfbsch.f:180). NEVER FFI'd — a faithful reimplementation.
"""
@inline function dfb_rand!(d::DfbState)::Float32
    isnan(d.rng_s0) && (d.rng_s0 = Float64(d.orseed) + 1128.0)   # DFBSCH: S0 = ORSEED + 1128
    s1 = rem(16807.0 * d.rng_s0, 2147483647.0)                   # DMOD (exact, values < 2^31)
    d.rng_s0 = s1
    return Float32(s1 / 2147483648.0)                            # SEL = REAL(S1 / 2^31)
end

# -----------------------------------------------------------------------------
# BACHLO (base/bachlo.f) — normal draw via Batchelor composite rejection, over DFBRAN.
# -----------------------------------------------------------------------------
"""
    dfb_bachlo(xbar, stdev, d) -> Float32

FVS `BACHLO(XBAR,STDEV,DFBRAN)`: a Batchelor composite-rejection normal draw consuming three
DFBRAN uniforms per attempt. Returns `XBAR` when `STDEV ≤ 0`. In the common `U ≤ 2/3` (uniform)
branch the RETURNED variate `X = 1.5·U` carries NO transcendental, so the draw is bit-exact
regardless of the platform `log`; `log` only enters the accept/reject test `Y = −ln(R1) ≤ Z`
and the `U > 2/3` exponential branch. Float32 throughout to mirror the REAL Fortran.
"""
function dfb_bachlo(xbar::Float32, stdev::Float32, d::DfbState)::Float32
    stdev <= 0.0f0 && return xbar
    @inbounds while true
        u  = dfb_rand!(d)
        r1 = dfb_rand!(d)
        r2 = dfb_rand!(d)
        local x::Float32, z::Float32
        if u <= (2.0f0 / 3.0f0)
            x = 1.5f0 * u
            z = 0.5f0 * x * x
        else
            zz = 3.0f0 * u - 2.0f0
            zz < 0.001f0 && continue                # GOTO 10: redraw all three
            x = 1.0f0 - 0.5f0 * flog(zz)             # ALOG
            z = 0.5f0 * (x - 2.0f0)^2
        end
        y = -flog(r1)                                # −ALOG(R1)
        y <= z && continue                          # reject → GOTO 10
        r2 >= 0.5f0 && (x = -x)
        return x * stdev + xbar
    end
end

# -----------------------------------------------------------------------------
# DFBMOD (dfbmod.f) — projected DF trees/ac killed this outbreak (the NEW-outbreak path).
# -----------------------------------------------------------------------------
"""
    dfb_mod(d, badf9, ba9, numyrs, icyc) -> Float32 (DFKILL)

FVS `DFBMOD`. New-outbreak (`.ELSE.`) branch:
`DFKILL = BACHLO(EXPCTD,EXSTDV,DFBRAN)·(BADF9/BA9)·NUMYRS + OKILL`, redrawn while `< 0`.

CUROUTBK in-progress-outbreak branch (`LINPRG .AND. ICYC == 1`, dfbmod.f:74):
`NUMYRS = NUMYRS − IYOUT` (recomputed but unused in the kill), then
* `IYOUT > 4` → `DFKILL = 0` (outbreak assumed over);
* `PREKLL ≤ 0` (mortality unknown / from the treelist) → redraw-while-<0
  `DFKILL = BACHLO(EXPCTD,EXSTDV)·(BADF9/BA9)·4.0·(1 − PERDD[IYOUT])`;
* `PREKLL > 0` (user-entered kill) → deterministic `DFKILL = PREKLL/PERDD[IYOUT] − PREKLL`.

`NUMYRS` is INTEGER promoted to REAL; Float32 with left-to-right associativity as the Fortran.
"""
function dfb_mod(d::DfbState, badf9::Float32, ba9::Float32, numyrs::Int, icyc::Int)::Float32
    share = ba9 > 0f0 ? badf9 / ba9 : 0f0             # no trees of 9 inches and more: nothing to kill (FVS divides 0 by 0)
    if d.linprg && icyc == 1
        iyout = Int(d.iyout)
        iyout > 4 && return 0.0f0                     # outbreak too long: assumed over
        p = @inbounds DFB_PERDD[iyout]                # IYOUT ∈ 1..4
        if d.prekll <= 0.0f0
            @inbounds while true
                dfkill = dfb_bachlo(d.expctd, d.exstdv, d) * share * 4.0f0 * (1.0f0 - p)
                dfkill >= 0.0f0 && return dfkill
            end
        else
            return d.prekll / p - d.prekll           # deterministic — no DFBRAN draw
        end
    end
    @inbounds while true
        dfkill = dfb_bachlo(d.expctd, d.exstdv, d) * share * Float32(numyrs) + d.okill
        dfkill >= 0.0f0 && return dfkill
    end
end

# -----------------------------------------------------------------------------
# DFBMRT (dfbmrt.f) — distribute DFKILL to WK2 over the DF records with DBH ≥ 9 (DCLAS ≥ 5).
# -----------------------------------------------------------------------------
"""
    dfb_mrt!(wk2, prob, dbh, dfidx, dfkill, badf9, lbamod, okill)

FVS `DFBMRT`: for every Douglas-fir record (`dfidx`, IND1 order) of 9" and more (DFBIND class ≥ 5), `TAMORT = DFKILL·(D·P/SUMDBH)`
(default) or `DFKILL·BA/BADF9` (MORTDIS), at most `P`. `WK2 = WK2 + TAMORT` after a windthrow (`OKILL > 0`), else `max(WK2, TAMORT)`,
then at most `PROB`. SUMDBH accumulates in IND1 order. `tot` (LIVEDF, DEADDF, CFTVOL by class) is filled for the report.
"""
function dfb_mrt!(wk2::AbstractVector{Float32}, prob::AbstractVector{Float32}, dbh::AbstractVector{Float32},
                  dfidx::AbstractVector{<:Integer}, dfkill::Float32, badf9::Float32, lbamod::Bool, okill::Float32;
                  tot::Union{Nothing,Matrix{Float32}} = nothing, cfv::AbstractVector{Float32} = dbh)
    sumdbh = 0.0f0
    if !lbamod
        @inbounds for j in dfidx
            dbh[j] >= 9.0f0 && (sumdbh += prob[j] * dbh[j])
        end
    end
    tot === nothing || (tot[:, 1] = dfb_dbh_start(view(dbh, dfidx), view(prob, dfidx)))   # DFBDBH: LIVEDF starts as START
    @inbounds for j in dfidx
        p = prob[j]; dd = dbh[j]
        tamort = 0.0f0
        if dfb_ind(dd) >= 5
            tamort = lbamod ? dfkill * (DFB_BAF * dd * dd * p) / badf9 : dfkill * (dd * p / sumdbh)
            tamort > p && (tamort = p)
        end
        if tot !== nothing
            k = dfb_ind(dd)
            tot[k, 1] = tot[k, 1] - tamort; tot[k, 2] = tot[k, 2] + tamort
            tot[k, 3] = tot[k, 3] + tamort * cfv[j]
        end
        if okill > 0.0f0
            wk2[j] = wk2[j] + tamort
        elseif tamort > wk2[j]
            wk2[j] = tamort
        end
        wk2[j] > p && (wk2[j] = p)
    end
    return nothing
end

# -----------------------------------------------------------------------------
# DFB variant gate — the FVS species number of Douglas-fir (dfblkd<v>.f IDFSPC).
# -----------------------------------------------------------------------------
"""
    dfb_idfspc(variant) -> Int

The FVS species index of Douglas-fir for a DFB-linked variant (dfblkd<v>.f `IDFSPC`): 3 for
BC/BM/CI/CR/EC/IE/KT/TT/UT, 16 for PN; for the variants FVS has no file for, data/insect_hosts.csv. `0` (no Douglas-fir) keeps
the DFB seam inert.
"""
function dfb_idfspc(variant)::Int
    (variant isa BritishColumbia || variant isa BlueMountains || variant isa CentralIdaho ||
     variant isa CentralRockies || variant isa EastCascades || variant isa InlandEmpire || variant isa Kootenai ||
     variant isa Teton || variant isa Utah) && return 3
    variant isa PacificNorthwest && return 16
    h = insect_hosts(variant)
    return h === nothing ? 0 : h.idfspc
end

# -----------------------------------------------------------------------------
# DFBWIN windthrow tables (dfblkd<v>.f) — shared WINSUC + per-variant IFVSSP crosswalk.
# -----------------------------------------------------------------------------
# WINSUC: the DFB model's 39 species-susceptibility-to-windthrow values (identical in every
# dfblkd<v>.f — a model constant, indexed by the DFB species number via IFVSSP).
const DFB_WINSUC = Float32[
    0.028, 0.083, 0.056, 0.139, 0.111, 0.111, 0.028, 0.139, 0.139, 0.056,
    0.111, 0.042, 0.139, 0.111, 0.056, 0.098, 0.028, 0.056, 0.056, 0.139,
    0.139, 0.0,   0.0,   0.056, 0.139, 0.0,   0.028, 0.056, 0.0,   0.042,
    0.056, 0.0,   0.0,   0.111, 0.056, 0.056, 0.0,   0.0,   0.139,
]
# IFVSSP: FVS-species → DFB-species crosswalk (into WINSUC). Per-variant (dfblkd<v>.f). ROWDOM is
# 80.0 for every species in every variant, MWINHT the DFBINT default 20.0 — carried as scalars.
const _DFB_IFVSSP_IE = Int[1,2,3,4,5,6,7,8,9,10,11,22,23,36,33,26,38,19,24,30,30,18,17]
const _DFB_IFVSSP_KT = Int[1,2,3,4,5,6,7,8,9,10,30]                      # dfblkd.f, "for the variants NI, CI, and KT"
# dfblkdcr.f has no IFVSSP; dfbincr.f sets it for the 11 species a model type had before CR got its 38. The root disease model numbers its
# species as the beetle does (1-39) and rd/rdblk1cr.f maps the 38 (IRTSPC); its 40, not a host, which only paper birch has, is OTH = 30 here, as in
# dfblkdie.f (docs/patches/insects_dfb_cr.patch).
const _DFB_IFVSSP_CR = Int[9,21,3,4,13,11,6,2,33,23,7,33,10,22,1,26,20,8,25,19,24,24,18,29,18,29,29,30,26,26,26,26,33,33,33,10,17,18]
const _DFB_IFVSSP_PN = Int[16,13,4,9,15,8,39,34,14,8,7,31,12,1,10,3,35,6,5,11,18,18,
                           18,18,32,19,24,29,26,36,22,37,38,18,30,18,30,30,30]
const _DFB_IFVSSP_BC = Int[1,2,3,4,5,6,7,8,9,10,19,19,24,3,19]
const _DFB_IFVSSP_BM = Int[1,2,3,4,11,26,7,8,9,10,22,23,38,34,19,24,17,18]
const _DFB_IFVSSP_CI = Int[1,2,3,4,5,6,7,8,9,10,22,38,19,26,30,23,24,17,18]
const _DFB_IFVSSP_EC = Int[1,2,3,16,6,4,7,8,9,10,5,11,38,22,39,13,36,34,26,18,18,18,
                           18,32,18,19,24,29,18,30,17,18]
const _DFB_IFVSSP_TT = Int[22,23,3,33,20,19,7,8,9,10,26,26,18,18,24,30,17,18]
const _DFB_IFVSSP_UT = Int[22,23,3,13,20,19,7,8,9,10,33,26,18,33,26,26,33,24,24,30,18,30,17,18]
"""
    dfb_ifvssp(variant) -> Vector{Int} | nothing

The FVS-species → DFB-species (WINSUC) crosswalk (dfblkd<v>.f `IFVSSP`, or data/insect_hosts.csv).
`nothing` for a variant without one.
"""
function dfb_ifvssp(variant)
    variant isa InlandEmpire     && return _DFB_IFVSSP_IE
    variant isa PacificNorthwest && return _DFB_IFVSSP_PN
    variant isa BritishColumbia  && return _DFB_IFVSSP_BC
    variant isa CentralRockies   && return _DFB_IFVSSP_CR
    variant isa Kootenai         && return _DFB_IFVSSP_KT
    variant isa BlueMountains    && return _DFB_IFVSSP_BM
    variant isa CentralIdaho     && return _DFB_IFVSSP_CI
    variant isa EastCascades     && return _DFB_IFVSSP_EC
    variant isa Teton            && return _DFB_IFVSSP_TT
    variant isa Utah             && return _DFB_IFVSSP_UT
    h = insect_hosts(variant)
    return h === nothing || isempty(h.dfb) ? nothing : h.dfb
end

# -----------------------------------------------------------------------------
# DFBWIN (dfbwin.f) — Douglas-fir Beetle windthrow: WK2 windthrow mortality + OKILL feed.
# -----------------------------------------------------------------------------
"""
    dfb_win_kernel!(order, isct, dbh, ht, prob, pct, wk2, ifvssp, rowdom, mwinht, crash, thresh, idfspc)
        -> (df9kil, telig)

FVS `DFBWIN` (dfbwin.f) numeric core. `order`/`isct` are IND1/ISCT. A record is eligible when `PCT ≥ ROWDOM(=80)` and
`HT > MWINHT(=20)`; `ELIGBL(ISPI)` = Σ eligible PROB, `TOTSUC` = Σ WINSUC over the `SPCNUM` species present. When `TELIG ≥ THRESH` each
eligible record gets `WK2 += PROB·PRPMRT`, `PRPMRT = (CRASH·ELIGBL·(WINSUC/(TOTSUC/SPCNUM)))/ELIGBL ≤ 0.95`, at most `PROB−1e-6`.
`DF9KIL` = Σ WK2 of the eligible Douglas-fir of 9" and more. Mutates `wk2`.
"""
function dfb_win_kernel!(order::AbstractVector{<:Integer}, isct::AbstractMatrix{<:Integer}, dbh::AbstractVector{Float32},
                         ht::AbstractVector{Float32}, prob::AbstractVector{Float32}, pct::AbstractVector{Float32},
                         wk2::AbstractVector{Float32}, ifvssp::AbstractVector{<:Integer}, rowdom::Float32, mwinht::Float32,
                         crash::Float32, thresh::Float32, idfspc::Int; tr::Union{Nothing,Function} = nothing)
    maxsp = length(ifvssp)
    eligbl = zeros(Float32, maxsp)
    totsuc = 0.0f0; spcnum = 0.0f0
    elig(i) = pct[i] >= rowdom && ht[i] > mwinht
    @inbounds for sp in 1:maxsp                       # DO 300
        isct[sp, 1] > 0 || continue
        spcnum += 1.0f0
        totsuc += DFB_WINSUC[ifvssp[sp]]
        for jj in isct[sp, 1]:isct[sp, 2]
            i = order[jj]
            elig(i) && (eligbl[sp] += prob[i])
        end
    end
    telig = 0.0f0
    @inbounds for sp in 1:maxsp; telig += eligbl[sp]; end
    df9kil = 0.0f0; totkll = 0.0f0
    tr === nothing || tr(0, telig, 0f0)
    telig >= thresh || return (df9kil, telig, totkll)
    tr === nothing || tr(1, crash, totsuc)
    @inbounds for sp in 1:maxsp                       # DO 600
        eligbl[sp] > 0.0f0 || continue
        prp = (crash * eligbl[sp] * (DFB_WINSUC[ifvssp[sp]] / (totsuc / spcnum))) / eligbl[sp]
        prp > 0.95f0 && (prp = 0.95f0)
        tr === nothing || tr(2, prp, 0f0, sp)
        for jj in isct[sp, 1]:isct[sp, 2]
            i = order[jj]
            elig(i) || continue
            tr === nothing || tr(3, wk2[i], prob[i], i)
            wk2[i] = wk2[i] + prob[i] * prp
            prob[i] - wk2[i] < 1.0f-6 && (wk2[i] = prob[i] - 1.0f-6)
            tr === nothing || tr(4, wk2[i], prob[i], i)
            (sp == idfspc && dbh[i] >= 9.0f0) && (df9kil = df9kil + wk2[i])
            totkll = totkll + wk2[i]
        end
    end
    return (df9kil, telig, totkll)
end

"""
    dfb_win!(s, prob, wk2)

FVS `DFBWIN` (gradd.f:72, before `DFBDRV`), on the post-TRIPLE list at full PROB. OPGET takes the last WINDTHR activity due this cycle, with
that activity's own PRPWIN/MINDEN. A windthrow that kills at least 1 large Douglas-fir per acre starts the outbreak itself when a regional
one is scheduled and DFBGO had declined it (dfbwin.f: no LMIN test, no draw), and feeds OKILL. Too few eligible trees: OPREDT moves the
activities dated exactly IY(ICYC) to the next cycle.
"""
function dfb_win!(s::StandState, prob::AbstractVector{Float32}, wk2::AbstractVector{Float32})
    d = s.dfb
    (d === nothing || !d.active) && return nothing
    c = s.control; cyc = Int(c.cycle)
    k = 0; kd = typemin(Int)                                   # OPFIND/OPGET(NTODO): the last by date, then input order
    @inbounds for (i, a) in enumerate(d.windthr)
        dfb_activity_due((a[1],), s) || continue
        yr = act_year(s, a[1])
        yr >= kd && (k = i; kd = yr)
    end
    k == 0 && return nothing
    idfspc = dfb_idfspc(s.variant); ifvssp = dfb_ifvssp(s.variant)
    (idfspc == 0 || ifvssp === nothing) && return nothing      # no DFB block data for this variant
    t = s.trees
    crash, thresh = d.windthr[k][2], d.windthr[k][3]
    df9kil, telig, totkll = dfb_win_kernel!(s.scratch.idx1, c.sp_count_tab, t.dbh, t.height, prob, t.crown_ratio, wk2, ifvssp,
                                    80.0f0, d.mwinht, crash, thresh, idfspc;
                                    tr = d.debug && rpt_on(s) ? (k, a, b, i = 0) -> _dfb_win_debug(s, k, a, b, Int(i)) : nothing)
    if telig >= thresh
        op_done!(s, op_find!(s, 2210), cycle_year_at(c, cyc))
        if df9kil >= 1.0f0
            if !d.go && dfb_outbreak_due(d, s)
                d.go = true; d.out.work[cyc+1] = true
                dfb_acts_done!(s, cycle_year_at(c, cyc); rank = 78)
            end
            d.go && (d.okill = df9kil)
        end
        dfb_win_report!(s, d, cyc + 1, totkll, df9kil)
    else
        iy0 = Int(cycle_year_at(c, cyc)); iy1 = run_dated(Int32(cycle_year_at(c, cyc + 1)))
        @inbounds for i in eachindex(d.windthr)
            a = d.windthr[i]
            dfb_activity_due((a[1],), s) && act_year(s, a[1]) == iy0 && (a[1] > 0 ? (d.windthr[i] = (iy1, a[2], a[3])) : push!(d.windthr, (iy1, a[2], a[3])))
        end
        op_redt!(s, 2210, iy0, cycle_year_at(c, cyc + 1)); op_incr!(s, _op_iy(s), cyc + 1, _op_ncyc(s))
    end
    return nothing
end

"OPFIND for an insect model's activity list (`years` = the dates given on its cards): one of them is due this cycle."
dfb_activity_due(years, s::StandState)::Bool = any(d -> act_due(s, Int(d)), years)

# -----------------------------------------------------------------------------
# DFBSCH (dfbsch.f) — RANSCHED auto-scheduler: draw the regional-outbreak cycles.
# -----------------------------------------------------------------------------
"""
    dfb_schedule!(d, c)

FVS `DFBSCH` (dfbsch.f), called once from MAIN (fvs.f:143) BEFORE the cycle loop. On the RANSCHED
path (`IDBSCH == 2`) it walks the DFBRAN stream — seeded at `ORSEED` (the DFBINT/blockdata seed,
NOT the `+1128` cycle-loop seed) — treating each draw as one calendar year and scheduling a regional
outbreak (OPNEW activity 2208) whenever `RAND ≤ DBEVNT`. Between outbreaks it waits `IWAIT` years
plus the `NYR` draws it took to hit the probability, snaps the outbreak to the enclosing FVS cycle
(the cycle year ≤ the drawn year), and continues until the next outbreak would fall past
`IY(NCYC)+10` or the schedule reaches the final cycle. The resulting 1-based cycle numbers are the
regional-outbreak cycles `DFBGO`'s OPFIND then matches. `DFBSCH` ends by resetting the seed to
`ORSEED+1128` (dfbsch.f:180) — modelled here by leaving `d.rng_s0` lazy-seeded to `ORSEED+1128`, so
the cycle-loop draws are stream-identical whether or not scheduling consumed draws. On MANSCHED the
loop is skipped (only the seed reset applies) so this is a no-op there.
"""
function dfb_schedule!(d::DfbState, c)
    d.scheduled = true
    d.idbsch == Int32(2) || return nothing         # only RANSCHED walks the stream (else: seed reset only)
    cyc = dfb_sch_cycles(d, c)[1]; n = max(Int(c.ncycle_eff), 1)
    # The activity is dated IY(IYI), before OPEXPN: a year from 1 to 40 is then read as a cycle number, year 0 as every cycle (a run from year 0)
    d.scheduled_cycles = sort!(unique(k for y in (Int(cycle_year_at(c, i - 1)) for i in cyc) for k in 1:n
                                      if opexpn_due(c, y, cycle_year_at(c, k - 1), cycle_year_at(c, k), k)))
    return nothing
end

"The walk itself: the outbreak cycles, and whether DFBSCH gave up because the event probability is too small (its message)."
function dfb_sch_cycles(d::DfbState, c)::Tuple{Vector{Int},Bool}
    cyc = Int[]
    ncyc = max(Int(c.ncycle_eff), 1)
    iy(k) = Int(cycle_year_at(c, k - 1))            # IY(k), 1-based Fortran subscript
    invyr  = iy(1)
    ifinyr = iy(ncyc) + 10
    iwait  = Int(d.iwait)
    dbevnt = d.dbevnt
    iprev  = Int(d.ipast)
    i1     = 1
    s0     = Float64(d.orseed)                       # DFBSCH start seed = ORSEED (no +1128)
    @inbounds while true                             # label 100
        nyr = 0
        found = false
        while true                                   # label 200
            s1 = rem(16807.0 * s0, 2147483647.0); s0 = s1
            rand = Float32(s1 / 2147483648.0)        # DFBRAN
            if rand <= dbevnt                        # GOTO 400: outbreak year found
                found = true; break
            end
            nyr += 1
            (iprev + iwait + nyr) >= ifinyr && return cyc, false   # past the run end (GOTO 1000)
            nyr < 100 || return cyc, true              # DBEVNT too small: warning + exit
        end
        found || return cyc, false
        next = iprev + iwait + nyr                   # label 400
        next < invyr && (next = invyr)
        iprev = next
        i = i1                                        # find enclosing cycle: first IY(I) > NEXT
        while i <= ncyc + 1 && iy(i) <= next      # IY goes on past the last cycle (fvs.f:110-114)
            i += 1
        end
        iyi = i - 1
        iyi <= ncyc && push!(cyc, iyi)   # OPNEW(2208) at IY(IYI) ⇒ regional outbreak in cycle IYI (after the last cycle: never due)
        i1 = iyi
        iyi >= ncyc && return cyc, false
        # RANSCHED 0 with a probability ≥ 1 stays in this year: live schedules it again until the activity table is full (OPNEW's KODE)
        iwait <= 0 && dbevnt >= 1f0 && return cyc, false
    end
end

"""
    dfb_inv!(d, killed_tpa)

FVS `DFBINV` (dfbinv.f), called once from MAIN (fvs.f:174) before the cycle loop. When CUROUTBK
requested the in-progress kill be taken from the tree list (`LINV`, no user PREKLL), it sums the
TPA (PROB) of the Douglas-fir records read in as recently DFB-killed — the trees `DAMCDS`/`DFBDAM`
flagged (damage code 3, severity ≥ 3, tree-history 6/7 ⇒ IMC 7) — into `PREKLL`. `killed_tpa` is
that list of per-record TPA. FVSjl's tree reader does not carry DFB damage/tree-history codes, so on
every currently-loadable stand this list is empty and `PREKLL` stays 0 (the DFBMOD `PREKLL ≤ 0`
BACHLO branch) — bit-exact with the oracle on iet01 (no DFB damage codes). The summation itself is
ported and unit-tested against synthetic records so the arithmetic is faithful when a reader ever
supplies the codes. No-op unless `LINV`.
"""
function dfb_inv!(d::DfbState, killed_tpa::AbstractVector{Float32})
    d.linv || return nothing
    isempty(killed_tpa) && return nothing
    acc = 0.0f0
    @inbounds for p in killed_tpa                    # DFBINV: PREKLL = Σ PROB(IPT(II)), in order
        acc += p
    end
    d.prekll = acc
    return nothing
end

"""
    dfb_setup!(s)

FVS `DFBSCH`/`DFBINV` seam (fvs.f:143/174), wired into `setup_growth!` after the cycle schedule
(`IY`) is built. Inert unless a DFB block is active; runs the RANSCHED auto-scheduler and the
CUROUTBK pre-killed-DF inventory count once per stand. Idempotent.
"""
function dfb_setup!(s::StandState)
    d = s.dfb
    (d === nothing || !d.active || d.scheduled) && return nothing
    dfb_schedule!(d, s.control)
    # DFBDAM (dampro.f, live records then dead): damage 3 with severity ≥ 3 on a record of IMC 7
    t = s.trees; killed = Float32[]
    if d.linv
        @inbounds for i in 1:(t.n + t.ndead)
            any(k -> t.damage[k, i] == 3 && t.damage[k+1, i] >= 3, (1, 3, 5)) && t.mort_code[i] == 7 && push!(killed, t.tpa[i])
        end
    end
    dfb_inv!(d, killed)
    return nothing
end

# -----------------------------------------------------------------------------
# DFBGO outbreak gate (dfbgo.f) — MANSTART/MANSCHED deterministic path.
# -----------------------------------------------------------------------------
"""
    dfb_outbreak_due(d, s) -> Bool

Whether a regional DFB outbreak activity (MANSCHED's code-2209, scheduled by dfbin.f option 9 at
date `IDT`) is due this cycle — the OPFIND(2208/2209) test in `DFBGO` (`act_due`).
"""
function dfb_outbreak_due(d::DfbState, s::StandState)::Bool
    # RANSCHED (IDBSCH=2): the DFBSCH-computed regional-outbreak cycles.
    (Int(s.control.cycle) + 1) in d.scheduled_cycles && return true
    # MANSCHED (IDBSCH=1): the user-scheduled OPNEW(2209) dates.
    return dfb_activity_due(d.mansched_years, s)
end

# -----------------------------------------------------------------------------
# DFBGO (grincr.f:418, before growth) and DFBDRV (gradd.f:74, after TRIPLE and DFBWIN).
# -----------------------------------------------------------------------------
"""
    dfb_go!(s)

FVS `DFBGO`: DFBER's stand statistics on the cycle-start list, then the outbreak decision `d.go`: a regional outbreak is scheduled
(activity 2208/2209), the minimum conditions hold (LMIN) and, with RANSTART, a DFBRAN draw falls below the outbreak probability.
Reads the IND1/ISCT of the caller's `species_sort!`.
"""
function dfb_go!(s::StandState)
    d = s.dfb
    (d === nothing || !d.active) && return nothing
    d.debug && rptl(s, " ** ENTERING SUBROUTINE DFBGO")        # dfbgo.f:76 … :176
    _dfb_go!(s, d)
    d.debug && rptl(s, " ** LEAVING SUBROUTINE DFBGO")
    return nothing
end
function _dfb_go!(s::StandState, d::DfbState)
    d.go = false
    idfspc = dfb_idfspc(s.variant)
    idfspc == 0 && return nothing
    t = s.trees
    dfidx = insect_sp_records(s, idfspc)
    r = dfb_er(view(t.dbh, 1:t.n), view(t.tpa, 1:t.n), t.dbh[dfidx], t.tpa[dfidx], s.plot.basal_area)
    d.badf9 = r.badf9; d.ba9 = r.ba9
    d.debug && (rptl(s, " ** ENTERING SUBROUTINE DFBER"); rptl(s, " ** LEAVING SUBROUTINE DFBER"))
    icyc = Int(s.control.cycle) + 1; yr = cycle_year_at(s.control, icyc - 1)
    protbk = d.lepi ? d.epiprb : dfb_prb(r.a45dbh, r.pbadf4, r.badf9, r.ba9)
    if d.debug && !d.lepi                                      # dfbprb.f:62
        rptl(s, "IN DFBPRB   *******************"); rptl(s, "A45DBH = ", r.a45dbh); rptl(s, "PBADF4 = ", r.pbadf4)
        rptl(s, "BADF9  = ", r.badf9); rptl(s, "BA9    = ", r.ba9); rptl(s, "PROTBK = ", protbk); rptl(s, "LEAVING DFBPRB   **************")
    end
    d.out.prob[icyc] = protbk; d.out.work[icyc] = false
    dfb_outbreak_due(d, s) || return nothing
    d.out.year[icyc] = yr
    r.lmin || return nothing
    d.go = d.ismeth == 1 || dfb_rand!(d) < protbk
    d.go && (d.out.work[icyc] = true; dfb_acts_done!(s, yr))
    return nothing
end

"OPDONE of the regional outbreak found (dfbgo.f, dfbwin.f): RANSCHED's 2208, else MANSCHED's 2209; the last one found."
function dfb_acts_done!(s::StandState, year::Integer; rank::Integer = 58)
    n = op_find!(s, 2208); n == 0 && (n = op_find!(s, 2209))
    n == 0 || op_done!(s, n, year; rank = rank)
    return nothing
end

"""
    dfb_drv!(s, prob, wk2, fint)

FVS `DFBDRV` (DFBMOD → DFBMRT) on the post-TRIPLE list at full PROB: DFKILL from the go-stage BADF9/BA9, spread over the large Douglas-fir.
"""
function dfb_drv!(s::StandState, prob::AbstractVector{Float32}, wk2::AbstractVector{Float32}, fint::Real)
    d = s.dfb::DfbState
    d.debug && rptl(s, " ** ENTERING SUBROUTINE DFBDRV")       # dfbdrv.f:33, dfbmod.f:118, dfbmrt.f:78, :185
    numyrs = min(Int(d.ilenth), round(Int, fint), 10)          # dfbmod.f: min(ILENTH, IFINT), at most 10
    dfkill = dfb_mod(d, d.badf9, d.ba9, numyrs, Int(s.control.cycle) + 1)
    d.debug && (rptl(s, " ** LEAVING SUBROUTINE DFBMOD"); rptl(s, " ** ENTERING SUBROUTINE DFBMRT"))
    df = insect_sp_records(s, dfb_idfspc(s.variant))
    tot = rpt_on(s) || d.out.xio !== nothing ? zeros(Float32, 20, 3) : nothing
    dfb_mrt!(wk2, prob, s.trees.dbh, df, dfkill, d.badf9, d.lbamod, d.okill; tot = tot, cfv = s.trees.cuft_vol)
    tot === nothing || isempty(df) || dfb_table!(s, d, prob, dfkill, tot)
    d.okill = 0.0f0
    d.debug && (rptl(s, " ** LEAVING SUBROUTINE DFBMRT"); rptl(s, " ** LEAVING SUBROUTINE DFBDRV"))
    return nothing
end

# -----------------------------------------------------------------------------
# kw_dfbin! (dfbin.f) — DFB keyword-block reader (initre option 100)
# -----------------------------------------------------------------------------
const DFBIN_TABLE = ["END", "CUROUTBK", "DEBUG", "DFBECHO", "MANSTART", "RANSTART", "RANNSEED", "RANSCHED", "MANSCHED", "WINDTHR", "STOPROB",
                     "NODEBUG", "MORTDIS", "", "OLENGTH", "EXYRMORT"]   # dfbin.f DATA TABLE

"""
    kw_dfbin!(s, rec, kr)

Parse the `DFBEETLE … END` block (dfb/dfbin.f). Faithfully sets the DFBCOM-
equivalent state on `s.dfb` and consumes sub-keyword records up to `END`,
exactly as FVS `DFBIN` does. `LDFBON` (active) is set true as soon as the block
is entered; the outbreak then runs in the projection (`dfb_*` in simulate.jl).

Every record is echoed in the main report as DFBIN writes it, and MANSCHED/WINDTHR file their activities (2209/2210).
"""
function kw_dfbin!(s::StandState, rec, kr::KeywordReader)
    s.dfb === nothing && (s.dfb = dfb_defaults!())
    d = s.dfb
    d.out.note = !kr.insect_note; kr.insect_note = true            # dfbin.f:113 TXNOTE
    b = s.variant isa BritishColumbia ? :dfbin_m : :dfbin          # metric/dfb/dfbin.f
    metric = b === :dfbin_m
    while true
        r = read_keyword!(kr; ldebug = false)
        d.debug && r.status == KW_OK && rpt_keydmp(s, kr, r)        # keyrdr.f:168 LDEBUG
        blk_bad!(s, kr, r) && continue
        r.status == KW_EOF && break
        n = findfirst(==(strip(r.name)), DFBIN_TABLE)
        n === nothing && (xnokey!(s, r, kr); s.control.fatal = true; break)   # ERRGRO (.FALSE.,1)
        d.active = true                                            # dfbin.f:149 LDFBON
        v = r.values; p = r.present; nm = r.name
        if n == 1                                                  # END
            xe(s, b, 1010, nm)
            break
        elseif n == 2                                              # CUROUTBK
            if p[1]
                d.iyout = _ifix(v[1]); d.linprg = true
                if p[2]
                    xe(s, b, 1210, nm, d.iyout, _ifix(v[2]))
                    d.prekll = metric ? v[2] / _EV_HAtoACR : v[2]
                else
                    d.linv = true
                    xe(s, b, 1220, nm, d.iyout)
                end
            end
        elseif n == 3                                              # DEBUG
            xe(s, b, 1310, nm); d.debug = true
        elseif n == 4                                              # DFBECHO: a file-name record
            f = eof(kr.io) ? "" : readline(kr.io)
            d.out.xio = IOBuffer(); d.out.xpath = isempty(strip(f)) ? "DFBOUT" : String(strip(f))
            xe(s, b, 1430, nm, rpad(isempty(strip(f)) ? "DFBOUT" : f, 80)[1:80])
        elseif n == 5                                              # MANSTART
            d.ismeth = Int32(1); xe(s, b, 1510, nm)
        elseif n == 6                                              # RANSTART
            d.ismeth = Int32(2); xe(s, b, 1610, nm)
        elseif n == 7                                              # RANNSEED: DFBNSD makes the seed odd; blank restarts the old one
            p[1] && (d.orseed = v[1] % 2f0 == 0f0 ? v[1] + 1f0 : v[1])
            xe(s, b, 1710, nm, d.orseed)
        elseif n == 8                                              # RANSCHED
            d.idbsch = Int32(2)
            p[1] && (d.iwait = _ifix(v[1])); p[2] && (d.dbevnt = v[2]); p[3] && (d.ipast = _ifix(v[3]))
            xe(s, b, 1810, nm, d.iwait, d.dbevnt, d.ipast)
        elseif n == 9                                              # MANSCHED
            idt = p[1] ? _ifix(v[1]) : Int32(1)
            d.idbsch = Int32(1)
            push!(d.mansched_years, idt)
            k = idt > MAXCYC ? (d.ndated += 1) : 0                      # dfbin.f:315-319: the k-th date after 40 is noted at cycle k (DFBGO writes over it)
            (idt > MAXCYC && k <= MAXCYC) && (d.out.year[k] = idt)
            op_new!(s, idt, 2209)
            xe(s, b, 1910, nm, idt)
        elseif n == 10                                             # WINDTHR
            idt = p[1] ? _ifix(v[1]) : Int32(1)
            a1 = p[2] ? v[2] : d.prpwin; a2 = p[3] ? v[3] : d.minden
            metric && (a2 = a2 / _EV_HAtoACR)                          # metric/dfb/dfbin.f:337, a blank field too
            push!(d.windthr, (idt, a1, a2))
            op_new!(s, idt, 2210, (a1, a2))
            xe(s, b, 2010, nm, idt, a1, metric ? a2 * _EV_HAtoACR : a2)
        elseif n == 11                                             # STOPROB
            0f0 <= v[1] <= 1f0 || continue
            if p[1]
                d.lepi = true; d.epiprb = v[1]
                xe(s, b, 2110, nm, d.epiprb)
            else
                xw(s, b, 2120, nm)
            end
        elseif n == 12                                             # NODEBUG
            xe(s, b, 2210, nm); d.debug = false
        elseif n == 13                                             # MORTDIS
            d.lbamod = true; xe(s, b, 2310, nm)
        elseif n == 15                                             # OLENGTH (14 is a spare entry)
            1f0 <= v[1] <= 10f0 && (d.ilenth = _ifix(v[1]))
            xe(s, b, 2510, nm, d.ilenth)
        elseif n == 16                                             # EXYRMORT
            p[1] && (d.expctd = v[1]); p[2] && (d.exstdv = v[2])
            xe(s, b, 2610, nm, d.expctd, d.exstdv)
        end
    end
    return nothing
end
