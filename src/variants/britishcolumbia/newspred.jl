# =============================================================================
# newspred.jl (britishcolumbia) — BC NEWSPRED / NISI spatial dwarf-mistletoe (#196).
# Port of canada/newmist (the New & Improved Spread & Intensification model).
# See docs/archive/plans/BC_NEWSPRED_PORT_PLAN.md for the C0-C7 chunk plan + validation vehicle.
#
# STATUS 2026-08-13 — FUNCTIONALLY COMPLETE end-to-end. C0-C6 all landed + wired:
#   keyword (MISTOE/NEWSPRED/DMAUTO/MISTPRT, keyword_dispatch.jl:2399) → dm_init! seeds
#   DMR (simulate.jl:142) → dm_tregro! DMTREG spatial spread + DMNDMR (simulate.jl:525) →
#   the MISDGF DG loss in the DG driver (`_misdrv`) + ie_dm_mortality_combine! DM mortality
#   (britishcolumbia/mortality.jl) via t.dmr + the BC C6 tables (BC_MIS_*). All ~27
#   components unit-validated + the weave smoke-tested (healthy neighbours acquire DM).
#   ENGINE-ACTIVE only when the NEWSPRED/MISTOE keyword fires (ms.active||newmod); every
#   non-DM BC run stays .sum-INERT (validated). See docs/archive/plans/BC_NEWSPRED_PORT_PLAN.md + [[fvsjl-bc-newspred-port]].
# =============================================================================

# --- DMCOM PARAMETERs (canada/newmist/DMCOM.F77) ---
const DM_CRTHRD = 3          # crown thirds
# life-history compartments (DMINF 3rd index): IMMATURE / LATENT / SUPPRESSED / ACTIVE / DEAD
const DM_IMMAT  = 1
const DM_LATENT = 2
const DM_SUPRSD = 3
const DM_ACTIVE = 4
const DM_DEAD   = 5
const DM_NPOOL  = 5
# With a biological control agent (DMBCI) each record has DMINF_BC behind these pools: the four living ones, suppressed by agent L.
_dm_npool(ms) = any(!=(0), ms.bcspp) ? DM_NPOOL + 4 * DM_MAXBC : DM_NPOOL
@inline _dm_bcpool(k::Int, l::Int) = DM_NPOOL + 4 * (l - 1) + k
const DM_MAXDMR = 6          # DMR (dwarf-mistletoe rating) classes 0..6
const DM_BPCNT  = DM_CRTHRD + 1   # crown-third breakpoints (4): top, 2 dividers, bottom

# --- DMCOM.F77 spatial-grid PARAMETERs (MESH geometry) ---
# The spread model works in MESH units — a MESH-metre spatial grid (default 2 m).
const DM_MESH   = 2               # MESH grid-cell size (metres)
const DM_FPM    = 3.2808f0        # feet per metre (HT() is feet, model wants MESH)
const DM_MXHT   = 50 ÷ DM_MESH    # max stand height in MESH (25)
const DM_MXTHRX = 14 ÷ DM_MESH    # max lateral seed x-travel in MESH (7) = # sampling rings
const DM_MXTHRZ = 26 ÷ DM_MESH    # max vertical seed z-travel in MESH (13)
const DM_ORIGIN = 20 ÷ DM_MESH    # trajectory origin cell (10)
const DM_TWOPIE = 6.283185f0      # 2π (subtended-angle interception, dmtreg.f)
const _DM_PIE   = 3.14159f0       # dmcom PIE
const _DM_SQM2AC = 1f0 / 4046.8564f0   # m² → acres
const DM_DSTLEN = 1000            # max sampling-ring source-count array length (DMCOM DSTLEN)
const DM_TOP1   = 1496            # length of the Shd1 trajectory table (DMCOM TOP1)
const DM_MXTRAJ = 1              # max trajectories per grid cell (DMCOM MXTRAJ)
const DM_XX     = 1              # CShd/DMRDMX 3rd-index: x-position
const DM_ZZ     = 2              # CShd 3rd-index: z-position
# CrArea(i) = cumulative circle area (acres) of radius (MESH·i) m; Dstnce(i) = midpoint dist (m)
# of ring i. Compile-time (dminitbc.f:170-179), i = 1..MXTHRX.
const DM_CRAREA = Float32[_DM_PIE * _DM_SQM2AC * Float32(DM_MESH * i)^2 for i in 1:DM_MXTHRX]
const DM_DSTNCE = Float32[Float32(DM_MESH) * (Float32(i) - 0.5f0) for i in 1:DM_MXTHRX]

# DMDMR[dmr(0:6), crownthird(1:3)] — default initial DM distribution across crown
# thirds for a tree of rating `dmr` (dminitbc.f TPDMR DATA, column-major). Row index
# here is dmr+1 (Julia 1-based; dmr 0 → row 1). E.g. dmr6→(2,2,2), dmr3→(0,1,2),
# dmr1→(0,0,1). Overridable by the DMCRTHRD keyword.
const DM_DMDMR = Int32[
#   ct1 ct2 ct3     dmr
    0   0   0   ;#  0
    0   0   1   ;#  1
    0   0   2   ;#  2
    0   1   2   ;#  3
    0   2   2   ;#  4
    1   2   2   ;#  5
    2   2   2    #  6
]

# DMOPAQ[sp] — relative crown opacity per BC species (dminitbc.f TPOPAQ DATA; April
# 1993 Model Review Workshop Report Table 4.1). BC MAXSP=15 species order:
# PW LW FD BG HW CW PL SE BL PY EP AT AC OC OH. Overridable by the DMOPQ keyword.
const DM_OPAQ = Float32[1.2, 0.9, 1.5, 1.8, 2.0, 1.8, 1.0, 1.7, 1.8, 1.0, 2.0, 2.0, 2.0, 1.5, 2.0]

# --- Crown-shape discriminant (dmshap.f) — assigns each tree crown to one of 5 shapes
# (1=sphere/circle, 2=cone/triangle, 3=neiloid, 4=paraboloid, 5=ellipsoid) via Fisher's
# linear discriminant (Moeur crown-shape models). BC's 15 species map to 11 discriminant
# groups (dmshap.f MAPBC): PW LW FD BG HW CW PL SE BL PY EP AT AC OC OH →
# [1,2,3,4,5,6,7,8,9,10,6,6,6,3,6] (EP/AT/AC/OH→RC grp6, OC→DF grp3). Groups: 1=WP 2=WL
# 3=DF 4=GF 5=WH 6=RC 7=LP 8=ES 9=AF 10=PP 11=MH. −99 coeff = shape disallowed for that
# group (its score goes hugely negative → never selected). SCORE(shape) = CONST + BCR·CR +
# BHT·HT + BCL·CL + BRAD·RAD + BDBH·DBH + BTPA·TPA; highest score wins (ties keep lower shape).
const DM_MAPBC = Int32[1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 6, 6, 6, 3, 6]

const DM_SHP_CONST = reshape(Float32[
    -13.943f0, -37.395f0, -99f0, -32.104f0, -32.042f0,
    -99f0, -38.278f0, -99f0, -44.875f0, -32.742f0,
    -25.38f0, -31.308f0, -35.906f0, -31.435f0, -28.185f0,
    -19.633f0, -23.785f0, -20.062f0, -22.012f0, -22.962f0,
    -19.633f0, -23.785f0, -20.062f0, -22.012f0, -22.962f0,
    -99f0, -27.573f0, -99f0, -22.434f0, -26.275f0,
    -22.322f0, -37.19f0, -99f0, -38.316f0, -31.988f0,
    -99f0, -46.116f0, -99f0, -49.99f0, -43.456f0,
    -24.002f0, -37.611f0, -99f0, -30.234f0, -36.183f0,
    -20.296f0, -24.195f0, -36.526f0, -26.622f0, -22.397f0,
    -24.002f0, -37.611f0, -99f0, -30.234f0, -36.183f0,
], 5, 11)  # [shape 1:5, group 1:11]
const DM_SHP_BCR = reshape(Float32[
    49.794f0, 100.24f0, -99f0, 86.383f0, 94.554f0,
    -99f0, 123.805f0, -99f0, 134.78f0, 116.554f0,
    52.715f0, 60.761f0, 63.156f0, 61.744f0, 59.922f0,
    45.992f0, 54.464f0, 38.042f0, 51.755f0, 53.598f0,
    45.992f0, 54.464f0, 38.042f0, 51.755f0, 53.598f0,
    -99f0, 59.56f0, -99f0, 53.273f0, 55.799f0,
    73.92f0, 104.413f0, -99f0, 102.38f0, 99.877f0,
    -99f0, 106.784f0, -99f0, 110.115f0, 100.844f0,
    56.463f0, 80.909f0, -99f0, 67.587f0, 78.258f0,
    45.808f0, 57.54f0, 60.76f0, 59.567f0, 57.457f0,
    56.463f0, 80.909f0, -99f0, 67.587f0, 78.258f0,
], 5, 11)  # [shape 1:5, group 1:11]
const DM_SHP_BHT = reshape(Float32[
    0.48348f0, 0.92054f0, -99f0, 0.81786f0, 0.85462f0,
    -99f0, 1.03836f0, -99f0, 1.00712f0, 1.02891f0,
    1.02304f0, 1.13332f0, 1.28061f0, 1.13364f0, 1.16673f0,
    0.72015f0, 0.88508f0, 0.56218f0, 0.84169f0, 0.88962f0,
    0.72015f0, 0.88508f0, 0.56218f0, 0.84169f0, 0.88962f0,
    -99f0, 1.08626f0, -99f0, 0.98588f0, 0.98314f0,
    0.83497f0, 1.16782f0, -99f0, 1.17028f0, 1.15645f0,
    -99f0, 1.60533f0, -99f0, 1.62982f0, 1.59203f0,
    1.25278f0, 1.59728f0, -99f0, 1.38587f0, 1.5867f0,
    0.71361f0, 0.91473f0, 0.98645f0, 0.89231f0, 0.91047f0,
    1.25278f0, 1.59728f0, -99f0, 1.38587f0, 1.5867f0,
], 5, 11)  # [shape 1:5, group 1:11]
const DM_SHP_BRAD = reshape(Float32[
    0.56507f0, 1.1108f0, -99f0, 1.82564f0, 1.32317f0,
    -99f0, 1.08869f0, -99f0, 1.8112f0, 0.79969f0,
    -0.10457f0, 0.28897f0, -0.49614f0, 0.07177f0, -0.04803f0,
    0.13463f0, 0.3542f0, 0.24447f0, 0.32306f0, 0.18187f0,
    0.13463f0, 0.3542f0, 0.24447f0, 0.32306f0, 0.18187f0,
    -99f0, 0.92215f0, -99f0, 0.91886f0, 0.48536f0,
    0.62301f0, 1.6984f0, -99f0, 1.57036f0, 1.08601f0,
    -99f0, 1.12257f0, -99f0, 0.86087f0, 0.8917f0,
    1.64765f0, 1.72301f0, -99f0, 1.83248f0, 1.53816f0,
    0.98573f0, 0.60433f0, 2.22885f0, 0.89341f0, 0.5818f0,
    1.64765f0, 1.72301f0, -99f0, 1.83248f0, 1.53816f0,
], 5, 11)  # [shape 1:5, group 1:11]
const DM_SHP_BCL = reshape(Float32[
    -0.8373f0, -1.5604f0, -99f0, -1.3933f0, -1.4959f0,
    -99f0, -1.9316f0, -99f0, -2.1712f0, -1.8977f0,
    -1.3082f0, -1.4288f0, -1.5055f0, -1.4393f0, -1.4367f0,
    -1.1754f0, -1.3304f0, -0.9574f0, -1.3074f0, -1.325f0,
    -1.1754f0, -1.3304f0, -0.9574f0, -1.3074f0, -1.325f0,
    -99f0, -1.2529f0, -99f0, -1.1295f0, -1.1502f0,
    -1.6455f0, -2.2164f0, -99f0, -2.1892f0, -2.1148f0,
    -99f0, -2.2233f0, -99f0, -2.3029f0, -2.1475f0,
    -1.6686f0, -2.0343f0, -99f0, -1.8193f0, -2.0154f0,
    -1.0722f0, -1.3127f0, -1.3903f0, -1.3079f0, -1.2973f0,
    -1.6686f0, -2.0343f0, -99f0, -1.8193f0, -2.0154f0,
], 5, 11)  # [shape 1:5, group 1:11]
const DM_SHP_BTPA = reshape(Float32[
    0.00437f0, 0.00911f0, -99f0, 0.00603f0, 0.00899f0,
    -99f0, 0.01548f0, -99f0, 0.02342f0, 0.02134f0,
    0.00634f0, 0.00706f0, 0.00673f0, 0.00683f0, 0.00673f0,
    0.00782f0, 0.00841f0, 0.00813f0, 0.00778f0, 0.00816f0,
    0.00782f0, 0.00841f0, 0.00813f0, 0.00778f0, 0.00816f0,
    -99f0, 0.00896f0, -99f0, 0.00736f0, 0.0081f0,
    0.006f0, 0.00406f0, -99f0, 0.00542f0, 0.00613f0,
    -99f0, 0.04348f0, -99f0, 0.04908f0, 0.0541f0,
    0.01644f0, 0.01891f0, -99f0, 0.01809f0, 0.01923f0,
    0.01233f0, 0.01068f0, 0.01136f0, 0.0119f0, 0.0107f0,
    0.01644f0, 0.01891f0, -99f0, 0.01809f0, 0.01923f0,
], 5, 11)  # [shape 1:5, group 1:11]
const DM_SHP_BDBH = reshape(Float32[
    0.05236f0, 0.08377f0, -99f0, -0.17327f0, 0.22765f0,
    -99f0, -0.1477f0, -99f0, 0.25077f0, 0.0121f0,
    -0.40495f0, -0.66563f0, -0.42355f0, -0.50661f0, -0.5478f0,
    0.14819f0, -0.02081f0, 0.14503f0, 0.1476f0, 0.00202f0,
    0.14819f0, -0.02081f0, 0.14503f0, 0.1476f0, 0.00202f0,
    -99f0, -0.81991f0, -99f0, -0.99031f0, -0.33308f0,
    0.21973f0, -0.17842f0, -99f0, 0.00182f0, -0.04777f0,
    -99f0, 0.06301f0, -99f0, 0.41333f0, 0.0243f0,
    -0.61101f0, -0.80165f0, -99f0, -0.74084f0, -0.72773f0,
    -0.39061f0, -0.33475f0, -0.99571f0, -0.4074f0, -0.37839f0,
    -0.61101f0, -0.80165f0, -99f0, -0.74084f0, -0.72773f0,
], 5, 11)  # [shape 1:5, group 1:11]

# DMOPTS / DMCYCL scheduled DM activities (OPNEW from metric/newmist/misin.f): 2008 DMCLUMP (PRM = variance/mean
# ratio), 2009 DMAUTO (PRM = DMALPHA, DMBETA; -999 = keep). `date` is the raw OPNEW IDT (1..MAXCYC = cycle number,
# else a calendar year); `seq` = keyword order (OPFIND ties).
struct DMActivity
    date::Int32
    code::Int32
    p1::Float32
    p2::Float32
    seq::Int32
    p3::Float32
end

const DM_MAXBC = 5          # DMCOM MAXBC: max biological-control agents
const DM_BCMAXSP = 15       # BC MAXSP (the DMCOM per-species arrays)

