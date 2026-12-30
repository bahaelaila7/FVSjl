# =============================================================================
# state.jl — StandState: the explicit replacement for FVS's COMMON blocks
#
# The original FVS keeps ~52 COMMON blocks (~1,300 globals) that every subroutine
# mutates. That is what makes the faithful port unreadable and single-threaded.
# Here each COMMON block becomes a plain mutable struct, grouped onto one
# `StandState` that is passed as the first argument to (almost) every function.
#
# Consequences:
#   * no globals               (requirement #1)
#   * one state per stand/thread → no shared mutable state → trivially threadable
#                               (requirement #5)
#   * construct a state, call a function, assert on it → testable
#                               (requirement #6)
#
# Each sub-struct names the COMMON block it comes from; each field carries a short
# meaning + its Fortran name so the port can be cross-checked (requirement #2).
# Defaults reproduce the Fortran BLOCK DATA / initializer values exactly.
# =============================================================================

# ---------------------------------------------------------------------------
# ScheduledActivity — a parsed management activity (thinning/harvest) with its
# calendar date, the CUTS method code (icflag), and up to 6 numeric parameters.
# Populated by the THIN* keyword handlers; consumed by `cuts!` each cycle.
struct ScheduledActivity
    year::Int32                  # calendar year the activity fires
    icflag::Int32                # CUTS method code (8=THINDBH, …)
    params::NTuple{6,Float32}    # method parameters (post-date keyword fields)
    aux::Float32                 # 7th param for keywords that need it (THINQFA QFATAR)
end
# A scheduled tree-list request (TREELIST act 80 / CUTLIST act 199 / ATRTLIST act 198; initre.f opts 17/92/135
# → OPNEW). `idt` = the raw date field (0 = all cycles, 1..MAXCYC = cycle number, else a year); `params` =
# PRMS(1:NPRMS) = keyword fields 2.. (field 2 blank ⇒ JOLIST=3). `seq` = keyword order (OPSORT tie-break).
struct ListActivity
    code::Int32
    idt::Int32
    params::Vector{Float32}
    seq::Int32
end

# 3-arg form (the common case): aux defaults to 0.
ScheduledActivity(year, icflag, params) =
    ScheduledActivity(Int32(year), Int32(icflag), params, 0f0)

# GrowthMultiplier — a keyword growth/mortality multiplier (MULTS, base/mults.f).
# `kind` ∈ (:bai,:htg,:regh,:mort,:regd); applies to `species` (0 = all) from `year`
# onward (the most recent matching one wins). `value` is the per-species multiplier.
# `d1`/`d2` are the DBH window for MORTMULT (morts.f:518: X applied only if d1≤DBH<d2;
# defaults 0/99999 = all trees); unused by the other kinds.
struct GrowthMultiplier
    kind::Symbol
    year::Int32
    species::Int32        # 0 = all species
    value::Float32
    d1::Float32           # MORTMULT DBH window low  (XMDIA1, default 0)
    d2::Float32           # MORTMULT DBH window high (XMDIA2, default 99999)
    oneshot::Bool         # CRNMULT only — initre.f opt 96 ARRAY(6) "DUB FLAG" ⇒ crown.f ICFLG(ISPC)=1:
                          # apply the multiplier to the LSTART inventory dub, then reset CRNMLT to 1
                          # (crown.f statement 60: IF(LSTART .AND. ICFLG(ISPC).EQ.1) CRNMLT=1; ICFLG=0)
end
GrowthMultiplier(kind, year, species, value) =
    GrowthMultiplier(kind, year, species, value, 0f0, 99999f0, false)
GrowthMultiplier(kind, year, species, value, d1, d2) =
    GrowthMultiplier(kind, year, species, value, d1, d2, false)

# Event-monitor expression AST node (concrete types + evaluator in event_monitor.jl).
abstract type EvNode end

# ConditionalActivity — an IF/THEN/ENDIF block (event monitor, evif.f/evtact.f): the activities its first group's
# keywords scheduled while the block was open (OPNEW under LOPEVN, opnew.f:71-100 — the date field is a DELAY,
# defaulting as at top level), fired by `evmon!` (evmon.f) when the condition is true and the event is armed.
#   acts   — the `s.control.schedule` activities (thins, cut modifiers, SETSITE, ESTAB …), `year` = delay
#   items  — every other activity container's captures as (container tag => item), the item's date = delay
#   iwait  — IF field 1, the minimum delay between responses (IEVNTS(,3), evif.f; default 1)
#   posted — the year the event last fired (IEVNTS(,2)); -1 = armed. EVAGE re-arms it once posted+iwait ≤ IY(ICYC).
"""
One activity group of an event (THEN or ALSOTRY; IEVACT, evtact.f): its activities, its AGPLABEL set (`nothing` = LENAGL -1) and
the branch weight multiplier of the card (IEVACT(,6): `nothing`, a number or an expression). Only the landscape program (PPE,
ppe_events.jl) schedules a group other than the first.
"""
mutable struct EvLeg
    acts::Vector{ScheduledActivity}
    items::Vector{Pair{Symbol,Any}}
    label::Union{Nothing,Vector{String}}
    weight::Union{Nothing,Float32,EvNode}
end

mutable struct ConditionalActivity
    cond::EvNode
    acts::Vector{ScheduledActivity}
    src::String
    # AGPLABEL activity-group label set of the event's (first) group (AGLSET/LENAGL, lbaglr.f); `nothing` = LENAGL -1
    aglabel::Union{Nothing,Vector{String}}
    items::Vector{Pair{Symbol,Any}}
    iwait::Int32
    posted::Int32
    legs::Vector{EvLeg}                           # every activity group; the first one shares `acts` and `items`
end
ConditionalActivity(cond, acts, src, aglabel, items, iwait, posted) =
    ConditionalActivity(cond, acts, src, aglabel, items, iwait, posted, [EvLeg(acts, items, aglabel, nothing)])
ConditionalActivity(cond, acts, src, aglabel = nothing) =
    ConditionalActivity(cond, acts, src, aglabel, Pair{Symbol,Any}[], Int32(1), Int32(-1))

"""
One `ESTUMP` cut record (estump.f) for stump-sprout regeneration. Built per removed
tree of a *sprouting* species, in removal order, and consumed by `esuckr!`:
`species` (FVS species code), `dstmp` (stump DBH = the cut tree's DBH), `prem`
(TPA removed, less standing snags), `plot` (point id), `ishag` (sprout age = the
cycle length IFINT, carried into SPRTHT/ABIRTH).
"""
const CutRecord = @NamedTuple{species::Int32, dstmp::Float32, prem::Float32,
                             plot::Int32, ishag::Int32}

# Control — COMMON /CONTRL/ + /CONCHR/ : simulation control & flags
# ---------------------------------------------------------------------------
"""
Event-monitor function state the EVLDX functions read (evldx.f / evtstv.f):
  * `rows` — this run's summary rows by FVS cycle (IOSUM(·,I), SUMSTAT); `cur` = the current row as IOSUM holds it during
    the cycle (the DISPLY start-of-cycle part; the removal/growth part is loaded at the end of the cycle);
  * `bccfsp` / `accfsp` — RELDSP by species at EVTSTV phase 1 / phase 2 (BCCFSP / ACCFSP);
  * `deleted` — COMPUTE def ⇒ the FVS cycle an ALGEVL error deleted it in (OPDEL1);
  * `ostrst` — OSTRST(1:33, 1:2), the SSTAGE before/after-thin stratum statistics (STRSTAT);
  * `dist` — the DBHDIST attribute distributions (column = attribute 1-13: OACC OMORT ONTCUR OCVCUR OMCCUR OBFCUR ONTREM
    OCVREM OMCREM OBFREM ONTRES OSCCUR OSCREM; row = the 10/30/50/70/90th percentile DBH, max DBH, total); `cut` ⇒ this
    cycle's CUTS removed trees (TCUT>0, so ONTRES is computed);
  * `fm` — the FFE potential-fire / fuel values FMMAIN last left in COMMON (nothing ⇒ none yet); `ifmyr1` = IFMYR1
    (−1 from FMSDIT until this cycle's FMMAIN runs ⇒ every FFE function is undefined in EVMON).
"""
# OPNEW activities whose consumer reads the raw PRMS when it fires (OPFIND/OPGET in that subroutine): the keyword form and
# a PARMS form evaluated by OPEVAL (`ev_opeval!`) both land here. `year` = the activity date (IDATE), `aux` = NP where the
# consumer reads it.
Base.@kwdef mutable struct OpActs
    fixcw::Vector{ScheduledActivity} = ScheduledActivity[]       # FIXCW act 90 (cwidth.f): species, multiplier, DBH lo/hi
    fixcw_fired::Vector{NTuple{4,Float32}} = NTuple{4,Float32}[] # the FIXCW PRM sets applied by the last CWIDTH call
    permafrost::Vector{ScheduledActivity} = ScheduledActivity[]  # PRMFROST act 445 (grincr.f:206): PRM(1) 0/1 ⇒ LPERM
    resage::Vector{ScheduledActivity} = ScheduledActivity[]      # RESETAGE act 443 (resage.f): PRMS(1) new age
    maxsp::Int32 = Int32(0)                                      # MAXSP of the variant (the /MULTCM/ array length)
    ccadj::Vector{ScheduledActivity} = ScheduledActivity[]       # CCADJ act 444 (sstage.f UPDATECCCOEF): PRM(1) CCCOEF
    seq::Int32 = Int32(0)                                        # input order of the activities that need it (OPSORT ties)
    done::Set{Tuple{Int,Int}} = Set{Tuple{Int,Int}}()            # (seq, FVS cycle) of the CCADJ activities OPDONE'd
    parms_ins::Vector{Int} = Int[]                               # schedule positions PARMS cut activities were inserted at
    parms_at::Dict{Symbol,Vector{Int}} = Dict{Symbol,Vector{Int}}()   # the same for the other stores (`_parms_put!`)
    prune_cycle::Int32 = Int32(0)
    grincr_cycle::Int32 = Int32(0)                               # the FVS cycle whose top-of-GRINCR PARMS were evaluated
    # MISTMORT / MISTHMOD / MISTGMOD (mistoe/misin.f opts 5/2/7 → OPNEW activities 2003/2004/2005): params =
    # (species index 0..MAXSP, value(s)…), aux = the 6th DMR-class value. Folded in their own cycle (OPFIND/OPDONE) by
    # MISMRT / MISHGF / MISDGF into the MISCOM arrays below, which then persist for the stand (nothing = the misint*.f
    # defaults: DMMMLT 1.0 (misin0.f:98), HGPDMR AHGP, DGPDMR ADGP).
    mismod::Vector{ScheduledActivity} = ScheduledActivity[]
    mis_dmmmlt::Union{Nothing,Vector{Float32}} = nothing          # DMMMLT(ISPC)
    mis_hgp::Union{Nothing,Matrix{Float32}} = nothing             # HGPDMR(ISPC,IDMR) as [IDMR, ISPC]
    mis_dgp::Union{Nothing,Matrix{Float32}} = nothing             # DGPDMR(ISPC,IDMR) as [IDMR, ISPC]
    mis_cyc::Vector{Int32} = Int32[0, 0, 0]                       # FVS cycle last folded: 2003 / 2004 (MISCYC(2)) / 2005 (MISCYC(1))                                # the FVS cycle whose CUTS already ran its PRUNEs
end

# FIAVBC (initre.f:6164 opt 147, LFIANVB) — the NSVB volume/biomass state FVS keeps in COMMON (CONTRL/VARCOM) besides the
# LFIANVB flag itself (Control.fia_nvb): MRCHLMTS, the per-species NVB VEQNNC SITSET builds (NVBEQDEF), the merch
# fields the keyword cards set (applied over the zeroed standards before the end-of-keyword FIA defaults, initre.f:440),
# vols.f's CARBFACTOR (a local that survives from one tree to the next when WDBKWT has no row for a species), the
# PCTILE stand totals (gradd.f/cuts.f O*CUR / O*REM), and the FVS_FIAVBC_* DBS requests (VBCSUMDB/VBCTRLDB/…).
Base.@kwdef mutable struct FiaVbc
    mrchlmts::Int32 = Int32(0)
    merch_cards::Vector{Tuple{Int,NTuple{6,Float32}}} = Tuple{Int,NTuple{6,Float32}}[]   # (SPDECD isp, fields 4-9; NaN = blank)
    nvbeq::Vector{String} = String[]             # VEQNNC under METHC 10 (per species), set at SITSET
    sitset_done::Bool = false                    # NVB_REGION_CHECK + NVBEQDEF ran (fiavbc_sitset!)
    carbfactor::Float32 = 0.475f0
    cur::Dict{Symbol,Float32} = Dict{Symbol,Float32}()   # OAGBIOCUR … (7) — this cycle's PCTILE totals (per acre, lb)
    rem::Dict{Symbol,Float32} = Dict{Symbol,Float32}()   # OAGBIOREM … (7) — this cycle's harvest removals
    sumdb::Int32 = Int32(0)                      # IVBCSUM (VBCSUMDB)
    trldb::Int32 = Int32(0)                      # IVBCTRL (VBCTRLDB)
    cutdb::Int32 = Int32(0)                      # IVBCCUT (VBCCUTDB)
    atrdb::Int32 = Int32(0)                      # IVBCATR (VBCATRDB)
    sumrows::Vector{Any} = Any[]                 # FVS_FIAVBC_Summary rows (DBSCARBBIOSUMRY, one per DISPLY)
    trlrows::Vector{Any} = Any[]                 # FVS_FIAVBC_TreeList rows (DBS_FIAVBC_TRLS)
    cutrows::Vector{Any} = Any[]                 # FVS_FIAVBC_CutList rows (DBS_FIAVBC_CUTLST)
    atrrows::Vector{Any} = Any[]                 # FVS_FIAVBC_ATRTList rows (DBS_FIAVBC_ATRTLS)
    called::Set{Symbol} = Set{Symbol}()          # the list writers that ran: FVS makes the table before it looks for a tree
    last_ith::Int32 = Int32(0)                   # intree.f's SAVEd ITH after this stand's last tree read (carried)
    first_slot::Int = 0                          # tree slot of this stand's first record read from a FILE (0 = none)
    nvols::Int = 0                               # VOLS calls under LFIANVB so far (1st = the inventory: IREC2 dead pass)
    bf_mtops::Vector{Float32} = Float32[]        # TOPD(1:MAXSP) while raw_bf: the board call's MTOPS (fvsvol.f:191)
    raw_bf::Bool = false                         # set around FIAVBC's kernel board call: no vols.f BFMIND/BFTOPD gate
end

"""
    ApiMult

The /MULTCM/ arrays a caller of the API has set (fvsSpeciesAttr, src/api): (kind, `:value`/`:d1`/`:d2`) => (the first cycle, from 0,
whose own MULTS or MORTMULT cards come after the set, one value per species).
"""
struct ApiMult
    val::Dict{Tuple{Symbol,Symbol},Tuple{Int32,Vector{Float32}}}
end
ApiMult() = ApiMult(Dict{Tuple{Symbol,Symbol},Tuple{Int32,Vector{Float32}}}())

Base.@kwdef mutable struct EvExtra
    rows::Vector{Any} = Any[]
    cur::NTuple{22,Int} = ntuple(_ -> 0, 22)
    bccfsp::Vector{Float32} = Float32[]
    accfsp::Vector{Float32} = Float32[]
    deleted::Dict{Int,Int32} = Dict{Int,Int32}()
    ostrst::Matrix{Float32} = zeros(Float32, 33, 2)
    xreg::Vector{Float32} = Float32[]                # ALGEVL XREG (OPCOM COMMON): persists between evaluations and stands
    lreg::Vector{Bool} = Bool[]                      # LREG from its first place up (the logical stack), and from its last place down (XREG's undefined flags)
    xureg::Vector{Bool} = Bool[]
    code::Any = nothing                              # EvCode (event_monitor.jl): IEVCOD and the constants of the expressions
    sstv::Matrix{Float32} = fill(NaN32, 6, 2)     # SSTAGE EVSET4 16-19/24-25/40-45: class, DBHDOM, ICOVR, IHTLS, IHTSS, NSTR (B, A)
    dist::Matrix{Float32} = zeros(Float32, 7, 13)
    cut::Bool = false
    uses::Set{Symbol} = Set{Symbol}()
    fm::Any = nothing
    ifmyr1::Int32 = Int32(0)
    age0::NTuple{3,Int32} = (Int32(-1), Int32(-1), Int32(0))      # landscape runs: the cycle whose row keeps the age from before the last RESETAGE; that reset's year and age (ldsum.f)
    fmmain_cycle::Int32 = Int32(-1)       # the cycle (0-based) of the last FMMAIN, which sets FIRE to 0 before anything burns (fmmain.f:57)
    rfinal::Float32 = 0f0
    sumprb_set::Bool = false                     # metric/strp/estab.f SUMPRB is 1.1 since a tally with trees; kept from stand to stand
    fmkod0::Int32 = Int32(0)                     # FMKOD and ATSDIX as the stand before this one left them (0 for the first): FMSDIT and GRINCR set them
    atsdix0::Float32 = 0f0                       # in cycle 1, after SVSTART's FMCBA has read them for the first stand picture
    firtype::Int = 0                             # FIRTYPE (COMMON /FMFCOM/): 1 active or conditional crown, 2 passive, 3 surface; FMCFIR leaves it alone without a canopy
    pottyp::NTuple{2,Float32} = (0f0, 0f0)
    org_occ::Float32 = 0f0                       # ORGANON OCC / OAHT (EXECUTE2 OCC2/OAHT2; GETORGV ⇒ ORG%CC / ORGAHT)
    org_oaht::Float32 = 0f0
    fmcons_year::Int32 = Int32(-1)               # IYR of the last FMCONS(ICALL=0) burn — the IE/SO/BC fmcons EVSET4 20/23
    minsoil::Float32 = -1f0                      # its EXPOSR (EVSET4 21 MINSOIL; FMSDIT's −1 until then)
    compute_seq::Int32 = Int32(0)                # ISEQDN of the COMPUTEs done (opfind.f:178): FVS_Compute takes them in this order
    salv::Any = nothing                          # FMSALV's salvage snag list (SALVSPA…) of this cycle's CUTS, for SALVVOL
    tstv4::Dict{Int,Float32} = Dict{Int,Float32}()  # TSTV4(I) with LTSTV4(I) (evtstv.f:649-660 EVSET4/EVUST4): the extension-set vars
    cutrecs::Vector{Any} = Any[]                 # this cycle's cut records in post-TREDEL slot order with WK4 (grincr.f:306), SPMCDBH cut
    wk2cut::Union{Nothing,Vector{Float32}} = nothing   # WK2 after a CUTS thinning (removal priorities, cuts.f:1017-1102)
    parms_acts::Vector{Any} = Any[]              # PARMS activities (OPNEWC, IACT(I,2) < 0) awaiting OPEVAL: (kw, idt, args)
    fmin_in_event::Bool = false                  # the FMIN block being read starts the fire model inside an event
    fm_sav11::Dict{Int32,Float32} = Dict{Int32,Float32}()   # SURFVL(I,1,1) of fuel models no table defines: FMINIT leaves the last stand's (fminit.f:166-181)
    crn_bare::BitSet = BitSet()                  # cycles (from 0) whose CROWN call found no live tree and returned ahead of the CRNMULT activities (crown.f, `IF (ITRN.EQ.0) … RETURN`)
    kw_found::Bool = false                       # .NOT. LFIRST: INITRE has found a keyword of this stand and set its variables (initre.f:172-196)
    fmtba::Vector{Float32} = Float32[]           # FMTBA as the stands before left it
    ldx_k0::Int = 0                              # the register (XREG index) of an EVLDX call's first argument, XLDREG(1)
    mrep::Any = nothing                          # MainReport (io/main_report.jl) when the .out report is requested
    trem::Any = nothing                          # FMTREM's removed-tree list (PREMST/PREMCR, ICYCRM) of the last CUTS, for TREEBIO
    hab_icl5::Int32 = typemin(Int32)             # the common ICL5 (HABTYPE, evtstv.f:310); typemin = grinit default (ev_habtype.jl)
    habtyp_2ndpass::Bool = false                 # PCOMX = '2NDPASS ' after a SETSITE card whose habitat HABTYP did not know
    hab_kodtyp::Int32 = Int32(0)                 # the common KODTYP (initre.f:384 PROCESS test, grincr.f:104 SETSITE)
    hab_forkod::Bool = false                     # a FORKOD has run (KODFOR ≠ 0 from then on: STDINFO field 1, DB, PROCESS)
    ppe::Any = nothing                           # PpeLink (ppe_run.jl): this stand is one of a landscape run
    ppe_iy::Union{Nothing,Vector{Int32}} = nothing   # IY as INSTND made it from the master schedule (build_cycle_schedule! takes it over)
    ppe_dens::Union{Nothing,Tuple{Float32,Float32}} = nothing    # PDBAN, PDCCFN: what the neighbouring stands add to BA and CCF (hvnedn.f); nothing = LNEDNS false
    notrees::Bool = false                        # INITRE's LNOTRE: NOTREES given, or no projectable tree record read (FVS08)
    timeint_all::Bool = false                    # a TIMEINT card set every cycle's length (IY(2:) no longer -1; instnd.f IUSR)
    api::Any = nothing                           # ApiCommon (src/api): a caller of the library interface drives this stand
    case_uuid::String = ""                       # CASEID, when they are to be unique (dbs_new_caseid)
    api_dense::Any = nothing                      # the last DENSE's TPROB … AVH, when the API has changed the trees since (api_keep_dense!)
    api_mult::Union{Nothing,ApiMult} = nothing   # XDMULT … XRHMLT as the caller set them
    api_tfall::Union{Nothing,Matrix{Float32}} = nothing   # TFALL(1:MAXSP,0:5) as the caller set it
    ievt::Int = 1                                # IEVT (opinit.f:29): 1 + the events EVEND closed (evtact.f:266); evif.f:51 FVS10
end

"""
The trial-cut state of the running CUTS call (vbase/cuts.f): the sums CFCUT/CMCUT/SCCUT/BFCUT/BACUT/TCUT over every
method's DO 1100 (:1393-1399, read by the label-1400 and MINHARV tests), PROB at CUTS entry (`trees.tpa` carries WK4 while
the methods run) and IND2 (:1135/:1162) — the record order of the one DO 1700.
"""
mutable struct CutsTrial
    tcut::Float32; cfcut::Float32; cmcut::Float32; sccut::Float32; bfcut::Float32; bacut::Float32
    prob0::Vector{Float32}
    ind2::Vector{Int32}
    ptbaa::Vector{Float32}       # per point, as the last DENSE before CUTS left them (dense.f, ptbal.f): PTBAA, PCCF, PTPA —
    pccf::Vector{Float32}        # loaded only while a TCONDMLT point weight is set (`_cut_point_density!`)
    ptpa::Vector{Float32}
    lpdbh::Bool                  # LPDBH: the priority's size term is DBH (else HT)
    this::Float32                # THIS: what the current pass has cut (cuts.f:1146)
    cutall::Float32              # what the activity has cut in all its passes
    chpr::Float32                # OPCHPR: the efficiency written back into the activity (NaN = none)
    opdone::Bool                 # the pass reached cuts.f:1014 OPDONE (REMOVE > 0), whatever it cut then
    wk2_share::Bool              # KUTNOW = -1 (cuts.f:649): the activity cuts WK4*WK2
    goon::Bool                   # SETPTHIN has points to come: the pass over the stand goes on to label 650 with REMOVE <= 0, too (cuts.f:1002-1007)
end
CutsTrial() = CutsTrial(0f0, 0f0, 0f0, 0f0, 0f0, 0f0, Float32[], Int32[], Float32[], Float32[], Float32[], true, 0f0, 0f0, NaN32, false, false, false)

"The COMMON /CFIMCOM/ (FMFCOM.F77) and the C++ static of the CFIM crown fire initiation model (USECFIM / CFIMCALC, BC and ON; fire/cfim.jl)."
mutable struct CfimState
    on::Bool                   # CFIM_ON
    bd::Float32                # CFIM_BD duff bulk density, kg/m^3
    dc::Float32                # CFIM_DC drought code
    input::Vector{Float32}     # CFIM_INPUT(1:26)
    x2::Float64                # cfim.cpp `static double x2`: the plume's path length; grows by 2 m until the plume clears the
                               # canopy base and is never set back, so a later call starts from (and steps by) the longer path
    avh::Float32               # AVH and ATEMP at the last FMBURN with a fire: FMPOFL of that year reads the same values
    atemp::Float32
    set_use::Bool              # USECFIM / CFIMCALC read in this stand (else ON keeps the values of the stand before)
    set_calc::Bool
    nfmods::Int                # NFMODS (FMCOM): the number of models the last FMCFMD call chose; ON keeps it over years and stands
    tp::Float64                # cfim.cpp `static double Tp`: the last particle temperature, also of a call that heats no particle
    listed::Bool               # bPrintOut: CFIMdebug.txt has its header
end
CfimState() = CfimState(false, 0f0, 0f0, zeros(Float32, 26), 4.0, 0f0, 70f0, false, false, 0, 0.0, false)

mutable struct Control
    faithful::Bool               # bit-exact Fortran mode (true) vs apply fixes (false)

    # character (/CONCHR/)
    cf_cruise_type::String       # cubic-ft volume cruise type           (CFCTYPE)
    bf_cruise_type::String       # board-ft volume cruise type           (BFCTYPE)
    variant_code::String         # 2-char variant designator             (VARACD)
    sdi_method::String           # "ZEIDE"/"REINEKE"/blank                (CALCSDI)
    tree_format::String          # tree-record format string             (TREFMT)
    keyword_file::String         # keyword file name                     (KWDFIL)
    title::String                # run title                             (ITITLE)
    species_used::Vector{String} # 4-char per-species "used" flags       (IUSED)
    group_names::Vector{String}  # 10-char species-group names           (NAMGRP)
    ptg_names::Vector{String}    # 10-char point-group names             (PTGNAME)

    # logical flags
    auto_thin::Bool              # auto-thinning on                      (LAUTON)
    background_density::Bool     #                                       (LBKDEN)
    do_bdft_vol::Bool            # board-ft volumes requested            (LBVOLS)
    do_cuft_vol::Bool            # cubic volumes requested               (LCVOLS)
    ldcor2::Bool                 #                                       (LDCOR2)
    dub_dg::Bool                 # diameter-growth dubbing               (LDUBDG)
    is_fia::Bool                 # FIA input data                        (LFIA)
    fire_on::Bool                # fire model active                     (LFIRE)
    lflag::Bool                  # general scratch flag                  (LFLAG)
    mort_on::Bool                # mortality active                      (LMORT)
    permanent_plots::Bool        #                                       (LPERM)
    lrcor2::Bool                 #                                       (LRCOR2)
    site_set::Bool               # site index supplied                   (LSITE)
    started::Bool                # simulation started                    (LSTART)
    summary_on::Bool             #                                       (LSUMRY)
    tripling::Bool               # record tripling on                    (LTRIP)
    zeide_sdi::Bool              # use Zeide SDI                         (LZEIDE)
    mort_data::Bool              #                                       (MORDAT)
    no_tripling::Bool            #                                       (NOTRIP)
    fia_nvb::Bool                # FIA NVB biomass                       (LFIANVB)
    metric::Bool                 # metric output mode                    (LMTRIC)
    permafrost::Bool             # AK PERMAFROST keyword → DGF PFMOD      (LPERM, ak/dgf.f)

    dg_calib_sp::Vector{Bool}    # per-species DG calibration            (LDGCAL)
    leave_species::Vector{Bool}  # per-species leave flag                (LEAVESP)
    ht_drag_sp::Vector{Bool}     # per-species height drag               (LHTDRG)

    # integer scalars
    error_code::Int32            # error/warning code                    (ICCODE)
    cut_algorithm::Int32         #                                       (ICFLAG)
    icl1::Int32; icl2::Int32; icl3::Int32; icl4::Int32; icl5::Int32; icl6::Int32  # cut limits
    cycle::Int32                 # current cycle number                  (ICYC)
    dg_calib_opt::Int32          # DG calibration option                 (IDG)
    first_cycle_flag::Int32      #                                       (IFST)
    read_flag::Int32             #                                       (IREAD)
    first_live_rec::Int32        # first active tree record              (IREC1)
    dead_rec_cutoff::Int32       #                                       (IREC2)
    irecnt::Int32                #                                       (IRECNT)
    irecrd::Int32                #                                       (IRECRD: records read, intree.f:87/:204)
    start_year::Int32            # start date (year)                     (ISTDAT)
    ithnpa::Int32; ithnpi::Int32; ithnpn::Int32   # thinning point counters
    ntrees_active::Int32         # active tree records (mirror TreeList.n)(ITRN)
    unit_calib::Int32            # calibration output unit               (JOCALB)
    unit_list::Int32             # listing unit                         (JOLIST)
    unit_stand::Int32            # standard output unit (stdout)         (JOSTND)
    unit_summary::Int32          # summary output unit                   (JOSUM)
    unit_tree::Int32             # tree-list output unit                 (JOTREE)
    lstknt::Int32; nstknt::Int32 # stocking counters
    ncycle::Int32                # number of cycles requested            (NCYC)
    n_ptgroups::Int32            # number of point groups                (NPTGRP)
    n_spgroups::Int32            # number of species groups              (NSPGRP)
    nspecies::Int32              # species encountered in stand          (NUMSP)

    sp_begin::Vector{Int32}      # per-species begin index               (IBEGIN)
    sp_ref::Vector{Int32}        # chain-sort reference                   (IREF)
    sp_count_tab::Matrix{Int32}  # species count table (MAXSP,2)          (ISCT)
    sp_count::Vector{Int32}      # count per species                     (KOUNT)
    sp_ptr::Vector{Int32}        # pointer per species                   (KPTR)
    method_b::Vector{Int32}      #                                       (METHB)
    method_c::Vector{Int32}      #                                       (METHC)
    input_fields::Vector{Int32}  # input number fields (6)               (INS)
    ptgroup_assign::Matrix{Int32}# point-group assignments (30,52)        (IPTGRP)
    spgroup_assign::Matrix{Int32}# species-group assignments (30,92)      (ISPGRP)
    cycle_year::Vector{Int32}    # year at start of each cycle (MAXCY1)   (IY)
    table_flags::Vector{Int32}   # output table flags (7)                 (ITABLE)

    # real scalars
    auto_eff::Float32            # auto-thin cutting efficiency          (AUTEFF)
    auto_max::Float32            # auto-thin upper limit                 (AUTMAX)
    auto_min::Float32            # auto-thin lower limit                 (AUTMIN)
    ba_max::Float32              # max attainable BA                     (BAMAX)
    ba_min::Float32              #                                       (BAMIN)
    bf_min::Float32              # min harvest BF/acre                   (BFMIN)
    cc_coef::Float32             # canopy overlap coefficient            (CCCOEF)
    cc_coef2::Float32            #                                       (CCCOEF2)
    cf_min::Float32              # min harvest merch cuft/acre           (CFMIN)
    dbh_sdi::Float32             # DBH breakpoint for SDI mortality      (DBHSDI)
    dbh_stage::Float32           # min DBH for Reineke/Curtis SDI        (DBHSTAGE)
    dbh_zeide::Float32           # min DBH for Zeide SDI                 (DBHZEIDE)
    # MORTMSB alternate-mortality (mature-stand breakup): inert by default (QMDMSB=999 ⇒ D10>QMDMSB never).
    msb_qmd::Float32             # QMD threshold above which MSB fires    (QMDMSB; default 999)
    msb_slope::Float32           # self-thin slope (≤−1.605, ≥−10)        (SLPMSB; default 0 = MSB off)
    msb_eff::Float32             # mortality efficiency per pass          (EFFMSB; default 0.90)
    msb_dlo::Float32             # lower DBH (≥) of the kill range        (DLOMSB; default 0)
    msb_dhi::Float32             # upper DBH (<) of the kill range        (DHIMSB; default 999)
    msb_flag::Int32              # 1=from above, 2=from below, 3=throughout (MFLMSB; default 1)
    dg_sd::Float32               # DG variance bound (std dev)           (DGSD)
    zeide_dr016::Float32         #                                       (DR016)
    zeide_dr016_at::Float32      #                                       (ATDR016)
    zeide_dr016_old::Float32     #                                       (ODR016)
    cut_eff::Float32             # cutting effectiveness                 (EFF)
    mort_period::Float32         # mortality observation period (yr)     (FINTM)
    thin_ba_wt::Float32          #                                       (PBAWT)
    thin_ccf_wt::Float32         #                                       (PCCFWT)
    thin_tpa_wt::Float32         #                                       (PTPAWT)
    scf_min::Float32             #                                       (SCFMIN)
    special_wt::Float32          #                                       (SPCLWT)
    tcf_min::Float32             #                                       (TCFMIN)
    total_wt::Float32            #                                       (TCWT)
    total_removal::Float32       # total removal (TPA)                   (TRM)
    year::Float32                # current year (float)                  (YR)

    sp_dbh_min::Vector{Float32}  # min DBH for merch cubic vol           (DBHMIN)
    sp_form_class::Vector{Float32}# form class per species               (FRMCLS)
    sp_rcor2::Vector{Float32}    #                                       (RCOR2)
    sp_size_cap::Matrix{Float32} # size cap (MAXSP,4)                     (SIZCAP)
    sp_stump_ht::Vector{Float32} #                                       (STMP)
    sp_top_diam::Vector{Float32} #                                       (TOPD)
    sp_scf_dbhmin::Vector{Float32}#                                      (SCFMIND)
    sp_scf_topd::Vector{Float32} #                                       (SCFTOPD)
    sp_scf_stump::Vector{Float32}#                                       (SCFSTMP)
    sp_bf_dbhmin::Vector{Float32}#  board-foot min merch DBH              (BFMIND)
    sp_bf_topd::Vector{Float32}  #  board-foot merch top diameter         (BFTOPD)
    sp_bf_stump::Vector{Float32} #  board-foot stump height               (BFSTMP)
    sp_cf_defect::Matrix{Float32}#  cubic-foot defect curve, 9 DBHCLS pts × MAXSP (CFDEFT; MCDEFECT)
    sp_bf_defect::Matrix{Float32}#  board-foot defect curve, 9 DBHCLS pts × MAXSP (BFDEFT; BFDEFECT)
    sp_cf_form0::Vector{Float32} #  cubic log-linear form model intercept (CFLA0; MCFDLN), default 0
    sp_cf_form1::Vector{Float32} #  cubic log-linear form model slope     (CFLA1; MCFDLN), default 1
    sp_bf_form0::Vector{Float32} #  board log-linear form model intercept (BFLA0; BFFDLN), default 0
    sp_bf_form1::Vector{Float32} #  board log-linear form model slope     (BFLA1; BFFDLN), default 1

    schedule::Vector{ScheduledActivity}  # parsed THIN*/harvest activities (cuts!)
    conditionals::Vector{ConditionalActivity} # IF/THEN/ENDIF event-monitor blocks
    years_cut::Set{Int32}                # years the cut methods were already evaluated (applied, MINHARV-canceled or ECON PRETEND) — idempotent cuts!
    site_from_trees::Bool                # ISISP was set by MBACAL and STNDSI not computed since (`mbacal!`)
    yardloss_prlost::Float32             # YARDLOSS PRLOST (cuts.f:1461): proportion of harvested merch/saw/
                                         # board volume lost in yarding (0 = inactive). The reported removed
                                         # merch/saw/bdft are scaled by (1−PRLOST); total cubic + BA are not.
    yardloss_prdsng::Float32             # YARDLOSS PRDSNG (cuts.f:1462): of the yarding LOSS, this proportion
                                         # becomes DOWNED snags and (1−PRDSNG) STANDING snags (FFE, cuts.f:1384-85).
    yardloss_prcrwn::Float32             # YARDLOSS PRCRWN (cuts.f:1463, default 1): proportion of the non-lost removed
                                         # trees' crowns left in the stand as slash (CTCRWN, cuts.f:1386-88).
    cut_pref::Vector{Int32}              # per-species cut preference (IORDER, set by SPECPREF)
    multipliers::Vector{GrowthMultiplier} # keyword growth/mortality multipliers (MULTS)
    htgstp_events::Vector{ScheduledActivity} # HTGSTOP/TOPKILL top-damage events (htgstp.f);
                                             # icflag = activity (110 HTGSTOP / 111 TOPKILL),
                                             # params = species,HT1,HT2,PRB,AVEPRB,STDPBR
    fixmort_events::Vector{ScheduledActivity} # FIXMORT forced-mortality events (morts.f:781);
                                             # params = species,rate,d1,d2,IP(1=replace/2=add/
                                             # 3=max/4=mult),pointflag
    sp_groups::Vector{Vector{Int32}}         # SPGROUP species groups (ISPGRP members); group N
                                             # = sp_groups[N], referenced in a species field by -N
    sp_group_names::Vector{String}           # SPGROUP group names (NAMGRP), upper-cased
    compute_defs::Vector{Tuple{Int32,String,EvNode}} # COMPUTE event-monitor variable definitions
                                             # (start year, NAME, parsed RHS expression AST)
    compute_vars::Dict{String,Float32}       # current COMPUTE variable values (EVMON user vars)
    volume_events::Vector{ScheduledActivity} # dated MCDEFECT (215) / BFDEFECT (216) cards (volkey.f)
    volume_specs::Vector{ScheduledActivity}  # VOLUME (217) / BFVOLUME (218) cards: the merch standards from the start of the run on, never
                                             # an activity (initre.f); params = species, then the standards of that path
    merch_init::Bool                         # whether the per-stand sp_* merch arrays are populated yet
    voleqnum_cards::Vector{Tuple{Vector{Int32},String,String,Bool}} # VOLEQNUM cards in read order: (species, field 2,
                                             # field 3, KODFOR known when the card was read); "" = blank field
    voleq_cf::Vector{String}                 # VEQNNC / VEQNNB as VOLEQNUM left them ("" = the sitset.f default stands);
    voleq_bf::Vector{String}                 # empty vectors without a card (apply_voleqnum_overrides!)
    sp_bf_vol_eq::Vector{String}             # SN: board-foot NVEL equation per species (VEQNNB)
    cfvolequ::Matrix{Float32}                # BC/ON CFVOLEQU / BFVOLEQU (metric/vbase/initre.f options 97/98): per species the
    bfvolequ::Matrix{Float32}                # transition code and size, CF/BFVEQS(1:7), CF/BFVEQL(1:7); empty without a card
    on_r9_blank::Vector{Int8}                # ON METHC 5: R9VOL calls on a blank VEQNNB, up to 3 (on_gvrvol)
    fertilize_events::Vector{ScheduledActivity} # FERTILIZE (ffin.f): icflag 260, params[1]=efficacy
    ifert_date::Int32                        # year of the last fertilizer application (FFCOM IFFDAT; −1=none)
    ifert_eff::Float32                       # efficacy of that application (FFCOM FFPRMS(4))
    lsprut::Bool                             # stump-sprouting enabled (LSPRUT; SPROUT/NOSPROUT)
    cut_log::Vector{CutRecord}               # ESTUMP cut record per removed sprouting tree, fed to ESUCKR
    dg_stddev_bound::Float32                  # DGSD: std-dev bound on stochastic DG variation (DGSTDEV; <1 ⇒ off)
    dg_bjphi::Float32                         # ARMA(1,1) AR parameter for DGSCOR (BJPHI; SERLCORR), default 0.74
    dg_bjthet::Float32                        # ARMA(1,1) MA parameter for DGSCOR (BJTHET; SERLCORR), default 0.42
    age_reset_year::Int32                     # RESETAGE: calendar year of the age reset (−1 = none)   (resage.f)
    age_reset_age::Int32                      # RESETAGE: stand age to set AT that year                (PRMS(1))
    dbs_out_file::String                      # DATABASE/DSNOUT output SQLite file ("" = none)         (DSNOUT)
    dbs_summary::Bool                         # DATABASE SUMMARY ⇒ emit the FVS_Summary table          (ISUMARY)
    dbs_treelist::Bool                        # DATABASE TREELIDB ⇒ emit the FVS_TreeList table        (ITREELIST)
    dbs_compute::Bool                         # DATABASE COMPUTDB ⇒ emit the FVS_Compute table         (ICOMPUTE)
    dbs_cutlist::Bool                         # DATABASE CUTLIDB ⇒ FVS_CutList enabled (ICUTLIST>0; rows need a due CUTLIST)
    dbs_climate::Bool                         # DATABASE CLIMREDB ⇒ emit the FVS_Climate table         (ICLIM)
    dbs_canprofile::Bool                      # FFE CANFPROF keyword ⇒ emit the FVS_CanProfile table   (ICANPR)
    dbs_strclass::Bool                        # DATABASE STRCLSDB ⇒ emit the FVS_StrClass table        (ISTRCLAS)
    dbs_calibstats::Bool                      # DATABASE CALBSTDB ⇒ emit the FVS_CalibStats table      (ICALBSTAT)
    dbs_mistoe::Bool                          # DATABASE MISRPTS ⇒ emit the FVS_DM_* summary tables    (IDM1/2/3)
    dmrmin::Float32                           # DMRMIN (misin0.f:79 1.0; MISTPRT field 1): least DBH of the DMR/DMI statistics (BC: MistletoeState)
    mistprt_on::Bool                          # MISTPRT keyword ⇒ the by-DBH-class DM report (FVS_DM_Sz_Sum) (PRTMIS)
    dbs_bm_main::Bool                         # DATABASE PPBMMAIN ⇒ emit the FVS_BM_Main WWPB summary table (IBMMAIN)
    dbs_bm_tree::Bool                         # DATABASE PPBMTREE ⇒ emit FVS_BM_Tree per-size-class detail (IBMTREE)
    dbs_bm_vol::Bool                          # DATABASE PPBMVOL  ⇒ emit FVS_BM_Vol per-size-class volume (IBMVOL)
    dbs_bm_bkp::Bool                          # DATABASE PPBMBKP  ⇒ emit FVS_BM_BKP beetle-killing-potential detail (IBMBKP)
    dbs_rd_sum::Bool                          # DATABASE RDSUM    ⇒ emit FVS_RD_Sum WRD root-disease summary (dbsin.f opt 34)
    dbs_rd_detail::Bool                       # DATABASE RDDETAIL ⇒ emit FVS_RD_Det WRD per-species patch detail (dbsin.f opt 35)
    dbs_rd_bbmort::Bool                       # DATABASE RDBBMORT ⇒ emit FVS_RD_Beetle WRD bark-beetle kill (dbsin.f opt 36, IRD3)
    cutlist_capture::Union{Nothing,Vector{Any}} # active per-cycle FVS_CutList row sink (filled by cuts! at DO 1700), else nothing
    dbs_cutlist_mode::Int32                   # ICUTLIST from DATABASE CUTLIDB (1 = table + text report, 2 = table only)
    strclass_on::Bool                         # STRCLASS keyword ⇒ compute the structural stage each cycle (LCALC)
    strclass_thresh::NTuple{6,Float32}        # STRCLASS thresholds: gappct/ssdbh/sawdbh/ccmin/tpamin/pctsmx
    growth_idg::Int32                         # GROWTH: input DIAMETER-growth data type (0=none/incr, 1/3=past DBH, 2=incr) (IDG)
    growth_ihtg::Int32                        # GROWTH: input HEIGHT-growth data type (IHTG)
    growth_fint::Float32                      # GROWTH: DG measurement period (FINT, default 5)
    growth_finth::Float32                     # GROWTH: HTG measurement period (FINTH, default 5)
    growth_fintm::Float32                     # GROWTH: mortality measurement period (FINTM, default 5)
    cycle_lengths::Vector{Int32}              # per-cycle period override (TIMEINT field-1); 0 = use uniform `year`  (IY pre-cumulation)
    cycleat_years::Vector{Int32}              # CYCLEAT-requested extra cycle-boundary years (calendar)              (IWORK1)
    ncycle_eff::Int32                         # effective cycle count after CYCLEAT insertions (build_cycle_schedule!) (NCYC)
    iy_expn::Vector{Int32}                    # IY as OPEXPN saw it, once the run inserts or drops a cycle (set_cycles!); empty before that
    dg_cor2::Vector{Float32}                  # READCORD/REUSCORD large-tree DG correction terms per sp (default 1)  (COR2)
    htg_cor2::Vector{Float32}                 # READCORH/REUSCORH large-tree HTG correction terms per sp (default 1) (HCOR2)
    regh_cor2::Vector{Float32}                # READCORR/REUSCORR small-tree HTG correction terms per sp (default 1) (RCOR2)
    dg_cor2_on::Bool                          # LDCOR2: apply ln(COR2) to DGCON before calibration                   (LDCOR2)
    htg_cor2_on::Bool                         # LHCOR2: apply ln(HCOR2) to HTCON before calibration                  (LHCOR2)
    regh_cor2_on::Bool                        # LRCOR2: small-tree con multiplied by RHCON=RCOR2                     (LRCOR2)
    carbon_report_on::Bool                    # CARBREPT: emit the Stand Carbon Report                              (LCARBON)
    carbon_method::Int32                      # CARBCALC field 1: 0 = FFE (default), 1 = JENKINS                    (ICMETH)
    carbon_units::Int32                       # CARBCALC field 2: 0 = US tons/acre (default, USA), 1 = metric t/ha,
                                              #                   2 = metric tons/acre (fminit.f:909-914 ICMETRC)
    potfire_report_on::Bool                   # POTFIRE: emit the Potential Fire (FMPOFL) report                    (IPFLMB/E)
    unrecognized_keywords::Set{String}        # keywords seen but neither dispatched nor a KNOWN_NOOP — surfaced
                                              # so a silently-ignored SN semantic (e.g. YARDLOSS) can't hide
    growth_dg_set::Bool                       # GROWTH: was the DG measurement period (FINT) set by a GROWTH keyword?
                                              # (distinguishes an EXPLICIT FINT=5 — non-native on NE/CS — from the default)
    sp_methc::Vector{Int32}                   # VOLUME field 7: cubic volume METHOD per species (default 6=Clark;
                                              # 5 ⇒ R9 DVEE/Gevorkiantz r9vol_dvee). initre.f:1843/1875/1926 METHC
    sp_methb::Vector{Int32}                   # BFVOLUME field 7: board volume METHOD (default 6; 5 ⇒ R9 DVEE board
                                              # table, 9 ⇒ Int'l ¼" TVOL(10)). initre.f:2013/2034/2066 METHB
    idtree_maxtre::Int32                      # IDTREE(MAXTRE): the first-read inventory dead record's id (intree.f:544-546,
                                              # IREC2=MAXTRE; never cleared — fvs.f:352 only resets IREC2). FMSVOL's OCFVOL
                                              # reads IMC(IT=0), which aliases it in COMMON /ARRAYS/ (IDTREE precedes IMC).

    # SVS (Stand Visualization System) data path — base/svkey.f (SVKEY). JSVOUT≠0 ⇒ produce .svs output.
    svs_on::Bool                              # SVS keyword seen and output enabled (JSVOUT≠0)          (JSVOUT)
    svs_iplgem::Int32                         # plot geometry: 0=square/ignore pts, 1=subdiv sq, …      (IPLGEM)
    svs_igrid::Int32                          # ground-file grid resolution (0 ⇒ none)                 (IGRID)
    svs_imetric::Int32                        # 0=imperial, 1=metric output                            (IMETRIC)
    svs_keystem::String                       # stem for <stem>_index.svs / <stem>_NNN.svs             (KWDFIL)
    svs_irpoles::Int32                        # 1 ⇒ draw range poles (SVS field 3, svkey.f)              (IRPOLES)
    svs_idplots::Int32                        # 1 ⇒ draw subplot boundaries (SVS field 4)                (IDPLOTS)
    svs_icolidx::Int32                        # ground-file colour index (SVS field 5; svinit.f 2)       (ICOLIDX)
    svs_nfmsvpx::Int32                        # fire pictures per fire (FMIN SVS field; fminit.f:987 3)  (NFMSVPX)

    # MISTPINF (mistoe/misin.f opt 10, activity 2006 → misinf.f MISINF): forced initial dwarf-mistletoe
    # infection. Each card = ScheduledActivity(year, 2006, (species, proportion, level, method, 0, 0)).
    # `year` = the raw date field (calendar year, or cycle number 1..40; blank ⇒ 1). Fires in the cycle
    # its date falls in, once (OPDONE — single-cycle; not carried forward). Multiple cards allowed.
    mistpinf::Vector{ScheduledActivity}
    dm_jran::Int32                            # MISRAN dwarf-mistletoe LCG state (misin0.f JRAN=123231, MISCOM);
                                              # advanced ONLY by the MISTPINF random-method infection (misran.f)
    # MISTPREF (mistoe/misin.f opt 4, activity 2002 → miscpf.f MISCPF): dwarf-mistletoe cutting preferences. Each card =
    # (date, species index 0..MAXSP, the six DMR-class preferences). MISCPF (called at every CUTS entry, cuts.f:423) folds
    # the cards due this cycle into PRFMST(ISPC,IDMR) = pref·MISFIT(ISPC) (MISCOM, persists; misin0.f:94 zeroes it);
    # cuts.f:1080 adds PRFMST(IS,IDMR) to the removal priority WK2 of every non-LSPECL thin when IDMR > 0.
    mistpref::Vector{Tuple{Int32,Int32,NTuple{6,Float32}}}
    prfmst::Matrix{Float32}
    dm_flag::Bool                             # MISCOM DMFLAG: cleared by each MISTOE call (mistoe.f:193), set when a host
                                              # species carries mistletoe (mistoe.f:267) or MISTPINF targets a host species
                                              # (misinf.f:182, even with no trees of it); MISPRT reports when it is set
    gradd_dg_done::Bool                       # insect_gradd! has run this cycle's FFERT and DG scaling (taken by insect_dg_done!)
    dm_mrt_defer::Bool                        # true while MORTS runs on a non-fire TRIPLING cycle: the DM mortality
                                              # (MISMRT) is then applied post-TRIPLE in the GRADD MISTOE seam instead
    # Tree-list activities (TREELIST/CUTLIST/ATRTLIST) and the OPDONE state of their per-cycle copies,
    # keyed (index into list_acts, 1-based FVS cycle). See `prtrls_requests!` (prtrls.f).
    list_acts::Vector{ListActivity}
    list_done::Set{Tuple{Int,Int}}
    dbs_atrtlist::Bool                        # DATABASE ATRTLIDB ⇒ emit FVS_ATRTList (dbsatrtls.f)      (IATRTLIST)
    dbs_treelist_mode::Int32                  # ITREELIST value (1 table+text, 2 table only)             (ITREELIST)
    dbs_atrtlist_mode::Int32                  # IATRTLIST value                                          (IATRTLIST)
    atrtlist_capture::Union{Nothing,Vector{Any}} # active per-cycle FVS_ATRTList row sink (PRTRLS(3) at cuts.f:1740), else nothing
    dbs_caseid_set::Bool                      # CASEID assigned (dbscase.f:235) during keyword read ⇒ a later DSNOUT is rejected (dbsin.f:116-122)
    dbs_case_no::Int                          # this stand's place in the run (its CaseID suffix)
    dbs_caseid::String                        # the CaseID of a row already written during the keyword read (dbs_flush_case!), else ""
    dbs_err_done::Int                         # error_msgs already written to FVS_Error then
    # IFINTH — the INTEGER HTG period the LSTART REGENT calibration reads for NTYR (em/ie/kt/tt/ci regent.f
    # `IF(LSTART) NTYR=IFINTH`). grinit.f sets 5; the GROWTH keyword does NOT change it (initre.f:834 has the
    # IFINTH assignment commented out — it sets FINTH only); only the DB HTG_MEASURE column does
    # (dbsstandin.f:711 IFINTH = IFIX(FINTH)). So a keyfile GROWTH FINTH=10 still calibrates with NPER=1.
    growth_ifinth::Int32
    # FVS_Fuels DBS table (dbsfuels.f via fmdout.f:399): written only when DATABASE FUELSOUT set IFUELS (dbsin.f:1400)
    # AND the FMIN FUELOUT "all fuels report" window covers the year (fmin.f:1500 IFLALB=IY(1), IFLALE=IY(1)+999;
    # fminit.f default 9999/9999 ⇒ never). jl wrote FVS_Fuels whenever CARBREPT was on (live: table absent).
    dbs_fuels::Bool
    ffe_fuelout::Bool
    # Fire-event DBS tables (fmfout.f): each needs BOTH its FMIN report keyword (window IY(1)..IY(1)+999, fmin.f
    # BURNREPT/MORTREPT/FUELREPT; fminit.f default never) AND its DATABASE toggle (dbsin.f BURNREDB IBURN /
    # MORTREDB IMORTF / FUELREDB IFUELC; dbsfmburn/dbsfmmort/dbsfmfuel RETURN when 0).
    dbs_burnrept::Bool
    ffe_burnrept::Bool
    dbs_mortrept::Bool
    ffe_mortrept::Bool
    dbs_fuelcons::Bool
    ffe_fuelrept::Bool
    # IFINT as dbsstandin.f:700-703 leaves it: IFIX(FINT) whenever the DB supplies a DG_MEASURE column, or as the BC/ON
    # GROWTH keyword sets it (canada/bc/initre.f:2300, metric/vbase/initre.f:834: IFINT = IFIX(ARRAY(2))) (-1 = never set).
    # Before cycling only grinit (IFINT=10; 5 in SN/OC/OP) and this set it (grincr.f:65 sets it per cycle), so the
    # inventory FVS_TreeList's PrdLen is this value, else grinit's.
    dbs_ifint::Int32
    # The FVS common BAMAX as a variant's CROWN reads it (ci/crown.f:217 RELSDI=BA/BAMAX): SITSET's BAMAXA(ICINDX) or
    # the user BAMAX, then overwritten by every SDICAL with XMAX·0.5454154·PMSDIU unless LBAMAX (sdical.f:203-204).
    sdical_bamax::Float32
    # FFE DBS tables: each needs its DATABASE toggle (dbsin.f) AND, where FVS has one, its FMIN report switch.
    #   CARBREDB → ICMRPT/ICHRPT (FVS_Carbon, FVS_Hrv_Carbon; fmcrbout.f/fmchrvout.f run every FMMAIN year —
    #   ICRPTB/ICHRVB default 9999, never 0); POTFIRDB → IPOTFIRE/IPOTFIREC (FVS_PotFire[_East], FVS_PotFire_Cond);
    #   SNAGSUDB → ISSUM + FMIN SNAGSUM (ISNGSM≠−1, fmssum.f); SNAGOUDB → ISDET + FMIN SNAGOUT (fmsout.f window);
    #   DWDVLDB → IDWDVOL + FMIN DWDVLOUT; DWDCVDB → IDWDCOV + FMIN DWDCVOUT (fmdout.f LPRINT2/LPRINT3).
    dbs_carbrept::Bool
    dbs_potfire::Bool
    dbs_snagsum::Bool
    dbs_snagdet::Bool
    dbs_dwdvol::Bool
    dbs_dwdcov::Bool
    ffe_snagsum::Bool
    ffe_snagout::Bool
    ffe_dwdvlout::Bool
    ffe_dwdcvout::Bool
    # ERRGRO (errgro.f) message text (CMSG) per stand, written to FVS_Error by DBSERROR (dbserror.f) — see io/errgro.jl.
    # `ext_stub_strict`: an extension IN keyword hit its ex*.f stub (FVS11) ⇒ the following records are read by the base
    # reader (FVS01 for any non-keywds.f name). `dm_block_open`: a linked MISTOE block whose sub-keywords jl reads here.
    error_msgs::Vector{String}
    # NPLT when each message was raised (dbserror.f:31 TRIM(NPLT)) — '' for an ERRGRO before STDIDENT.
    error_sids::Vector{String}
    # The FVS_Cases row as DBSCASE(1) INSERTed it (dbscase.f:266-279) when the case was forced during the keyword read:
    # (stand_id, mgmt_id, title, sample_weight, groups) at that moment; `nothing` = not forced before the stand ran.
    case_snap::Any
    # DBSINIT has run in this FVS process (initre.f:196, at the first keyword FNDKEY finds). Before it CASEID holds the
    # never-initialised COMMON bytes (dbsblkd.f has no DATA for it) ⇒ DBSCASE(1) bails at `CASEID.NE.""` and DBSERROR's
    # INSERT goes to IoutDBref -1: an ERRGRO there writes no row and forces no case. each_stand clears it for the run's
    # first stand; true elsewhere.
    dbs_inited::Bool
    ext_stub_strict::Bool
    insects_all::Bool            # with_disabled_insects: run the insect models FVSjl rejects by default (errgro.jl)
    dm_block_open::Bool
    habtyp_done::Bool          # HABTYP ran for this stand (DB PV_CODE / STDINFO) ⇒ initre.f:384 skips its default call
    evmon_err_cycle::Int32     # ON: the last cycle whose IF-condition ALGEVL errors (FVS21) were recorded (one pair per IF block per cycle)
    # grincr.f:74 LTRIP tests ITRN at GRINCR entry, BEFORE CUTS TREDELs the previous cycle's zero-PROB records (cuts.f:
    # 255-275): the record count latched there for cycle `itrn_grincr_cycle` (the .sum driver runs CUTS before grow_cycle!).
    itrn_grincr::Int32
    itrn_grincr_cycle::Int32
    # grincr.f:291-294 OLDBA=BA / RELDM1=RELDEN, latched with ITRN just before CUTS (same cycle tag): the density of the
    # last DENSE — at cycle 1 the inventory's, so a cycle-1 thin does not leak into the KT/IE/EM/BC crown backdating.
    grincr_oldba::Float32
    grincr_reldm1::Float32
    oldpct_preseeded::Bool       # cycle 1's OLDPCT (cratet.f OLDPCT=PCT) likewise put on the records before CUTS
    # cr/fmcrow.f:106 `IF (KODFOR.EQ.203 .OR. KODFOR.EQ.207) ISPMAP(13) = 25` rewrites a DATA (static) array: once a
    # Black Hills stand's FMCROW has run, ponderosa stays crown group 25 for every later stand of the run.
    cr_ispmap13_bh::Bool
    # FMCOM TCWD(6) (fire/ie/fmcons.f:268-287, so/fmcons.f:300-319, canada/fire/bc/fmcons.f:288; set by every consuming
    # FMCONS — a fire that carries or a PILEBURN): COMMON, never reset, so a fire picture's #PRE_FIRE_LOAD (fmsvfl.f:46,
    # written by FMEFF before that fire's own FMCONS) shows the previous consuming FMCONS of the RUN, an earlier stand's included.
    fm_tcwd::Vector{Float32}
    # FMFCOM MOIS(2,5) as it stands before this stand's first fire: the defaults a POTFMOIS card reads (fmin.f:1390), else what the
    # stand before left (fm_mois_left), -1 when nothing in the run has set it (zeros). Read by a SIMFIRE with moisture code 0.
    fm_mois::Matrix{Float32}
    # ITRE/DBH as the COMMON arrays hold them in slots 1..MXDEAD (SVDEAD.F77:9) ABOVE ITRN, which SVESTB/SVRMOV's overlap
    # test reads through a SNAG slot (svestb.f:326-333, svrmov.f:452-459): what TREDEL left there (tredel.f:79-107 fills
    # holes from the end and never clears the vacated top slots) — in this stand or, as the arrays are never cleared
    # between stands, an EARLIER stand of the run (its final records and its own TREDEL leftovers); never-written slots are
    # the zero COMMON. Captured at every SVTDEL whether or not SVS is on (svs_tdel!/svs_tdel_slots!), carried stand to stand.
    svs_shplot::Vector{Int32}
    svs_shdbh::Vector{Float32}
    # IPTINV / NONSTK given by DESIGN fields 4/5 or the DB NUM_PLOTS / NONSTK_PLOTS (grinit.f:206 default −9999 ⇒
    # initre.f:330-331 takes the counted IPTKNT / NSTKNT, kept in lstknt / nstknt by the tree reader).
    iptinv_set::Bool
    nonstk_set::Bool
    # MISFLG (mistoe/misin0.f:83 .TRUE.; the MISTOFF keyword, misin.f:446, clears it): when .FALSE. MISDAM (misdam.f:64)
    # loads no dwarf-mistletoe rating from the damage codes and BC's NEWSI (canada/newmist/mistoe.f:203) stays off.
    misflg::Bool
    # CWEQN (initre.f option 9, :1900-1910): per-species user crown-width equation LSPCWE / CWTDBH / CWDS0-3 / CWDL0-3
    # (CWDCOM), read by cwidth.f:67-74 in place of CWCALC. Rows of `cweqn_coef`: 1=CWTDBH, 2-5=CWDS0-3, 6-9=CWDL0-3.
    cweqn_on::Vector{Bool}
    cweqn_coef::Matrix{Float32}
    # DEFECT (initre.f option 119) field 3 > 0 ⇒ IGNDEF=1 ⇒ initre.f:478-481 zeroes every record's input DEFECT at PROCESS.
    defect_ignore_input::Bool
    # Input-tree DBH screen (initre.f:117-119 SDLO=0, SDHI=999, ISDSP=0; set by DATASCRN option 127 and TREEDATA
    # fields 3-5, option 4) applied by INTREE (intree.f:457-490): a record of a screened species with DBH < SDLO or
    # DBH ≥ SDHI is not read. Local to INITRE ⇒ per stand.
    scrn_lo::Float32
    scrn_hi::Float32
    scrn_sp::Int
    # STANDCN (initre.f option 121) DBCN — the FVS_Cases Stand_CN; else the DB STAND_CN (dbsstandin.f:487-495).
    stand_cn::String
    # DBCN when CASEID was assigned during the keyword read (DSNOUT dbsin.f:173 / STANDSQL dbsstandin.f:216 DBSCASE(1)) — the
    # FVS_Cases row is INSERTed then (dbscase.f:270) and the PROCESS update (IFORSURE=2) never rewrites Stand_CN. A DB
    # STAND_CN (dbsstandin.f:487) is therefore never seen by FVS_Cases: the case exists before it is read.
    case_cn::Union{Nothing,String}
    # SPLABEL stand policy label set (SLSET/LENSLS, lbsplr.f; `nothing` = LENSLS -1 from opinit.f:42) and LBSETS
    # (set by SPLABEL, or AGPLABEL inside an IF block, lbaglr.f:71).
    stand_labels::Union{Nothing,Vector{String}}
    lbsets::Bool
    # every activity group's AGPLABEL set in IEVA order (IF groups and their ALSOTRY alternatives; `nothing` = unlabelled),
    # for LBDSET's default stand label set (lbdset.f:34-60).
    ag_groups::Vector{Union{Nothing,Vector{String}}}
    # Event monitor: LOPEVN (opnew.f OPMODE — keywords are being read between a THEN and its ENDIF), the IF block being
    # read (`EvOpen`, keyword_dispatch.jl; `nothing` when none is open), and the FVS cycle EVMON phase 1 last ran for.
    lopevn::Bool
    ev_open::Any
    evmon_cycle::Int32
    setsite_cycle::Int32            # the cycle whose SETSITE activities were last applied (apply_setsite!)
    compute_names::Vector{String}   # COMPUTE variable names in registration order (CTSTV5/ITST5) — IF blocks' included
    # EVTSTV test-variable tables (evtstv.f): the cycle's phase-1 snapshot (groups 1 and 3, TSTV1/TSTV3) and, after
    # CUTS, group 2 (TSTV2) — name ⇒ value; ev_tstv_cycle = the FVS cycle the table belongs to (−1 ⇒ none).
    ev_phase::Int32
    ev_tstv::Dict{String,Float32}
    ev_tstv_cycle::Int32
    ev_row::Any                     # this cycle's SummaryRow (IOSUM/BCYMAI of ICYC)
    ev_prev_row::Any                # the previous cycle's SummaryRow (IOSUM(·,ICYC−1), IOLDBA, IBTCCF)
    ev_sumf::Dict{Symbol,Float32}   # this cycle's raw PCTILE totals (OCVCUR(7)…, before /GROSPC)
    compute_done::Dict{Int,Tuple{Int32,Float32,Int32}}   # COMPUTE def k ⇒ (FVS cycle it was done, value, order of completion) — OPDONE
    ev_wk3::Vector{Float32}         # CUTS WK3: per-record removed TPA of this CUTS call (PCTILE ⇒ ONTREM(7)…, cuts.f:1772)
    ev_dsng::Vector{Float32}        # CUTS DSNG(IT)/SSNG(IT): this CUTS call's per-record yarding-loss pools, each method's
    ev_ssng::Vector{Float32}        # DO-1100 PREM·PRLOST split by PRDSNG (cuts.f:1382-1385); DO 1700 PREM2 = PREM−DSNG−SSNG
    # ORGANON control (oc/op grinit.f:340-372, read by vorganon/orin.f ORGINFO/ORGVOLS/ORGOFF): INDS(1..30) — 1 CALH, 2 CALC,
    # 3 CALD (height / crown-base / diameter calibration), 4 EVEN (even-aged), 9 MORT (SDI-based mortality); LORGANON;
    # LORGVOLS; IMODTY (ORGINFO field 1 — OC forces 1, OP 2 or 3).
    org_inds::Vector{Int32}
    lorganon::Bool
    lorgvols::Bool
    org_imodty::Int32
    # ORGANON OSU volume specifications (oc/op grinit.f:409-420 defaults; vorganon/orin.f OSUCFVOL opt 500 /
    # OSUBFVOL opt 600; read only by organon/orgvol.f VOLCAL under LORGVOLS, which also resets non-positive ones):
    # CFTD/CFSH/CFTDHW = conifer cubic top DIB / stump ht / hardwood cubic top DIB; LOGTD/LOGTA(inches)/LOGSH/LOGLL/
    # LOGML = board-foot log top DIB / trim / stump ht / target log length / minimum log length.
    org_cftd::Float32
    org_cfsh::Float32
    org_cftdhw::Float32
    org_logtd::Float32
    org_logta::Float32
    org_logsh::Float32
    org_logll::Float32
    org_logml::Float32
    cuts::CutsTrial                      # the running CUTS call's trial-cut state (cuts.jl)
    # STATS keyword (initre.f opt 36, :1323-1335): LSTATS + ALPHA (grinit.f:164/217 defaults .FALSE. / 0.05) ⇒ STATS
    # (fvs.f:317) cruise statistics; DATABASE INVSTATS (dbsin.f opt 38: ISTATS1/ISTATS2) ⇒ FVS_Stats_Species/_Stand;
    # DATABASE REGREPTS (dbsin.f opt 39: IREG1..IREG5) ⇒ the establishment regen tables (FVS_Regen_Ingrow = IREG5).
    lstats::Bool
    stats_alpha::Float32
    dbs_invstats::Bool
    dbs_regrepts::Bool
    # ESTAB OUTPUT field 1 (esin.f:1600-1610 opt 6; esinit.f:55 default 1): IPRINT = 0 skips the regeneration summary
    # (estab.f `IF(IPRINT.EQ.0) GO TO 260`) — and with it the DBSINGROW/DBSTALLY rows.
    es_iprint::Int32
    # FVS_Regen_Ingrow rows collected per ingrowth tally (estab.f label 258 DBSINGROW(KDT,TTOTTP,NSP(M,1),TOTTPA(M))):
    # (KDT, TTOTTP, [(species, TOTTPA)...] for TOTTPA > 0 in species order). Written at stand end.
    regen_ingrow::Vector{Tuple{Int,Float32,Vector{Tuple{Int,Float32}}}}
    # The regeneration-summary DBS rows of each ESTAB call's report section (estab.f "PRINT REGENERATION SUMMARY", IPRINT≠0),
    # in call order: (:siteprep, (YearNone, YearMech, YearBurn, PcntNone, PcntMech, PcntBurn)) — DBSSITEPREP (IREG2);
    # (:habtype, (NumPlots, group M)) — DBSPLOTHAB (IREG3); (:tally, EsTallyRow) — DBSTALLY (IREG4). `regen_tally_off`
    # = IREG4 reset to 0 by a failed INSERT prepare (dbstally.f: a ProbStock row into a table created without that column).
    regen_rows::Vector{Any}
    regen_tally_off::Bool
    # DATABASE SUMMARY with field 1 = 2 (dbsin.f:204-205 ISUMARY=2): FVS_Summary2 (DBSSUMRY2, disply.f:427) in place of
    # FVS_Summary (dbssumry.f:40 returns unless ISUMARY=1).
    dbs_summary2::Bool
    # LBAMAX: a USER maximum basal area is in force — the BAMAX keyword (initre.f:2557-2558), SETSITE's BAMAX field
    # (grincr.f:113-114) or FVS_STANDINIT MAX_BA > 0 (dbsstandin.f:790-792). SDICAL then keeps BAMAX and re-derives the
    # stand XMAX = BAMAX/(0.5454154·PMSDIU) (sdical.f:203-209). NOT implied by ba_max > 0 (OP SITSET seeds ba_max itself).
    lbamax::Bool
    # cratet.f `IF(MISSCR) CALL CROWN` (every variant): CRATET runs the LSTART CROWN pass only when some live or cycle-0
    # dead record lacks a crown. Only then do cycle 1's CRNMULT activities fire at LSTART and a DUB-FLAG entry get
    # reverted by crown.f statement 60; otherwise they fire in cycle 1's own CROWN and persist (see crn_mult_band).
    crn_lstart_pass::Bool
    crn_lstart_sp::Vector{Bool}      # species with live records in that pass (ISCT(ISPC,1) > 0): the others never reach statement 60; empty: none
    # CALBSTAT (initre.f:2757-2763 option 83) fields 2/3: FNMIN (min DG observations to calibrate the large-tree DG model,
    # default 5, grinit.f) and NCALHT (min HTG observations to calibrate the small-tree HTG model, default 5), each floored at 3.
    cal_fnmin::Float32
    cal_ncalht::Int
    # A FORKOD has run for this stand (STDINFO non-blank forest, dbsstandin.f:543/551) — FVS's FORKOD always leaves KODFOR
    # non-zero, so initre.f:383 `IF(KODFOR.EQ.0) CALL FORKOD` (and its FVS03) fires only when none has.
    forkod_ran::Bool
    # ak/forkod.f `LOGICAL FORFOUND/.FALSE./` — SAVEd, never reset: set by the first JFOR match of the RUN and carried
    # stand to stand (each_stand) ⇒ no FVS03 after it (forkod_errgro.jl).
    ak_forfound::Bool
    # the stand's keywords ended at STOP/EOF, not PROCESS: FVS never projects it; only its DBSERROR case/rows are written
    unprocessed::Bool
    # fvsRtnCode ≠ 0: an ERRGRO(.FALSE.,n) ran (errgro.f:9000 → cmdline.f:369 fvsSetRtnCode → FILClose closes the output
    # database and files). The stand unwinds where FVS's callers test fvsGetRtnCode, and no later stand runs (main.f90).
    fatal::Bool
    # a fatal raised inside FMMAIN during the projection (fmgfmv.f:130): its year IYR (0 = none / at read time) and whether
    # FMSOUT/FMSSUM had already written that year's FVS_SnagDet/FVS_SnagSum rows (a fatal in FMPOFL, fmmain.f:177-196) —
    # FMDOUT/FMCRBOUT/FMCHRVOUT/DBSFMPF for the year come after the fatal and are never written.
    fatal_year::Int32
    fatal_snags::Bool
    # FVS COMMON that survives from one stand of a run to the next (nothing re-initializes it between stands):
    # `ipvec` = PLOT.F77 IPVEC — intree.f:346 writes only the IPTKNT points the stand reads (`intree_npts`), the rest keep
    # the previous stand's values, and FVS_TreeList/CutList/ATRTList report ActPt = IPVEC(ITRE(I)) (dbstrls.f:413).
    # `intree_tail` = the LBIRTH intree.f leaves in slot IREC1+1 (= ITRN+1): a nonstockable/LDELTR record read after the
    # last live one re-reads into it (GO TO 30) and keeps its own LBIRTH, a dead one zeroes it (:609); −1 ⇒ untouched.
    ipvec::Vector{Int32}
    intree_npts::Int32
    intree_tail::Int8
    cw_regen::Bool                # records were added in this cycle's GRADD: see _cwcalc_species
    ev_x::EvExtra                   # event-monitor function state (IOSUM rows, BCCFSP/ACCFSP, deleted COMPUTEs, FFE values)
    acts::OpActs                    # activity stores of OPNEW keywords consumed by their own subroutine (FIXCW, PRMFROST, …)
    # ORGANON INPFILE (vorganon/orin.f:400-318): LORGPREP — the trees came from a prepared ORGANON .INP file, so CRATET skips
    # PREPARE (oc|op/cratet.f:139); and INITRE's LNOTRE, which it also sets (no default tree read, IPTKNT 0, no FVS08/FVS09).
    lorgprep::Bool
    fvb::FiaVbc                     # FIAVBC NSVB state (nsvb.jl / fiavbc.jl)
    dbs_in_file::String             # DBSCOM DSNIN: the input database (persists across DATABASE blocks; SQLIN / act 101)
    cfim::CfimState                 # /CFIMCOM/ (USECFIM, CFIMCALC)