"""
NISI spatial dwarf-mistletoe state (canada/newmist DMCOM), one per BC stand. `nothing`
on the stand until a NEWSPRED/MISTOE keyword activates it. Per-tree×crown-third×
compartment infection pools (`dminf`) + per-tree DMR (`dmr`); the spatial-grid /
shade / trajectory arrays (DMRDMX/CShd/Shd1/…) are added with the spread core (C4).
The per-species tuning arrays start at the dminitbc.f DMINIT defaults (MISIN0 → DMINIT once per stand, before the
keywords are read) and the metric/newmist/misin.f options 13-30 change them.
"""
mutable struct MistletoeState <: AbstractMistletoeState
    active::Bool                       # MISTOE keyword seen (DM extension on)
    newmod::Bool                       # NEWSPRED — use the NISI spatial spread model (misin.f opt 12)
    prtmis::Bool                       # MISTPRT — emit the DM reports (misin.f opt 6)
    dmalph::Float32                    # DMALPH like-class autocorrelation decay (dminitbc.f -0.50; DMAUTO act 2009 → DMOPTS)
    dmbeta::Float32                    # DMBETA unlike-class decay (dminitbc.f 0.0; DMAUTO)
    dmclmp::Float32                    # DMCLMP clumping (variance/mean) for the neighbour PDF (DMINIT 1.0; DMCLUMP act 2008 / DMOPTS plot variance)
    dmdmr::Matrix{Int32}               # DMDMR (7, 3): initial crown-third DM split per DMR 0..6 (DMCRTHRD, misin.f opt 13)
    opaq::Vector{Float32}              # DMOPAQ(sp): relative foliage opacity (DMOPAQ kw); ×DMOPQM once at the first DMTREG (dmtreg.f:228)
    opq2::Vector{Float32}              # DMOPQ2(sp) = 1-(1-DMOPAQ)^MESH (dmtreg.f:229)
    opqm::Float32                      # DMOPQM opacity multiplier (dminitbc.f 0.20; DMOPQMLT, misin.f opt 27)
    ltrx::Array{Float32,4}             # DMLtRx(sp, fwd/bwd, x/y, point 1:4) light-transition curves (DMLIGHT, misin.f opt 20)
    ltnp::Matrix{Int32}                # DMLtnp(sp, fwd/bwd) curve point counts
    ktun::Vector{Int32}                # DMKTUN(sp) lowest source DMR class (DMKTUNE, opt 16)
    etun::Vector{Float32}              # DMETUN(sp) spread+intensification multiplier (DMETUNE, opt 19)
    stun::Vector{Float32}              # DMSTUN(sp) spread multiplier (DMSTUNE, opt 17)
    itun::Vector{Float32}              # DMITUN(sp) intensification multiplier (DMITUNE, opt 18)
    flwr::Vector{Int32}                # DMFLWR(sp) years latent → flowering (DMFLOWER, opt 28)
    cap::Vector{Float32}               # DMCAP(sp) crown-third infection cap (DMCAP, opt 22)
    deth::Vector{Float32}              # DMDETH(sp) annual DM death rate (DMDEATH, opt 21)
    surv::Vector{Float32}              # DMSURV(sp) = 1 - DMDETH, set at the first DMTREG (dmtreg.f:230)
    dcdn::Bool                         # DCDn: the first-DMTREG initialization block has run
    zpdn::Bool                         # ZPDn: the 30-year DMCYCL spin-up has run
    ldetail::Bool                      # LDETAIL (DMTABLE, opt 25) — no consumer in the linked FVS source
    bcspp::Vector{Int32}               # BC(i)%Spp   biocontrol agent host species (DMBCI, opt 29)
    bcmort::Matrix{Float32}            # BC(i)%Mort(4)  immediate mortality %
    bcsuprs::Matrix{Float32}           # BC(i)%Suprs(4) suppression %
    bcyr::Matrix{Float32}              # BC(i)%Yr(4)    suppression half-life (yr)
    bchflf::Matrix{Float32}            # BC(i)%HfLf(4)  EXP(LOG(0.5)/Yr)
    acts::Vector{DMActivity}           # scheduled DMCLUMP (2008) / DMAUTO (2009) activities (DMOPTS consumes them)
    # per-tree state (sized to the stand's live-record count when DMINIT runs)
    dmr::Vector{Int32}                 # per-tree dwarf-mistletoe rating 0..6
    dminf::Array{Float32,3}            # (tree, crownthird 1:3, compartment 1:5) infection pools
    newspr::Matrix{Float32}            # (tree, crownthird 1:3) new SPREAD accumulator (DMADLV→DMOTHR→DMCYCL)
    newint::Matrix{Float32}            # (tree, crownthird 1:3) new INTENSIFICATION accumulator
    brkpnt::Matrix{Float32}            # (tree, BPCNT 1:4) crown-third breakpoints in MESH units (DMFBRK)
    pbrkpt::Matrix{Float32}            # (tree, BPCNT 1:4) PREVIOUS-cycle breakpoints — DMNTRD remap source
    ntdn::Bool                         # NTDn (DMCOM): false until the first DMTREG entry; gates DMNTRD to cyc≥2
    idmshp::Vector{Int32}              # per-tree crown shape 1:5 (DMSHAP Fisher discriminant)
    dmrdmx::Array{Float32,3}           # (tree, MESH band 1:MXHT, {RADIUS=1,VOLUME=2}) crown frustum geometry (DMSUM)
    sf::Matrix{Float32}                # (DMR-diff 0:6 → 1:7, ring 1:MXTHRX) autocorrelation scaling (DMINIT/DMAUTO)
    dms0::Float64                      # DMRANN current LCG state (own stream; never FFI'd)
    dmss::Float32                      # DMRANN saved seed DMSS (REAL; DMRNSD)
    rnseed::Int64                      # (reserved)
end

function MistletoeState()
    sp = DM_BCMAXSP
    ltrx = zeros(Float32, sp, 2, 2, 4); ltnp = fill(Int32(2), sp, 2)
    @inbounds for i in 1:sp                       # dminitbc.f:248-258 default light curves
        ltrx[i, 1, 1, 1] = 0f0; ltrx[i, 1, 2, 1] = 0f0; ltrx[i, 1, 1, 2] = 1f0; ltrx[i, 1, 2, 2] = 1f0
        ltrx[i, 2, 1, 1] = 0f0; ltrx[i, 2, 2, 1] = 1f0; ltrx[i, 2, 1, 2] = 1f0; ltrx[i, 2, 2, 2] = 0f0
    end
    ms = MistletoeState(false, false, false, -0.50f0, 0.0f0, 1.0f0,
                        copy(DM_DMDMR), copy(DM_OPAQ), zeros(Float32, sp), 0.20f0, ltrx, ltnp,
                        zeros(Int32, sp), fill(1f0, sp), fill(1f0, sp), fill(1f0, sp), fill(Int32(4), sp),
                        fill(3f0, sp), fill(0.08f0, sp), zeros(Float32, sp), false, false, false,
                        zeros(Int32, DM_MAXBC), zeros(Float32, DM_MAXBC, 4), zeros(Float32, DM_MAXBC, 4),
                        zeros(Float32, DM_MAXBC, 4), zeros(Float32, DM_MAXBC, 4), DMActivity[],
                        Int32[], Array{Float32,3}(undef, 0, DM_CRTHRD, DM_NPOOL),
                        Matrix{Float32}(undef, 0, DM_CRTHRD), Matrix{Float32}(undef, 0, DM_CRTHRD),
                        Matrix{Float32}(undef, 0, DM_BPCNT),
                        Matrix{Float32}(undef, 0, DM_BPCNT), false, Int32[],
                        Array{Float32,3}(undef, 0, DM_MXHT, 2),
                        Matrix{Float32}(undef, 7, DM_MXTHRX),
                        55329.0, 55329f0, 0)
    dm_compute_sf!(ms)                            # dminitbc.f:190-203 SF from the default DMALPH/DMBETA
    return ms
end

# DMRDMX 3rd-index tags (DMCOM RADIUS/VOLUME)
const DM_RADIUS = 1
const DM_VOLUME = 2

# DMCYCL's DMCAP "pushback" (dmcycl.f:509-510) New = xPrv + (DMCAP − xPrv)·(1 − EXP((−1/DMCAP)·(xNow − xPrv))), with the
# guard of the private oracle FVSbc_dmfix (docs/patches/livecrash_bc_dmcap_dmbci.patch, docs/FVS_SOURCE_BUGS.md). A loading above
# DMCAP that falls comes out larger, more so every year, until EXP overflows (SIGFPE); −1/0 for DMCAP = 0 (a blank field) stops at
# once. Every value of the stock formula is kept until the loading has run away (more than 1000·DMCAP): it is DMCAP then. DMCAP = 0: no
# change keeps xPrv, a fall leaves the pools unscaled (New = xNow ⇒ x = 1); an EXP that underflows makes 1−EXP = 1 exactly.
@inline function dm_pushback(cap::Float32, xprv::Float32, xnow::Float32)::Float32
    dif = xnow - xprv
    dif == 0f0 && return xprv
    if cap <= 0f0
        return dif > 0f0 ? xprv + (cap - xprv) : xnow
    end
    arg = (-1f0 / cap) * dif
    arg > 60f0 && return cap
    arg < -87f0 && return xprv + (cap - xprv)
    new = xprv + (cap - xprv) * (1f0 - fexp(arg))
    return new > 1000f0 * cap ? cap : new
end

# --- DMRANN (dmrann.f) — the DM spatial RNG: a MINSTD/Park-Miller LCG (16807, 2^31-1) whose
# output divides by 2^31, giving SEL ∈ (0,1). Float64 state (DMS0), seeded to 55329.0 (dminitbc.f:276).
# Its OWN stream — NEVER FFI'd and NEVER shared with the ZZRAN growth RNG; the spatial draws are an
# accepted realization straddle vs live (the whole-loop call order can't be byte-matched).
@inline function dm_rann!(ms::MistletoeState)
    dms1 = mod(16807.0 * ms.dms0, 2147483647.0)     # DMOD(16807D0*DMS0, 2147483647D0)
    sel = Float32(dms1 / 2147483648.0)              # /2^31
    ms.dms0 = dms1
    return sel
end
# DMRNSD (dmrann.f:67-76): LSET=.FALSE. resets the stream to the saved seed DMSS (dminitbc.f:281); LSET=.TRUE. (DMSED,
# metric/newmist/misin.f:657) odd-ifies the REAL seed (AMOD(SEED,2.0).EQ.0 ⇒ +1) and stores it in DMSS and DMS0.
dm_rnsd_reset!(ms::MistletoeState) = (ms.dms0 = Float64(ms.dmss); ms)
function dm_rnsd_set!(ms::MistletoeState, seed::Float32)
    (rem(seed, 2f0) == 0f0) && (seed += 1f0)
    ms.dmss = seed; ms.dms0 = Float64(seed); ms
end

# --- DMSLOP (dmslop.f) — site-slope offset (in MESH height) between a source tree in sampling
# ring `ring` and its target: Offset = INT((ring-0.5)·cos(2π·Rnd)·SLOPE). + = source above target.
# Draws one DMRANN angle ⇒ stochastic. `slope` = stand slope fraction (PLOT SLOPE).
@inline function dm_slop(ms::MistletoeState, ring::Int, slope::Float32)
    d = Float32(ring) - 0.5f0
    rnd = dm_rann!(ms)
    return trunc(Int, d * fcos(DM_TWOPIE * rnd) * slope)
end

# --- DMNDMR (dmndmr.f) — recompute each tree's DMR (dwarf-mistletoe rating 0..6) from the
# infection pools after a spread cycle. Per crown third: x = ACTIVE + SUPRSD + DEAD infection;
# rating k = 2 if x>2, else INT(x) with a stochastic +1 (DMRANN draw ≤ frac). DMR = Σ over the
# 3 thirds (so 0..6, Hawksworth). Stochastic (fractional rounding). Runs after the spread core each cycle.
# Grow the DM per-tree arrays to the current tree count `n` (the treelist expands between cycles via
# tripling/regen, but dm_init! only sized to the inventory count). The PERSISTENT infection state
# (dmr + dminf pools) is preserved for the existing records + zero-filled for new ones; the per-cycle
# arrays (newspr/newint/brkpnt/idmshp/dmrdmx — all recomputed each cycle) are (re)allocated to n.
# TRIPLE's copies carry the parent's DMR (MISPUT) with empty pools (MISPUTZ), which DMNTRD fills the next cycle.
# DMMTRX→DMCW (canada/newmist/dmcw.f:85): DMTRCW(I) = CRWDTH(I) — the base crown width as metric/base/cwidth.f last stored
# it (fvs.f:207 at load, gradd.f:254 at the end of the previous cycle; TRIPLE copies it to a record's copies). DMTREG runs
# from GRADD's MISTOE (gradd.f:96), before this cycle's CWIDTH. BC's CRWDTH is the national cwcalc.f BCMAP width
# (`bc_cwcalc` via `cwidth!`), NOT canada/bc/r6crwd.f (jl's former `dm_crwdth_bc`), so
# t.crown_width already holds DMTRCW; a record CWIDTH never reached falls back to its current-dims CRWDTH.
function dm_cw!(s::StandState)
    t = s.trees
    @inbounds for i in 1:t.n
        t.crown_width[i] = stored_crwdth(s, i)
    end
    return s
end

# TRIPLING / regen DMR carry (base triple.f:110-111 MISGET/MISPUT): each new offspring record
# (appended at nold+1..n by triple_records! / regen) inherits its PARENT's DMR — jl's copy_tree!
# already propagated it into t.dmr — so re-sync ms.dmr for the appended records. Their DMINF pools
# stay ZERO (MISPUT loads BrkPnt/PBrkPt/DMINF from DMKLDG, a COMMON scratch never populated ⇒ all
# zero; MISPUTZ likewise zeros them), so an offspring enters DMFINF classification at the parent's
# DMR but contributes NO source infection until it accumulates its own spread — the exact FVS state.
@inline function _dm_triple_carry!(ms::MistletoeState, t, nold::Int)
    @inbounds for i in (nold + 1):t.n
        ms.dmr[i] = t.dmr[i]
    end
    return ms
end

function _dm_ensure_capacity!(ms::MistletoeState, n::Int)
    old = length(ms.dmr)
    if old < n
        d = zeros(Int32, n); @inbounds d[1:old] .= ms.dmr; ms.dmr = d
        inf = zeros(Float32, n, DM_CRTHRD, size(ms.dminf, 3)); @inbounds inf[1:old, :, :] .= ms.dminf; ms.dminf = inf
    end
    # pbrkpt is PERSISTENT across cycles (holds last cycle's breakpoints for DMNTRD), so preserve
    # existing rows + zero-fill the new (tripled/regen) records — MISPUTZ zeros PBRKPT for offspring,
    # which makes DMNTRD skip them (Σpbrkpt==0) on the cycle they are created (correct: no remap yet).
    if size(ms.pbrkpt, 1) != n
        pb = zeros(Float32, n, DM_BPCNT); m = min(size(ms.pbrkpt, 1), n)
        @inbounds pb[1:m, :] .= @view ms.pbrkpt[1:m, :]; ms.pbrkpt = pb
    end
    size(ms.newspr, 1) == n || (ms.newspr = zeros(Float32, n, DM_CRTHRD))
    size(ms.newint, 1) == n || (ms.newint = zeros(Float32, n, DM_CRTHRD))
    size(ms.brkpnt, 1) == n || (ms.brkpnt = zeros(Float32, n, DM_BPCNT))
    length(ms.idmshp) == n  || (ms.idmshp = zeros(Int32, n))
    size(ms.dmrdmx, 1) == n || (ms.dmrdmx = zeros(Float32, n, DM_MXHT, 2))
    return ms