end

function Control()
    s4(n)   = fill("    ", n)
    Control(
        true,                                                  # faithful
        " ", " ", "SN", "       ", repeat(' ',160), repeat(' ',250), repeat(' ',72),
        s4(MAXSP), fill(" "^10, 30), fill(" "^10, 30),
        false,false,false,false,false,false,false,false,false,false,false,false,
        false,false,false,false,false,false,false,false,false,
        false,                                                 # permafrost (LPERM, AK) — off by default
        trues(MAXSP), zeros(Bool,MAXSP), zeros(Bool,MAXSP),     # dg_calib_sp(LDGCAL)=on, leave_species, ht_drag_sp
        Int32(0),Int32(0),                                      # error_code, cut_algorithm
        Int32(0),Int32(0),Int32(0),Int32(2),Int32(0),Int32(0), # icl1..6 (icl4=tripling cycle limit, grinit ICL4=2)
        Int32(0),Int32(0),Int32(0),Int32(0),Int32(0),Int32(0),Int32(0),Int32(0),Int32(0), # cycle..start_year (9)
        Int32(0),Int32(1),Int32(-1),Int32(0),                   # ithnpa,ithnpi(=1 grinit: POINTREF ids as input),ithnpn(grinit −1),ntrees_active
        Int32(0),Int32(7),Int32(6),Int32(8),Int32(9),           # unit_calib,list,stand,summary,tree
        Int32(0),Int32(0),                                      # lstknt,nstknt
        Int32(0),Int32(0),Int32(0),Int32(0),                    # ncycle,n_ptgroups,n_spgroups,nspecies
        zeros(Int32,MAXSP), zeros(Int32,MAXSP), zeros(Int32,MAXSP,2),
        zeros(Int32,MAXSP), zeros(Int32,MAXSP), zeros(Int32,MAXSP), zeros(Int32,MAXSP),
        zeros(Int32,6), zeros(Int32,30,52), zeros(Int32,30,92),
        zeros(Int32,MAXCY1), zeros(Int32,7),
        0.0f0,60.0f0,45.0f0,0.0f0,0.0f0,0.0f0,1.0f0,1.0f0,0.0f0,  # …,cc_coef(CCCOEF)=1, cc_coef2(CCCOEF2)=1 (grinit.f:269-270)
        0.0f0,0.0f0,0.0f0,                                      # dbh_sdi, dbh_stage, dbh_zeide
        999f0, 0f0, 0.90f0, 0f0, 999f0, Int32(1),               # MORTMSB: msb_qmd/slope/eff/dlo/dhi/flag (off by default)
        0.0f0,0.0f0,0.0f0,0.0f0,1.0f0,5.0f0,                    # dg_sd, zeide_dr016/at/old, cut_eff(EFF)=1.0, mort_period=5
        0.0f0,0.0f0,0.0f0,0.0f0,0.0f0,0.0f0,0.0f0,0.0f0,0.0f0,
        zeros(Float32,MAXSP), zeros(Float32,MAXSP), zeros(Float32,MAXSP),
        zeros(Float32,MAXSP,4), zeros(Float32,MAXSP), zeros(Float32,MAXSP),
        zeros(Float32,MAXSP), zeros(Float32,MAXSP), zeros(Float32,MAXSP),
        zeros(Float32,MAXSP), zeros(Float32,MAXSP), zeros(Float32,MAXSP), # sp_bf_dbhmin, sp_bf_topd, sp_bf_stump
        zeros(Float32,9,MAXSP), zeros(Float32,9,MAXSP),         # sp_cf_defect (MCDEFECT), sp_bf_defect (BFDEFECT)
        zeros(Float32,MAXSP), ones(Float32,MAXSP),              # sp_cf_form0/1 (MCFDLN): CFLA0=0, CFLA1=1
        zeros(Float32,MAXSP), ones(Float32,MAXSP),              # sp_bf_form0/1 (BFFDLN): BFLA0=0, BFLA1=1
        ScheduledActivity[], ConditionalActivity[], Set{Int32}(), # schedule, conditionals, years_cut
        false,                                                  # site_from_trees
        0f0,                                                    # yardloss_prlost (YARDLOSS, inactive)
        0f0,                                                    # yardloss_prdsng (YARDLOSS downed-snag proportion)
        1f0,                                                    # yardloss_prcrwn (YARDLOSS crowns left, default 1)
        zeros(Int32, MAXSP),                                    # cut_pref (IORDER)
        GrowthMultiplier[],                                     # multipliers (MULTS)
        ScheduledActivity[],                                    # htgstp_events (HTGSTOP/TOPKILL)
        ScheduledActivity[],                                    # fixmort_events (FIXMORT)
        Vector{Int32}[], String[],                              # sp_groups, sp_group_names (SPGROUP)
        Tuple{Int32,String,EvNode}[], Dict{String,Float32}(),   # compute_defs, compute_vars (COMPUTE)
        ScheduledActivity[], ScheduledActivity[], false,        # volume_events (MCDEFECT/BFDEFECT), volume_specs (VOLUME/BFVOLUME), merch_init
        Tuple{Vector{Int32},String,String,Bool}[], String[], String[],   # voleqnum_cards, voleq_cf, voleq_bf
        String[],                                               # sp_bf_vol_eq (board equation snapshot)
        zeros(Float32, 0, 0), zeros(Float32, 0, 0), zeros(Int8, MAXSP),   # cfvolequ, bfvolequ, on_r9_blank
        ScheduledActivity[], Int32(-1), 0f0,                    # fertilize_events, ifert_date, ifert_eff
        true, CutRecord[],                                      # lsprut (FVS esinit.f:50 default ON; NOAUTOES/NOSPROUT turn it off), cut_log
        2f0, 0.74f0, 0.42f0,                                    # dg_stddev_bound(DGSD=2), dg_bjphi(0.74), dg_bjthet(0.42)
        Int32(-1), Int32(0),                                    # age_reset_year(none), age_reset_age
        "", false, false, false,                                # dbs_out_file, dbs_summary, dbs_treelist, dbs_compute (DATABASE)
        false, false, false, false, false, false, 1f0, false, false, false, false, false, false, false, false, nothing, Int32(0), # dbs_cutlist, dbs_climate, dbs_canprofile, dbs_strclass, dbs_calibstats, dbs_mistoe, dmrmin, mistprt_on, dbs_bm_main, dbs_bm_tree, dbs_bm_vol, dbs_bm_bkp, dbs_rd_sum, dbs_rd_detail, dbs_rd_bbmort, cutlist_capture, dbs_cutlist_mode
        false, SS_THRESH_DEFAULT,                               # strclass_on, strclass_thresh (SSTAGE)
        Int32(0), Int32(0), 5f0, 5f0, 5f0,                      # GROWTH: idg, ihtg, fint, finth, fintm (defaults)
        zeros(Int32, MAXCY1), Int32[], Int32(0), Int32[],        # cycle_lengths(TIMEINT), cycleat_years(CYCLEAT), ncycle_eff, iy_expn
        ones(Float32, MAXSP), ones(Float32, MAXSP), ones(Float32, MAXSP),  # dg_cor2/htg_cor2/regh_cor2 (COR2/HCOR2/RCOR2 = 1)
        false, false, false,                                     # dg_cor2_on/htg_cor2_on/regh_cor2_on (LDCOR2/LHCOR2/LRCOR2)
        false, Int32(0), Int32(0),                               # carbon_report_on, carbon_method=FFE, carbon_units=US-t/ac (FVS fminit.f defaults)
        false,                                                   # potfire_report_on (POTFIRE)
        Set{String}(),                                           # unrecognized_keywords
        false,                                                   # growth_dg_set (GROWTH FINT explicitly set?)
        fill(Int32(6), MAXSP),                                   # sp_methc: cubic vol method per species (6=Clark default)
        fill(Int32(6), MAXSP),                                   # sp_methb: board vol method per species (6 default)
        Int32(0),                                                # idtree_maxtre (COMMON zero-initialised)
        false, Int32(1), Int32(100), Int32(0), "",               # SVS: svs_on, svs_iplgem, svs_igrid, svs_imetric, svs_keystem (svinit.f)
        Int32(0), Int32(0), Int32(2), Int32(3),                  # SVS: svs_irpoles, svs_idplots, svs_icolidx, svs_nfmsvpx
        ScheduledActivity[], Int32(123231),                      # mistpinf (MISTPINF cards, activity 2006), dm_jran (MISRAN seed)
        Tuple{Int32,Int32,NTuple{6,Float32}}[], zeros(Float32, MAXSP, 6),   # mistpref (MISTPREF cards), prfmst (PRFMST)
        false,                                                   # dm_flag (DMFLAG)
        false,                                                   # gradd_dg_done
        false,                                                   # dm_mrt_defer
        ListActivity[], Set{Tuple{Int,Int}}(),                   # list_acts (TREELIST/CUTLIST/ATRTLIST), list_done
        false,                                                   # dbs_atrtlist (ATRTLIDB)
        Int32(0), Int32(0),                                      # dbs_treelist_mode, dbs_atrtlist_mode
        nothing, false, 1, "", 0,                               # atrtlist_capture, dbs_caseid_set, dbs_case_no, dbs_caseid, dbs_err_done
        Int32(5),                                                # growth_ifinth (IFINTH, grinit.f)
        false, false,                                            # dbs_fuels (FUELSOUT), ffe_fuelout (FUELOUT)
        false, false, false, false, false, false,                # BURNREDB/BURNREPT, MORTREDB/MORTREPT, FUELREDB/FUELREPT
        Int32(-1),                                               # dbs_ifint
        0f0,                                                     # sdical_bamax
        false, false, false, false, false, false,                # CARBREDB, POTFIRDB, SNAGSUDB, SNAGOUDB, DWDVLDB, DWDCVDB
        false, false, false, false,                              # FMIN SNAGSUM, SNAGOUT, DWDVLOUT, DWDCVOUT
        String[], String[], nothing, true,                       # error_msgs, error_sids, case_snap, dbs_inited
        false, false, false, false, Int32(-1),                   # ext_stub_strict, insects_all, dm_block_open, habtyp_done, evmon_err_cycle
        Int32(0), Int32(-1),                                     # itrn_grincr, itrn_grincr_cycle
        0f0, 0f0,                                                # grincr_oldba, grincr_reldm1
        false,                                                   # oldpct_preseeded
        false,                                                   # cr_ispmap13_bh
        zeros(Float32, 6),                                       # fm_tcwd
        fill(-1f0, 2, 5),                                        # fm_mois
        zeros(Int32, 1000), zeros(Float32, 1000),                # svs_shplot, svs_shdbh (MXDEAD = 1000)
        false, false,                                            # iptinv_set, nonstk_set
        true,                                                    # misflg (misin0.f:83)
        zeros(Bool, MAXSP), zeros(Float32, 9, MAXSP),            # cweqn_on (LSPCWE), cweqn_coef (CWTDBH/CWDS*/CWDL*) — grinit.f:110-119
        false,                                                   # defect_ignore_input (IGNDEF)
        0f0, 999f0, 0,                                           # scrn_lo/scrn_hi/scrn_sp (SDLO/SDHI/ISDSP)
        "", nothing, nothing, false, Union{Nothing,Vector{String}}[],  # stand_cn, case_cn, stand_labels, lbsets, ag_groups
        false, nothing, Int32(-1), Int32(-1), String[],          # lopevn, ev_open, evmon_cycle, setsite_cycle, compute_names
        Int32(1), Dict{String,Float32}(), Int32(-1), nothing, nothing, Dict{Symbol,Float32}(),
        Dict{Int,Tuple{Int32,Float32,Int32}}(), Float32[], Float32[], Float32[],   # ev_phase … compute_done, ev_wk3, ev_dsng, ev_ssng
        Int32[1,1,1,1,0,0,0,0,1,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0], true, false, Int32(0),   # org_inds, lorganon, lorgvols, org_imodty
        0f0, 0f0, 0f0, 6f0, 8f0, 0.5f0, 32f0, 8f0,              # org_cftd … org_logml (grinit.f:412-419)
        CutsTrial(),                                             # cuts
        false, 0.05f0, false, false,                             # lstats, stats_alpha, dbs_invstats, dbs_regrepts
        Int32(1), Tuple{Int,Float32,Vector{Tuple{Int,Float32}}}[],  # es_iprint, regen_ingrow
        Any[], false, false,                                     # regen_rows, regen_tally_off, dbs_summary2
        false,                                                   # lbamax (LBAMAX)
        true,                                                    # crn_lstart_pass (MISSCR; set by setup_growth!)
        Bool[],                                                  # crn_lstart_sp
        5f0, 5,                                                  # cal_fnmin (FNMIN), cal_ncalht (NCALHT) — grinit.f
        false, false, false, false, Int32(0), false,             # forkod_ran, ak_forfound, unprocessed, fatal, fatal_year, fatal_snags
        zeros(Int32, MAXPLT), Int32(0), Int8(-1), false,   # ipvec, intree_npts, intree_tail, cw_regen
        EvExtra(),                                               # ev_x
        OpActs(),                                                # acts
        false,                                                   # lorgprep (INPFILE)
        FiaVbc(),                                                # fvb (FIAVBC)
        "",                                                      # dbs_in_file (DSNIN)
        CfimState(),                                             # cfim
    )
end

# ---------------------------------------------------------------------------
# PlotData — COMMON /PLOT/ + /PLTCHR/ : stand/plot-level data
# ---------------------------------------------------------------------------
mutable struct PlotData
    # character (/PLTCHR/)
    mgmt_id::String              # management id                        (MGMID)
    ecoregion::String           # Bailey's ecoregion                   (ECOREG)
    pv_ref::String              # PV reference code                     (CPVREF)
    stand_id::String            # stand identification                  (NPLT)
    db_control::String          # database control number              (DBCN)
    eco_unit::String            # SN ecological unit code (e.g. 231Dd)  (PCOM)

    # integer scalars
    stand_age::Int32            # input stand age                       (IAGE)
    aspect_deg::Int32           # input aspect (deg)                    (IASPEC)
    computed_age::Int32         #                                       (ICAGE)
    county::Int32               # FIA county                           (ICNTY)
    forecast_interval::Int32    # integer years/cycle                  (IFINT)
    forest_idx::Int32           # forest subscript                     (IFOR)
    forest_type::Int32          #                                       (IFORTP)
    geo_location::Int32         # 1=N 2=C 3=S                          (IGL)
    inv_forest_type::Int32      #                                       (IIFORTP)
    model_type::Int32           #                                       (IMODTY)
    physio_region::Int32        #                                       (IPHREG)
    points_inv::Int32           #                                       (IPTINV)
    site_species::Int32         # species of max BA                    (ISISP)
    slope_raw::Int32            #                                       (ISLOP)
    n_small::Int32              # records < 3.0" DBH                   (ISMALL)
    state::Int32                # FIA state                           (ISTATE)
    stocking_class::Int32       #                                       (ISTCL)
    size_class::Int32           #                                       (ISZCL)
    habitat_input::Int32        #                                       (ITYPE)
    sp_format_default::Int32    #                                       (JSPINDEF)
    user_forest_code::Int32     #                                       (KODFOR)
    habitat_code::Int32         #                                       (KODTYP)
    managed::Int32              # 0=unmanaged 1=managed               (MANAGD)
    nonstockable::Int32         #                                       (NONSTK)
    n_site_trees::Int32         #                                       (NSITET)
    stand_origin::Int32         # 0=natural 1=plantation              (ISTDORG)

    sp_format::Vector{Int32}    # per-species code format              (JSPIN)
    valid_habitat::Vector{Int32}# valid habitat codes (122)           (JTYPE)

    # real scalars
    aspect::Float32             # aspect (radians)                    (ASPECT)
    at_qmd::Float32             # QMD after thinning                  (ATAVD)
    at_avg_ht::Float32          #                                     (ATAVH)
    at_ba::Float32              #                                     (ATBA)
    at_ccf::Float32             #                                     (ATCCF)
    at_max_sdi::Float32         #                                     (ATSDIX)
    at_tpa::Float32             #                                     (ATTPA)
    avg_height::Float32         # current avg stand height            (AVH)
    basal_area::Float32         # ft²/acre                            (BA)
    baf::Float32                # basal area factor                   (BAF)
    min_dbh_var_plot::Float32   #                                     (BRK)
    before_max_sdi::Float32     #                                     (BTSDIX)
    cov_mult::Float32           #                                     (COVMLT)
    cov_year::Float32           #                                     (COVYR)
    elevation::Float32          # hundreds of feet                    (ELEV)
    cycle_length::Float32       #                                     (FINT)
    fixed_plot_inv::Float32     #                                     (FPA)
    gross_space::Float32        #                                     (GROSPC)
    old_avg_ht::Float32         #                                     (OLDAVH)
    old_ba::Float32             #                                     (OLDBA)
    old_tpa::Float32            #                                     (OLDTPA)
    old_qmd::Float32            #                                     (ORMSQD)
    pi::Float32                 #                                     (PI)
    pct_sdimax_mort_lo::Float32 #                                     (PMSDIL)
    pct_sdimax_mort_hi::Float32 #                                     (PMSDIU)
    relative_density::Float32   # current CCF                         (RELDEN)
    relative_density_prev::Float32 #                                  (RELDM1)
    mai_adj::Float32            #                                     (RMAI)
    qmd::Float32                # quadratic mean diameter             (RMSQD)
    sample_weight::Float32      #                                     (SAMWT)
    sdi_after_cut::Float32      #                                     (SDIAC)
    sdi_after_cut_z::Float32    #                                     (SDIAC2)
    sdi_before_cut::Float32     #                                     (SDIBC)
    sdi_before_cut_z::Float32   #                                     (SDIBC2)
    sdi_max::Float32            # max SDI for stand                   (SDIMAX)
    slope::Float32              # 0..1                                (SLOPE)
    site_index::Float32         # site index of site species          (STNDSI)
    total_fixed_plot::Float32   #                                     (TFPA)
    latitude::Float32           #                                     (TLAT)
    longitude::Float32          # negative = west                     (TLONG)
    total_tpa::Float32          # = sum(tpa[1:n])                     (TPROB)
    var_mult::Float32           #                                     (VMLT)
    var_mult_year::Float32      #                                     (VMLTYR)

    sp_ba_rank::Vector{Float32} #                                     (BARANK)
    sp_relden::Vector{Float32}  # CCF contribution by species         (RELDSP)
    sp_sdi_def::Vector{Float32} # max SDI by species                  (SDIDEF)
    sp_site_index::Vector{Float32} # site index by species            (SITEAR)
    site_trees::Matrix{Float32} # site tree records (MAXSTR,6)        (SITETR)
    # FVS_STANDINIT DB FUEL_* columns (dbsstandin.f:396-458) parked until the FFE state exists: the raw FUELINIT parms
    # RSTANDDATA(39:50) (12, -1 = NULL) and FUELSOFT parms RSTANDDATA(55:63) (9). EMPTY = no such column / already
    # scheduled as activities 2521/2553 by ffe_schedule_db_fuels! (dbsstandin.f:1069-1075).
    ffe_fuel_hard::Vector{Float32}
    ffe_fuel_soft::Vector{Float32}
    # PHOTO_REF/PHOTO_CODE (dbsstandin.f:1008-1065): FOTODATA = (reference, FMPHOTOCODE index) when both are valid, to be
    # OPNEW'd as a FUELFOTO (2548, 2 parms) ahead of the FUEL_* activities; EMPTY = none / already scheduled.
    ffe_fuel_photo::Vector{Float32}
    # FVS_StandInit FUEL_MODEL (dbsstandin.f:460 ISTANDDATA(51) → FUELMODL activity 2538, fmusrfm.f LUSRFM):
    # parked like the FUEL_* columns until the FFE state exists; -1 = none / already scheduled.
    fuel_model_input::Int32
    # The WRD carryover's DO 462 leaves /PLOT/ ITYPE = 3 (rd/rdcntl.f:404), over what HABTYP put there. `habitat_input` (and the
    # KODTYP / ICL5 / ICINDX that go with it) stay HABTYP's; these two say who sees the 3:
    rd_itype3::Bool                 # /PLOT/ ITYPE is 3 now: its per-cycle readers (estab.f:369, fmr6sdcy.f, fmcba.f) — `cur_itype`
    rcon_itype3::Bool               # it was 3 when RCON last ran (a SETSITE after it, grincr.f:197) — `con_itype`
    # The user's forest type (MODTYPE field 3, StandInit FOREST_TYPE): IFORTP as INITRE leaves it, 0 = none. `forest_type` is IFORTP now.
    user_forest_type::Int32
    forest_type_const::Bool         # the input was > 999: that type in every cycle (LFLAGV)
    forkod_model_type::Int32        # CR: IMODTY when FORKOD ran on the input forest; -1 = FORKOD runs last (initre.f:383)
end

function PlotData()
    PlotData(
        "NONE", "    ", " "^10, repeat(' ',26), repeat(' ',40), " "^10,   # mgmt_id "NONE": grinit.f:212 MGMID = NONE
        Int32(0),Int32(0),Int32(0),Int32(0),Int32(0),Int32(0),Int32(0),Int32(0),
        Int32(0),Int32(0),Int32(0),Int32(0),Int32(0),Int32(0),Int32(0),Int32(0),
        Int32(0),Int32(0),Int32(0),Int32(0),Int32(0),Int32(0),Int32(0),Int32(0),Int32(0),Int32(0),
        zeros(Int32,MAXSP), zeros(Int32,122),
        0.0f0,0.0f0,0.0f0,0.0f0,0.0f0,0.0f0,0.0f0,0.0f0,0.0f0,40.0f0,5.0f0,0.0f0,
        0.0f0,0.0f0,0.0f0,0.0f0,300.0f0,1.0f0,0.0f0,0.0f0,0.0f0,0.0f0,3.14159265f0,
        0.0f0,0.0f0,0.0f0,0.0f0,0.0f0,0.0f0,0.0f0,0.0f0,0.0f0,0.0f0,0.0f0,0.0f0,
        0.0f0,0.0f0,0.0f0,0.0f0,0.0f0,0.0f0,0.0f0,0.0f0,
        zeros(Float32,MAXSP), zeros(Float32,MAXSP), zeros(Float32,MAXSP),
        zeros(Float32,MAXSP), zeros(Float32,MAXSTR,6),
        Float32[], Float32[], Float32[],  # ffe_fuel_hard, ffe_fuel_soft, ffe_fuel_photo
        typemin(Int32),                 # fuel_model_input (FVS_StandInit FUEL_MODEL; typemin = none)
        false, false,                    # rd_itype3, rcon_itype3
        Int32(0), false, Int32(-1),     # user_forest_type, forest_type_const, forkod_model_type
    )
end

"""
    cur_itype(p::PlotData) -> Int

/PLOT/ ITYPE as it is now, for the readers FVS runs every cycle (fire model, establishment). CI's ITYPE: `ci_itype`.
"""
cur_itype(p::PlotData)::Int = p.rd_itype3 ? 3 : Int(p.habitat_input)

"""
    con_itype(p::PlotData) -> Int

ITYPE as the last RCON saw it (DGCONS, HTCONS, REGCON, MORCON, CRCONS): what jl's per-cycle growth/mortality code must index
MAPHAB/MAPCCF/IPDG with, since FVS resolves those once per RCON (cratet.f at setup, grincr.f:197 after a SETSITE), not per cycle.
"""
con_itype(p::PlotData)::Int = p.rcon_itype3 ? 3 : Int(p.habitat_input)

# ---------------------------------------------------------------------------
# SpeciesData — variant-loaded species identity (from /PLTCHR/) + per-stand
# derived coefficients. The immutable base coefficient tables live as `const`
# arrays in the variant module (e.g. src/variants/southern/species.jl); this
# struct holds the per-stand mutable pieces. Expanded in C2/C3.
# ---------------------------------------------------------------------------
mutable struct SpeciesData
    alpha::Vector{String}        # 2/4-char alpha codes                  (JSP)
    fia::Vector{String}          # FIA species codes                     (FIAJSP)
    plants::Vector{String}       # PLANTS symbols                        (PLNJSP)
    class_codes::Matrix{String}  # species-tree class codes (MAXSP,3)     (NSP)
    code2::Vector{String}        # precomputed class_codes[sp,1][1:2] (crown-width key), set at species load
    dg_const::Vector{Float32}    # site-dependent DG constant per sp      (DGCON)
    vol_eq::Vector{String}       # per-species NVEL volume equation id    (VEQNNC/VEQNNB)
end
SpeciesData() = SpeciesData(
    fill("    ",MAXSP), fill("    ",MAXSP), fill("      ",MAXSP),
    fill("    ",MAXSP,3), fill("  ",MAXSP), zeros(Float32,MAXSP), fill("           ",MAXSP),
)