end

# NEWSI (canada/newmist/mistoe.f:168): the NISI spatial model (DMTREG/DMMDMR) runs only when NEWMOD (the NEWSPRED keyword,
# misin.f:599) AND MISFLG (cleared by MISTOFF, metric/newmist/misin.f:480; Control.misflg). A MISTOE block alone keeps the base mistoe.f spread
# (`_base_mistoe_on`) — it never enters DMTREG.
@inline _dm_newsi(s, ms)::Bool = ms.newmod && s.control.misflg
@inline _bc_newsi(s)::Bool = s.variant isa BritishColumbia && s.mistletoe isa MistletoeState && _dm_newsi(s, s.mistletoe)
# canada/newmist/mistoe.f:197 DMFLAG=.FALSE.; under NEWSI only MISINF (MISTPINF) sets it again, and :548 runs MISMRT only
# IF(DMFLAG) — so the NISI model applies no dwarf-mistletoe mortality unless a MISTPINF card fired this cycle.
@inline _dm_mismrt_off(s)::Bool = _bc_newsi(s) && !s.control.dm_flag

# GRADD's MISTOE under NEWSI (canada/newmist/mistoe.f:190-253): ITRN=0 skips; DMFLAG=.FALSE.; DMTREG; DMMDMR(DMRATE,IMIST)
# (inside dm_tregro!). MISINF follows (dm_misinf!, the caller's seam), then MISMRT IF(DMFLAG).
function bc_newsi_mistoe!(s::StandState; fint::Float32)
    s.trees.n == 0 && return s
    s.control.dm_flag = false
    dm_tregro!(s, round(Int, fint))
    return s
end

# TREMOV (base/tremov.f:190-195): a record moved by TREDEL is MISGET/MISPUT-swapped with its vacancy — MISPUT
# (canada/newmist/misputz.f:93-121) sets IMIST and DMRATE to the moved rating and loads BrkPnt/PBrkPt/DMINF(/_BC) from
# DMKLDG, a COMMON never written (all zero): the moved record and the vacancy lose their infection pools.
function dm_tdel!(s::StandState, iv::Integer, ir::Integer)
    ms = s.mistletoe
    ms isa MistletoeState || return
    n = length(ms.dmr)
    for (k, src) in ((iv, iv), (ir, ir))
        k > n && continue
        ms.dmr[k] = s.trees.dmr[src]
        @inbounds for j in 1:DM_CRTHRD, p in axes(ms.dminf, 3); ms.dminf[k, j, p] = 0f0; end
        k <= size(ms.brkpnt, 1) && (ms.brkpnt[k, :] .= 0f0)
        k <= size(ms.pbrkpt, 1) && (ms.pbrkpt[k, :] .= 0f0)
    end
    return
end

# After the cycle's TREDEL/COMCUP (and before TRIPLE): records beyond ITRN are gone. Drop their DM rows so the TRIPLE /
# ESTAB records later appended at those slots start as MISPUT / MISPUTZ leave them (zero pools, DMRATE = IMIST) —
# _dm_ensure_capacity! + _dm_triple_carry! at the next DMTREG.
# TPROB of the last DENSE (dense.f:182, IND1 order) — the cycle-start one (grincr.f:291 OLDTPA=TPROB), or the post-CUTS /
# post-COMCUP one; DMSHAP's stand TPA is MAX(TPROB, OLDTPA) (dmshap.f:344).
dm_oldtpa!(s::StandState) = (s.plot.old_tpa = stand_oldtpa(s); s.plot.total_tpa = s.plot.old_tpa; s)

function dm_sync_rows!(s::StandState)
    ms = s.mistletoe
    (ms isa MistletoeState && _dm_newsi(s, ms)) || return
    s.plot.total_tpa = stand_oldtpa(s)
    n = s.trees.n
    length(ms.dmr) > n || return
    ms.dmr = ms.dmr[1:n]
    ms.dminf = ms.dminf[1:n, :, :]
    ms.pbrkpt = ms.pbrkpt[1:min(n, size(ms.pbrkpt, 1)), :]
    return
end

function dm_ndmr!(s::StandState)
    ms = s.mistletoe
    (ms === nothing || !_dm_newsi(s, ms)) && return s
    t = s.trees; n = t.n
    length(ms.dmr) == n || (ms.dmr = zeros(Int32, n))
    @inbounds for i in 1:n
        rate = 0
        for j in 1:DM_CRTHRD
            x = ms.dminf[i, j, DM_ACTIVE] + ms.dminf[i, j, DM_SUPRSD]
            size(ms.dminf, 3) > DM_NPOOL && for l in 1:DM_MAXBC; x = x + ms.dminf[i, j, _dm_bcpool(DM_ACTIVE, l)] + ms.dminf[i, j, _dm_bcpool(DM_SUPRSD, l)]; end
            x += ms.dminf[i, j, DM_DEAD]
            if x > 2f0
                k = 2
            else
                k = trunc(Int, x)
                frac = x - Float32(k)
                dm_rann!(ms) <= frac && (k += 1)
            end
            rate += k
        end
        ms.dmr[i] = Int32(rate)
    end
    return s
end

# --- DMFINF (dmfinf.f) — build the treelist DM-index: sort records by (species, DMR) via
# OPSORT, then fill Ptr[sp, dmr+1, {FST=1,LST=2}] = the first/last positions of each
# (species, DMR) group in the sorted `index`. The spread loop iterates species×DMR through
# this Ptr. Deterministic (OPSORT unstable tie order). Core split out for testability.
function _dm_build_dm_index(species::AbstractVector{<:Integer}, dmr::AbstractVector{<:Integer}, n::Int)
    maxsp = n == 0 ? 1 : Int(maximum(@view species[1:n]))
    ptr = zeros(Int32, maxsp, 7, 2)      # [species, DMR 0:6→1:7, {1=FST, 2=LST}]
    index = zeros(Int32, n)
    n == 0 && return (ptr, index)
    opsort!(n, species, dmr, index, true)
    k = Int(index[1]); sp = Int(species[k]); dm = Int(dmr[k])
    prsp = sp; prdm = dm
    ptr[sp, dm+1, 1] = 1
    @inbounds for i in 2:n
        k = Int(index[i]); sp = Int(species[k]); dm = Int(dmr[k])
        if sp != prsp
            ptr[prsp, prdm+1, 2] = i - 1
            ptr[sp, dm+1, 1] = i
            prsp = sp; prdm = dm
        elseif dm != prdm
            ptr[sp, prdm+1, 2] = i - 1
            ptr[sp, dm+1, 1] = i
            prdm = dm
        end
    end
    ptr[sp, dm+1, 2] = n
    return (ptr, index)
end
dm_finf(s::StandState) = _dm_build_dm_index(s.trees.species, s.mistletoe.dmr, s.trees.n)

# --- Species index ISCT/IND1 (the DMTREG driver's per-species tree grouping): IND1 = a species-
# sorted permutation of the treelist (opsort by species, secondary key 0), ISCT[sp,{FST,LST}] =
# the first/last positions of species `sp` in IND1. Used by the driver's per-species spread loop +
# DMOTHR. Deterministic. Analogous to DMFINF but keyed on species only.
function dm_species_index(species::AbstractVector{<:Integer}, n::Int)
    maxsp = n == 0 ? 1 : Int(maximum(@view species[1:n]))
    isct = zeros(Int32, maxsp, 2)
    ind1 = zeros(Int32, n)
    n == 0 && return (isct, ind1)
    zerokey = zeros(Int32, n)                       # unused secondary key
    opsort!(n, species, zerokey, ind1, true)
    sp = Int(species[ind1[1]]); isct[sp, 1] = 1; prsp = sp
    @inbounds for i in 2:n
        sp = Int(species[ind1[i]])
        if sp != prsp
            isct[prsp, 2] = i - 1
            isct[sp, 1] = i
            prsp = sp
        end
    end
    isct[sp, 2] = n
    return (isct, ind1)
end

# --- DMFDNS (dmfdns.f) — trees/acre density of each target DMR class (0..6) for species `sp`:
# D[i+1] = Σ PROB over the trees in group (sp, i) via the Ptr range. Deterministic.
function dm_fdns(sp::Int, ptr, index, tpa)
    d = zeros(Float32, 7)
    @inbounds for i in 0:6
        fst = ptr[sp, i+1, 1]
        fst > 0 || continue
        acc = 0f0
        for j in fst:ptr[sp, i+1, 2]
            acc += tpa[index[j]]
        end
        d[i+1] = acc
    end
    return d
end

const DM_TINY = 1f-10   # DMCOM DMTINY

# --- DMSRC (dmsrc.f) — build the packed per-DMR-class cumulative source-selection vectors for
# species `sp`: for each class i, walk its trees accumulating cumulative proportional probability
# y += PROB·(1/(D[i]+tiny)) (rises 0→1 within the class); SrcI[k]=tree, SrcCD[k]=cum-prob,
# SPtr[i+1]=end offset of class i. A later uniform draw picks a source tree by bisecting SrcCD.
# Deterministic. Returns (srci, srccd, sptr) — class i occupies k in (sptr[i]|0)+1 .. sptr[i+1].
function dm_src(sp::Int, d, ptr, index, tpa)
    srci = Int32[]; srccd = Float32[]; sptr = zeros(Int, 7)
    k = 0
    @inbounds for i in 0:6
        fst = ptr[sp, i+1, 1]
        if fst > 0
            x = 1f0 / (d[i+1] + DM_TINY)
            y = 0f0
            for j in fst:ptr[sp, i+1, 2]
                k += 1
                y += tpa[index[j]] * x
                push!(srci, index[j]); push!(srccd, y)
            end
        end
        sptr[i+1] = k
    end
    return (srci, srccd, sptr)
end

# --- DMTLST (dmtlst.f) — the list of TARGET trees of species `sp` with DMR `tdmr` that have
# positive expansion (PROB>0), via the Ptr range. Deterministic. Returns the vector of tree
# record indices (Fortran TLst(0)=count → Julia length(tlst)).
function dm_tlst(sp::Int, tdmr::Int, ptr, index, tpa)
    tlst = Int32[]
    fst = ptr[sp, tdmr+1, 1]
    if fst > 0
        @inbounds for i in fst:ptr[sp, tdmr+1, 2]
            j = index[i]
            tpa[j] > 0f0 && push!(tlst, j)
        end
    end
    return tlst
end

# --- DMSAMP (dmsamp.f) — how many SOURCE trees of a given class to place in a target's sampling
# ring: draw a uniform, bisect the neighbour CDF `cnb` to get BigS = total trees in the ring, then
# binomially thin BigS by x = Prop·(D/TotD) (the source-class fraction) via BigS more draws.
# Stochastic (1 + BigS DMRANN draws). Returns S. `cnb` is the (cnb,End) from dm_nb (0-based cnb[j+1]).
function dm_samp!(ms::MistletoeState, totd::Float32, d::Float32, cnb, prop::Float32)
    rnd = dm_rann!(ms)
    bigs = 0
    @inbounds for j in 0:DM_DSTLEN
        if rnd <= cnb[j+1]
            bigs = j; break
        end
    end
    s = 0
    if bigs > 0
        x = prop * (d / totd)
        for _ in 1:bigs
            dm_rann!(ms) <= x && (s += 1)
        end
    end
    return s
end

# --- DMSLST (dmslst.f) — select `n` SOURCE trees of DMR class `dmrcls` (with replacement, weighted
# by the cumulative SrcCD within the class from dm_src), deduped into (tree, count) pairs. For each
# of n draws, bisect SCD[pFrst..pLast] to pick a tree; accumulate its occurrence count. Stochastic
# (n DMRANN draws). Returns (idxs, knts) — m unique sources = length(idxs). sptr is dm_src's length-7
# vector (sptr[c+1] = end offset of class c).
function dm_slst!(ms::MistletoeState, dmrcls::Int, n::Int, sind, scd, sptr)
    pfrst = dmrcls == 0 ? 1 : sptr[dmrcls] + 1
    plast = sptr[dmrcls+1]
    idxs = Int32[]; knts = Int32[]
    for _ in 1:n
        rnd = dm_rann!(ms)
        @inbounds for j in pfrst:plast
            if rnd <= scd[j]
                tree = sind[j]
                pos = findfirst(==(tree), idxs)
                if pos === nothing
                    push!(idxs, tree); push!(knts, Int32(1))
                else
                    knts[pos] += Int32(1)
                end
                break
            end
        end
    end
    return (idxs, knts)
end

# --- DMBSHD (dmbshd.f) — decode the encoded Shd1 trajectory data for grid cell (iz, ix) into the
# CShd trajectory list: for each of `vcnt` trajectories, a header (weight at cs[i,0,XX], StrtVl,
# EndVal=Shd1/2) then (x,z) pairs cs[i,j,XX]/cs[i,j,ZZ] for j=StrtVl..EndVal. Deterministic (a pure
# table decode). Returns (cs[traj, j+1 (j 0:28), {XX,ZZ}], vlen[traj], vcnt). ShdPtr(iz,ix)=0 → vcnt 0.
function dm_bshd(iz::Int, ix::Int)
    cs = zeros(Int32, DM_MXTRAJ, 29, 2)
    vlen = zeros(Int, DM_MXTRAJ)
    ptr = Int(DM_SHDPTR[iz, ix])
    vcnt = 0
    if ptr != 0 && 1 <= ptr < DM_TOP1
        vcnt = Int(DM_SHD1[ptr]); ptr += 1
        @inbounds for i in 1:vcnt
            cs[i, 0+1, DM_XX] = DM_SHD1[ptr]; ptr += 1
            strtvl = Int(DM_SHD1[ptr]); ptr += 1
            endval = Int(DM_SHD1[ptr]) ÷ 2; ptr += 1
            for j in strtvl:endval
                cs[i, j+1, DM_XX] = DM_SHD1[ptr]; ptr += 1
                cs[i, j+1, DM_ZZ] = DM_SHD1[ptr]; ptr += 1
            end
            vlen[i] = endval
        end
    end
    return (cs, vlen, vcnt)
end

const DM_TRAJWT = 1f0 / 1000f0   # DMCOM TRAJWT PARAMETER (1/1000) — per-observation shading weight
const DM_SPIN = 30               # dmcycl.f DATA Spin /30/: years of first-entry spin-up

# ALGSLP (base/algslp.f) — segmented-linear interpolation of the n-point curve (x[i],y[i]) at xx, clamped
# to y[1]/y[n] outside [x[1],x[n]]. General form for the DMLtRx light-response curves.
@inline function dm_algslp(xx::Float32, x, y, n::Int)
    xx < x[1] && return y[1]
    xx >= x[n] && return y[n]
    @inbounds for i in 1:n-1
        xx >= x[i+1] && continue
        return y[i] + ((y[i+1] - y[i]) / (x[i+1] - x[i])) * (xx - x[i])
    end
    return y[n]
end

# --- DMCYCL (dmcycl.f) — the ANNUAL life-history driver for one growth cycle.
# Setup (dmcycl.f:178-245): TVol per tree × crown third (dm_tvol); per species with trees (ISCT), the DMLtRx forward /
# backward curves (DMLIGHT) evaluated by ALGSLP at FLOAT(IHT), IHT = the crown third's mid MESH cell clamped to
# [1,MXHT] (so with curve x-values in 0..1 the last y of each curve applies); xOriginal = DMINF(ACTIVE).
# LastYr = IFINT, plus the 30-year spin-up on the first entry (ZPDn, :258-262). Each year, per species with trees and
# each of its records × crown third (:338-563): New=(NewSpr+NewInt)/TVol (DMTINY if TVol≤DMTINY); Imm→Lat (·1/DMFLWR),
# Lat/Spr→Act (·FProp), Act→Spr (·BProp); ·DMSURV; Imm+=New; DMCAP saturation x = New'/xNow rescales every pool; at
# year Spin of the spin-up the pools are rescaled to xOriginal/xNow. An agent of biological control (DMBCI) applied in a year
# (DMBCA, activity 2010; misin_dmbca_schedule.patch) kills a part of each pool and suppresses another, which comes back with
# the agent's half-life.
"""
    _dm_bc_apply!(bm, bs, acts, ms, shade, iyr) -> Bool

The applications of year `iyr` (dmcycl.f:288-332): `bm[pool, band]`, the share of a species' mistletoe killed, `bs[pool, band, agent]` the share
suppressed, by species. The strength of an application falls off from its height with the shade of the bands between.
"""
function _dm_bc_apply!(bm, bs, acts, ms::MistletoeState, shade, iyr::Int)
    any(a -> a[1] == iyr, acts) || return false
    fill!(bm, 0f0); fill!(bs, 0f0); att = zeros(Float32, DM_MXHT)
    for (d, _, a) in acts
        d == iyr || continue
        l = unsafe_trunc(Int, a.p1); 1 <= l <= DM_MAXBC || continue
        sp = Int(ms.bcspp[l]); 1 <= sp <= size(bm, 3) || continue
        x = max(0f0, a.p2); h = clamp(1 + unsafe_trunc(Int, clamp(a.p3, 0f0, Float32(DM_MXHT * DM_MESH)) / Float32(DM_MESH)), 1, DM_MXHT)
        att[h] = 1f0
        for v in h+1:DM_MXHT; att[v] = att[v-1] * (1f0 - shade[v-1]); end
        for v in h-1:-1:1; att[v] = att[v+1] * (1f0 - shade[v+1]); end
        for v in 1:DM_MXHT, k in 1:4
            bm[k, v, sp] += att[v] * x * flog(max(DM_TINY, 1f0 - ms.bcmort[l, k] / 100f0))
            bs[k, v, l, sp] += att[v] * x * flog(max(DM_TINY, 1f0 - ms.bcsuprs[l, k] / 100f0))
        end
    end
    lo = flog(DM_TINY)
    map!(v -> 1f0 - fexp(max(lo, v)), bm, bm); map!(v -> 1f0 - fexp(max(lo, v)), bs, bs)
    return true
end

function dm_cycl!(ms::MistletoeState, isct, ind1, lastyr::Int, s = nothing, shade = nothing)
    tr = s !== nothing && dbg(s, "DMCYCL")
    n = size(ms.dminf, 1)
    maxsp = size(isct, 1)
    tvol = zeros(Float32, n, DM_CRTHRD)
    fprop = zeros(Float32, n, DM_CRTHRD); bprop = zeros(Float32, n, DM_CRTHRD)
    xorig = zeros(Float32, n, DM_CRTHRD)
    @inbounds for i in 1:n
        tv = dm_tvol(ms, i); for j in 1:DM_CRTHRD; tvol[i, j] = tv[j]; end
    end
    fx = zeros(Float32, 4); fy = zeros(Float32, 4); bx = zeros(Float32, 4); by = zeros(Float32, 4)
    @inbounds for ispc in 1:maxsp
        i1 = isct[ispc, 1]; i1 == 0 && continue
        i2 = isct[ispc, 2]
        nf = Int(ms.ltnp[ispc, 1]); nb = Int(ms.ltnp[ispc, 2])
        for k in 1:nf; fx[k] = ms.ltrx[ispc, 1, 1, k]; fy[k] = ms.ltrx[ispc, 1, 2, k]; end
        for k in 1:nb; bx[k] = ms.ltrx[ispc, 2, 1, k]; by[k] = ms.ltrx[ispc, 2, 2, k]; end
        for i3 in i1:i2
            i = ind1[i3]
            for j in 1:DM_CRTHRD
                iht = trunc(Int, (ms.brkpnt[i, j] + ms.brkpnt[i, j+1]) / 2f0) + 1
                iht = max(1, min(iht, DM_MXHT))
                fprop[i, j] = dm_algslp(Float32(iht), fx, fy, nf)
                bprop[i, j] = dm_algslp(Float32(iht), bx, by, nb)
                xorig[i, j] = ms.dminf[i, j, DM_ACTIVE]
            end
        end
    end
    spin = !ms.zpdn
    lasty = spin ? lastyr + DM_SPIN : lastyr
    bc = s !== nothing && size(ms.dminf, 3) > DM_NPOOL
    acts = bc ? _dm_acts_due(s, ms, 2010; date = true) : Tuple{Int,Int,DMActivity}[]; iy0 = s === nothing ? 0 : Int(current_cycle_year(s))
    bm = zeros(Float32, 4, DM_MXHT, bc ? maxsp : 0); bs = zeros(Float32, 4, DM_MXHT, DM_MAXBC, bc ? maxsp : 0)
    p = zeros(Float32, 4); sup = zeros(Float32, 4, DM_MAXBC); back = zeros(Float32, 4, DM_MAXBC); now = zeros(Float32, 4, DM_MAXBC)
    @inbounds for m in 1:lasty                    # DO M = 1,LastYr (year loop is OUTERMOST in FVS)
        app = bc && _dm_bc_apply!(bm, bs, acts, ms, shade, iy0 + m - 1 - (spin ? DM_SPIN : 0))
        for ispc in 1:maxsp
            i1 = isct[ispc, 1]; i1 == 0 && continue
            i2 = isct[ispc, 2]
            sps = ms.surv[ispc]                   # DMSURV(ISPC) = 1 − DMDETH
            fp2 = 1f0 / Float32(ms.flwr[ispc])    # FProp2 = 1/DMFLWR(ISPC)
            cap = ms.cap[ispc]                    # DMCAP(ISPC)
            for i3 in i1:i2
                i = ind1[i3]
                for j in 1:DM_CRTHRD
                    tv = tvol[i, j]
                    tr && _tr_dmcycl1(s, i, j, m, ms.newspr[i, j], ms.newint[i, j], tv)
                    New = tv > DM_TINY ? (ms.newspr[i, j] + ms.newint[i, j]) / tv : DM_TINY
                    imm = ms.dminf[i, j, DM_IMMAT]; lat = ms.dminf[i, j, DM_LATENT]
                    spr = ms.dminf[i, j, DM_SUPRSD]; act = ms.dminf[i, j, DM_ACTIVE]
                    ded = ms.dminf[i, j, DM_DEAD]
                    ks = ka = 0f0
                    if bc
                        iht = clamp(trunc(Int, (ms.brkpnt[i, j] + ms.brkpnt[i, j+1]) / 2f0) + 1, 1, DM_MXHT)
                        fill!(sup, 0f0)
                        if app                                                          # killed, then suppressed by each agent in turn
                            ks = spr * bm[DM_SUPRSD, iht, ispc]; ka = act * bm[DM_ACTIVE, iht, ispc]
                            p[1] = imm * (1f0 - bm[DM_IMMAT, iht, ispc]); p[2] = lat * (1f0 - bm[DM_LATENT, iht, ispc]); p[3] = spr - ks; p[4] = act - ka
                            for l in 1:DM_MAXBC, k in 1:4; sup[k, l] = p[k] * bs[k, iht, l, ispc]; p[k] -= sup[k, l]; end
                            imm = p[1]; lat = p[2]; spr = p[3]; act = p[4]
                        end
                        for l in 1:DM_MAXBC, k in 1:4
                            now[k, l] = ms.dminf[i, j, _dm_bcpool(k, l)]; back[k, l] = now[k, l] * (1f0 - ms.bchflf[l, k])
                        end
                    end
                    immlat = imm * fp2
                    latact = lat * fprop[i, j]
                    spract = spr * fprop[i, j]
                    actspr = act * bprop[i, j]
                    imm -= immlat; lat -= latact; spr -= spract; act -= actspr
                    lat += immlat; spr += actspr
                    act += latact; act += spract
                    bc && for l in 1:DM_MAXBC
                        imm += back[1, l]; lat += back[2, l]; spr += back[3, l]; act += back[4, l]
                        for k in 1:4; now[k, l] = (now[k, l] - back[k, l] + sup[k, l]) * sps; end
                    end
                    app && (ded += ks; ded += ka)
                    imm *= sps; lat *= sps; spr *= sps; act *= sps; ded *= sps
                    imm += New
                    xnow = act + spr
                    xprv = ms.dminf[i, j, DM_ACTIVE] + ms.dminf[i, j, DM_SUPRSD]
                    bc && for l in 1:DM_MAXBC
                        xnow = xnow + now[4, l] + now[3, l]; xprv = xprv + ms.dminf[i, j, _dm_bcpool(DM_SUPRSD, l)] + ms.dminf[i, j, _dm_bcpool(DM_ACTIVE, l)]
                    end
                    newsat = dm_pushback(cap, xprv, xnow)
                    x = xnow > DM_TINY ? newsat / xnow : 1f0
                    tr && _tr_dmcycl2(s, newsat, xnow, x)
                    imm *= x; lat *= x; spr *= x; act *= x; ded *= x
                    bc && (now .*= x)
                    x = 1f0
                    if m == DM_SPIN && spin
                        xnow = act + spr
                        bc && for l in 1:DM_MAXBC; xnow = xnow + now[4, l] + now[3, l]; end
                        x = xnow > DM_TINY ? xorig[i, j] / xnow : 1f0
                    end
                    ms.dminf[i, j, DM_IMMAT] = imm * x; ms.dminf[i, j, DM_LATENT] = lat * x
                    ms.dminf[i, j, DM_SUPRSD] = spr * x; ms.dminf[i, j, DM_ACTIVE] = act * x
                    ms.dminf[i, j, DM_DEAD] = ded * x
                    bc && for l in 1:DM_MAXBC, k in 1:4; ms.dminf[i, j, _dm_bcpool(k, l)] = now[k, l] * x; end
                end
            end
        end
    end
    bc && _dm_acts_done!(ms, DMActivity[x[3] for x in acts])
    ms.zpdn = true
    tr && rpt(s, "('DMCYCL-999: leaving sub')")
    return ms
end

# --- C6 PAYOFF coefficient tables (mistoe/misintbc.f AFIT/ADGP/APMC, BC's 15 species PW/LW/FD/BG/HW/
# CW/PL/SE/BL/PY/EP/AT/AC/OC/OH). Consumed by _mis_tables → the base ie_dm_dg_mult (misdgf DG loss)
# + ie_dm_mortality_rate (mismrt DMR-mortality), exactly as the N-Rockies variants. Affected species
# (AFIT=1): LW=2, FD=3, HW=5, PL=7, PY=10, OC=14. OC copies FD.
const BC_MIS_FIT = Int32[0, 1, 1, 0, 1, 0, 1, 0, 0, 1, 0, 0, 0, 1, 0]
# ADGP(MAXSP,7): DG multiplier by species(col) × DMR 0..6(row); flat = per-species DMR-fastest → reshape 7×15.
const BC_MIS_DGP = reshape(Float32[
    1.0,1.0,1.0,1.0,1.0,1.0,1.0,   # PW
    1.0,.94,.92,.88,.84,.58,.54,   # LW
    1.0,.98,.97,.85,.80,.52,.44,   # FD
    1.0,1.0,1.0,1.0,1.0,1.0,1.0,   # BG
    1.0,1.0,1.0,1.0,.82,.82,.82,   # HW
    1.0,1.0,1.0,1.0,1.0,1.0,1.0,   # CW
    1.0,1.0,1.0,1.0,.94,.80,.59,   # PL
    1.0,1.0,1.0,1.0,1.0,1.0,1.0,   # SE
    1.0,1.0,1.0,1.0,1.0,1.0,1.0,   # BL
    1.0,1.0,1.0,.98,.86,.73,.50,   # PY
    1.0,1.0,1.0,1.0,1.0,1.0,1.0,   # EP
    1.0,1.0,1.0,1.0,1.0,1.0,1.0,   # AT
    1.0,1.0,1.0,1.0,1.0,1.0,1.0,   # AC
    1.0,.98,.97,.85,.80,.52,.44,   # OC=FD
    1.0,1.0,1.0,1.0,1.0,1.0,1.0,   # OH
], 7, 15)
# APMC(MAXSP,3): DM-mortality quadratic coeffs, 3 per species; flat → reshape 3×15.
const BC_MIS_PMC = reshape(Float32[
    0.0,0.0,0.0,                   # PW
    0.01319,-0.01627,0.00822,      # LW
    0.01319,-0.01627,0.00822,      # FD
    0.0,0.0,0.0,                   # BG
    0.00681,-0.00580,0.00935,      # HW
    0.0,0.0,0.0,                   # CW
    0.00112,0.02170,-0.00171,      # PL
    0.0,0.0,0.0,                   # SE
    0.0,0.0,0.0,                   # BL
    0.00681,-0.00580,0.00935,      # PY
    0.0,0.0,0.0,                   # EP
    0.0,0.0,0.0,                   # AT
    0.0,0.0,0.0,                   # AC
    0.01319,-0.01627,0.00822,      # OC=FD
    0.0,0.0,0.0,                   # OH
], 3, 15)