# ---------------------------------------------------------------------------
# Calibration — COMMON /CALCOM/ + /HTCAL/ : growth-model calibration (C3)
# ---------------------------------------------------------------------------
mutable struct Calibration
    dg_mult::Vector{Float32}     # per-species DG growth multiplier        (XDMULT)
    htg_mult::Vector{Float32}    # per-species HTG growth multiplier
    dg_const::Vector{Float32}    # site-dependent DG constant              (DGCON)
    dg_cor::Vector{Float32}      # large-tree DG calibration correction    (COR)
    htg_cor::Vector{Float32}     # height-growth calibration constant      (HTCON)
    atten::Vector{Float32}       # prior observation count (Bayes)         (ATTEN)
    sigma::Vector{Float32}       # DG residual standard deviation          (SIGMA)
    vardg::Vector{Float32}       # DG variance                             (VARDG)
    dg_cor_goal::Vector{Float32} # DG calibration attenuation goal          (WCI)
    htg_cor_small::Vector{Float32} # small-tree (REGENT) height calibration (HCOR)
    htg_cor_init::Vector{Float32}  # initial small-tree HCOR from the regent calibration regression (HCOR @ ICYC=1)
    bark_a::Vector{Float32}      # per-stand bark intercept (BRATIO; Fort Bragg override)
    bark_b::Vector{Float32}      # per-stand bark slope     (BRATIO; Fort Bragg override)
    ht_dbh_aa::Vector{Float32}   # calibrated Wykoff HT-DBH intercept per sp (NOHTDREG/LHTDRG, cratet.f:329) (AA)
    ht_dbh_iabflg::Vector{Int32} # 0=use calibrated AA (Wykoff), 1=use inventory Curtis-Arney HTDBH (cratet.f) (IABFLG)
    vmlt::Float32                # ARMA variance multiplier (calibration)  (VMLT)
    calib_dbh::Vector{Float32}   # transient: CURRENT-stand dbh for the NE calibration BADIST (empty except
                                 # during calibrate's dgf! — FVS NE calib computes BAL on the current stand while
                                 # predicting at the backdated per-tree dbh; ne_badist! reads this when non-empty)
    dg_dsq::Vector{Float32}      # EM per-stand DGDSQ = DGDS[ISPDSQ,sp] (em/dgf.f DGCONS); unused by other variants
    dg_ccf::Vector{Float32}      # EM per-stand DGCCF (em/dgf.f DGCONS, sp-specific); unused by other variants
    sm_const::Vector{Float32}    # BM small-tree (<10") DG constant SMCON (bm/dgf.f DGCONS); unused by other variants
    organon_acalib::Matrix{Float32}  # OC ORGANON PREPARE calibration ACALIB(3,18) (row 1=HT/HDCALIB, 2=CR/CRCALIB,
                                     # 3=DG/DGCALIB), loaded once at setup by oc_organon_prepare! (oc/cratet.f:393-401);
                                     # all-1.0 for non-OC / no-big-6. HTGRO2 consumes row 1; SWO growth ignores 2/3.
    # OP (Olympic) per-tree ORGANON stash for the COOPERATING hooks (op/dgdriv.f): diameter_growth!(::Olympic)
    # runs the ORGANON EXECUTE once and stashes IORG/HGRO/CR2/MORTEXP here; height_growth!/crown_ratio_update!/
    # mortality! consume them (HGRO for IORG=1, CR2 for IORG=1, MORTEXP for ALL trees when ORGANON ran). Sized
    # to t.n and refilled each diameter_growth! call; empty ⇒ ORGANON did not run this cycle. When records triple (NUMTRIP)
    # organon_orgtrip! gives the copies their record's values. OC uses the same ones in a cycle that triples.
    op_iorg::Vector{Int32}
    op_hgro::Vector{Float32}
    op_cr2::Vector{Float32}
    op_mortexp::Vector{Float32}
    op_org_ran::Bool                 # true ⇒ ORGANON EXECUTE ran this cycle (SMORMT>0 ⇒ MORTEXP-for-all in mortality!)
    organon_com::Vector{Vector{Float32}}   # /ORGANON/ DGRO, HGRO, CR2, MORTEXP as the COMMON holds them (slot-indexed, grow-only):
                                     # written by a completed EXECUTE (execute2.f:411-433; CR2 zeroed 1..2000 at :210), MORTEXP(1..ITRN)
                                     # zeroed by a no-big-6 DGDRIV; an EDIT_RUN error leaves them all as they were (organon_edit_run_error)
    organon_stor::Vector{Float32}    # /ORGANON/ STOR(1:6) carried across cycles (execute2.f:147-152 load, :442-447 store):
                                     # NO, RD0, A1, A2, A1MAX, PA1MAX — zeroed at {oc,op}/grinit.f:422-427
    organon_thin::Vector{Float32}    # ORGANON thinning state carried across cycles (/ORGANON/ YST(1:5)=[1:5], BART(1:5)=[6:10], BABT=[11],
                                     # grincr.f:283 OLDBA (pre-CUTS stand BA)=[12], last cycle managed by dgdriv.f:304-327=[13], cycle OLDBA latched=[14])
    organon_rvars::Vector{Float32}   # RVARS(1:5) = the ORGANON SITE_1/SITE_2 and MSDI_1/2/3, loaded ONCE by {oc,op}/sitset.f
                                     # (`IF(RVARS(k).EQ.0.)`) from SDIDEF BEFORE cratet's SDICHK can raise SDIDEF; empty ⇒ unset
    oc_ht0::Vector{Int32}            # OC: each record's START-of-cycle HT bits / ICR for the FFE pass (FMMAIN reads PRE-growth dims):
    oc_cr0::Vector{Int32}            #     [ht0 as Float32 bits via reinterpret, crown_pct at cycle start]
    oc_dbh0::Vector{Float32}         # OC: each record's START-of-cycle DBH (organon_apply_growth! grows DBH inline in the
                                     # DG driver; GRADD's MISTOE/MISMRT reads the pre-UPDATE DBH)
    oc_cr0_cycle::Int32              # OC: the cycle whose hook filled oc_cr0 (−1 = none). organon/vols.f's ORGVOLS branch reads
                                     # ICR at UPDATE — still the cycle-start crown (CROWN runs after), which the hook overwrote
    oc_nh0::Vector{Int32}            # OC: the cycle-start NORMHT, the ORGANON CR2 crown ANINT(CR2·100) and whether REGENT wrote
    oc_crnew::Vector{Float32}        #     DBH(K) itself — what `organon_ffert_update!` needs to redo the inline UPDATE/CROWN after
    oc_direct::Vector{Bool}          #     FFERT changed DG/HTG (grincr.f:574 runs FFERT after MORTS, before GRADD's UPDATE)
    oc_pre::Bool                     # OC: the records hold the cycle-start DBH/HT/ICR just now (_oc_with_pre_dims)
    oc_pest::Int8                    # OC: 1 = an insect or rust model is running on them, 2 = it has run and UPDATE has to be redone
    # FVS_CalibStats (dgdriv.f, DBSCALIB): the LARGE-tree DG-calibration sample stats, captured during the DGSCOR
    # calibration for the CALBSTDB DBS report. cal_ntree = NUMCAL (N calibration trees), cal_stdrat = STDRAT =
    # SQRT(SVAR/SIGMAR²), cal_wci = WC (the Bayes weight-to-input). ScaleFactor=exp(dg_cor), ReadCorMult=exp(dg_cor/WC).
    cal_ntree::Vector{Int32}         # NUMCAL — 0 = species not large-tree-calibrated (no CalibStats row)
    cal_stdrat::Vector{Float32}      # STDRAT — ratio of standard errors
    cal_wci::Vector{Float32}         # WC — calibration weight to input
    cal_cortem::Vector{Float32}      # CORTEM = EXP(COR) at calibration time (ScaleFactor; pre CORMLT re-scale)
    # BM dgdriv.f DO 220 dub inputs (:735 CALL DGF(WK3) after the correction terms are final, then :746-769):
    # WK2 (predicted ln DDS at the backdated diameters WK3, final COR, calibration-time density) and WK3 itself,
    # captured inside calibrate_diameter_growth!. Empty until the BM calibration runs; read by bm_cycle0_dg.
    dub_wk2::Vector{Float32}
    dub_wk3::Vector{Float32}
    # BM cratet.f:195 DENSE (whose AVH the LSTART CROWN dub at :610 reads) runs BEFORE the missing-height dub
    # (DO 130 :363 / DO 145 :464), so it sees HT exactly as read (missing = 0). Snapshot of t.height[1:n+ndead]
    # taken by dub_missing_heights! just before it dubs (BM only; empty otherwise).
    cratet_ht_in::Vector{Float32}
    # HTG(I) of the live records as the inventory carried it (GROWTH IHTG 1/3: the PAST HEIGHT, not yet the increment) —
    # what every variant's LSTART CROWN reads (cratet.f: CROWN at ~:520 precedes the IHTG conversion at ~:583). Set by
    # apply_growth_input_types! only when it converts; empty otherwise (then HTG is already the as-read value).
    cratet_htg_in::Vector{Float32}
    # BM RELDEN left by that same cratet.f:195 DENSE (LBKDEN ⇒ dense.f:258-261 RELDEN=RELDM1 = the BACKDATED,
    # dead-inclusive first-pass CCF), read by the REGENT(.FALSE.,1) small-tree HCOR calibration at cratet.f:667.
    cratet_relden::Float32
    # The rest of that cratet.f:182 DENSE's state, which em/regent.f's LSTART REGCAL (reached at cratet.f:553 with no
    # DENSE in between) reads: TEMBA = BA (dense.f:261 BA=OLDBA, the backdated first pass), AVH (the dense.f AVH walk,
    # heights as read), RELDM1 (dense.f:259 interpolated to FINTH years: (RELDEN_cur−RELDEN_bk)·FINTH/FINT+RELDEN_bk;
    # =RELDEN when not backdating), the per-point PCCF (accumulated ONLY in the backdated pass, dense.f:202) and PCT
    # (dense.f:244 PCTILE of the backdated pass). jl recomputes all of them live-only at current DBH before REGCAL.
    cratet_ba::Float32
    cratet_avh::Float32
    cratet_reldm1::Float32
    cratet_pccf::Vector{Float32}
    cratet_pct::Vector{Float32}
    # RMSQD from that DENSE's second (current-DBH) pass (dense.f:249-252 SQRT(TSUMD2/TPROB)): live + every dead record at
    # its DBH with the FINT/FINTM-inflated PROB. The calibration DGF/DGFASP (dgdriv.f:391/:759) reads it. 0 = unset.
    cratet_rmsqd::Float32
    # OLDBA that DENSE leaves (dense.f:260 TEMP2 = (BA_cur−BA_bk)·FINTH/FINT + BA_bk; current pass dead-inclusive at the
    # read DBH) — the BAL base of the LSTART dead-record crown dub (canada/bc/crown.f:616). 0 = unset (no backdating).
    cratet_oldba::Float32
    # Input sequence number of every loaded record (live 1:n, dead n+1:n+ndead), in intree read order. FVS keeps the
    # dead INTERLEAVED at their input positions until cratet.f:199-215 deletes them, so SETUP's IND1 (fvs.f:158) —
    # the seed of cratet.f:163-166 `RDPSRT(ITRN,DBH,IND,.FALSE.)` — is species-major over ALL records in this order.
    # Valid only before any record moves (cycle-0 setup). Empty when unset.
    input_seq::Vector{Int32}
    # The cycle-0 dead records' PCT and PTBALT from that same CRATET DENSE (dead index k = record t.n+k), which
    # dbstrls.f reports on the inventory-year FVS_TreeList dead rows (no later DENSE touches IREC2..MAXTRE).
    notre_dead_prob::Vector{Float32}   # PROB of the inventory-dead records as notre.f:119-124 leaves it (factors × FINT/FINTM)
    cratet_dead_pct::Vector{Float32}
    cratet_dead_ptbal::Vector{Float32}
    # PTBAA(IP) that CRATET DENSE's PTBAL leaves (dense.f:280 → ptbal.f XBALT): per point, live + every inventory-dead
    # record at its READ DBH and FINT/FINTM-inflated PROB. The LSTART CROWN (ak/crown.f BAPLT → QMDPLT) reads it.
    cratet_ptbaa::Vector{Float32}
    # PTBALT(I) of the LIVE records from that same PTBAL walk (cratet.f:150-157 IND = IND1; RDPSRT(.FALSE.), dead
    # interleaved) — the PBAL the AK LSTART calibration DGF reads (no DENSE between it and dgdriv.f).
    cratet_live_ptbal::Vector{Float32}
    # WK3 of the LIVE records after that CRATET DENSE: the BACKDATED diameter when LBKDEN (dense.f:70-128), else DBH.
    # cr/badist.f:45-49 reads it (`IF(LSTART) TDBH=WK3(I)`) for the LSTART CROWN's BA-above-class BAU.
    cratet_wk3::Vector{Float32}
    # The CURRENT-stand RMSQD the calibration's aspen DGFASP reads (#191/#195; ≥0 only while DGSCOR calibration /
    # the :770 dub DGF run, −1 otherwise ⇒ dgf! uses stand_qmd). Per stand: it was a process-global Ref
    # (_TT_CUR_RMSQD), so under TIERED_THREADS>1 one stand's calibration leaked its RMSQD into another stand's growth
    # dgf! (non-deterministic aspen DG — 474187636489998 econ flipped between runs).
    cur_rmsqd::Float32
    # Species that had records at the PREVIOUS cycle's DGDRIV: dgdriv.f:186-205 `IF(I1.EQ.0) GO TO 50` precedes the COR/HCOR
    # attenuation, so COR is advanced (for the NEXT cycle's DGF) only for species present in that cycle. A species absent for
    # a cycle keeps the COR it had; when it reappears (sprouts, regen) DGF uses that stale value, not the elapsed-time curve.
    dg_cor_present::Vector{Bool}
    # BC V2 (LV2ATV) SEI recalibration resolved by BECSET once per stand (bc_v2_bec!, canada/bc/becset.f): LLTDGOK,
    # DGCON2 and V2SEICOR = EXP(DGCON2) per species (dgf.f:2051-2058), JBECY (LTHGMOD/MORTMOD index) and ITYPE.
    bc_bec_done::Bool
    bc_lltdgok::Vector{Bool}
    bc_dgcon2::Vector{Float32}
    bc_v2seicor::Vector{Float32}
    bc_jbecy::Int
    bc_itype::Int
    # FVS_CalibStats 'SM' rows (regent.f label 80 → DBSCALIB(2)): NUMCAL = N small-tree HTG calibration records per
    # species with trees, CORTEM = CORNEW after the FVS27 trap (1 when not computed). Row when CORTEM≠1 or N≥FNMIN.
    cal_sm_n::Vector{Int32}
    cal_sm_cortem::Vector{Float32}
    # IREF (lnkchn.f:28-32): the species in order of their first live record at LSTART — DBSCALIB writes the
    # FVS_CalibStats rows in this order (DO K=1,MAXSP over IREFI), for both the 'LG' and the 'SM' rows.
    cal_sp_order::Vector{Int32}
    # BC V3 DGF's local DDS, SAVEd across calls (-fno-automatic): an EP/OH record outside IDF/ICH reads it unassigned
    # (canada/bc/dgf.f:1950-1964), i.e. the previous record's WK2 — or, first in a call, the last call's.
    bc_dgf_dds::Float32
    # BC COMMON that nothing resets between the stands of a run (carried by run_keyfile): the ZNKONST row whose slopes
    # DGCONS last loaded into /DGCOEFFS/ DGLD1…DGDSQ1,DGCCF1 per species (dgf.f:2207-2214; a species DGCONS skips at
    # :2191 GOTO 11 keeps them), and the ST_COEF row whose STG%SD REGENT's DO 30 reads for an unfit species (regent.f:1547,
    # loaded at :2093-2106 only for a fit one). 0 = never loaded (the zero static init of a fresh process).
    bc_dg_ip::Vector{Int32}
    bc_stg_ip::Vector{Int32}
    # CR/TT/UT stagnation (cr|tt|ut/dgf.f DSTAG): ISTAGF per species from SDIMAX field 7 (vbase/initre.f:2968-2995, 0 by
    # grinit), and DSTAG, the COMMON multiplier every DGF call recomputes and HTGF reads (1 by grinit).
    istagf::Vector{Int32}
    dstag::Float32
end
Calibration() = Calibration(ones(Float32,MAXSP), ones(Float32,MAXSP),
    zeros(Float32,MAXSP), zeros(Float32,MAXSP), zeros(Float32,MAXSP),
    zeros(Float32,MAXSP), zeros(Float32,MAXSP), zeros(Float32,MAXSP),
    zeros(Float32,MAXSP), zeros(Float32,MAXSP), zeros(Float32,MAXSP),
    zeros(Float32,MAXSP), zeros(Float32,MAXSP),
    zeros(Float32,MAXSP), ones(Int32,MAXSP), 0f0, Float32[],   # ht_dbh_aa=0, iabflg=1, calib_dbh empty
    zeros(Float32,MAXSP), zeros(Float32,MAXSP), zeros(Float32,MAXSP),  # dg_dsq, dg_ccf (EM), sm_const (BM)
    ones(Float32, 3, 18),                                            # organon_acalib (OC) — default all-1.0
    Int32[], Float32[], Float32[], Float32[], false,                 # OP ORGANON per-tree stash (empty until diameter_growth!)
    [Float32[], Float32[], Float32[], Float32[]],                    # organon_com (/ORGANON/ DGRO/HGRO/CR2/MORTEXP)
    zeros(Float32, 6),                                               # organon_stor (ORGANON STOR)
    zeros(Float32, 14),                                              # organon_thin (YST/BART/BABT/OLDBA/last cycle)
    Float32[],                                                       # organon_rvars (RVARS 1-5)
    Int32[], Int32[],                                                # oc_ht0 (HT bits), oc_cr0 (ICR) at cycle start
    Float32[],                                                       # oc_dbh0 (OC start-of-cycle DBH)
    Int32(-1),                                                       # oc_cr0_cycle
    Int32[], Float32[], Bool[],                                      # oc_nh0, oc_crnew, oc_direct (FFERT redo)
    false, Int8(0),                                                  # oc_pre, oc_pest
    zeros(Int32,MAXSP), zeros(Float32,MAXSP), zeros(Float32,MAXSP),  # cal_ntree, cal_stdrat, cal_wci (CalibStats)
    zeros(Float32,MAXSP),                                            # cal_cortem (CalibStats ScaleFactor)
    Float32[], Float32[],                                            # dub_wk2, dub_wk3 (BM DO 220 dub stash)
    Float32[],                                                       # cratet_ht_in (BM pre-dub HT snapshot)
    Float32[],                                                       # cratet_htg_in (as-read HTG for the LSTART CROWN)
    0f0,                                                             # cratet_relden (BM CRATET DENSE RELDEN)
    0f0, 0f0, 0f0, Float32[], Float32[],                             # cratet_ba/avh/reldm1/pccf/pct (EM REGCAL)
    0f0,                                                             # cratet_rmsqd (IE calibration DGFASP)
    0f0,                                                             # cratet_oldba (BC dead-record crown dub)
    Int32[],                                                         # input_seq (record read order, cycle-0 only)
    Float32[], Float32[], Float32[],                                 # notre_dead_prob, cratet_dead_pct/ptbal (cycle-0 dead TreeList rows)
    Float32[],                                                       # cratet_ptbaa (CRATET PTBAL point BA)
    Float32[],                                                       # cratet_live_ptbal (CRATET PTBAL, live records)
    Float32[],                                                       # cratet_wk3 (CRATET DENSE live WK3)
    -1f0,                                                            # cur_rmsqd (calibration-time RMSQD stash)
    fill(false, MAXSP),                                              # dg_cor_present (species present at the previous DGDRIV)
    false, fill(false, MAXSP), zeros(Float32, MAXSP), ones(Float32, MAXSP), 0, 4,   # BC V2 SEI (bc_v2_bec!)
    zeros(Int32, MAXSP), ones(Float32, MAXSP),                        # cal_sm_n, cal_sm_cortem (SM CalibStats)
    Int32[],                                                          # cal_sp_order (IREF order)
    0f0,                                                              # bc_dgf_dds (BC DGF SAVEd DDS)
    zeros(Int32, MAXSP), zeros(Int32, MAXSP),                         # bc_dg_ip, bc_stg_ip (BC cross-stand COMMON)
    zeros(Int32, MAXSP), 1f0)                                         # istagf, dstag (CR/TT/UT stagnation)

# ---------------------------------------------------------------------------
# Density — COMMON /PDEN/ : stand density / SDI scratch (C4). Minimal for now.
# ---------------------------------------------------------------------------
mutable struct Density
    sdi_sum::Float32
    point_ba::Vector{Float32}    # per-point basal area (PTBAA), indexed by subplot
    point_bal::Vector{Float32}   # per-tree BA in larger trees on its point (PTBALT)
    point_ccf::Vector{Float32}   # per-point crown competition factor (PCCF), indexed by subplot (dense.f:210)
    point_tpa::Vector{Float32}   # per-point trees-per-acre (PTPA), indexed by subplot           (dense.f:211)
    mort_slope::Float32          # Pretzsch self-thinning line slope             (SLPMRT)
    mort_intercept::Float32      # Pretzsch self-thinning line intercept         (CEPMRT)
    tpa_mort::Float32            # last cycle's surviving over-threshold TPA      (TPAMRT)
    mort_ibasp::Int32            # ON only: persisted index of the species with the most BA (IBASP,
                                 # canada/on/morts.f) — resets the ON self-thinning line when the
                                 # dominant species changes. Default 0 (inert for all other variants).
    # PTBALT of the last DENSE, by SLOT, saved when the .sum driver's CUTS-entry TREDEL compacts the list ahead of
    # grow_cycle! (see `cuts_entry_tredel!`): FVS's TREMOV does not move PTBALT and no DENSE follows a removal-free CUTS
    # (grincr.f:305-312 DENSE only when ONTREM(7)>0), so the cycle's DGDRIV/MORTS read the old value of each SLOT.
    ptbal_stale::Vector{Float32}
    ptbal_stale_n::Int           # 0 = none saved
    # CUTS re-sorted IND this cycle (cuts.f:301-302 / :1839-1840 `RDPSRT(ITRN,DBH,IND,.TRUE.)` after a TREDEL that deleted
    # records): the first cycle's DENSEs then no longer read CRATET's IND (bm_cratet_ind!). Cleared by grow_cycle!.
    ind_resorted::Bool
    # The inventory had dead records (IREC2 < MAXTP1 in CRATET): its IND ended on the identity RDPSRT(.TRUE.), and the first
    # cycle still reads that IND after fvs.f:352 has purged them (purge_inventory_dead!, bm_cratet_ind!).
    inv_dead::Bool
    # IND at MORTS, for MSBMRT (_msbmrt!): the last sort before REGENT moved the DBH of the trees below 4.5 ft. Set by grow_cycle! every cycle, empty when MSBMRT
    # cannot run.
    morts_ind::Vector{Int32}
    # PCT of the same last DENSE, by record after that TREDEL (tremov.f moves PCT with its record)
    pct_stale::Vector{Float32}
    # BA, AVH, RMSQD, RELDEN, TPROB and, one point after the other, PTBAA, PCCF, PTPA of the same last DENSE (empty = none saved)
    dense_stale::Vector{Float32}
    tprob::Float32               # trees per acre as the last DENSE summed them (TPROB)
    # SDIAC and ATSDIX as GRINCR stores them after CUTS (grincr.f:332-333), TPROB as DENSE left it by then, and the cycle they
    # belong to (-1 = none yet). The FFE's FMSSTAGE reads them all cycle long, so a fire that kills trees does not change them.
    sdiac::Float32
    atsdix::Float32
    tprobac::Float32
    sdi_cycle::Int32
    btsdix::Float32              # BTSDIX of the last GRINCR (structure_class; 0 = none yet)
end
Density(maxtre::Int = MAXTRE) = Density(0.0f0, zeros(Float32, MAXPLT), zeros(Float32, maxtre),
                    zeros(Float32, MAXPLT), zeros(Float32, MAXPLT), 0.0f0, 0.0f0, 0.0f0, Int32(0),
                    zeros(Float32, maxtre), 0, false, false, Int32[], Float32[], Float32[], 0.0f0, 0.0f0, 0.0f0, 0.0f0, Int32(-1), 0.0f0)

# ---------------------------------------------------------------------------
# OutputState — COMMON /OUTCOM/ + /SUMTAB/ : summary table & output controls
# ---------------------------------------------------------------------------
mutable struct OutputState
    summary::Matrix{Float32}     # per-cycle summary rows (MAXCY1, ncols)
end
OutputState() = OutputState(zeros(Float32, MAXCY1, 22))

# ---------------------------------------------------------------------------
# Scratch — COMMON /WORKCM/ + per-tree work columns (WK1..WK15, sort indices).
# Preallocated so the hotpath never allocates (requirement #3).
# ---------------------------------------------------------------------------
mutable struct Scratch
    wk::Matrix{Float32}          # 15 per-tree work columns (15, MAXTRE)  (WK1..WK15)
    idx::Vector{Int32}           # sort index                            (IND)
    idx1::Vector{Int32}          #                                       (IND1)
    idx2::Vector{Int32}          #                                       (IND2)
    # Per-cycle mortality work buffers (VARMRT) — preallocated to MAXTRE and reused each cycle (sliced to
    # the live count), so the hot mortality path allocates nothing. `killed` is zeroed per call, `efftr`
    # is fully rewritten, `temwk2` is written-before-read per index, so reuse is value-safe.
    mort_killed::Vector{Float32}
    mort_efftr::Vector{Float32}
    mort_temwk2::Vector{Float32}
    # Per-species Weibull crown-parameter caches for crown_ratio_update! (SN crown.f) — computed once per
    # species per call, read per tree. Preallocated to MAXSP + reused; `crown_seen` is fill!(false)-reset each
    # call (the compute gate), so the values are value-safe and the per-cycle crown path allocates nothing.
    crown_aw::Vector{Float32}
    crown_bw::Vector{Float32}
    crown_cw::Vector{Float32}
    crown_seen::Vector{Bool}
    # Descending-DBH sort permutation for the once-per-cycle stand-stat passes (stand_top_height /
    # point_basal_area! / stand_pct!). They run sequentially (never nested) ⇒ one shared buffer is
    # value-safe; `sortperm!` (same default alg as `sortperm`) reproduces the identical permutation ⇒ bit-exact.
    stat_idx::Vector{Int32}
    # FORTYP per-group stocking accumulator (stkval.f) — 210 FIA groups, filled fresh (fill!(0)) each
    # compute_forest_type! (once per cycle); reused instead of a per-cycle `zeros(210)`.
    stkval_s::Vector{Float32}
    # R9 Clark volume (NE/CS/LS) per-tree reused buffers — the vol[15] result (fill!(0) each call) and the
    # R9LOGS log-length buffer (written-before-read), threaded into r9clark_cubic from compute_volumes_ne!'s
    # hot loop so the per-cycle R9 volume path allocates nothing. (Non-hot callers — snag/mortality — pass
    # `nothing` and allocate, staying bit-exact and unchanged.)
    r9_vol::Vector{Float32}
    r9_logbuf::Vector{Float32}
    r9_hts::Vector{Float32}
    # IND1 (SPESRT) walk order for the once-per-call stand-statistic sums that FVS accumulates in IND1 order
    # (DENSE BA/RMSQD/PCCF, SDICAL, SDICLS, SDICHK, CCCLS) — `_ind1_order` fills it and returns a view. The
    # callers never nest, so one shared buffer is value-safe; `sdi_baxsp` is SDICAL's per-species BAXSP.
    ind1_buf::Vector{Int32}
    sdi_baxsp::Vector{Float32}
    # ON VOLS (canada/on/vols.f:127-133): each record's start-of-cycle DBH, written by the UPDATE loop and read by the
    # compute_volumes_on! that immediately follows it — a top-killed record's VOLS diameter is D + DG/BRATIO(D, NORMHT),
    # not the DBH UPDATE grew with BRATIO(D, HT). 0 = no update this call (LSTART, or any other VOLS call).
    vol_dstart::Vector{Float32}
    # NE /TWIGCOM/ EBAU(50): the BAL-by-DBH-class array BADIST fills inside DGF (ne/dgf.f:109, its only caller) and
    # that BALMOD reads until the next DGF — so the end-of-cycle REGENT(LESTB) sees THIS cycle's DGF basis.
    ne_ebau::Vector{Float32}
    # vwc|op|ak/morts.f WKII(MAXTRE): the over-density PASS loop's per-record kill (sdi_pass_loop!).
    mort_wkii::Vector{Float32}
    # legacy_vol.jl: what a western VOLS kernel handed CFTOPK for a top-killed record — VMAX (the NATCRS total cubic
    # before the trim), BARK and the NORMHT-based H — so a BFVOL board volume (METHB ≠ 6/9) can take its BFTOPK with
    # BFMAX = VMAX (fvsvol.f:504). Cleared per VOLS call only when a stand uses a legacy method (lv_any).
    lv_vmax::Vector{Float32}
    lv_bark::Vector{Float32}
    lv_h::Vector{Float32}
    # UPDATE/VOLS WK5 and WK6 (update_accmort_wk), sized to the live count per call; the PTPA `_fresh_point_ccf` discards.
    accm_wk5::Vector{Float32}
    accm_wk6::Vector{Float32}
    pt_tpa_tmp::Vector{Float32}
end
Scratch(mt::Int = MAXTRE) = Scratch(zeros(Float32,15,mt), zeros(Int32,mt), zeros(Int32,mt), zeros(Int32,mt),
                    zeros(Float32,mt), zeros(Float32,mt), zeros(Float32,mt),
                    zeros(Float32,MAXSP), zeros(Float32,MAXSP), zeros(Float32,MAXSP), falses(MAXSP),
                    zeros(Int32,mt), zeros(Float32,210), zeros(Float32,15), zeros(Float32,40), zeros(Float32,3),
                    zeros(Int32,mt), zeros(Float32,MAXSP), zeros(Float32,mt), zeros(Float32,50), zeros(Float32,mt),
                    zeros(Float32,mt), zeros(Float32,mt), zeros(Float32,mt),
                    zeros(Float32,mt), zeros(Float32,mt), Float32[])

# ---------------------------------------------------------------------------
# Extension states — allocated lazily only when the extension is active.
# Filled out in their own chunks (fire C7, econ C8, establishment C4).
# ---------------------------------------------------------------------------
# ADDTREES (esin.f opt 28 → estb/esaddt.f, activity 432): the external-regeneration-model
# bridge. Each ADDTREES card schedules one activity 432; when it fires (ESADDT, at the ESNUTR
# establishment seam) FVS writes a `.es1` stand summary, runs SYSTEM(CMDLN), then reads back a
# `.es2` activity block (OPRDAT) and OPADD-schedules those activities (431=PLANT/NATURAL → the
# already-validated regen path). Only IMET==1 (run external program) is a portable path.
mutable struct AddTreesActivity
    idt::Int32       # field 1: activity date/cycle (IDT) — the cycle the 432 bridge fires in
    iyr1::Int32      # field 2: planting-year offset (added to KDT → IPYR written into the .es1)
    cmdln::String    # field-3==1 (IMET): the external command line read from the NEXT keyfile card
    fired::Bool      # OPDONE — already executed (idempotent per cycle)
end

"""
    RegenRpt

One ESTAB call's regeneration-summary accumulators (estb/estab.f, strp/estab.f, ls/estab.f, metric/strp/estab.f,
ak/estab.f — all zeroed at ESTAB entry): TOTTPA/BESTPA/PASTPA (all/best/small trees per species), SUMPX/SUMPI
(ESGENT's PROB·HT and PROB over the IMC=1 new records), TTOTTP/TCROP1/TCROP2, SUMPRB (Σ PROB1 per plot, estb/AK),
SUMPRE(1:5) (plots per site prep + total) and IHABT(1:16) (plots per habitat group), and what the report section
needs to emit its DBSSITEPREP/DBSPLOTHAB/DBSTALLY rows (`family` = :estb, :ak, :strp, :metric).
"""
mutable struct RegenRpt
    family::Symbol
    kdt::Int
    ntally::Int                 # 99 = an ingrowth call (INGRO=1)
    idup::Int
    dupnpt::Float32
    tottpa::Vector{Float32}
    bestpa::Vector{Float32}
    pastpa::Vector{Float32}
    sumpx::Vector{Float32}
    sumpi::Vector{Float32}
    ttottp::Float32
    tcrop1::Float32
    tcrop2::Float32
    sumprb::Float32
    sumpre::Vector{Float32}
    ihabt::Vector{Int}
    zharv::Float32
    zmech::Float32
    zburn::Float32
    # estb/AK: the per-plot bookings (plot NCOUNT, phase, species, TPA, best) replayed in estab.f's plot order — per plot
    # the excess trees (phase 1, DO 228 :1356), the PLANT/NATURAL trees (2, DO 35 :1376) and the naturals (3, DO 215
    # :1456; `best` = NOTE=1) — because jl books the tally's plots before establish! books the keyword trees.
    ev::Vector{Tuple{Int,Int,Int,Float32,Bool}}
end
RegenRpt(family::Symbol, kdt::Integer, ntally::Integer, idup::Integer, dupnpt::Real, nsp::Integer) =
    RegenRpt(family, Int(kdt), Int(ntally), Int(idup), Float32(dupnpt), zeros(Float32, nsp), zeros(Float32, nsp), zeros(Float32, nsp),
             zeros(Float32, nsp), zeros(Float32, nsp), 0f0, 0f0, 0f0, 0f0, zeros(Float32, 5), zeros(Int, 16),
             0f0, 0f0, 0f0, Tuple{Int,Int,Int,Float32,Bool}[])

"Pre-ESCPRS copy of the tree fields DENSE reads (record-indexed) plus its IND1 order — see Establishment.dense_snap."
struct EstabDenseSnap
    order::Vector{Int32}
    dbh::Vector{Float32}
    tpa::Vector{Float32}
    plot_id::Vector{Int32}
    species::Vector{Int32}
    ba::Float32                 # establish!'s stand_ba / stand_top_height / stand_qmd (BA, AVH, RMSQD of DENSE)
    avh::Float32
    qmd::Float32
    ebau::Vector{Float32}       # NE BADIST EBAU (ne/dgf.f) — empty for other variants
    ptba::Vector{Float32}       # OP per-point BA PTBAA — empty for other variants
end

const ESETPR_NONE = (zmech = 0f0, zburn = 0f0, pmech = 0f0, pburn = 0f0, ialn2 = 0, ialn3 = 0)

"""
The plot site data of the establishment COMMON (/ESHAP/ PSLO, PASP, IPHAB, IPHYS, IPPREP, IPTIDS, NPTIDS, IPINFO and the
/ESHAP2/ NSID list ESPLT1 hands to ESPLT2). Before `esplt2!` the arrays hold what ESPLT1 / the PLOTINFO keyword stored, by input
plot; after it the decoded values by inventory point, read through NNID = IPTIDS(NN). `esinit.f` resets only NPTIDS, IPINFO, LOAD
and NSTK, so a slot this stand did not write keeps the previous stand's value: it is `ESHAP_UNSET*` until `esplt2!`, which takes it
from `carry_eshap!`'s copy (0 for the first stand). Code: src/engine/plotdata.jl.
"""
mutable struct EshapPlots
    ipinfo::Int32               # 0 no plot data, 1 PLOTINFO, 2 tree records, 3 some plots without PLOTINFO, 4 all nonstockable
    nptids::Int32
    iptids::Vector{Int32}
    pslo::Vector{Float32}
    pasp::Vector{Float32}
    iphab::Vector{Int32}
    iphys::Vector{Int32}
    ipprep::Vector{Int32}       # also ESTAB's per-plot site preps (LOAD compression, ESPREP sampling), as in FVS
    nsid::Vector{Int32}         # NSID(1:NSTK): nonstockable plot ids PLOTINFO has no card for (esplt1.f:89-90)
    decoded::Bool               # ESPLT2 has run
end
const ESHAP_UNSETF = NaN32
const ESHAP_UNSET = typemin(Int32)
EshapPlots() = EshapPlots(Int32(0), Int32(0), zeros(Int32, MAXPLT), fill(ESHAP_UNSETF, MAXPLT), fill(ESHAP_UNSETF, MAXPLT),
                          fill(ESHAP_UNSET, MAXPLT), fill(ESHAP_UNSET, MAXPLT), fill(ESHAP_UNSET, MAXPLT), Int32[], false)

"One plot group's ESSUBH inputs (estab.f:475-493): BAA=BAAA(NNID) in [1,400], XCOS, XSIN, SLO, IHTSER=MYHTS(IHAB), IPHY."
const EsPointInputs = @NamedTuple{baa::Float32, xcos::Float32, xsin::Float32, slo::Float32, ihtser::Int, iphy::Int}

mutable struct Establishment
    active::Bool
    idsdat::Int32       # date of disturbance (ESTAB keyword); -9999 = unset (ESNUTR defaults it)
    ntally::Int32       # regen-tally counter (NTALLY)
    es_seed::Float32    # persisted ESDRAW establishment reseed value (estab.f ESDRAW, SAVEd across tallies)
    years_done::Set{Int32}  # scheduled-PLANT/NATURAL (establish!) years already applied (idempotent ESNUTR)
    # SEPARATE AUTOES idempotency set. FVS estab.f produces the automatic natural tally (DO 99, indices 1..ITPP)
    # and the scheduled planted-tree append (ITPP+1..ITPP+ITODO) in the SAME call with NO cross-gate — PLANT leaves
    # LAUTAL/LINGRW TRUE (esin.f:1205; only NATURAL zeroes them at :1300). Sharing one `years_done` between
    # establish! (PLANT/NATURAL scheduled handler) and ie_autoes_establish! (automatic AUTOES tally) let a PLANT
    # cycle stamp the year and SUPPRESS the entire natural-regen cohort — the plant-regime ~½-ingrowth bug.
    autoes_years_done::Set{Int32}  # AUTOES automatic-tally years already applied (ie_autoes_establish! re-entry guard)
    # AUTOES automatic-tally controls (esinit.f:50-64 defaults; western/IE auto-establishment). LAUTAL fires a
    # regen tally when a thinning removes ≥THRES of the stand; LINGRW adds periodic ingrowth. NOAUTOES clears both.
    lautal::Bool        # LAUTAL — automatic tallies after thinnings (default TRUE)
    lingrw::Bool        # LINGRW — automatic ingrowth (default TRUE)
    thres1::Float32     # THRES1 — lower removal fraction for a single AUTOES tally (default 0.10)
    thres2::Float32     # THRES2 — upper removal fraction for a full AUTOES tally sequence (default 0.30)
    last_xtes::Float32  # removal fraction (max TPA/cuft) from the most recent within-cycle thin (cuts! stashes
                        # it; ie_autoes_establish! consumes+resets it). Drives the LAUTAL removal trigger.
    esb_shift::Float32  # AUTOES inventory-calibration logit shift ESB-ESB1 (estab.f:319-326,579), computed once
                        # at the first inventory-year tally, reused by its continuation. NaN = not yet computed.
    es_stream::Float32  # AUTOES ESRANN stream state (ESS0) for the NEXT disturbance seed draw; a new NTALLY==1
                        # tally draws seed0=ESRANN(es_stream) then advances es_stream to the post-tally ESAVE_50.
                        # 0 = fresh (start at ESSS=55329). Continuations reuse `es_seed` (this tally's seed0).
    es_nstore::Vector{Int32}    # per-plot stocked tree count (NSTORE, estab.f:685) from the prior tally in this
                                # disturbance sequence; a continuation books only the increment ITPP-NSTORE.
    es_pnn::Vector{Float32}     # per-plot prior PROB1 (PNN, estab.f:953); old trees get the increment PROB1-PNN.
    es_ipprep::Vector{Int32}    # per-plot site-prep IPPREP (estab.f DO 10) sampled at NTALLY=1; PERSISTED and
                                # REUSED by continuation tallies (estab.f:341 IF(NTALLY.NE.1) GO TO 242 skips the
                                # re-sample), so the per-plot per-IPREP SPRE stocking term carries into cycle-2+.
    stoadj::Float32             # STOCKADJ keyword (esnutr.f IACTK 440 STOADJ): multiplier on the establishment
                                # stocking probability PROB1 = logistic(PN+ESB-ESB1)·STOADJ (estab.f:579). Default
                                # 1.0 (inert); NATURAL implies STOADJ=0.0 (esin.f:1230). Set inside the ESTAB packet.
    spec_mult::Dict{Int32,Float32}  # SPECMULT keyword (esin.f opt 7 → esnutr.f IACTK 95 XESMLT(ISP)): per-species
                                # establishment-occupancy multiplier, occ = OCURHT·XESMLT·OCURNF (estab.f). Default
                                # lookup 1.0 (empty = inert). Set inside the ESTAB packet; 0/group/single species.
    ht_adj::Dict{Int32,Float32} # HTADJ keyword (esin.f opt 15 → esnutr.f IACTK 442 HTADJ(ISP)): per-species height
                                # adjustment added to established-tree height before the XMIN/HHTMAX clamps
                                # (estab.f:932/1033/1036). Default lookup 0.0 (empty = inert).
    minrep::Int32               # MINPLOTS keyword (esin.f opt 20 → MINREP): minimum plot-replication target
                                # (esinit.f:58 default 50; esin.f:587-588 IF(MINREP<20) MINREP=20). Drives the
                                # estab.f:199-207 IDUP loop → DUPNPT = NPTIDS·ceil(MINREP/NPTIDS), so it sets the
                                # number of establishment plots looped ⇒ the ESRANN draw-stream length (measured
                                # model-affecting: MINPLOTS 100 shifts the under-stocked-IE tally-2 seed 61997→31334).
    pasmax::Float32             # PASSALL keyword (esin.f opt 18 → CONFID → estab.f:171 PASMAX): the MAXIMUM number
                                # of EXCESS regeneration trees passed per plot per species (esinit.f:50 default
                                # CONFID=5.0; esin.f:557 IF(CONFID<1) CONFID=1). Caps the post-draw excess-tree
                                # PROB at estab.f:1318-1321 XCSMAX=min(EXCESS/BRKUP, PASMAX/BRKUP) — deterministic,
                                # no RNG effect. NOTE (estab.f:249): the AUTOES ingrowth path (NTALLY==99) OVERRIDES
                                # PASMAX=15.0 regardless of this value, so PASSALL bites only the dated/regular tally
                                # path (NTALLY 1,2,…). MEASURED model-affecting on the live oracle (see es_pasmax_xcsmax).
    addtrees::Vector{AddTreesActivity}  # ADDTREES (esin.f opt 28): scheduled external-regen bridge activities
    # ESB1's BAAOLD, frozen at stand setup (base/fvs.f:201 CALL ESFLTR, BEFORE any growth). esfltr.f accumulates,
    # once at inventory, the per-point OVERSTORY (D≥REGNBK) basal area BAAINV(NNID) — the BAAOLD fed to ESB1 =
    # ESTOCK(BAAOLD). ESFLTR runs only at setup, never re-called after a harvest, so a disturbance-triggered first
    # regen tally (post-thin) still predicts the INVENTORY stocking from the INVENTORY BA, not the thinned BA. jl
    # formerly read the CURRENT (post-thin) per-point BA when it lazily computed ESB1 at the first firing tally —
    # correct only when that tally is cycle-1 & un-thinned; for a stand whose first AUTOES tally fires AFTER a
    # cycle-2 thin, jl used the post-thin BA (e.g. 40 vs inventory-overstory 133) ⇒ ESB1 wrong-signed ⇒ PROB1 0.18
    # vs 0.87 ⇒ the post-thin re-stocking cohort under- (or over-) produced ~10× (the D1 count-partition bug).
    # (ESB's small-tree TPACRE, by contrast, IS the current tally-time value — estab.f:301-322 — so it stays live.)
    # NaN = not snapshotted.
    inv_baaold::Float32         # ESFLTR BAAINV(1): inventory per-point OVERSTORY (D≥REGNBK) BA (ESB1 BAAOLD)
    inadv::Bool                 # INADV — "advance component of the inventory is invalid" (estab.f). Set TRUE by
                                # EZCRUISE (esinit.f:79 ESEZCR, auto-invoked by initre.f:280 when a stand has < 1
                                # projectable tree record at inventory, i.e. a BARE plot). PERSISTS for the whole
                                # run (getstd/putstd INTS(33)). When TRUE, estab.f SKIPS the ESB inventory-stocking
                                # calibration in EVERY cycle (estab.f:319/511 IF(INADV.EQ.1.OR.NTALLY.NE.1)) — so a
                                # bare-origin ingrowth tally uses PROB1 = logistic(PN) with NO ESB-ESB1 shift.
    inv_point_baaold::Vector{Float32}  # ESFLTR BAAINV(NNID) for ALL stockable inventory points 1..NPTIDS — the
                                # PER-POINT frozen inventory OVERSTORY (D≥REGNBK) BA. inv_baaold above is just its
                                # element [1]. Needed because ESB1(NCOUNT)=ESTOCK(BAAINV(NNID)) is computed PER
                                # POINT in estab.f (inside the per-plot loop), so the actual-vs-predicted stocking
                                # correction ESB−ESB1(NCOUNT) is per-point. Empty = not snapshotted (non-IE).
    esb_shift_pt::Vector{Float32}  # PER-INVENTORY-POINT stocking shift ESB−ESB1(NNID), frozen at the calibrating
                                # tally (INADV=0, first tally). The ingrowth per-point PROB1 uses this instead of the
                                # scalar esb_shift (=element[1]). Empty ⇒ ie_autoes_run falls back to the scalar.
    # BURNPREP(491)/MECHPREP(493) activity status (IACT(,4)): schedule index ⇒ year accomplished (>0) or −1 deleted;
    # absent = pending. Set where FVS's ESTAB does it — ESETPR on the first tally (esetpr.f OPDON2) and the
    # NTALLY>1 cancel (estab.f OPFIND/OPDEL1). Read by ECON MECHCST/BURNCST (eccalc.f OPSTUS/OPGET3).
    prep_status::Dict{Int,Int32}
    prep_years_done::Set{Int32}   # cycle years whose ESTAB site-prep bookkeeping already ran (idempotent ESNUTR)
    # bookkeeping-only replica of the ESNUTR tally state for the non-AUTOES variants (esnutr.f NTALLY/IDSDAT/LONE +
    # the TALLY/TALLYONE/TALLYTWO activity statuses) — decides WHEN ESTAB runs and with which NTALLY; never read by
    # the establishment model itself.
    prep_ntally::Int32
    prep_idsdat::Int32            # -99999 = not yet initialised from the ESTAB keyword's IDSDAT
    tally_status::Dict{Int,Int32} # schedule index of a 427/428/429 ⇒ year done (>0) / −1 deleted
    tally_stale::Int32            # cycle year whose user tally came more than 20 years after its disturbance (esnutr.f GOTO 300: no ESTAB)
    # Per-plot ESRANN stream position for the PLANT/NATURAL trees of THIS cycle's ESTAB call (IE/EM, estb/estab.f).
    # FVS books the keyword trees INSIDE the per-plot loop (DO 322, estab.f:975) right after that plot's ESAVE draw
    # (:967) and before the ESRNSD(ESAVE) reseed (:1075), so plot NCOUNT's planted-height BACHLO draws continue the
    # plot's own stream from the post-ESAVE state. ie_autoes_establish! fills these from the tally's seed chain; the
    # scheduled-regen pass (establish!) reads them. es_plot_year = the cycle year they belong to (-1 = none).
    es_plot_state::Vector{Float64}   # ESS0 immediately after plot NCOUNT's ESAVE draw
    es_plot_emsqr::Vector{Float32}   # plot NCOUNT's EMSQR (estab.f:646-650), fed to ESSUBH for no-height PLANT
    es_plot_year::Int32
    # The AUTOES natural records booked THIS cycle (first index + their plot NCOUNT, in booking order). FVS books
    # every record inside the per-plot loop — plot k's best (estab.f:1255) → excess (:1344) → PLANT/NATURAL (:1436)
    # before plot k+1 — so establish! interleaves its planted records with these to reproduce the storage order
    # that the REGENT(LESTB) crown-dub draw (regent.f:301) and the SPESRT species-major order both follow.
    es_aut_first::Int32
    es_aut_plot::Vector{Int32}
    es_plot_dil::Vector{Float32}    # DILATE=FIRST(2,sp) each PLANT/NATURAL tree read (plot-major, es_plot_nph per plot)
    es_plot_nph::Int32
    kdtold::Int32                   # KDTOLD (ESHAP): KDT of the previous ESTAB call (estab.f:1654; esinit.f:59 −99)
    es_plot_note::Vector{Int}       # NBEST NOTE of each PLANT/NATURAL tree (plot-major like es_plot_dil) → IMC (estab.f:1385-1386)
    es_plot_itpp::Vector{Int32}     # each plot NCOUNT's natural ITPP (estab.f:679-682) on the stocked tally — the AGEPL
                                    # cross-index of the DO 322 PLANT ABIRTH (estab.f:990/1064/1414); empty ⇒ ITPP=0
    es_xstore::Vector{Float32}      # XSTORE(NCOUNT) (ESHAP2): the ESTPP draw stored on a fresh stocked tally (estab.f:676)
                                    # and re-read by every later call (:677); empty ⇒ the zero-initialised COMMON
    esb_shift_ptip::Matrix{Float32}  # ESB − ESB1(NNID, IPREP) per inventory point × site prep (npt×4: IPREP 4 = ROAD). estab.f:510-545
                                # computes ESB1(NCOUNT) inside the per-plot loop with THAT plot's IPREP (and prep-specific
                                # TIME), so the SPRE(IPREP) stocking term cancels in PN(IPREP)+ESB−ESB1(IPREP) on the
                                # fresh AND continuation tallies. Empty ⇒ callers fall back to esb_shift_pt / scalar.
    # estab.f's GENTIM after the last PLANT activity it processed this cycle (:1055-1059 resets it per planting to
    # FINT−DELAY<5 ? 0 : FINT−DELAY−5), and the cycle that set it. estab.f:1504 adds the FINAL GENTIM to every new
    # record's ABIRTH after ESGENT; with no planting that cycle it is :448's FINT−5. IE only (ie_esgent!).
    gentim_post::Float32
    gentim_cyc::Int32
    # strp ESNUTR (TT/UT): the NTALLY of this cycle's ESTAB call as esnutr.f decides it (a new ESTAB/TALLY date ⇒ 1,
    # the ≤19-yr continuation ⇒ NTALLY+1, a lone PLANT/NATURAL ⇒ 1; 0 = no ESTAB call) and the cycle year it is for.
    cyc_ntally::Int32
    cyc_ntally_year::Int32
    # AK (ak/estab.f) full-establishment-model state SAVEd across ESTAB calls (the per-regen-plot ESB1/PNN/PLPROB/
    # NSTORE/PROB1/XSTORE/IPPREP vectors, IFT0, the site-prep dates, the SAVEd locals). `nothing` for other variants.
    ak_state::Any
    # The two halves of the stocking calibration kept separately, because estab.f:579 evaluates
    # 1/(1+EXP(-(PN+ESB-ESB1(NCOUNT)))) LEFT-TO-RIGHT — (PN+ESB)−ESB1 — which rounds differently from PN+(ESB−ESB1)
    # (1-ULP PROB1 ⇒ 1-ULP PROB on the ingrowth records). esb_value=ESB (NaN until the ESB block runs); esb1_*
    # = ESB1 for the scalar (point-1), per-point and per-(point × IPREP) forms that parallel esb_shift/_pt/_ptip.
    esb_value::Float32
    esb1_scalar::Float32
    esb1_pt::Vector{Float32}
    esb1_ptip::Matrix{Float32}
    # LOAD (ESHAP): 1 ⇒ the disturbance tally takes each plot's site prep from the plot data (IPPREP, default 1 = none)
    # instead of sampling ESPREP's default proportions. esplt2.f:274 sets it when plot site data came with the tree
    # records (IPINFO 1-4: every FIA-DB stand with ≥1 tree row); estab.f:167-170 (>20 yr past inventory), :246 (an
    # ingrowth call) and esetpr.f (a MECHPREP/BURNPREP) clear it — permanently (it is never set again).
    load::Bool
    # The ESSUBH inputs of each plot group NN for this cycle's DO 322 PLANT/NATURAL heights (estab.f:473-493, set once per
    # point in the plot loop, NNID=IPTIDS(NN)). Filled by ie_autoes_establish! before the tally; empty ⇒
    # estb_planted_height falls back to the stand values.
    es_pt_hin::Vector{EsPointInputs}
    # ITRNIN (estab.f:156 ITRNIN=ITRN+1): the first record of this cycle's ESTAB call still to be grown by its closing
    # ESGENT (estab.f:1493). A mid-ESTAB ESCPRS (estab.f:1183-1189, strp :562-568, ak :1968-1974) resets it to ITRN+1.
    itrnin::Int32
    # true while a MID-ESTAB ESGENT runs (estab.f:1185 before ESCPRS): the closing DO 230 loop (ABIRTH+=GENTIM, CRWDTH,
    # estab.f:1496-1505 / strp :699-708) runs only after the final ESGENT, over the post-ESCPRS ITRNIN..ITRN.
    esgent_mid::Bool
    # The DENSE-common inputs as gradd.f:192 DENSE saw them, kept when ESNUTR compresses before ESTAB (esnutr.f:391):
    # COMPRS never re-runs DENSE, so ESTAB's BAAA/OVER/BAT (dense.f:179-214) predate the merge. nothing otherwise.
    dense_snap::Union{Nothing,EstabDenseSnap}
    # IND1 as gradd.f:192 DENSE walked it, kept when ESNUTR's ESUCKR→SPESRT (esnutr.f:119-125) re-sorts the species chains
    # before ESTAB (the sprout records are appended after it): ESTAB's BAAA/OVER/BAT predate that SPESRT. Empty otherwise.
    dense_ind1::Vector{Int32}
    # IE-family tally natural records not yet booked: with PLANT/NATURAL due, estb/estab.f books each regen plot's best
    # (DO 33) → excess (DO 228) → PLANT/NATURAL (DO 35) records after that plot's room check (estab.f:1183-1190), so
    # ie_autoes_establish! hands its plot-tagged records to establish!'s plot loop (ie_book_pending!). nothing otherwise.
    es_pending::Any
    # BUDWORM (esin.f option 8): IBWHST(1:2, 1:NBWHST) — the western spruce budworm activity windows [from, to] (≤ 20;
    # esinit.f:49 NBWHST=0 per stand) that ESTIME (estb/estime.f) turns into BWB4/BWAF/SQBWAF for the estb models.
    bw_hist::Vector{NTuple{2,Int32}}
    # (BWB4, BWAF) the DO 322 PLANT/NATURAL ESSUBH (estab.f:1023) reads from /ESWSBW/ — the plot loop's last ESTIME:
    # :795 on a stocked plot, :642 when STOCKADJ<0.0001 jumps past it (whose IEVTYR follows the plot's IPREP) — by IPREP
    # (1 = none/roads, 2 = mech, 3 = burn).
    bw_plant::NTuple{3,NTuple{2,Float32}}
    # /ESHAP/ ZMECH, ZBURN: the site-prep years of the last fresh tally (ESETPR, floored at ZHARV, estab.f:265-268) or
    # ZHARV=KDT+1−SHORTY on an ingrowth tally (:254-255); COMMON, so a continuation keeps them. A plot with IPREP 2|3
    # measures TIME=FLOKDT+1−ZMECH|ZBURN and IEVTYR=IFIX(ZMECH|ZBURN) from them (:512-519, :555-561, :631-637).
    zmech::Float32
    zburn::Float32
    # ESETPR's outputs (esetpr.f: ZMECH/ZBURN = the date of the last pending MECHPREP/BURNPREP in [IDSDAT, KDT], 0 if none;
    # PMECH/PBURN = its PRMS(1)/100; IALN(2|3) = 1 when one was found) for the ESTAB call of cycle year `esetpr_year`.
    esetpr::typeof(ESETPR_NONE)
    esetpr_year::Int32
    # The INVENTORY bare latch: fewer than 1 projectable tree record READ (vbase/initre.f:280-292 IREC1<1 ⇒ ESEZCR
    # INADV=1 AND LSTKNT=1 ⇒ IPTKNT=0). Separate from `inadv`, which the EZCRUISE keyword (esin.f:348-350) also sets
    # on a stand WITH trees — that one only gates the ESB calibration (estab.f:319/511), not IPTKNT (the padded/empty
    # points' PSLO/PASP, ie_autoes_establish!). Reached by esopts ie_ezcruise_d5 (EZCRUISE + a DESIGN-padded point).
    inv_bare::Bool
    # The two terms of the LAUTAL removal fraction cuts! stashes with `last_xtes` (esnutr.f:271-274): ONTREM(7), the TPA
    # this cycle's thin removed, and XCUF = OCVREM(7)/OCVCUR(7). WRD RDRDEL (rd/rdrdel.f:138, RRTREIN, only when it deleted
    # records) refreshes ONTCUR(7) to the post-thin, post-deletion stand before ESNUTR reads XTPA = ONTREM(7)/ONTCUR(7):
    # rd_rdel! re-forms last_xtes from these (MEASURED FVSie_up THINDBH 0.25 + RRTREIN: XTPA 0.3495, not 0.25).
    last_ontrem::Float32
    last_xcuf::Float32
    # The ESTAB call's regeneration-summary accumulators (RegenRpt) between its booking and its report section
    # (estab.f:1509-1600 estb, strp :712-790, ls, metric/strp, ak :2373-2428), which follows the closing ESGENT that
    # accumulates SUMPX/SUMPI. Set only when the DBS REGREPTS tables are requested; nothing otherwise.
    rpt::Any
    eshap::EshapPlots             # the plot site data (ESPLT1 / PLOTINFO / ESPLT2), src/engine/plotdata.jl