# ===========================================================================================
# DMTREG (dmtreg.f) — the NISI spread-&-intensification DRIVER for one growth cycle. Weaves the
# ~27 ported components in FVS order: setup (DMMTRX/DMFBRK/DMFSHD/DMFINF/species-index/DMNB/SF/
# TVol/FProp-BProp) → per-species × target-DMR × ring × source-DMR × target × source spread
# (DMSAMP/DMSLST → DMSLOP + DMADLV accumulation w/ the DMFSHD shade → NewSpr interception) →
# self-intensification (NewInt) → DMOTHR scale → DMCYCL annual advance → DMNDMR DMR recompute.
# `lastyr` = the cycle length in years (IFINT). STOCHASTIC (DMRANN spread draws → realization
# straddle vs live, expected). Mutates ms.dminf / ms.newspr / ms.newint / s.trees.dmr.
#
# MISFIT gates the species (BC_MIS_FIT); MISDGF scales the source seed production (`_dm_misdgf`).
# --- DMNTRD (dmntrd.f) — the multi-cycle crown-third infection REMAP. Height + crown recede/grow as
# each tree is projected, but DM infections are FIXED on branches (they do not move within the crown).
# So each cycle the per-(crown-third × life-history pool) DMINF loads must be re-binned onto the MOVED
# crown-third breakpoints: new uninfected crown appears at the top, crown death removes the lower margin.
# By locating where each PREVIOUS breakpoint now lies among the CURRENT breakpoints, the infection density
# is re-apportioned. GATED to cyc≥2 (ms.ntdn) — the first DMTREG entry has no previous breakpoint yet
# (dmtreg.f:261). Uses ms.pbrkpt (last cycle's BrkPnt) vs the current ms.brkpnt (dm_fbrk! this cycle).
# `Mult` scales density down as the crown ENLARGES (fixed infection count spread over more crown).
# Deterministic (no RNG). A tripled/regen record has pbrkpt≡0 ⇒ Σpbrkpt==0 ⇒ it is skipped (no remap the
# cycle it is born — MISPUTZ zeros its PBRKPT), exactly as the Fortran GOTO 100 divide-by-zero guard.
function dm_ntrd!(s::StandState)
    ms = s.mistletoe
    (ms === nothing || !_dm_newsi(s, ms)) && return s
    t = s.trees; n = t.n
    n == 0 && return s
    TINY = 1.0f-25; np = size(ms.dminf, 3)
    oldval = zeros(Float32, DM_CRTHRD, np)
    newval = zeros(Float32, DM_CRTHRD, np)
    pb = ms.pbrkpt; bp = ms.brkpnt; inf = ms.dminf
    @inbounds for u in 1:n
        # Compressed/newborn record ⇒ previous breakpoints all zero ⇒ remap meaningless (÷0 guard).
        x = 0f0
        for i in 1:DM_CRTHRD
            x += pb[u, i]
        end
        x == 0f0 && continue
        # Mult ≈ crown-growth density scalar: oldCrownLen / newCrownLen (top − bottom breakpoint).
        mult = (pb[u, 1] - pb[u, DM_BPCNT]) / (bp[u, 1] - bp[u, DM_BPCNT])
        for i in 1:DM_CRTHRD, v in 1:np
            oldval[i, v] = inf[u, i, v] * mult
            newval[i, v] = 0f0
        end
        # For each OLD breakpoint i, find the NEW crown third k=j in which it now lies (k=0 ⇒ outgrown).
        for i in 1:DM_CRTHRD
            k = 0
            for j in 1:DM_CRTHRD
                if (pb[u, i] <= bp[u, j]) && (pb[u, i] > bp[u, j+1])
                    k = j
                    break
                end
            end
            if k > 0
                if pb[u, i+1] >= bp[u, k+1]
                    for v in 1:np
                        newval[k, v] += oldval[i, v]
                    end
                else
                    wt = (pb[u, i] - bp[u, k+1]) / (pb[u, i] - pb[u, i+1])
                    for v in 1:np
                        oldval[i, v] > TINY && (newval[k, v] += oldval[i, v] * wt)
                    end
                    if k < DM_CRTHRD
                        for v in 1:np
                            oldval[i, v] > TINY && (newval[k+1, v] += oldval[i, v] * (1f0 - wt))
                        end
                    end
                end
            end
        end
        for i in 1:DM_CRTHRD, v in 1:np
            inf[u, i, v] = newval[i, v]
        end
    end
    return s
end

# A DM activity (OPNEW date `d`) is due this cycle (OPFIND) as OPEXPN/OPCYCL schedule it: a date in 1..MAXCYC is a cycle
# number ⇒ IY(d) (opexpn.f:39-44), and the cycle is the first with date < IY(ICYC+1) (opcycl.f; so a date before the
# inventory falls in cycle 1); a date ≤ 0 is copied into EVERY cycle at IY(ICYC) with a sequence number after the dated
# activities (opexpn.f:47-67 / :70-160). OPFIND order: date, then sequence. MEASURED FVSbc_dbfix YSM029-265: DMCLUMP and
# DMAUTO dated 0 change the run (jl had treated date 0 as never due).
function _dm_acts_due(s::StandState, ms::MistletoeState, code::Integer; date::Bool = false)
    icyc = Int(s.control.cycle) + 1
    yr = Int(current_cycle_year(s))
    due = Tuple{Int, Int, DMActivity}[]
    for a in ms.acts
        a.code == code || continue
        d = Int(a.date)
        if d <= 0
            push!(due, (yr, typemax(Int32) + Int(a.seq), a))
        else
            dd = expn_date(s.control, d)
            _ec_cycle_of(s, dd) == icyc && push!(due, (dd, Int(a.seq), a))
        end
    end
    sort!(due; by = x -> (x[1], x[2]))
    return date ? due : DMActivity[x[3] for x in due]
end
_dm_acts_done!(ms::MistletoeState, due) = filter!(a -> a.date <= 0 || !(a in due), ms.acts)   # OPDONE (a date ≤ 0 recurs)

# --- DMOPTS (dmopts.f) — at every DMTREG: DMAUTO activities (2009) replace DMALPH/DMBETA (−999 keeps one) and rebuild SF
# (DMNAC); a DMCLUMP activity (2008) sets DMCLMP; with none and more than one inventory point (IPTINV > 1), DMCLMP is the
# variance/mean ratio of the per-plot stems (PROB summed by ITRE, mean = ΣPROB/PI, n−1 divisor over the stocked plots).
function dm_opts!(s::StandState, ms::MistletoeState)
    due = _dm_acts_due(s, ms, 2009)
    if !isempty(due)
        for a in due
            a.p1 != -999f0 && (ms.dmalph = a.p1)
            a.p2 != -999f0 && (ms.dmbeta = a.p2)
            op_act!(s, 2009, (a.p1, a.p2), Int(current_cycle_year(s)); rank = 80)      # the report's OPDONE
        end
        _dm_acts_done!(ms, due)
        dm_compute_sf!(ms)                          # DMNAC(DMALPH,DMBETA)
    end
    due = _dm_acts_due(s, ms, 2008)
    if !isempty(due)
        for a in due
            ms.dmclmp = a.p1
            op_act!(s, 2008, (a.p1,), Int(current_cycle_year(s)); rank = 80)
        end
        _dm_acts_done!(ms, due)
    elseif s.plot.points_inv > 1
        t = s.trees; n = t.n
        np = 0
        @inbounds for i in 1:n; np = max(np, Int(t.plot_id[i])); end
        pltdns = zeros(Float32, max(np, 1))
        mean = 0f0
        @inbounds for i in 1:n
            p = Int(t.plot_id[i]); x = t.tpa[i]
            pltdns[p] += x
            mean += x
        end
        mean /= s.plot.pi
        var = 0f0; k = 0
        @inbounds for i in eachindex(pltdns)
            if pltdns[i] > 0f0
                d = pltdns[i] - mean
                var += d * d
                k += 1
            end
        end
        if k > 1
            var /= (Float32(k) - 1f0)
            ms.dmclmp = var / mean
        end
    end
    return ms
end

# MISDGF(v, sp) (mistoe/misdgf.f) as DMTREG reads it (dmtreg.f:384/463): the source's DMR (IMIST = t.dmr) DG multiplier,
# 1.0 for DMR 0, clamped to [0,1].
@inline function _dm_misdgf(s::StandState, v::Int, sp::Int)
    dmr = Int(s.trees.dmr[v]); dmr == 0 && return 1f0
    m = Float32(ie_dm_dg_mult(BC_MIS_DGP, 15, sp, dmr))
    return m > 1f0 ? 1f0 : (m < 0f0 ? 0f0 : m)
end

# DMNTRD (multi-cycle crown-third infection remap) runs on cyc≥2 (ms.ntdn); the tripling seam carries
# the parent's DMR to offspring (MISPUT), pools zeroed (MISPUTZ / DMKLDG=0), remapped next cycle.
# Runs at gradd.f:96 (canada/newmist/mistoe.f:252 under NEWSI) on the post-TRIPLE records at full pre-UPDATE PROB.
function dm_tregro!(s::StandState, lastyr::Int)
    ms = s.mistletoe
    (ms === nothing || !_dm_newsi(s, ms)) && return s
    t = s.trees; n = t.n
    n == 0 && return s
    slope = s.plot.slope                         # DMSLOP: PLOT SLOPE (proportion)
    species = t.species; prob = t.tpa            # PROB = trees/acre expansion factor
    maxsp = Int(maximum(@view species[1:n]))
    nold = length(ms.dmr)                        # DM record count BEFORE this cycle's growth
    _dm_ensure_capacity!(ms, n)                  # the treelist can GROW between cycles (tripling/regen)
                                                 # since dm_init! sized the DM arrays — track current n
    _dm_triple_carry!(ms, t, nold)              # tripling/regen offspring inherit parent's DMR (MISPUT)

    # dmtreg.f:215-237 first pass (DCDn): seed DMINF(ACTIVE) from DMDMR(DMRATE), scale the opacity by DMOPQM, DMOPQ2,
    # DMSURV. DMRATE = IMIST for every record before the first DMTREG (misdam.f:82, MISPUT, MISPUTZ set both alike).
    if !ms.dcdn
        @inbounds for i in 1:n
            ms.dmr[i] = t.dmr[i]
            for j in 1:DM_CRTHRD
                ms.dminf[i, j, DM_ACTIVE] = Float32(ms.dmdmr[Int(ms.dmr[i]) + 1, j])
            end
        end
        @inbounds for i in 1:DM_BCMAXSP
            ms.opaq[i] = ms.opaq[i] * ms.opqm
            ms.opq2[i] = 1f0 - fpowi(1f0 - ms.opaq[i], DM_MESH)
            ms.surv[i] = 1f0 - ms.deth[i]
        end
        ms.dcdn = true
    end

    # --- SETUP (DMTREG:239-298) ---
    dm_opts!(s, ms)                              # DMOPTS: DMAUTO/DMCLUMP activities, plot-variance clumping
    dm_cw!(s)                                    # DMMTRX→DMCW: DMTRCW = the stored CRWDTH (dmcw.f:85)
    dm_shap!(s)                                  # DMSHAP → ms.idmshp (crown shape; DMMTRX calls it first)
    dm_rdmx!(s)                                  # DMMTRX → ms.dmrdmx (crown frustum radius/volume)
    _tr_dmmtrx(s)
    dm_fbrk!(s)                                  # DMFBRK → ms.brkpnt (crown-third breakpoints)
    shade = dm_fshd!(ms, species, prob, n)       # DMFSHD → per-MESH-band shade field
    # DMNTRD (dmtreg.f:261): on cyc≥2, remap the DMINF pools onto the moved crown-third breakpoints
    # (ms.pbrkpt→ms.brkpnt); the first entry has no previous breakpoint, so just arm the flag.
    if ms.ntdn
        dm_ntrd!(s)
    else
        ms.ntdn = true
    end
    fill!(ms.newspr, 0f0); fill!(ms.newint, 0f0) # zero the spread/intensification accumulators
    ptr, index = dm_finf(s)                      # DMFINF → per-(species,DMR) pointer/index
    isct, ind1 = dm_species_index(species, n)    # ISCT/IND1 species grouping
    dbg_any(s) && (o = _ind1_order(s); length(o) == n && copyto!(ind1, o))      # the trace follows IND1; no result depends on it
    totd = 0f0; @inbounds for i in 1:n; totd += prob[i]; end
    nbc = [dm_nb(m, totd, ms.dmclmp)[1] for m in 1:DM_MXTHRX]   # DMNB neighbour CDF vector per ring

    sprfld = zeros(Float32, DM_MXHT); intfld = zeros(Float32, DM_MXHT)

    # --- SPREAD LOOP (DMTREG:302-504) ---
    @inbounds for j in 1:maxsp                   # species
        (BC_MIS_FIT[j] == 0 || isct[j, 1] == 0) && continue    # dmtreg.f:304 MISFIT(j)=0 .OR. ISCT(j,1)=0
        dnsty = dm_fdns(j, ptr, index, prob)
        srci, srccd, sptr = dm_src(j, dnsty, ptr, index, prob)
        for k in 0:6                             # target DMR class
            dnsty[k+1] <= 0f0 && continue
            trglst = dm_tlst(j, k, ptr, index, prob)
            isempty(trglst) && continue
            for m in 1:DM_MXTHRX                 # sampling ring
                sdens = dm_auto(ms, k, m, dnsty)
                for nn in Int(ms.ktun[j]):6      # source DMR class (dmtreg.f:349 DO 400 n = DMKTUN(j),6)
                    ptr[j, nn+1, 1] == 0 && continue
                    for u in trglst              # target trees
                        sample = dm_samp!(ms, totd, sdens[nn+1], nbc[m], 1f0)
                        sample == 0 && continue
                        idxs, knts = dm_slst!(ms, nn, sample, srci, srccd, sptr)
                        for vv in 1:length(idxs)
                            fill!(sprfld, 0f0)
                            v = Int(idxs[vv]); scnt = Int(knts[vv])
                            dgfx = _tr_mdg(s, v, _dm_misdgf(s, v, j))    # dmtreg.f:384 MISDGF(v,j)
                            offset = dm_slop(ms, m, slope)
                            for r in 2:DM_BPCNT  # source crown-thirds → SprFld
                                level = ms.dminf[v, r-1, DM_ACTIVE]
                                level > 0f0 || continue
                                lht = trunc(Int, ms.brkpnt[v, r]) + 1
                                uht = min(DM_MXHT, trunc(Int, ms.brkpnt[v, r-1]) + 1)
                                for sidx in lht:uht
                                    htwt = dm_htwt(ms.brkpnt, v, r, sidx, lht, uht)
                                    x = level * htwt * ms.dmrdmx[v, sidx, DM_VOLUME] * dgfx
                                    dm_adlv!(ms, species, v, scnt, sprfld, intfld,
                                             sidx + offset, m, x, shade)
                                end
                            end
                            for r in 2:DM_BPCNT  # target interception → NewSpr
                                lht = trunc(Int, ms.brkpnt[u, r]) + 1
                                uht = min(DM_MXHT, trunc(Int, ms.brkpnt[u, r-1]) + 1)
                                for sidx in lht:uht
                                    htwt = dm_htwt(ms.brkpnt, v, r, sidx, lht, uht)   # v, per FVS
                                    rad = ms.dmrdmx[u, sidx, DM_RADIUS]
                                    # dmtreg.f:440 ATAN → glibc atanf (fatan). Julia's atan(Float32) differs on ~1% of these calls
                                    # (ns 1108/123906), moving NewSpr by an ULP; MEASURED not output-visible in any of the 34 cases
                                    # nor 4 stands × 20 cycles (YSM029-246/250/265/266) — kept for pool-level bit-exactness.
                                    xang = fatan(rad / (Float32(m) - 0.5f0)) * DM_TWOPIE
                                    ms.newspr[u, r-1] += htwt * xang * sprfld[sidx] * rad
                                end
                            end
                        end
                    end
                end
            end
        end
        # self-intensification (DMTREG:455-496) — common distance MXTHRX, all trajectories
        for jj in isct[j, 1]:isct[j, 2]
            v = Int(ind1[jj])
            fill!(intfld, 0f0)
            dgfx = _tr_mdg(s, v, _dm_misdgf(s, v, j))    # dmtreg.f:463 MISDGF(v,j)
            for r in 2:DM_BPCNT
                level = ms.dminf[v, r-1, DM_ACTIVE]
                level > 0f0 || continue
                lht = trunc(Int, ms.brkpnt[v, r]) + 1
                uht = min(DM_MXHT, trunc(Int, ms.brkpnt[v, r-1]) + 1)
                for sidx in lht:uht
                    htwt = dm_htwt(ms.brkpnt, v, r, sidx, lht, uht)
                    x = level * htwt * ms.dmrdmx[v, sidx, DM_VOLUME] * dgfx
                    dm_adlv!(ms, species, v, 1, sprfld, intfld, sidx, DM_MXTHRX, x, shade)
                end
            end
            for r in 2:DM_BPCNT
                lht = trunc(Int, ms.brkpnt[v, r]) + 1
                uht = min(DM_MXHT, trunc(Int, ms.brkpnt[v, r-1]) + 1)
                for sidx in lht:uht
                    intfld[sidx] > 0f0 || continue
                    htwt = dm_htwt(ms.brkpnt, v, r, sidx, lht, uht)
                    ms.newint[v, r-1] += intfld[sidx] * htwt * ms.dmrdmx[v, sidx, DM_VOLUME]
                end
            end
        end
        dm_othr!(ms, j, isct, ind1)              # DMOTHR scale (7.5e-5 × DMETUN·DMSTUN / DMETUN·DMITUN)
    end

    # --- DMCYCL + DMNDMR (DMTREG:509-510) ---
    dm_cycl!(ms, isct, ind1, lastyr, s, shade)
    dm_ndmr!(s)
    # DMMDMR(DMRATE, IMIST) (canada/newmist/mistoe.f:253): IMIST = DMRATE — the DMR the base MISDGF/MISHGF/MISMRT read.
    @inbounds for i in 1:n
        t.dmr[i] = ms.dmr[i]
    end
    # Cycle complete — map the current breakpoints into PBrkPt before the next growth cycle moves them,
    # so next cycle's DMNTRD re-bins the infection against THIS cycle's crown geometry (dmtreg.f:512-518).
    if size(ms.pbrkpt, 1) != n
        ms.pbrkpt = zeros(Float32, n, DM_BPCNT)
    end
    @inbounds for i in 1:n, v in 1:DM_BPCNT
        ms.pbrkpt[i, v] = ms.brkpnt[i, v]
    end
    return s