end
Establishment() = Establishment(false, Int32(-9999), Int32(0), 0f0, Set{Int32}(), Set{Int32}(),
                                true, true, 0.10f0, 0.30f0, 0f0, NaN32, 0f0, Int32[], Float32[], Int32[], 1f0,
                                Dict{Int32,Float32}(), Dict{Int32,Float32}(), Int32(50),
                                5.0f0, AddTreesActivity[], NaN32, false, Float32[], Float32[],
                                Dict{Int,Int32}(), Set{Int32}(), Int32(0), Int32(-99999), Dict{Int,Int32}(), Int32(-99999),
                                Float64[], Float32[], Int32(-1), Int32(0), Int32[], Float32[], Int32(0), Int32(-99), Int[], Int32[], Float32[],
                                Matrix{Float32}(undef, 0, 0), 0f0, Int32(-1), Int32(0), Int32(-1), nothing,
                                NaN32, NaN32, Float32[], Matrix{Float32}(undef, 0, 0), false,
                                EsPointInputs[], Int32(1), false, nothing, Int32[], nothing,
                                NTuple{2,Int32}[], ((0f0, 0f0), (0f0, 0f0), (0f0, 0f0)), 0f0, 0f0,
                                ESETPR_NONE, Int32(-1), false, 0f0, 0f0, nothing, EshapPlots())

mutable struct DbsState
    enabled::Bool
    db_path::String
    out_db::Any                  # SQLite.DB handle (or nothing); not serialized
    report_flags::Dict{Symbol,Bool}
end
DbsState() = DbsState(false, "FVSOut.db", nothing, Dict{Symbol,Bool}())

"""
Standing-dead (snag) records (FFE FMCOM), structure-of-arrays. Each entry is a cohort of
snags created when trees died: `sp` species, `dbh`, `den_hard`/`den_soft` the densities
(stems/ac) still standing in the hard / soft decay states, `origden` the density at
creation, `year` the year of death. Snags fall and decay each cycle (`update_snags!`).
"""
mutable struct SnagList
    sp::Vector{Int32}
    dbh::Vector{Float32}
    den_hard::Vector{Float32}     # DENIH — initially-hard snags still standing
    den_soft::Vector{Float32}     # DENIS — soft (decayed) snags still standing
    origden::Vector{Float32}      # DEND  — original density at creation
    year::Vector{Int32}           # the FALL-clock start (jl's age-based update_snags! basis); for ordinary
                                  # mortality this is the cycle-START year (tuned so the bit-exact StandDead
                                  # falldown holds), which is NOT FVS's YRDEAD — see `yrdead`.
    yrdead::Vector{Int32}         # the TRUE death year = FVS YRDEAD (input: dead-10yr; fire: fire year; ordinary
                                  # mortality: cycle-END−1, fmkill.f:140 IY(ICYC+1)−1). Used for the hard→soft
                                  # DKTIME classification (snag_summary) + the post-burn window — NOT the fall.
    bolevol::Vector{Float32}      # per-tree death-time MERCH STEM-volume bole biomass, tons (MCF·V2T) — the
                                  # FFE Stand-Dead snag basis (SNVIS·V2T, fmdout.f); 0 = unset
    fallvol::Vector{Float32}      # per-tree TOTAL STEM-volume bole biomass, tons (total-cuft·V2T) — the FALL→
                                  # down-wood basis (FVS CWD1 uses TVOLI=FMSVL2 'D'=TOTAL, fmcwd.f:185), distinct
                                  # from the merch `bolevol` the standing-snag Stand-Dead report uses. 0 ⇒ use bolevol.
    height::Vector{Float32}       # HTDEAD — snag height at death (ft); drives the cone-taper split of a
                                  # fallen bole across CWD size classes (FMCWD/CWD1). 0 = unset (single-class)
    htcur::Vector{Float32}        # HTIH/HTIS — CURRENT snag height (ft), = `height` at creation; only shrinks
                                  # when SNAGBRK sets HTX>0 (FMSNGHT). Drives the recomputed bole then. At
                                  # default (HTX=0) it stays = `height`, so the frozen `bolevol` is used (bit-exact).
    htcur_soft::Vector{Float32}   # HTIS — CURRENT height of the INITIALLY-SOFT pool (ft); `htcur` is HTIH, the hard pool's. fmsnag.f
                                  # advances them separately (FMSNGHT IHRD=1 on HTIH, IHRD=0 on HTIS) and fmsout/fmdout/CWD1/CWD2/
                                  # FMSALV use each pool's own height; they differ only where PSOFT>0 (SNAGPSFT) makes a soft pool.
    pbfris::Vector{Float32}       # PBFRIS/PBFRIH — the post-burn soft/hard fall rates FMSNAG stores per record in the
    pbfrih::Vector{Float32}       # burn year and the year after (fmsnag.f:182-190) and reuses through PBTIME
    softened::Vector{Bool}        # HARD(I) already .FALSE. when ITYPE last changed (`snag_latch_hard!`)
    late::Vector{Bool}            # FMSADD ITYP 4, the ordinary mortality: added after FMSNAG had run for the year YRDEAD (fmkill.f:140-142)
    latch_year::Int32             # the first year FMSNAG ran with the current ITYPE (0 = ITYPE never changed)
end
SnagList() = SnagList(Int32[], Float32[], Float32[], Float32[], Float32[], Int32[], Int32[], Float32[], Float32[], Float32[], Float32[],
                      Float32[], Float32[], Float32[], Bool[], Bool[], Int32(0))

"""
Preallocated, reused work buffers for `book_mortality_snags!`'s FMSADD snag-record binning (fire path only).
Replaces the per-call `Dict`s + growable `Vector`s with dense arrays keyed on the (species, DBH-class 1:19,
HT-class 1:2) tuple space, so the fire mortality path allocates nothing. `minht`/`maxht` index by
`(sp-1)*19 + dbhcl`; `gkey` indexes by `((sp-1)*19 + (dbhcl-1))*2 + htcl` → the class's first-appearance
slot g (0 = unseen), with `gsp/gdbh/ght/gden` the per-class accumulators in first-appearance order. All are
reset (`fill!`) at the top of each call; the i=1:n scan order — hence both the Float32 running-mean
accumulation order and the emission order — is IDENTICAL to the old Dict version (bit-exact).
"""
struct SnagBinScratch
    minht::Vector{Float32}   # [MAXSP*19]  per (sp,dbhcl) min dying-tree height
    maxht::Vector{Float32}   # [MAXSP*19]  per (sp,dbhcl) max dying-tree height
    gkey::Vector{Int32}      # [MAXSP*19*2] class (sp,dbhcl,htcl) → first-appearance slot g (0 = unseen)
    gsp::Vector{Int32}       # [MAXTRE] first-appearance class species
    gdbh::Vector{Float32}    # [MAXTRE] class density-weighted running-mean dbh
    ght::Vector{Float32}     # [MAXTRE] class density-weighted running-mean height
    gden::Vector{Float32}    # [MAXTRE] class total density
end
# class slots ≤ dying records ≤ the largest variant MAXTRE (ON 6000; variant_maxtre)
SnagBinScratch() = SnagBinScratch(Vector{Float32}(undef, MAXSP * 19), Vector{Float32}(undef, MAXSP * 19),
                                  zeros(Int32, MAXSP * 19 * 2), Vector{Int32}(undef, 6000),
                                  Vector{Float32}(undef, 6000), Vector{Float32}(undef, 6000),
                                  Vector{Float32}(undef, 6000))

"""
PotFire-report weather-scenario conditions, overridable by the POTF* keywords (POTFMOIS/POTFWIND/
POTFTEMP/POTFSEAS/POTFPAB) for the SEVERE and MODERATE scenarios of the FVS_PotFire report (fmpofl.f).
A field of −1 (moisture/wind/temp/pab) or 0 (season) means "use the hardcoded scenario default".
"""
mutable struct PotFireCond
    mois::NTuple{7,Float32}   # 7 fuel moistures as fractions, PRESVL(IFIRE,2:8) (1hr/10hr/100hr/3+/duff/woody/herb); −Inf = default
    wind::Float32             # 20-ft wind (mi/h); −Inf = default, here and below: every number of a card counts
    temp::Float32             # air temperature (°F)
    season::Int32             # burn season 1-4; typemin = default
    pab::Float32              # percent area burned
end
PotFireCond() = PotFireCond(ntuple(_ -> -Inf32, 7), -Inf32, -Inf32, typemin(Int32), -Inf32)
potf_set(x) = x isa Int32 ? x != typemin(Int32) : x > -Inf32

"""
Overridable FFE (Fire & Fuels Extension) model parameters — the scalar coefficients that
FMIN-block keywords change from their variant defaults. Defaults are the SN values (fmvinit.f).
Each keyword that tunes a model coefficient (SNAGPBN, FUELMULT, MOISTURE, …) sets the matching
field here; the apply sites read these instead of hardcoded constants. Grows as more FFE keywords
are ported. Kept on FireState (per-stand, no globals).
"""
mutable struct FFEParams
    snprcl::NTuple{6,Float32}   # SNPRCL: lower DBH bounds of the snag report classes (SNAGCLAS; fmvinit.f 0/12/18/24/30/36)
    # post-burn accelerated snag fall (SNAGPBN; fmvinit.f:1100-1104, applied in FMSNAG/FMSFALL)
    pb_soft::Float32   # PBSOFT: total fraction of soft-at-fire snags fallen after PBTIME (1.0)
    pb_smal::Float32   # PBSMAL: total fraction of small (<PBSIZE) snags fallen after PBTIME (0.9)
    pb_size::Float32   # PBSIZE: small-snag DBH breakpoint, in (12.0)
    pb_time::Float32   # PBTIME: post-burn accelerated-fall window, yr (7.0)
    pb_scor::Float32   # PBSCOR: scorch-height threshold (ft) to trigger post-burn fall (fmburn.f:414) (0.0)
    # SNAGFALL (opt 9): per-species overrides of the snag fall-rate correction (FALLX) and the snag age by
    # which the last 5% fall (ALLDWN). Sparse — only overridden species; snag_fall_density prefers these
    # over the fire_species_props.csv defaults. Keyed by species index.
    snag_fallx_ovr::Dict{Int32,Float32}
    snag_alldwn_ovr::Dict{Int32,Float32}
    # FUELMULT (opt 29) / FUELDCAY (opt 16): override of the [11 size, 4 decay-class] fuel decay-rate matrix
    # DKR. Empty (0×0) ⇒ use the `_FM_DKR` default; the keywords lazily copy _FM_DKR then modify it, and
    # fmcwd! reads this when populated.
    dkr::Matrix{Float32}
    # DUFFPROD (opt 17): override of the [11 size, 4 decay-class] proportion-of-decay-to-duff matrix PRDUFF.
    # Empty (0×0) ⇒ the uniform 0.02 default (`_FM_PRDUFF`); fmcwd! reads this when populated.
    prduff::Matrix{Float32}
    # FUELPOOL (opt 19): per-species override of the fuel decay-rate class DKRCLS (1-4) — which decay-class
    # column a species' dead fuel / snag bole flows into. Sparse; `ffe_dkr_cls` prefers it over the CSV.
    dkrcls_ovr::Dict{Int32,Int32}
    # POTF* (opt 30/35/36/41/42): PotFire-report SEVERE (idx 1) and MODERATE (idx 2) scenario conditions.
    potf::NTuple{2,PotFireCond}
    # SNAGPSFT (opt 37): per-species proportion of snags that are SOFT at creation (PSOFT, default 0 = all
    # hard). Sparse; add_snag! splits new density into hard/soft by this fraction.
    psoft_ovr::Dict{Int32,Float32}
    # SNAGDCAY (opt 11): per-species DECAYX override (snag decay-rate multiplier; DKTIME/TSOFT =
    # DECAYX·(1.24·D+13.82)). Sparse — only overridden species; the snag soft-decay transition + the
    # crown-fall TSOFT prefer these over the fire_species_props.csv defaults (0.07/0.21/0.35).
    snag_decayx_ovr::Dict{Int32,Float32}
    # SNAGBRK (opt 10): per-species snag height-LOSS coefficients HTX(1..4) = (hard>0.5HTD, hard<0.5HTD,
    # soft>0.5HTD, soft<0.5HTD), calibrated from the keyword's YRS50/YRS30 (fmin.f:538/546/557/566). Sparse;
    # EMPTY ⇒ HTX=0 = no height loss (the SN default, fmvinit.f:1089) ⇒ snag bole stays frozen at death height.
    # When set, FMSNGHT shrinks the snag height each year (snag.jl) and the bole volume is recomputed from it.
    snag_htx::Dict{Int32,NTuple{4,Float32}}
    # SETDECAY(11,4) (fminit.f:84-89 = -1; fmin.f:831-860): the decay rate FUELDCAY set for each [size, class] element (a
    # value ≥ 0 marks it user-set). The first-FFE-year habitat/site decay multipliers (fmcba.f DCYMLT/DKRADJ) scale ONLY the
    # elements still < 0. Empty (0×0) ⇒ every element is -1.
    setdecay::Matrix{Float32}
    so_snag_set::Bool     # SO: the first FMCBA has set ALLDWN/DECAYX/FALLX (−1 until then, so/fmvinit.f:227-229)
end
FFEParams() = FFEParams((0f0, 12f0, 18f0, 24f0, 30f0, 36f0), 1.0f0, 0.9f0, 12.0f0, 7.0f0, 0.0f0, Dict{Int32,Float32}(), Dict{Int32,Float32}(),
                        Matrix{Float32}(undef, 0, 0), Matrix{Float32}(undef, 0, 0),
                        Dict{Int32,Int32}(), (PotFireCond(), PotFireCond()), Dict{Int32,Float32}(),
                        Dict{Int32,Float32}(), Dict{Int32,NTuple{4,Float32}}(),
                        Matrix{Float32}(undef, 0, 0), false)

"""
The values of an activity. A list PARMS( ) may have fewer than the routine of the activity reads; OPGET (opfind.f:45-70) then leaves the rest of the
caller's PRMS as it was, which nothing has set: here such a value is 0.
"""
struct ActParams <: AbstractVector{Float32}
    v::Vector{Float32}
end
Base.size(p::ActParams) = size(p.v)
Base.IndexStyle(::Type{ActParams}) = IndexLinear()
Base.getindex(p::ActParams, i::Int) = i <= length(p.v) ? p.v[i] : 0f0
Base.setindex!(p::ActParams, x, i::Int) = (p.v[i] = x)
Base.copy(p::ActParams) = ActParams(copy(p.v))
Base.convert(::Type{ActParams}, v::Vector{Float32}) = ActParams(v)
Base.convert(::Type{Vector{Float32}}, p::ActParams) = p.v

"""
One scheduled FFE activity (fmin.f OPNEW codes 2505 MOISTURE, 2507 FLAMEADJ, 2525 FUELTRET, 2529 DROUGHT, 2538 FUELMODL,
2539 DEFULMOD, 2549 FIRECALC …): the keyword's date (1..40 = a CYCLE number, opexpn.f:40-44), its parameter vector
(PRMS) and a done flag (OPDONE). `ffe_find` is OPFIND: the not-done activities whose date falls in the CURRENT cycle, in
date order (ties in keyword order).
"""
mutable struct FFEAct
    code::Int32
    date::Int32
    seq::Int32
    dcyc::Int32            # cycle (0-based) in which OPDONE last marked it; −1 = never. A date ≤ 0 repeats every cycle (opexpn.f).
    params::ActParams
end

"""
FFE model state the FMIN keywords set that persists across cycles (FMCOM): LDYNFM (STATFUEL), LOWDBH (MORTCLAS), IDRYB/IDRYE
(DROUGHT), the canopy-fuel options (CANCALC), the FIRECALC fire-model choice and the user fuel-model list/weights (LUSRFM,
FMDUSR, FWTUSR from FUELMODL) and the FUELTRET fuel-bed treatment (IFTYR, FTREAT, HARTYP, DPMOD).
"""
mutable struct FFEUser
    snagout_yrs::NTuple{2,Int32}   # ISNAGB, ISNAGE: the snag list's report years (fminit.f:853 9999; SNAGOUT, fmsout.f:77-86)
    acts::Vector{FFEAct}
    ldynfm::Bool
    lowdbh::Vector{Float32}
    idryb::Int32
    idrye::Int32
    icbhmt::Int32
    canmht::Float32
    icansp::Int32
    cbhcut::Float32
    folmc::Float32
    iflogic::Int32
    ifmset::Int32
    usav::NTuple{3,Float32}
    ubd::NTuple{2,Float32}
    ulhv::Float32
    lusrfm::Bool
    fmdusr::Vector{Int32}
    fwtusr::Vector{Float32}
    iftyr::Int32
    ftreat::Int32
    hartyp::Int32
    dpmod::Float32
    pburned::Vector{Float32}   # BURNED(3,1:11) tons/ac consumed by PILEBURN (FMCONS BTYPE=1) since the last carbon/fuel report
    crdcay::Float32        # CRDCAY dead coarse-root decay rate (fminit.f:918 0.0425; CARBCALC field 3)
    bioroot_init::Vector{Float32}  # the dead roots of each SNAGINIT card, waiting for FMSNAG: BIOROOT gets them after the cycle's FMCRBOUT decay
    cdbrk::NTuple{2,Float32}   # CDBRK pulp/saw DBH break, softwood/hardwood (fminit.f:919-920 9/11; CARBCALC fields 4/5)
    ifuelmon::Vector{Int32}    # IFUELMON(1:MXDFMD) (fminit.f:832 = -1): FMODLIST per-model switch for FMCFMD2's pick list (0 = force on, 1 = force off)
    soiltp::Int32          # SOILTP (fminit.f:142 = 3 fine; SOILHEAT field 3): FOFEM's soil type 1-5
end
FFEUser() = FFEUser((Int32(9999), Int32(9999)), FFEAct[], true, Float32[0, 5, 10, 20, 30, 40, 50], Int32(0), Int32(0), Int32(0), 6f0, Int32(0), 30f0, 100f0,
                    Int32(0), Int32(2), (2000f0, 1800f0, 1500f0), (0.10f0, 0.75f0), 8000f0, false, zeros(Int32, 4),
                    zeros(Float32, 4), Int32(0), Int32(0), Int32(0), 1f0, zeros(Float32, 11), 0.0425f0, Float32[], (9f0, 11f0), fill(Int32(-1), 256), Int32(3))

# CA-variant (NC/WS/CA/OC) shrub-delay model state — FMFCOM FM89YR/LATSHRB/LPRV89/PRV8/PRV9/CCCHNG (fminit.f:93-101),
# advanced once per FMCFMD call by FMSHRUB (ws/fmshrub.f). `prev_percov` is OPERCOV (the PERCOV the previous FMCBA left,
# ca/fmcba.f:435), `key`/`cache` make repeat jl selections for the same FVS call (year, phase) idempotent.
mutable struct FMShrubState
    ccchng::Float32
    prev_percov::Float32
    fm89yr::Int32
    latshrb::Bool
    lprv89::Bool
    prv8::Float32
    prv9::Float32
    key::Tuple{Int32,Int8}
    cache::Vector{Tuple{Int,Float32}}
end
FMShrubState() = FMShrubState(0f0, 0f0, Int32(-1), false, false, 0f0, 0f0, (Int32(-1), Int8(0)), Tuple{Int,Float32}[])

mutable struct FireState
    active::Bool                       # FFE enabled (FMIN keyword)
    covtyp::Int32                      # cover type = species with the most basal area (COVTYP)
    covtyp_ict::Int32                  # LS fuel-model cover-type metagroup (OLDICT, ls/fmcfmd.f); persists across
                                       # cycles so a treeless cycle reuses the prior metagroup (FMVINIT default RPCT=3)
    percov::Float32                    # percent canopy cover (PERCOV)
    bigdbh::Float32                    # largest DBH seen in the stand (BIGDBH)
    flive::NTuple{2,Float32}           # live herb / shrub surface fuel, tons/ac (FLIVE)
    cwd::Array{Float32,3}              # surface fuel [size class 1:11, dead(2)/soft(1), decay class 1:4] (CWD)
    fuels_init::Bool                   # dead-fuel pools loaded yet (first FFE year only)
    # scheduled SIMFIRE event (fire_year = 0 ⇒ none) and its conditions
    fire_year::Int32                   # calendar year of the simulated fire (SIMFIRE date)
    swind::Float32                     # 20-ft wind (mi/h)               (SWIND, PRMS1)
    fmois::Int32                       # fuel-moisture dryness model 1–4 (FMOIS, PRMS2)
    atemp::Float32                     # air temperature (°F)            (ATEMP, PRMS3)
    mortcode::Int32                    # 1 = FFE estimates mortality     (MKODE, PRMS4)
    psburn::Float32                    # percent of the stand burned     (PSBURN, PRMS5)
    burnseas::Int32                    # burn season 1–4                 (BURNSEAS, PRMS6)
    snags::SnagList                    # standing-dead snag cohorts
    bioroot::Float32                   # dead coarse-root biomass pool, tons/ac (BIOROOT) — accrues at
                                       # tree death, decays at CRDCAY each cycle; → the Below-Dead column
    cwd2b::Array{Float32,3}            # crown debris-in-waiting [decay 1:4, crown size 0:5→idx 1:6,
                                       # year-to-fall 1:60] (CWD2B); the un-fallen part is the Stand-Dead
                                       # crown, it flows to `cwd` (down wood) as it falls (FMSCRO)
    crown_lift_annual::Matrix{Float32} # per-YEAR crown-lift down-wood input [cwd size 1:9, decay 1:4],
                                       # computed once per cycle (FMSDIT OLDCRW) and added each year in the
                                       # fuel loop (FMCADD crown-lift term); zero unless compute_crown_lift!
                                       # has run this cycle (so the non-carbon-report path is unaffected)
    burn_reports::Vector{Any}          # one record per SIMFIRE event (year + moistures + wind + flame +
                                       # scorch + fuel models/weights + consumption) for the FVS_BurnReport /
                                       # FVS_Consumption / FVS_Mortality DBS tables (pushed by fmburn!)
    hwp_fate::Dict{NTuple{3,Int},Float32}  # harvested-wood-products carbon FATE accumulator (fmscut.f:151):
                                       # key (cut_year, product 1=pulp/2=saw, group 1=sw/2=hw) → harvested
                                       # merch BIOMASS (tons/ac). Drives the FVS_Hrv_Carbon table via the
                                       # FAPROP year-since-harvest decay curves. State per stand (no globals).
    fire_smlg::NTuple{2,Float32}       # the (SMALL,LARGE) down-wood an actual SIMFIRE burns on this cycle:
                                       # start-of-cycle + the fire-year's single annual fuel step (FVS runs the
                                       # surface-fuel loop ANNUALLY interleaved with FMBURN, so the fire sees
                                       # cycle-start + 1 yr, not the period-end left by ffe_fuel_update!). (-1,-1)=unset.
    params::FFEParams                  # overridable FFE model coefficients (SNAGPBN/FUELMULT/… keyword tuning)
    moisture_ovr::Vector{Tuple{Int32,NTuple{7,Float32}}}  # MOISTURE keyword: (date, 7 fuel-moisture % —
                                       # 1hr/10hr/100hr/3+/duff/live-woody/live-herb). A fire in the matching
                                       # cycle uses these instead of the FMMOIS dryness-model table (fmburn.f:367).
    snaginit::Vector{NTuple{6,Float32}}  # SNAGINIT keyword: user-added snags (species, DBH-at-death, ht-at-death,
                                       # CURRENT-ht, age, density stems/ac). Seeded at the first FFE year (fmsnag.f:90-105).
    salv_isalvs::Int32                 # SALVSP: salvage species selector (0=all, >0 species, <0 −SPGROUP); persists
    salv_isalvc::Int32                 # SALVSP: 0=cut-list (cut only ISALVS) / 1=leave-list (leave ISALVS, cut rest)
    fuelmodl::Vector{Tuple{Int32,Vector{Tuple{Int32,Float32}}}}  # FUELMODL: (date, [(standard-model#, weight)])
                                       # forced fuel models — used in place of FMCFMD auto-selection at the matching cycle
    fueltret::Vector{Tuple{Int32,Float32}}  # FUELTRET: (date, DPMOD) — fuel-bed DEPTH multiplier from the harvest/
                                       # treatment type, applied to the selected fuel model for ~5 yr after the date (fmusrfm.f)
    defulmod::Dict{Int32,Tuple{Matrix{Float32},Matrix{Float32},Float32,Float32}}  # DEFULMOD: model# → overridden
                                       # (load[2,4], sav[2,4], depth, mext); standard_fuel_model returns this in place of the table
    fire_schedule::Vector{NTuple{7,Float32}}  # every scheduled SIMFIRE as a separate event (FVS OPNEW: one
                                       # activity per keyword) — (year, swind, fmois, atemp, mortcode, psburn,
                                       # burnseas), conditions resolved with FVS defaults at parse time. A fire is
                                       # popped + its conditions loaded into the scalars above when its year falls in
                                       # the current cycle (so >1 SIMFIRE, e.g. fire_repeat, each fire at its own date).
    snagbin::SnagBinScratch            # preallocated FMSADD snag-binning work buffers (book_mortality_snags!) —
                                       # keeps the fire mortality path allocation-free (bit-exact; see SnagBinScratch)
    fmicr::Vector{Int32}               # FMICR per record for the burn in progress: seeded from ICR at the fire
                                       # (fmmain.f:111), shortened by scorch in FMEFF (fmeff.f:513); consumed by FMKILL
    crown_bypass::Vector{Int32}        # FMKILL ICR=-FMICR (fmkill.f:92-94): per record, the fire-set crown % (0 = none)
                                       # that the next CROWN call must keep instead of recomputing (crown.f "ICR(I) WAS
                                       # CALCULATED ELSEWHERE" bypass); cleared by that CROWN call
    exposr_last::Float32               # EXPOSR (FMCOM): % mineral soil exposed by the last FMCONS burn; a fire that
                                       # does not carry (FLAG(1)) skips FMCONS and FVS_Consumption reports the stale value
    hp_h::Vector{Float32}              # FMCROW HPCT basis (fmcrow.f PCTILE): live heights + TPA at the last FMSDIT
    hp_p::Vector{Float32}              # (cycle start, BEFORE CUTS) — CROWNW keeps those percentiles all cycle
    cwd2b2::Array{Float32,3}           # CWD2B2 (fmscro.f:160-170): crown debris FMSCRO schedules from a fire / cut / new
                                       # snag (ICALL≠4); FMMAIN adds it onto CWD2B after each year's FMCADD (fmmain.f:243)
    pend_cut::Vector{NTuple{7,Float32}} # R6 variants: this CUTS call's standing yarding-loss snags (FMSSEE), binned by
                                       # one FMSADD(IY(ICYC),2) at the end of the cut (fmscut.f:157) — see fmsadd_bin!
    tonrms::Float32                    # TONRMS (fmsalv.f:265) — salvaged snag biomass removed this cycle, reported by
                                       # FMDOUT as TONREM (FVS_Fuels Biomass_Removed) then zeroed (fmdout.f:289)
    firkil::Vector{Float32}            # FIRKIL(I) of this cycle's burn (fmeff.f:546) — FMKILL's WK2 = MAX(WK2, FIRKIL); empty ⇒ no burn
    fmcrow_on::Bool                    # FMCROW (ffe_fmcrow!) has filled TreeList.ffe_crownw — from then on every FFE
                                       # crown read takes the stored CROWNW(I,0:5) (_ffe_crownw), as FVS does
    oldict_top2::NTuple{3,Float32}     # WC/PN/OP fmcfmd.f (OLDICT2, OLDICTWT(1), OLDICTWT(2)) — the second cover group and the
                                       # top-2 weights a treeless call reuses (fmvinit.f 0 / 1.0 / 0.0; OLDICT = covtyp_ict)
    prob_prefire::Vector{Float32}      # PROB(I) at this cycle's burn, before FMEFF's kill: FVS takes the fire kill off
                                       # PROB only in FMKILL (GRADD), so FMMAIN's post-burn FMCFMD3→FMCFMD (fmmain.f:189,
                                       # bm/fmcfmd.f BMSTAGE; FMCBA's year-start FMTBA) still read the pre-fire density
    user::FFEUser                      # FMIN-keyword model state + scheduled activities (FFEAct) — see FFEUser
    harvyr::Int32                      # HARVYR (fminit.f:36 = 0; fmscut.f:75-76 = IY(ICYC) when a cut leaves crown slash or
                                       # downed snags): the last harvest year — FMCFMD's DSTLG/AFWT and FMCONS's activity test
    tonrmh::Float32                    # TONRMH (fmscut.f:162-177): tons removed by this cycle's harvest — Σ FMSVL2·V2T·WK3
                                       # − LVSNBM + TKCRBM; FMDOUT TONREM = TONRMS+TONRMH+TONRMC (fmdout.f:274), then zeroed
    tonrmc::Float32                    # TONRMC (fmtret.f:217/308/320): FUELMOVE tons exported (+) / imported (−) this year
    biorem1::Float32                   # BIOREM(1) (fmscut.f:124/184-187, fmdout.f:284): Jenkins-method removed biomass,
                                       # accumulated until FMCRBOUT reports and zeroes it (fmcrbout.f:198)
    cut_acc::Dict{Int32,NTuple{5,Float32}} # this CUTS call's per-record (WK3, SSNG, DSNG, CTCRWN, TKCRWN) (cuts.f:1381-1391),
                                       # consumed by FMSCUT (cuts.f:1823) before TREDEL
    salv_year::Int32                   # the year FMSALV last ran (it runs once per CUTS, cuts.f:386, ahead of the thin)
    o_large::Float32                   # OLARGE/OSMALL (fminit.f:79-80 = 0): FMTRET's SMALL/LARGE of the previous FMMAIN
    o_small::Float32                   #   (fmtret.f:372-373), the base of SLCHNG
    slchng::Float32                    # SLCHNG (fmtret.f:395-400): % change of SMALL+LARGE since the previous FMTRET
    latfuel::Bool                      # LATFUEL (fminit.f:82): the ≤5-yr post-activity fuel-model window is open (fmcfmd.f)
    fmtret_year::Int32                 # the year FMTRET last computed SLCHNG (once per FMMAIN)
    fmtba::Vector{Float32}             # FMTBA(KSP) as FMCBA last accumulated it (FMCOM): FMCFMD's LPPDOM reads this stale common
                                       # array (after a fire kill FMPROB is 0 but FMTBA is still the pre-fire stand)
    cwrec::Vector{Float32}             # CRWDTH(I) as FMCBA last read it (cwidth/fmcba.f CWIDTH=CRWDTH(I)); FMCFMD's CWHR call
                                       # reads the same common-block CRWDTH (ca/fmcfmd.f:230), so the NC/WS/CA selects reuse it
    pile_trmort::Float32               # this cycle's PILEBURN TRMORT (fmtret.f:138-166) still to apply at the FMMAIN seam (0 ⇒ none)
    fmtret_seam_cyc::Int32             # the cycle whose FMTRET/FMFMOV wait for the FMMAIN seam (first FFE cycle: FMCBA's load first)
    fire_stumps::Int32                 # stumps the last fire or pile burn put into cut_log (fmkill_stumps!) …
    stump_cyc::Int32                   # … and the cycle it was in: a fire after a pile burn books them again
    pburnyr::Int32                     # PBURNYR (FMCOM): the year of the last PILEBURN (fmtret.f:137), −1 before any (fminit.f:112)
    burnyr::Int32                      # BURNYR (FMCOM): the year of the last fire that carried with SCH > PBSCOR (fmburn.f:414, :478), −1 before any
    shrub::FMShrubState                # FMSHRUB shrub-delay model (NC/WS/CA/OC; ws/fmshrub.f)
end
FireState() = FireState(false, Int32(0), Int32(0), 0f0, 0f0, (0f0, 0f0), zeros(Float32, 11, 2, 4), false,
                        Int32(0), 20f0, Int32(1), 70f0, Int32(1), 100f0, Int32(1), SnagList(), 0f0,
                        zeros(Float32, 4, 6, 60), zeros(Float32, 9, 4), Any[], Dict{NTuple{3,Int},Float32}(),
                        (-1f0, -1f0), FFEParams(), Tuple{Int32,NTuple{7,Float32}}[], NTuple{6,Float32}[],
                        Int32(0), Int32(0), Tuple{Int32,Vector{Tuple{Int32,Float32}}}[],
                        Tuple{Int32,Float32}[],
                        Dict{Int32,Tuple{Matrix{Float32},Matrix{Float32},Float32,Float32}}(),
                        NTuple{7,Float32}[], SnagBinScratch(), Int32[], Int32[], 0f0, Float32[], Float32[],
                        zeros(Float32, 4, 6, 60), NTuple{7,Float32}[], 0f0, Float32[], false, (0f0, 1f0, 0f0),
                        Float32[], FFEUser(), Int32(0), 0f0, 0f0, 0f0, Dict{Int32,NTuple{5,Float32}}(), Int32(-1),
                        0f0, 0f0, 0f0, false, Int32(-1), Float32[], Float32[], 0f0, Int32(-1), Int32(0), Int32(-1), Int32(-1), Int32(-1), FMShrubState())


# ---------------------------------------------------------------------------
# ECON faithful per-cycle engine state — COMMON /ECNCOM/ (ECNCOM.F77, keyword tables + control) and
# /ECONSAVE/ (ECNCOMSAVES.F77, accumulators saved across cycles). Consumed by engine/econ_calc.jl
# (ECSTATUS / ECHARV / ECCALC / DBSECSUM). Constants from ECNCOM.F77.
# ---------------------------------------------------------------------------
const ECON_MAX_KEYWORDS    = 8    # MAX_KEYWORDS
const ECON_MAX_RATES       = 8    # MAX_RATES
const ECON_MAX_REV_UNITS   = 5    # MAX_REV_UNITS
const ECON_MAX_PLANT_COSTS = 2    # MAX_PLANT_COSTS
const ECON_MAX_YEARS       = 800  # MAX_YEARS = MAXCYC*20 (undiscCost/undiscRev dimension)

"An appreciation/depreciation schedule (ratesAndDurations, ecin.f:708): up to MAX_RATES (rate %, years) pairs."
mutable struct EconSched
    rates::Vector{Float32}    # valueRate(1:MAX_RATES), percent
    durs::Vector{Int32}       # valueDuration(1:MAX_RATES), years (0 = unused)
end
EconSched() = EconSched(zeros(Float32, ECON_MAX_RATES), zeros(Int32, ECON_MAX_RATES))

"A fixed amount + schedule (ANNUCST/ANNURVN/HRVFXCST/PCTFXCST/MECHCST/BURNCST)."
mutable struct EconAmtKw
    amt::Float32
    sched::EconSched
end
"A DBH-class variable cost (HRVVRCST/PCTVRCST): amt per `units` for DBH in [lo,hi)."
mutable struct EconVarKw
    amt::Float32
    units::Int32
    lo::Float32
    hi::Float32
    sched::EconSched
end
"One HRVRVN revenue class (assignRevValues, ecin.f:850): unit-corrected price, class lower diameter."
struct EconRevKw
    price::Float32
    dia::Float32
    sched::EconSched
end
"PLANTCST (ecin.f:491): amt per `units` (PER_ACRE=6 / TPA_1000=7)."
struct EconPlantKw
    amt::Float32
    units::Int32
    sched::EconSched
end
"An ECON Event-Monitor activity (OPNEW): PRETEND 2605 / SPECCST 2607 / SPECRVN 2608 / STRTECON 2609."
mutable struct EconEvent
    code::Int32
    date::Int32               # raw keyword date (≤MAXCYC ⇒ cycle number, resolved by OPEXPN)
    seq::Int32                # registration order (OPSORT tie-break)
    params::Vector{Float32}
    done::Int32               # IACT(,4): 0 = not done, else year accomplished
end

mutable struct EconCalc
    # --- /ECNCOM/ control (ecinit.f) ---
    econ_start_year::Int32     # econStartYear (-9999 until STRTECON/ECSETP)
    discount_pct::Float32      # discountRate (PERCENT)
    sev_input::Float32         # sevInput
    do_sev::Bool               # doSev
    no_output_tables::Bool     # noOutputTables (NOTABLE 1)
    no_log_stock_table::Bool   # noLogStockTable (NOTABLE 1/2)
    pct_min_dbh::Float32       # pctMinDbh (PCTSPEC)
    pct_min_units::Int32       # pctMinUnits (PCTSPEC; 0: none, every harvest is a commercial one)
    pct_min_volume::Float32    # pctMinVolume
    is_first_econ::Bool        # isFirstEcon
    ann_cost::Vector{EconAmtKw}
    ann_rev::Vector{EconAmtKw}
    fix_hrv::Vector{EconAmtKw}
    fix_pct::Vector{EconAmtKw}
    var_hrv::Vector{EconVarKw}
    var_pct::Vector{EconVarKw}
    plant::Vector{EconPlantKw}
    mech::EconAmtKw            # mechCostAmt (amt ≤ 0 ⇒ unset)
    burn::EconAmtKw            # burnCostAmt
    rev::Matrix{Vector{EconRevKw}}   # hrvRev*(MAXSP, MAX_REV_UNITS, k)
    has_rev_amt::Matrix{Bool}        # hasRevAmt(MAXSP, MAX_REV_UNITS)
    rev_idx::Matrix{Vector{Int}}     # hrvRevDiaIndx — descending-diameter index (ECSETP RDPSRT)
    events::Vector{EconEvent}
    dbs_econ::Int32            # IDBSECON (dbsin.f opt 30 ECONRPTS: 0 none / 1 summary / 2 summary+harvest)
    # --- /ECONSAVE/ (ECNCOMSAVES.F77) ---
    start_year::Int32
    rate::Float32
    cost_disc::Float32; cost_undisc::Float32; rev_disc::Float32; rev_undisc::Float32
    sev_ann_cst::Float32; sev_ann_rvn::Float32
    undisc_cost::Vector{Float32}; undisc_rev::Vector{Float32}   # (MAX_YEARS)
    hrv_cst::Vector{NTuple{4,Float32}}   # (time, typ, keywd, amt) — hrvCst{Time,Typ,Keywd,Amt}
    hrv_rvn::Vector{NTuple{5,Float32}}   # (time, sp, units, keywd, amt) — hrvRvn{Time,Sp,Units,Keywd,Amt}
    spec_cst_cnt::Int; spec_rvn_cnt::Int; mech_cnt::Int; burn_cnt::Int
    pretend_start_year::Int32; pretend_end_year::Int32; is_pretend_active::Bool
    # --- per-cycle harvest accumulators (ECHARV; reset by resetSavedCycleVariables) ---
    dbh_sq::Float32
    harvest::Vector{Float32}             # harvest(TPA:FT3_100)
    hrv_cost_bf::Vector{Float32}; hrv_cost_ft3::Vector{Float32}; hrv_cost_tpa::Vector{Float32}
    pct_bf::Vector{Float32}; pct_ft3::Vector{Float32}; pct_tpa::Vector{Float32}
    rev_volume::Array{Float32,3}         # revVolume(MAXSP, MAX_REV_UNITS, MAX_KEYWORDS)
    rows::Vector{Any}                    # FVS_EconSummary rows (DBSECSUM), one per ECCALC summary write
    # --- ECVOL per-tree log arrays for NVEL-profile (western FW2) volumes: ordered (LOGDIA(I+1,1), LOGVOL) ---
    tree_logs_bf::Dict{Int,Vector{NTuple{2,Float32}}}    # logDibBf/logBfVol (LOGVOL(1,·) gross Scribner)
    tree_logs_ft3::Dict{Int,Vector{NTuple{2,Float32}}}   # logDibFt3/logFt3Vol (LOGVOL(4,·) gross cubic)
    log_nlive::Int                       # live-record count of the current VOLS pass (econ_log_capture): FVS keeps
                                         # dead records at IREC2..MAXTRE, so their ECVOL slots never alias a live one
    hv_rows::Vector{Any}                 # FVS_EconHarvestValue rows (eccalc.f:745-855 DBSECHARV_insert)
    hv_open::Bool                        # DBSECHARV_open ran (eccalc.f:745-746: a non-PCT harvest with IDBSECON=2) — the
                                         # table is created even when no HRVRVN-valued row follows
    lbs_ft3::Vector{Float32}             # lbsFt3Amt(MAXSP) — LBSCFV pounds per cubic foot (Tons column)
    # --- ECON keywords inside an IF/THEN block (ecin.f addEvent LMODE path): the event keywords
    #     (PRETEND/SPECCST/SPECRVN/STRTECON) are captured as templates (date = WAIT time) while the IF
    #     block is read, and dated IY(ICYC)+wait when the condition fires (evmon.f OPSCHD) ---
    if_capture::Union{Nothing,Vector{EconEvent}}
    ev_fired::Set{Tuple{Int,Int}}         # (conditional index, fire year) already scheduled (idempotent cycle start)
end
function EconCalc(nsp::Integer)
    EconCalc(Int32(-9999), 0f0, 0f0, false, false, false, 0f0, Int32(0), 0f0, true,
             EconAmtKw[], EconAmtKw[], EconAmtKw[], EconAmtKw[], EconVarKw[], EconVarKw[], EconPlantKw[],
             EconAmtKw(0f0, EconSched()), EconAmtKw(0f0, EconSched()),
             [EconRevKw[] for _ in 1:nsp, _ in 1:ECON_MAX_REV_UNITS], falses(nsp, ECON_MAX_REV_UNITS),
             [Int[] for _ in 1:nsp, _ in 1:ECON_MAX_REV_UNITS], EconEvent[], Int32(0),
             Int32(0), 0f0, 0f0, 0f0, 0f0, 0f0, 0f0, 0f0,
             zeros(Float32, ECON_MAX_YEARS), zeros(Float32, ECON_MAX_YEARS),
             NTuple{4,Float32}[], NTuple{5,Float32}[], 0, 0, 0, 0,
             Int32(0), Int32(0), false,
             0f0, zeros(Float32, 3),
             zeros(Float32, ECON_MAX_KEYWORDS), zeros(Float32, ECON_MAX_KEYWORDS), zeros(Float32, ECON_MAX_KEYWORDS),
             zeros(Float32, ECON_MAX_KEYWORDS), zeros(Float32, ECON_MAX_KEYWORDS), zeros(Float32, ECON_MAX_KEYWORDS),
             zeros(Float32, nsp, ECON_MAX_REV_UNITS, ECON_MAX_KEYWORDS), Any[],
             Dict{Int,Vector{NTuple{2,Float32}}}(), Dict{Int,Vector{NTuple{2,Float32}}}(), 0, Any[], false,
             zeros(Float32, nsp), nothing, Set{Tuple{Int,Int}}())
end

"ECON extension state (no globals): on/off + the faithful ECIN/ECSTATUS/ECHARV/ECCALC engine (econ_calc.jl)."
mutable struct EconState
    active::Bool
    calc::Union{Nothing,EconCalc}                   # faithful ECSTATUS/ECHARV/ECCALC engine (built at ECIN time)
end
EconState() = EconState(false, nothing)

# ---------------------------------------------------------------------------
# StandState{V} — the whole simulation state for ONE stand. Parametric on the
# variant so variant hooks dispatch at zero cost. One per thread → no contention.
# ---------------------------------------------------------------------------
# Forward declaration so StandState can hold the Climate-FVS state (concrete `ClimateState`
# is defined in engine/climate.jl, which is included after this file). `nothing` until a
# CLIMATE keyword activates it — inert for every non-climate run.
abstract type AbstractClimateState end

# Forward declaration for the BC NEWSPRED/NISI spatial dwarf-mistletoe state (#196); concrete
# `MistletoeState` is in variants/britishcolumbia/newspred.jl (included after this file).
# `nothing` until a MISTOE/NEWSPRED keyword activates it — inert for every non-DM run.
abstract type AbstractMistletoeState end

# Forward declaration for the Western Root Disease (WRD) state; concrete
# `RootDiseaseState` is in engine/root_disease.jl (included after this file).
# `nothing` until an RDIN keyword activates it — inert for every non-RD run.
abstract type AbstractRootDiseaseState end

# Forward declaration for the Douglas-fir Beetle (DFB) impact-model state; concrete
# `DfbState` is in engine/dfb.jl (included after this file). `nothing` until a
# DFBEETLE keyword activates it — inert for every non-DFB run (no engine seam wired yet).
abstract type AbstractDfbState end

# Forward declaration for the Douglas-fir Tussock Moth (DFTM) defoliator-model
# state; concrete `DftmState` is in engine/dftm.jl (included after this file).
# `nothing` until a DFTM keyword activates it — inert for every non-DFTM run (no
# engine seam wired yet).
abstract type AbstractDftmState end

# Forward declaration for the White Pine Blister Rust (WPBR) canker-model state;
# concrete `WpbrState` is in engine/wpbr.jl (included after this file). `nothing`
# until a BRUST keyword activates it — inert for every non-WPBR run (no engine
# seam wired yet).
abstract type AbstractWpbrState end

# Forward declaration for the Westwide Pine Beetle (WWPB) model state; concrete
# `WwpbState` is in engine/wwpb.jl (included after this file). `nothing` until a
# BMIN keyword block activates it — inert for every non-WWPB run. WWPB is a PPE
# landscape model whose outbreak driver is absent from this tree, so only the
# stand-level BMIN output block is reachable (and faithfully inert); no seam wired.
abstract type AbstractWwpbState end

# Forward declaration for the Mountain Pine Beetle (LPMPB) model state; concrete
# `MpbState` is in engine/lpmpb.jl (included after this file). `nothing` until an
# MPB keyword block activates it — inert for every non-LPMPB run. Stand-level Cole
# rate-of-loss mortality; gated seam (engine/insects.jl) fires only on a scheduled outbreak.
abstract type AbstractMpbState end

# Forward declaration for the Western Spruce Budworm (WSBWE) defoliation model
# state; concrete `WsbweState` is in engine/wsbwe.jl (included after this file).
# `nothing` until a WSBW keyword block activates it — inert for every non-WSBWE
# run. Stand-level.
abstract type AbstractWsbweState end

# Forward declaration for the COVER understory/canopy-cover REPORT extension (covr/
# vcovr); concrete `CoverState` is in engine/cover.jl. `nothing` until the COVER
# keyword schedules activity 900. Report-only (no tree-record write, no RNG) ⇒ INERT
# for growth/mortality — a COVER run projects the tree byte-identically.
abstract type AbstractCoverState end

mutable struct StandState{V<:AbstractVariant}
    variant::V
    coef::SpeciesCoefficients         # variant coefficients (loaded once from CSV)
    control::Control
    trees::TreeList
    plot::PlotData
    species::SpeciesData
    calib::Calibration
    density::Density
    out::OutputState
    scratch::Scratch
    rng::FVSRng
    estab::Establishment
    dbs::DbsState
    fire::Union{FireState,Nothing}
    econ::Union{EconState,Nothing}
    climate::Union{AbstractClimateState,Nothing}
    mistletoe::Union{AbstractMistletoeState,Nothing}   # BC NEWSPRED/NISI spatial DM (#196); nothing until MISTOE/NEWSPRED
    root_disease::Union{AbstractRootDiseaseState,Nothing}  # Western Root Disease (WRD); nothing until RDIN
    dfb::Union{AbstractDfbState,Nothing}               # Douglas-fir Beetle (DFB) impact model; nothing until DFBEETLE
    dftm::Union{AbstractDftmState,Nothing}             # Douglas-fir Tussock Moth (DFTM) defoliator model; nothing until DFTM
    wpbr::Union{AbstractWpbrState,Nothing}             # White Pine Blister Rust (WPBR) canker model; nothing until BRUST
    wwpb::Union{AbstractWwpbState,Nothing}             # Westwide Pine Beetle (WWPB) model; nothing until BMIN (stand-level output block; inert)
    mpb::Union{AbstractMpbState,Nothing}               # Mountain Pine Beetle (LPMPB) model; nothing until MPB (Cole rate-of-loss mortality seam)
    wsbwe::Union{AbstractWsbweState,Nothing}           # Western Spruce Budworm (WSBWE) defoliation model; nothing until WSBW (stand-level)
    cover::Union{AbstractCoverState,Nothing}           # COVER understory/canopy-cover REPORT extension; nothing until COVER (report-only, INERT for growth/mort)
    svs::Any                                           # SVSState (SVDATA/SVDEAD/FMSVCM) once SVSTART ran with SVS on; else nothing
end

# ESINIT (esinit.f) per-variant establishment defaults: the Establishment() constructor carries the estb IE/EM/KT values
# (LAUTAL=LINGRW=.TRUE., STOADJ=1.0); variants whose esinit.f differs add a method (e.g. ci/esinit.f).
esinit_defaults!(est, ::AbstractVariant) = est

"""
    StandState(variant; faithful=true)

Construct a fresh, zeroed stand state for `variant`. Fire/econ are left `nothing`
until their keywords activate them. `faithful` is stored and has no effect (docs/design/DIVERGENCES.md).
"""
function StandState(variant::AbstractVariant; faithful::Bool = true)
    ctrl = Control()
    ctrl.faithful = faithful
    ctrl.variant_code = variant_code(variant)
    fill!(ctrl.sp_form_class, grinit_frmcls(variant))   # grinit.f FRMCLS(I)
    variant isa Ontario && (fill!(ctrl.sp_methc, Int32(8)); fill!(ctrl.sp_methb, Int32(8)))   # canada/on/grinit.f:148-149
    StandState(
        variant, coefficients(variant), ctrl, TreeList(variant_maxtre(variant)), PlotData(), SpeciesData(), Calibration(),
        Density(variant_maxtre(variant)), OutputState(), Scratch(variant_maxtre(variant)), FVSRng(), esinit_defaults!(Establishment(), variant),
        DbsState(), nothing, nothing, nothing, nothing, nothing, nothing, nothing, nothing, nothing, nothing, nothing, nothing,
        nothing,
    )
end