end

# --- DMHtWt (dmtreg.f:533) — weight of a MESH band `s` within crown-third `r` of tree `v`, handling
# the fractional top/bottom bands. ⚠ Fortran arg-swap: FUNCTION DMHtWt(v,r,s,UHt,LHt) but the callers
# pass (v,r,s,Lht,Uht) ⇒ the formal UHt binds to the caller's LOWER band, formal LHt to the UPPER.
# Rewritten here in CALLER terms (lht = lower band index, uht = upper band index):
#   s==uht & r<BPCNT → 1−frac(BrkPnt[v,r]) (fractional top slice); s==lht & r>2 → frac(BrkPnt[v,r−1])
#   (fractional bottom slice); else 1.0. Comment: special weighting only for inner breakpoints 2,3.
@inline function dm_htwt(brkpnt, v::Int, r::Int, s::Int, lht::Int, uht::Int)
    if uht == s && r < DM_BPCNT
        return 1f0 - (brkpnt[v, r] - trunc(brkpnt[v, r]))
    elseif lht == s && r > 2
        return brkpnt[v, r-1] - trunc(brkpnt[v, r-1])
    else
        return 1f0
    end
end

# --- DMOTHR (dmothr.f) — scale the per-tree/crown-third NewSpr & NewInt accumulators of species `sp`
# by the seed-production/interception constant × per-species tuning. Factor = .05·.15·.5·10·.25·MESH³·
# TRAJWT = 7.5e-5 for BC (MESH=2, TRAJWT=1e-3); FacS=DMETUN·DMSTUN·Factor, FacI=DMETUN·DMITUN·Factor
# (dmothr.f:63-64; DMETUNE/DMSTUNE/DMITUNE, misin.f opts 17-19). Runs per species after its spread patch, over its
# ISCT[sp,1:2] treelist slice via IND1.
function dm_othr!(ms::MistletoeState, sp::Int, isct, ind1)
    i1 = isct[sp, 1]; i2 = isct[sp, 2]
    i1 == 0 && return ms
    factor = 0.05f0 * 0.15f0 * 0.5f0 * 10f0 * 0.25f0 * Float32(DM_MESH^3) * DM_TRAJWT
    facs = ms.etun[sp] * ms.stun[sp] * factor
    faci = ms.etun[sp] * ms.itun[sp] * factor
    @inbounds for jj in i1:i2
        i = ind1[jj]
        for j in 1:DM_CRTHRD
            ms.newspr[i, j] *= facs
            ms.newint[i, j] *= faci
        end
    end
    return ms
end

# --- DMFSHD (dmfshd.f) — the per-MESH-band canopy shade field Shade[] that DMADLV reads. STOCHASTIC:
# for each canopy band, simulate each tree's expected count (PROB·SQM2AC·Grid²) at random (x,y) on a
# 121×121 grid (DMRANN Poisson), painting a disk of the crown radius with the species opacity (max,
# not additive); Shade = mean opacity over the inner 100×100 (11..110), then per-MESH 1−(1−sh)^MESH.
# Uses the DM RNG (realization straddle vs live). Returns Shade[1:MXHT].
function dm_fshd!(ms::MistletoeState, species, prob, itrn::Int)
    Grid = 121; LowIn = 11; HighIn = 110; Cells = 100f0
    shade = zeros(Float32, DM_MXHT)
    shdlst = Int[]
    @inbounds for u in 1:DM_MXHT
        for v in 1:itrn                                            # add band u if ANY tree has canopy there
            if prob[v] > 0.01f0 && ms.dmrdmx[v, u, DM_RADIUS] > 0.1f0
                push!(shdlst, u); break
            end
        end
    end
    slstln = min(length(shdlst), DM_MXHT)
    g = zeros(Float32, Grid, Grid)
    @inbounds for uu in 1:slstln
        v = shdlst[uu]
        fill!(g, 0f0)
        for i in 1:itrn
            rad = ms.dmrdmx[i, v, DM_RADIUS] * Float32(DM_MESH)
            rad > 0f0 || continue
            tnumbr = prob[i] * _DM_SQM2AC * Float32(Grid)^2
            n = trunc(Int, tnumbr)
            (dm_rann!(ms) <= (tnumbr - n)) && (n += 1)
            opq = ms.opaq[Int(species[i])]                         # dmfshd.f:175 DMOPAQ (×DMOPQM since the first DMTREG)
            for _ in 1:n
                x = Float32(trunc(Int, dm_rann!(ms) * Grid) + 1)
                y = Float32(trunc(Int, dm_rann!(ms) * Grid) + 1)
                for s in trunc(Int, x-rad):trunc(Int, x+rad), t in trunc(Int, y-rad):trunc(Int, y+rad)
                    if 0 < s <= Grid && 0 < t <= Grid
                        d = sqrt((Float32(s)-x)^2 + (Float32(t)-y)^2)
                        (d <= rad && g[s, t] < opq) && (g[s, t] = opq)
                    end
                end
            end
        end
        sm = 0f0
        for i in LowIn:HighIn, j in LowIn:HighIn
            sm += g[i, j]
        end
        sh = sm / Cells^2
        sh = 1f0 - fpowi(1f0 - sh, DM_MESH)
        shade[v] = clamp(sh, 0f0, 1f0)
    end
    return shade
end

# --- DMADLV (dmadlv.f) — accumulate one "level" of the spread field (SFld, to the target) and
# intensification field (IFld, self) from an infected source `srcind` at MESH height `mshht`,
# infection `level`, `cnt` copies, to a target at MESH `dist`. Walks each DMBSHD-decoded seed
# trajectory: inside the source crown (x≤Rad=DMRDMX radius) → IFld += VecWt·Op (opacity capture);
# at the target distance (CShd x == dist) → SFld += Cnt·VecWt·Op; else en-route shading loss
# VecWt −= VecWt·shade[h]. Op = DMOPQ2 = 1−(1−opaq)^MESH (per-MESH-cell opacity, dmtreg.f:229).
# Deterministic given `shade`. II=0/EB=0 (the DMTREG driver values) ⇒ Shd/Shd0 collapse to shade[h].
function dm_adlv!(ms::MistletoeState, species, srcind::Int, cnt::Int,
                  sfld::AbstractVector{Float32}, ifld::AbstractVector{Float32},
                  mshht::Int, dist::Int, level::Float32, shade::AbstractVector{Float32})
    op = ms.opq2[Int(species[srcind])]                              # dmadlv.f:170 Op = DMOPQ2(ISP(SrcInd))
    lszind = max(1, DM_ORIGIN - mshht + 1)                          # source z-index start
    lfzind = max(1, mshht - DM_ORIGIN + 1)                          # field z-index start
    hfzind = min(DM_MXHT, mshht - DM_ORIGIN + DM_MXTHRZ)            # field z-index end
    lsxind = dist                                                  # HSXInd=Dist ⇒ single x
    u = lszind
    @inbounds for i in lfzind:hfzind
        v = lsxind
        for j in lsxind:lsxind                                      # LFXInd..HFXInd = single (dist)
            if 1 <= u <= DM_MXTHRZ && 1 <= v <= DM_MXTHRX           # guard ShdPtr bounds (inert when in range)
                cs, veclen, n = dm_bshd(u, v)
                for k in 1:n
                    vecwt = Float32(cs[k, 1, DM_XX]) * level        # CShd(k,0,XX)
                    xlast = 0f0; hlast = 0
                    for m in 1:veclen[k]
                        h = mshht + Int(cs[k, m+1, DM_ZZ]) - DM_ORIGIN
                        x = Float32(cs[k, m+1, DM_XX]); xlast = x; hlast = h
                        if 1 <= h <= DM_MXHT
                            rad = ms.dmrdmx[srcind, h, DM_RADIUS]
                            y = x - rad
                            if x <= rad
                                loss = vecwt*op; vecwt -= loss; ifld[h] += loss
                            elseif 0f0 < y < 1f0
                                loss = vecwt*op*y; vecwt -= loss; ifld[h] += loss
                            elseif Int(cs[k, m+1, DM_XX]) == dist
                                loss = vecwt*op; sfld[h] += Float32(cnt)*loss
                            else
                                loss = vecwt*shade[h]; vecwt -= loss
                            end
                        end
                        if m == veclen[k] && i == lfzind && lfzind > 1   # edge downward loop
                            for w in i:-1:1
                                rad = ms.dmrdmx[srcind, w, DM_RADIUS]
                                y = xlast - rad
                                if y <= rad
                                    loss = vecwt*op; vecwt -= loss; ifld[w] += loss
                                elseif 0f0 < y < 1f0
                                    loss = vecwt*op*y; vecwt -= loss; ifld[w] += loss
                                elseif Int(cs[k, m+1, DM_XX]) == dist
                                    loss = vecwt*op; sfld[w] += Float32(cnt)*loss
                                else
                                    loss = vecwt*shade[hlast]; vecwt -= loss
                                end
                            end
                        end
                    end
                end
            end
            v += 1
        end
        u += 1
    end
    return nothing
end

# --- SF autocorrelation scaling matrix (dminitbc.f:190-203 / dmnac.f DMNAC) — SF[diff,ring] =
# exp(diff·DMALPH · exp(Dstnce[ring]·DMBETA)); reweights source density by the DMR difference between source and
# target class (spatial autocorrelation). Computed once at DMINIT and again by DMOPTS when a DMAUTO activity fires.
function dm_compute_sf!(ms::MistletoeState)
    alph = ms.dmalph; beta = ms.dmbeta
    size(ms.sf) == (7, DM_MXTHRX) || (ms.sf = Matrix{Float32}(undef, 7, DM_MXTHRX))
    @inbounds for j in 1:DM_MXTHRX
        tmp = fexp(DM_DSTNCE[j] * beta)
        for i in 0:6
            ms.sf[i+1, j] = fexp((Float32(i) * alph) * tmp)
        end
    end
    return ms
end

# --- DMAUTO (dmauto.f) — reweight the per-DMR-class source density `d[0:6]` for a target of
# DMR `trgdmr` in ring `rq` by the autocorrelation matrix SF (via the DMR difference |trgdmr−i|),
# preserving the total density DTot. Deterministic. Returns S[0:6] (as 1-based S[i+1]).
function dm_auto(ms::MistletoeState, trgdmr::Int, rq::Int, d)
    s = zeros(Float32, 7)
    dtot = 0f0
    @inbounds for i in 0:6
        dtot += d[i+1]
    end
    dtot <= 0f0 && return s
    ds = 0f0
    @inbounds for i in 0:6
        ds += d[i+1] * ms.sf[abs(trgdmr - i) + 1, rq]   # DMRDFF(i,trgdmr) = |trgdmr-i|
    end
    dtot /= ds
    @inbounds for i in 0:6
        s[i+1] = dtot * d[i+1] * ms.sf[abs(trgdmr - i) + 1, rq]
    end
    return s
end

# --- C1 keyword handlers (misin.f) — recognize the DM keywords the YSM stand uses.
# BC-only: for other variants these keywords stay in `unrecognized_keywords` (unchanged
# behaviour). Until C6 wires the model, these only set flags/state and are .sum-INERT.
_dm_state!(s) = (s.mistletoe === nothing && (s.mistletoe = MistletoeState()); s.mistletoe::MistletoeState)

function kw_mistoe!(s::StandState, rec)
    if s.variant isa BritishColumbia
        ms = _dm_state!(s)
        ms.active = true                                    # MISTOE: turn the DM extension on
        ms.newmod = false                                   # metric/newmist/misin.f:142 NEWMOD=.FALSE. on every MISIN entry
    else
        push!(s.control.unrecognized_keywords, "MISTOE")
    end
    return
end

function kw_newspred!(s::StandState, rec)
    if s.variant isa BritishColumbia
        _dm_state!(s).newmod = true                         # misin.f opt 12: NEWMOD=.TRUE. (NISI spatial model)
        xw(s, :misin, 1220, rec.name)
    else
        push!(s.control.unrecognized_keywords, "NEWSPRED")
    end
    return
end

# ---- metric/newmist/misin.f options 13-30 (BC MISTOE block): the NISI tuning keywords. Each changes the DMCOM state that
# DMINIT (dminitbc.f) defaulted for the stand; the consumers are in dm_tregro!/dm_cycl!/dm_othr!/dm_fshd!/dm_adlv!.
const _DM_TUNE_KEYWORDS = Set(["DMCRTHRD", "DMSED", "DMOPAQ", "DMKTUNE", "DMSTUNE", "DMITUNE", "DMETUNE", "DMLIGHT",
    "DMDEATH", "DMCAP", "DMCLUMP", "DMAUTO", "DMTABLE", "DMOPQMLT", "DMFLOWER", "DMBCI", "DMBCA"])

_dm_f(rec, k) = k <= length(rec.values) ? Float32(rec.values[k]) : 0f0
_dm_p(rec, k) = k <= length(rec.present) && rec.present[k]
_dm_idt(rec) = _dm_p(rec, 1) ? Int32(trunc(_dm_f(rec, 1))) : Int32(1)     # IDT=1; IF(LNOTBK(1)) IDT=IFIX(ARRAY(1))
_dm_push_act!(ms::MistletoeState, idt, code, p1, p2, p3 = 0f0) =
    push!(ms.acts, DMActivity(Int32(idt), Int32(code), Float32(p1), Float32(p2), Int32(length(ms.acts) + 1), Float32(p3)))

# SPDECD(1,…) then the misin.f `IF (ISPL.EQ.-1) GOTO 50` / `IF (ISPL.GE.0.AND.ISPL.LE.MAXSP) … ELSE KEYDMP; WRITE 8000;
# ERRGRO(4)` pattern of options 15-19/21/22/28: SPDECD's own −999 (it already raised ERRGRO 4) is not −1, so it reaches the
# ELSE branch and ERRGRO 4 is raised again; a species group is ERRGRO 4 too, except the first one (ISPL = −1), which drops the
# card without a word. Returns the species (0 = all) or nothing when rejected.
function _dm_species1(s::StandState, rec, kr)
    isp = something(_spdecd_field(s, rec, 1), -999)
    0 <= isp <= nspecies(s.variant) && return isp
    isp == -1 || _dm_badcard!(s, _spdecd_card(s, rec, 1, isp), kr, 8000, isp, nspecies(s.variant))
    return nothing
end
_dm_badcard!(s, rec, kr) = (rpt_keydmp(s, kr, rec); errgro!(s, 4); nothing)
_dm_badcard!(s, rec, kr, msg...) = (rpt_keydmp(s, kr, rec); xw(s, :misin, msg...); errgro!(s, 4); nothing)
_dm_setsp!(v::AbstractVector, isp::Int, x) = (isp > 0 ? (v[isp] = x) : fill!(v, x); v)

# metric/newmist/misin.f options 13-30 (NISI tuning). Every card is live-validated by test/integration/test_bc_dmtune.jl
# except these, which have no observable effect in the linked BC source (MEASURED vs FVSbc_up, YSM029-265: .sum and the DM
# tables equal the plain NEWSPRED run):
#  - DMTABLE (opt 25) sets LDETAIL, which no routine in FVSbc_sourceList reads.
#  - DMBCI (opt 29) only loads an agent's tables; DMBCA (opt 30) applies the agent.
#  - DMSED 0 asks GETSED for a clock seed, so two runs differ, in FVS and here.
#  - DMCAP far below the pool magnitude (DMCAP 1 on YSM029-265) drives the pools out of REAL*4 range: stock traps at
#    dmcycl.f:510, the guarded FVSbc_dmfix at dmadlv.f:283 (IFld 1.5E38 + Loss 1.07E38); no finite reference exists.
function kw_dmtune!(s::StandState, rec, kr, kw::AbstractString)
    ms = _dm_state!(s)
    if kw == "DMCRTHRD"
        # opt 13 (:613-641): five supplemental records READ(IREAD,'(3I10)') (IRECNT not advanced); the change is made only
        # if every row's three thirds sum to its DMR 1..5, else KEYDMP + ERRGRO 4.
        xw(s, :misin, 1301, rec.name)
        dmt = zeros(Int32, 5, 3)
        for i in 1:5
            eof(kr.io) && break
            line = rpad(readline(kr.io), 30)
            for k in 1:3
                fld = strip(line[10k-9:10k])
                dmt[i, k] = isempty(fld) ? Int32(0) : something(tryparse(Int32, fld), Int32(0))
            end
        end
        ok = true
        for i in 1:5
            dmt[i, 1] + dmt[i, 2] + dmt[i, 3] == i || (ok = false; xw(s, :misin, 1311, i))
        end
        if ok
            xw(s, :misin, 1307)
            @inbounds for i in 1:5
                xw(s, :misin, 1309, i, dmt[i, 1], dmt[i, 2], dmt[i, 3])
                for k in 1:3; ms.dmdmr[i + 1, k] = dmt[i, k]; end
            end
        else
            _dm_badcard!(s, rec, kr)
        end
    elseif kw == "DMSED"
        # opt 14 (:653-660): a 0 seed asks GETSED for a clock seed; then DMRNSD(.TRUE., ARRAY(1)) — a blank field is
        # ARRAY(1)=0 ⇒ seed 1.
        x = _dm_p(rec, 1) && _dm_f(rec, 1) == 0f0 ? getsed() : _dm_f(rec, 1)
        dm_rnsd_set!(ms, x)
        xw(s, :misin, 1401, rec.name, x % 2f0 == 0f0 ? x + 1f0 : x)      # DMRNSD makes its argument odd
    elseif kw in ("DMOPAQ", "DMKTUNE", "DMSTUNE", "DMITUNE", "DMETUNE", "DMDEATH", "DMCAP", "DMFLOWER")
        # blank field 2 ⇒ the default; a value out of range ⇒ a message and the same default
        dflt = kw == "DMOPAQ" ? 1f0 : kw == "DMDEATH" ? 0.08f0 : kw == "DMFLOWER" ? 4f0 : 0f0
        rec.present[2] || (rec.values[2] = dflt)
        isp = _dm_species1(s, rec, kr)
        isp === nothing && return
        x = rec.values[2]
        lo, hi, msg = kw == "DMOPAQ" ? (0f0, Inf32, 8100) : kw == "DMKTUNE" ? (0f0, 6f0, 8150) : kw == "DMDEATH" ? (0f0, 1f0, 8600) :
                      kw == "DMFLOWER" ? (1f0, Inf32, 8700) : (0f0, Inf32, 8150)
        (x < lo || x > hi) && (xw(s, :misin, msg, x); x = dflt)
        kard = spkard(s, rec.fields[1], isp)
        if kw == "DMOPAQ"                                   # opt 15
            _dm_setsp!(ms.opaq, isp, x); xw(s, :misin, 1501, rec.name, kard, isp, x)
        elseif kw == "DMKTUNE"                              # opt 16: DMKTUN = INT
            _dm_setsp!(ms.ktun, isp, Int32(trunc(x))); xw(s, :misin, 1601, rec.name, kard, isp, nint(x))
        elseif kw == "DMDEATH"                              # opt 21
            _dm_setsp!(ms.deth, isp, x); xw(s, :misin, 2101, rec.name, kard, isp, x)
        elseif kw == "DMFLOWER"                             # opt 28: DMFLWR = NINT
            _dm_setsp!(ms.flwr, isp, nint(x)); xw(s, :misin, 2801, rec.name, kard, isp, nint(x))
        else                                                # opts 17/18/19/22
            v, n = kw == "DMSTUNE" ? (ms.stun, 1701) : kw == "DMITUNE" ? (ms.itun, 1801) : kw == "DMETUNE" ? (ms.etun, 1901) : (ms.cap, 2201)
            _dm_setsp!(v, isp, x); xw(s, :misin, n, rec.name, kard, isp, x)
        end
    elseif kw == "DMLIGHT"
        _kw_dmlight!(s, ms, rec, kr)
    elseif kw == "DMCLUMP"
        # opt 23 (:1176-1189): field 2 > DMTINY ⇒ OPNEW 2008 (DMOPTS sets DMCLMP), else KEYDMP + ERRGRO 4
        if _dm_p(rec, 2) && _dm_f(rec, 2) > DM_TINY
            idt = _dm_idt(rec); x = _dm_f(rec, 2)
            _dm_push_act!(ms, idt, 2008, x, 0f0)
            op_new!(s, idt, 2008, (x,)); xw(s, :misin, 2301, rec.name, idt, x)
        else
            _dm_badcard!(s, rec, kr)
        end
    elseif kw == "DMAUTO"
        # opt 24 (:1196-1236): a blank or positive alpha/beta becomes −999 (kept by DMOPTS); OPNEW 2009
        a = _dm_p(rec, 2) ? _dm_f(rec, 2) : -999f0; a > 0f0 && (a = -999f0)
        b = _dm_p(rec, 3) ? _dm_f(rec, 3) : -999f0; b > 0f0 && (b = -999f0)
        idt = _dm_idt(rec)
        _dm_push_act!(ms, idt, 2009, a, b)
        op_new!(s, idt, 2009, (a, b))
        a != -999f0 ? xw(s, :misin, 2401, rec.name, idt, a) : xw(s, :misin, 2402, rec.name, idt)
        b != -999f0 ? xw(s, :misin, 2403, rec.name, idt, b) : xw(s, :misin, 2404, rec.name, idt)
    elseif kw == "DMTABLE"
        ms.ldetail = true                                   # opt 25: LDETAIL (no consumer in the linked source)
        xw(s, :misin, 2501, rec.name)
    elseif kw == "DMOPQMLT"
        # opt 27 (:1260-1271): field 1 > 0 ⇒ DMOPQM, else KEYDMP + ERRGRO 4
        if _dm_p(rec, 1) && _dm_f(rec, 1) > 0f0
            ms.opqm = _dm_f(rec, 1); xw(s, :misin, 2701, rec.name, ms.opqm)
        else
            _dm_badcard!(s, rec, kr)
        end
    elseif kw == "DMBCI"
        _kw_dmbci!(s, ms, rec, kr)
    elseif kw == "DMBCA"
        # opt 30 (:1377-1423): agent, strength, height in m; each blank field has a default and each value is put inside its limits
        q(n, lo, hi, def) = _dm_p(rec, n) ? min(hi, max(lo, _dm_f(rec, n))) : def
        top = Float32(DM_MXHT * DM_MESH); idt = _dm_idt(rec)
        a = trunc(q(2, 1f0, Float32(DM_MAXBC), 1f0)); b = q(3, 0f0, 20f0, 1f0); c = q(4, 0f0, top, top)
        _dm_push_act!(ms, idt, 2010, a, b, c); op_new!(s, idt, 2010, (a, b, c)); xw(s, :misin, 3010, rec.name, idt, Int(a), b, c)
    end
    return
end

# DMLIGHT (opt 20, :852-1027): species by SPDECD(1); up to four KEYRDR records of (x,y) forward / (x,y) backward points,
# stopping at a '-999' in the keyword columns or an all-blank record (both consumed); a side's points are taken while
# both of its fields are present. Each curve is checked (≥ 2 points; x ascending; points 2..n inside [0,1]) and only a
# valid one replaces DMLtRx/DMLtnp — for every species when ISPL = 0. An invalid species reads no points (no ERRGRO).
function _kw_dmlight!(s::StandState, ms::MistletoeState, rec, kr)
    isp = _spdecd_field(s, rec, 1)
    if isp === nothing || isp < 0 || isp > nspecies(s.variant)
        isp == -1 && return
        isp = something(isp, -999)
        rpt_keydmp(s, kr, _spdecd_card(s, rec, 1, isp)); xw(s, :misin, 8800, isp, nspecies(s.variant))
        return
    end
    lrx = zeros(Float32, 2, 2, 4)
    ltnp = Int[0, 0]; lchk = [true, true]
    for _ in 1:4
        r = read_keyword!(kr; ldebug = "MISIN")
        # Only a card with blank fields (e.g. the block's END) or a '-999' stops the point list — MEASURED FVSbc_dbfix: a blank line after the points (KEYRDR
        # skips it) lets DMLIGHT swallow MISTOE's END, and the DATABASE…END that follows is read as invalid MISTOE keywords (FVS01 ×4, no DM tables).
        r.status == KW_EOF && (errgro_fatal!(s, 2; irecnt = kr.record_count); return)   # metric/newmist/misin.f:943 (fatal)
        occursin("-999", r.name) && break
        p(k) = k <= length(r.present) && r.present[k]
        v(k) = Float32(r.values[k])
        (!p(1) && !p(2) && !p(3) && !p(4)) && break
        if lchk[1] && p(1) && p(2)
            ltnp[1] += 1; lrx[1, 1, ltnp[1]] = v(1); lrx[1, 2, ltnp[1]] = v(2)
        else
            lchk[1] = false
        end
        if lchk[2] && p(3) && p(4)
            ltnp[2] += 1; lrx[2, 1, ltnp[2]] = v(3); lrx[2, 2, ltnp[2]] = v(4)
        else
            lchk[2] = false
        end
    end
    for i in 1:2
        errt = 0
        if ltnp[i] <= 1
            errt = 1
        elseif any(j -> lrx[i, 1, j] <= lrx[i, 1, j-1], 2:ltnp[i])
            errt = 2
        elseif any(j -> lrx[i, 1, j] < 0f0 || lrx[i, 1, j] > 1f0 || lrx[i, 2, j] < 0f0 || lrx[i, 2, j] > 1f0, 2:ltnp[i])
            errt = 3
        end
        lchk[i] = errt == 0
        rtype = i == 1 ? "FORWARD " : "BACKWARD"
        lchk[i] ? xw(s, :misin, 2020, rec.name, rtype, isp) : ltnp[i] > 0 && xw(s, :misin, 2021, rec.name, rtype, isp, errt)
        if ltnp[i] > 0
            xw(s, :misin, 2025, rtype, ltnp[i]); xw(s, :misin, 2026)
            for j in 1:ltnp[i]; xw(s, :misin, 2041, j, lrx[i, 1, j], lrx[i, 2, j]); end
        end
    end
    j1, k1 = isp == 0 ? (1, DM_BCMAXSP) : (isp, isp)
    for i in 1:2
        lchk[i] || continue
        for m in j1:k1, nn in 1:2
            for pp in 1:ltnp[i]
                ms.ltrx[m, i, nn, pp] = lrx[i, nn, pp]
            end
            ms.ltnp[m, i] = Int32(ltnp[i])
        end
    end
    return
end

# DMBCI (opt 29, :1352-1393): agent I = field 1 (1..MAXBC), host species by SPDECD(2); when valid, three records
# READ(IREAD,'(4F10.0)') of Mort% / Suppression% / half-life years (IRECNT advanced), each bounded, HfLf=EXP(LOG(.5)/Yr);
# else KEYDMP + ERRGRO 4 and the records are left to the keyword reader. DMCYCL uses them where DMBCA applies the agent.
function _kw_dmbci!(s::StandState, ms::MistletoeState, rec, kr)
    lok = _dm_p(rec, 1)
    i = unsafe_trunc(Int, _dm_f(rec, 1))
    (i < 1 || i > DM_MAXBC) && (lok = false)
    isp = _spdecd_field(s, rec, 2)
    if !lok || isp == -1                                    # ISPL = −1: the first species group
        _dm_badcard!(s, _spdecd_card(s, rec, 2, something(isp, -999)), kr); return
    end
    rd() = (l = rpad(read_raw_line!(kr), 40); Float32[something(_g10_read(l[10k-9:10k]), 0f0) for k in 1:4])
    m = rd(); su = rd(); y = rd()
    for k in 1:4
        ms.bcmort[i, k]  = min(100f0, max(0f0, m[k]))
        ms.bcsuprs[i, k] = min(100f0, max(0f0, su[k]))
        ms.bcyr[i, k]    = min(999f0, max(0.04f0, y[k]))
        ms.bchflf[i, k]  = fexp(flog(0.5f0) / ms.bcyr[i, k])
    end
    ms.bcspp[i] = isp === nothing ? Int32(-999) : Int32(isp)
    xw(s, :misin, 2902, rec.name, i, isp === nothing ? rpad(first(lstrip(rec.fields[2]), 3), 3) : spkard(s, rec.fields[2], isp),
       ms.bcspp[i], ms.bcmort[i, :], ms.bcsuprs[i, :], ms.bcyr[i, :])
    return
end

function kw_mistprt!(s::StandState, rec)
    s.control.mistprt_on = true                             # misin.f opt 6: PRTMIS ⇒ by-DBH-class DM report (FVS_DM_Sz_Sum)
    bc = s.variant isa BritishColumbia
    bc && (_dm_state!(s).prtmis = true)
    if rec.present[1] && rec.values[1] >= 0f0               # misin.f:383, metric/newmist/misin.f:416 (·CMtoIN)
        s.control.dmrmin = Float32(rec.values[1]) * (bc ? BC_CMtoIN : 1f0)
    end
    xe(s, :misin, 620, rec.name, s.control.dmrmin * (bc ? IN_TO_CM : 1f0))
    return
end

# --- C1 DMINIT (partial): seed the per-tree initial DMR from the input damage codes.
# misdam.f: damage codes 30-34 are dwarf mistletoe (30 generic / 31 LP / 32 WL / 33 DF /
# 34 PP); IMIST/DMRATE = the SEVERITY that follows the code, capped 0..6. jl already stores
# the codes in `t.damage` (6×MAXTRE: dmg1/sev1/dmg2/sev2/dmg3/sev3). Runs once at BC setup
# when the DM model is active. Sizes dmr/dminf to the live-record count. The first
# DMTREG seeds the DMINF pools (dm_tregro!).
function dm_init!(s::StandState)
    ms = s.mistletoe
    (ms === nothing || !_dm_newsi(s, ms)) && return s
    t = s.trees; n = t.n
    ms.dmr = zeros(Int32, n)
    ms.dminf = zeros(Float32, n, DM_CRTHRD, _dm_npool(ms))
    ms.newspr = zeros(Float32, n, DM_CRTHRD)
    ms.newint = zeros(Float32, n, DM_CRTHRD)
    ms.brkpnt = zeros(Float32, n, DM_BPCNT)
    ms.pbrkpt = zeros(Float32, n, DM_BPCNT)   # no previous cycle yet ⇒ DMNTRD skipped on the first DMTREG
    ms.ntdn = false                           # NTDn: first DMTREG entry skips DMNTRD, then sets it true
    ms.idmshp = zeros(Int32, n)
    ms.dmrdmx = zeros(Float32, n, DM_MXHT, 2)
    @inbounds for i in 1:n, j in (1, 3, 5)
        ag = Int(t.damage[j, i])
        (30 <= ag <= 34) && (ms.dmr[i] = Int32(clamp(Int(t.damage[j+1, i]), 0, 6)))  # last DM code wins (misdam.f)
    end
    # The DMINF(ACTIVE) seeding from DMDMR(DMRATE) happens at the FIRST DMTREG (dmtreg.f:215-221, the .NOT.DCDn block),
    # on the records present then (after the cycle-1 TRIPLE) — dm_tregro!.
    return s
end

# --- C4 geometry substrate: DMFBRK (dmfbrk.f) — locate the 4 breakpoints defining each
# tree's crown thirds, in MESH units. BrkPnt[i,1] = TOP of crown, BrkPnt[i,4] = BOTTOM;
# [i,2]/[i,3] divide the thirds. HT is feet, ICR (crown_pct) is percent → MESH. This is the
# vertical spatial grid every spread/intensification loop in dmtreg reads. Deterministic;
# recomputed each cycle before spread. Still engine-INERT (nothing consumes brkpnt until C4/C6).
function dm_fbrk!(s::StandState)
    ms = s.mistletoe
    (ms === nothing || !_dm_newsi(s, ms)) && return s
    t = s.trees; n = t.n
    size(ms.brkpnt, 1) == n || (ms.brkpnt = zeros(Float32, n, DM_BPCNT))
    y = 1f0 / (DM_FPM * DM_MESH)                 # feet → MESH
    x = 0.01f0 * y / Float32(DM_CRTHRD)          # ICR% → MESH-per-crown-third scale
    @inbounds for i in 1:n
        z = t.height[i] * Float32(t.crown_pct[i]) * x   # MESH units per crown third
        ms.brkpnt[i, 1] = t.height[i] * y               # top of crown
        for j in 2:DM_BPCNT
            ms.brkpnt[i, j] = ms.brkpnt[i, j-1] - z
        end
    end
    return s
end

# --- C3 geometry: DMSHAP (dmshap.f) — assign each tree crown one of 5 geometric shapes via
# Fisher's linear discriminant. Feeds DMRDMX (the per-MESH-band frustum volume/radius). The
# stand TPA term is MAX(TPROB, OLDTPA) (PLOT.F77; pre-thin TPA). Deterministic; recomputed each
# cycle. Engine-INERT (nothing consumes idmshp until DMRDMX/spread land).
function dm_shap!(s::StandState)
    ms = s.mistletoe
    (ms === nothing || !_dm_newsi(s, ms)) && return s
    t = s.trees; n = t.n
    length(ms.idmshp) == n || (ms.idmshp = zeros(Int32, n))
    tpa = max(s.plot.total_tpa, s.plot.old_tpa)     # PLOT: TPA = MAX(TPROB, OLDTPA)
    @inbounds for i in 1:n
        sp = Int(t.species[i])
        g = (1 <= sp <= length(DM_MAPBC)) ? Int(DM_MAPBC[sp]) : 0
        g == 0 && continue
        rad = t.crown_width[i] * 0.5f0
        cr  = Float32(t.crown_pct[i]) / 100f0
        cl  = cr * t.height[i]
        best = Int32(1); bestsc = -999f0
        for j in 1:5
            sc = DM_SHP_CONST[j, g] + DM_SHP_BCR[j, g]*cr + DM_SHP_BHT[j, g]*t.height[i] +
                 DM_SHP_BCL[j, g]*cl + DM_SHP_BRAD[j, g]*rad + DM_SHP_BDBH[j, g]*t.dbh[i] +
                 DM_SHP_BTPA[j, g]*tpa
            sc > bestsc && (bestsc = sc; best = Int32(j))    # strict > ⇒ ties keep lower shape (dmshap.f .LE. skip)
        end
        ms.idmshp[i] = best
    end
    return s
end

# --- C3 geometry: DMRDMX (dmsum.f:96-256) — per-tree, per-MESH-band crown RADIUS & VOLUME,
# branching on the DMSHAP shape. Each band J (MESH height class) gets the frustum volume FRUST
# and the projected-area-equivalent radius RAD2, both in MESH units. This is what the spread
# loop reads (Level·HtWt·DMRDMX(VOLUME) for seed production; DMRDMX(RADIUS) for the subtended-
# angle interception). Deterministic; recomputed each cycle after dm_shap!. Engine-INERT.
# Faithful to dmsum.f; the dead J1 debug index and DEBUG writes are omitted. A crown with
# HC<=0 (0% crown) has no infectable volume ⇒ left at 0 (avoids the div-by-HC NaN; live never
# reaches such a tree with DM, crowns are dubbed >0).
const _DM_QRTRPI = 1.04720f0   # dmsum.f frustum constant (π/3)
const _DM_PIE    = 3.14159f0
const _DM_HLFPIE = 1.57080f0
function dm_rdmx!(s::StandState)
    ms = s.mistletoe
    (ms === nothing || !_dm_newsi(s, ms)) && return s
    t = s.trees; n = t.n
    (size(ms.dmrdmx, 1) == n && size(ms.idmshp, 1) == n) || (ms.dmrdmx = zeros(Float32, n, DM_MXHT, 2))
    fill!(ms.dmrdmx, 0f0)
    mscl = DM_FPM * DM_MESH                       # feet per MESH cell
    @inbounds for i in 1:n
        ht = t.height[i]
        hc = Float32(t.crown_pct[i]) * ht / 100f0    # crown length (feet)
        hc <= 0f0 && continue
        shp = Int(ms.idmshp[i])
        shp == 0 && continue
        itop = trunc(Int, ht / (mscl + 0.0001f0)) + 1
        itop > DM_MXHT && (itop = DM_MXHT)
        bot  = ht - hc
        ibot = trunc(Int, bot / mscl) + 1
        base = (shp == 1 || shp == 5) ? bot + hc/2f0 : bot
        rad  = t.crown_width[i] * 0.5f0
        cnop1 = mscl * ibot - 2f0*mscl
        cnop2 = cnop1 + mscl
        for j in ibot:itop
            cnop1 += mscl; cnop2 += mscl
            uplim  = min(ht, cnop2)
            j == itop && (uplim = ht)
            lowlim = max(bot, cnop1)
            h2 = uplim - lowlim
            h2 <= 0f0 && continue                   # degenerate band (no vertical extent) → 0
            h1 = lowlim - base
            # Only FRUST feeds the stored RADIUS/VOLUME (dmsum.f RAD2/FRUST); PAREA→RAD1 is
            # debug-only, so its Y/asin/^1.5 terms are omitted (same output, no NaN risk).
            local frust::Float32
            if shp == 1 || shp == 5                 # sphere / ellipsoid
                base >= lowlim && (h1 = base - uplim)
                cst = _DM_QRTRPI * h2 * rad*rad / (hc*hc)
                frust = cst * (3f0*hc*hc - 12f0*h1*h1 - 12f0*h1*h2 - 4f0*h2*h2)
            elseif shp == 2                         # cone / triangle
                r1 = (1f0 - h1/hc) * rad
                r2 = (1f0 - (h1+h2)/hc) * rad
                frust = (_DM_QRTRPI * h2) * (r1*r1 + r2*r2 + r1*r2)
            elseif shp == 3                         # neiloid
                frust = _DM_PIE*rad*rad*h2 - (_DM_HLFPIE*h2*rad*rad/hc)*(2f0*hc - 2f0*h1 - h2)
            else                                    # shp == 4, paraboloid
                frust = (_DM_HLFPIE*h2*rad*rad/hc)*(2f0*hc - 2f0*h1 - h2)
            end
            rad2 = sqrt(max(frust, 0f0) / (_DM_PIE * h2))
            ms.dmrdmx[i, j, DM_RADIUS] = rad2 / mscl
            ms.dmrdmx[i, j, DM_VOLUME] = frust / mscl^3
        end
    end
    return s
end

# --- TVol (dmcycl.f:178-198) — per-crown-third DM crown VOLUME of tree i: sum over the third's
# MESH bands of HtWt·DMRDMX(VOLUME), with the crown-third-boundary fractional weighting (DMHtWt).
# Normalizes the New infection density in DMCYCL (New=(NewSpr+NewInt)/TVol). Deterministic; needs
# brkpnt (dm_fbrk!) + dmrdmx (dm_rdmx!). Returns tvol[1:CRTHRD].
function dm_tvol(ms::MistletoeState, i::Int)
    tvol = zeros(Float32, DM_CRTHRD)
    @inbounds for r in 2:DM_BPCNT
        uht = trunc(Int, ms.brkpnt[i, r-1]) + 1
        lht = trunc(Int, ms.brkpnt[i, r]) + 1
        y = 0f0
        for s in lht:uht
            s > DM_MXHT && continue
            htwt = if lht == s && r < DM_BPCNT
                1f0 - (ms.brkpnt[i, r] - trunc(ms.brkpnt[i, r]))
            elseif uht == s && r > 2
                ms.brkpnt[i, r-1] - trunc(ms.brkpnt[i, r-1])
            else
                1f0
            end
            y += htwt * ms.dmrdmx[i, s, DM_VOLUME]
        end
        tvol[r-1] = y
    end
    return tvol
end

# --- C4 neighbour-count PDF: BNDIST + GAMMLN (bndist.f) — the Binomial/Poisson/Negative-Binomial
# family PDF for a population of given mean M and variance V (V≈M→Poisson, V>M→NegBinom, V<M→
# Binomial). Called by DMNB to distribute source trees across sampling rings. Pure deterministic
# (no RNG). Returns (pdf[1:ubound+1], endpos, err); pdf[j+1] = P(count=j). GAMMLN = Numerical-
# Recipes Lanczos log-gamma (float32, faithful to the Fortran cof/SqPI DATA).
const _DM_GAMMLN_COF = Float32[76.18009173, -86.50532033, 24.01409822, -1.231739516, 0.12085003f-2, -0.536382f-5]
const _DM_SQPI = 2.50662827465f0
@inline function dm_gammln(arg::Float32)
    x = arg - 1f0
    tmp = x + 5.5f0
    tmp = tmp - (x + 0.5f0) * flog(tmp)
    ser = 1f0
    @inbounds for j in 1:6
        x += 1f0
        ser += _DM_GAMMLN_COF[j] / x
    end
    return -tmp + flog(_DM_SQPI * ser)
end

function dm_bndist(m::Float32, v::Float32, ubound::Int)
    tol = 1f-6
    pdf = zeros(Float32, ubound + 1)
    endpos = 1
    (m < tol || v < tol) && return (pdf, endpos, true)      # err: degenerate mean/variance
    local method::Int, t1::Float32, t2::Float32, t3::Float32, k::Float32
    if abs(v - m) < tol                                     # Poisson
        method = 1; t1 = -m; t2 = flog(m); t3 = 0f0; k = 0f0
    elseif v > m                                            # Negative Binomial
        method = 2; p = (v / m) - 1f0; k = m / p
        t1 = -k * flog(1f0 + m/k); t2 = dm_gammln(k); t3 = flog(m / (m + k))
    else                                                    # Binomial
        method = 3; p = 1f0 - (v / m); k = m / p
        t1 = dm_gammln(k + 1f0); t2 = flog(p); t3 = flog(1f0 - p)
    end
    sum = 0f0; plast = 0f0
    for j in 0:ubound
        jp = j + 1; x = Float32(j)
        z = if method == 1
            t1 + x*t2 - dm_gammln(x + 1f0)
        elseif method == 2
            t1 + dm_gammln(k + x) - dm_gammln(x + 1f0) - t2 + x*t3
        else
            (k - x + 1f0) < 0f0 ? -99f0 :
                t1 - dm_gammln(x + 1f0) - dm_gammln(k - x + 1f0) + x*t2 + (k - x)*t3
        end
        z > -75f0 && (pdf[jp] = fexp(z))
        sum += pdf[jp]
        if j == 0
            plast = pdf[jp]
        else
            pnow = pdf[jp]
            if pnow < plast && pnow < tol
                endpos = j; break
            elseif sum >= 1f0
                endpos = j; pdf[jp] -= (sum - 1f0); break
            elseif j == ubound
                endpos = j; break
            end
            plast = pnow
        end
    end
    return (pdf, endpos, false)
end

# --- C4 neighbour build: DMNB (dmnb.f) — the cumulative distribution of the number of SOURCE
# trees in sampling-ring `rq`'s annulus (outer disk rq minus inner disk rq-1), for a source
# density `d` (trees/acre). Builds each disk's count PDF via BNDIST (mean = CrArea·d, var =
# DMCLMP·mean), conditions each on ≥1 tree, convolves outer⊛inner into the annulus count, then
# cumulates + normalizes. Deterministic (no RNG). Returns CNB (0-based via CNB[k+1]); only
# 0..End meaningful. Faithful to dmnb.f including the j==0 degenerate inner disk (target only).
function dm_nb(rq::Int, d::Float32, dmclmp::Float32)
    nb = zeros(Float32, DM_DSTLEN + 1, 2)   # nb[count+1, disk]
    emark = Int[1, 1]
    cur = 1
    for j in (rq-1):rq
        if j == 0
            nb[2, cur] = 1f0                  # NB(1,1)=1.0: inner disk = the target tree only, P(1)=1
            emark[cur] = 1
        else
            mu  = DM_CRAREA[j] * d
            var = dmclmp * mu
            pdf, endpos, _ = dm_bndist(mu, var, DM_DSTLEN)
            @inbounds for t in 1:DM_DSTLEN+1
                nb[t, cur] = pdf[t]
            end
            emark[cur] = endpos
        end
        cur = 2                               # (prv stays 1)
    end
    prv = 1; cur = 2
    # condition each disk's distribution on ≥1 tree (drop the P(0) mass, renormalize)
    for i in 1:2
        x = 1f0 / (1f0 - nb[1, i])            # nb[1,i] = P(count=0)
        nb[1, i] = 0f0
        @inbounds for j in 1:emark[i]
            nb[j+1, i] *= x
        end
    end
    cnb = zeros(Float32, DM_DSTLEN + 1)
    topend = emark[cur]
    @inbounds for k in 0:topend               # annulus count = outer(cur) ⊛ inner(prv)
        x = 0f0
        for j in k:min(k + emark[prv], DM_DSTLEN)
            yd = Float64(nb[j+1, cur]) * Float64(nb[(j-k)+1, prv])
            yd > 1.0e-25 && (x += Float32(yd))
        end
        cnb[k+1] = x
    end
    @inbounds for k in 1:topend               # cumulate
        cnb[k+1] += cnb[k]
    end
    x = 1f0 / cnb[topend+1]                    # normalize
    @inbounds for k in 0:topend
        cnb[k+1] *= x
    end
    return (cnb, topend)
end
