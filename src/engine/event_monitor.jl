# =============================================================================
# event_monitor.jl — FVS event monitor (IF/THEN/ENDIF conditional scheduling)
#
# Ported (semantics) from: base/evmon.f + base/algmon.f (ALGCMP/ALGEVL).
#
# An `IF <expr> THEN <activities> ENDIF` block schedules its activities only in the
# cycles where the algebraic condition <expr> evaluates true. The Fortran compiles
# <expr> to a postfix opcode stream (ALGCMP) and evaluates it each cycle (ALGEVL);
# we parse <expr> once into an expression AST (`EvNode`) and evaluate it per cycle
# (`eval_event`) — same results, idiomatic, and trim-friendly (no closures).
#
# Grammar (ALGKEY token set): arithmetic + - * /, comparison GT GE LT LE EQ NE,
# logical AND OR NOT (truth = nonzero), functions FRAC INT MOD EXP SQRT ALOG ABS,
# variables resolved by `_event_var` (CYCLE/YEAR + stand vars, extensible).
# =============================================================================

# --- AST node types (EvNode declared in core/state.jl) ----------------------
struct EvNum <: EvNode; v::Float32; end
struct EvVar <: EvNode; name::String; end
struct EvUn  <: EvNode; op::Symbol; a::EvNode; end
struct EvBin <: EvNode; op::Symbol; a::EvNode; b::EvNode; end
struct EvFun <: EvNode; name::Symbol; a::EvNode; b::EvNode; end   # b unused for 1-arg
struct EvTime <: EvNode; args::Vector{EvNode}; end                # TIME(v0,y1,v1,…) variadic year-step fn
struct EvCall <: EvNode; name::Symbol; args::Vector{EvNode}; end   # variadic stand functions (SPMCDBH, …; evldx.f)

"""
PPE MXHRVP landscape/policy variables an ALGEVL harvest expression (TARGET/PRIORITY/
CREDIT) can read — the PTSTV1(1..9) before-thin landscape aggregates plus the settable
SELECTED test var (PPHVCM/PPEXCM; hvaloc.f:212-223). Zero-initialized, mirroring the
Fortran's zeroed PTSTV1; `nothing` on an EventCtx ⇒ these variables read as 0.0.
"""
Base.@kwdef struct HarvestVars
    avbtpa::Float32   = 0f0    # PTSTV1(1) AVBTPA   average before-thin trees/acre
    avbtcuft::Float32 = 0f0    # PTSTV1(2) AVBTCUFT average before-thin total cubic volume
    avbmcuft::Float32 = 0f0    # PTSTV1(3) AVBMCUFT average before-thin merch cubic volume
    avbbdft::Float32  = 0f0    # PTSTV1(4) AVBBDFT  average before-thin board-foot volume
    avbba::Float32    = 0f0    # PTSTV1(5) AVBBA    average before-thin basal area
    avbacc::Float32   = 0f0    # PTSTV1(6) AVBACC   last-cycle accretion (cuft/acre/yr)
    avbmort::Float32  = 0f0    # PTSTV1(7) AVBMORT  last-cycle mortality  (cuft/acre/yr)
    totalwt::Float32  = 0f0    # PTSTV1(8) TOTALWT  Σ area over reporting stands
    oldtarg::Float32  = 0f0    # PTSTV1(9) OLDTARG  last master-cycle harvest target
    selected::Float32 = 0f0    # SELECTED (EVSET4 code 9): 1 if the stand is (trial-)selected
end

"Per-cycle context the condition reads (extend as variables are needed)."
struct EventCtx
    cycle::Int        # FVS CYCLE: 1-based cycle index
    year::Int         # calendar year of this cycle
    state             # StandState, for stand variables (BBA/SDI/TPA/…)
    harvest           # ::Union{Nothing,HarvestVars} — PPE MXHRVP policy vars (nothing = off)
end
# 3-arg form (the common case): no PPE harvest variables.
EventCtx(cycle::Integer, year::Integer, state) = EventCtx(Int(cycle), Int(year), state, nothing)

# True when the IF condition contains a comparison / logical operator (EQ NE GT GE LT LE AND OR) — the operators whose ALGEVL result the
# canada/on (metric) build reports as an error (FVS21; MEASURED FVSon_tiered kwcov_on eventmon: every IF with a comparison, `(CYCLE EQ 2)`,
# `(BBA GT 10)`, `(1 EQ 1)`, `(A AND B)`, errors twice per cycle and never fires; `IF (BBA)` and COMPUTE evaluate normally).
_ev_has_cmp(n::EvNode)::Bool = n isa EvCall ? any(_ev_has_cmp, n.args) : n isa EvBin ? (n.op in (:gt, :ge, :lt, :le, :eq, :ne, :and, :or) || _ev_has_cmp(n.a) || _ev_has_cmp(n.b)) :
                               n isa EvUn ? _ev_has_cmp(n.a) : n isa EvFun ? (_ev_has_cmp(n.a) || _ev_has_cmp(n.b)) :
                               n isa EvTime ? any(_ev_has_cmp, n.args) : false

# --- evaluator (single recursive function, no closures) ---------------------
function eval_event(n::EvNode, ctx::EventCtx)::Float32
    if n isa EvNum
        return n.v
    elseif n isa EvVar
        return _event_var(n.name, ctx)
    elseif n isa EvUn
        x = eval_event(n.a, ctx)
        isnan(x) && return NaN32                             # undefined stays undefined
        return n.op === :neg ? -x : (x == 0f0 ? 1f0 : 0f0)   # :neg | :not
    elseif n isa EvFun
        x = eval_event(n.a, ctx)
        n.name === :FRAC && return x - trunc(x)
        n.name === :INT  && return trunc(x)
        n.name === :ABS  && return abs(x)
        n.name === :EXP  && return exp(x)
        n.name === :SQRT && return sqrt(x)
        n.name === :ALOG && return log(x)
        n.name === :MOD  && (y = eval_event(n.b, ctx); return x - trunc(x / y) * y)
        return x   # RANN etc.: not yet exercised
    elseif n isa EvCall
        vals = Float32[eval_event(a, ctx) for a in n.args]
        any(isnan, vals) && return NaN32
        n.name === :SPMCDBH && return _ev_spmcdbh(ctx, vals)
        error("event-monitor function not yet ported: $(n.name)")
    elseif n isa EvTime
        # algevl.f:303 — TIME(v0,y1,v1,y2,v2,…): result v0 while year<y1, else the value vk for the
        # largest critical year yk ≤ year (years assumed increasing; stop at the first yk>year).
        # ≤2 args ⇒ v0 (IF(J.LE.2)). NOT the current year — that is the YEAR variable (evtstv.f:101).
        a = n.args
        result = eval_event(a[1], ctx)
        k = 2
        while k + 1 <= length(a)
            yk = eval_event(a[k], ctx)
            isnan(yk) && return NaN32
            ctx.year >= trunc(Int, yk) || break   # IYRCUR.GE.IFIX(year)
            result = eval_event(a[k + 1], ctx)
            k += 2
        end
        return result
    else  # EvBin
        b = n::EvBin
        a = eval_event(b.a, ctx); c = eval_event(b.b, ctx)
        # algevl.f:204 "IF EITHER OPERAND IS NOT DEFINED, BRANCH TO EXIT" (IRC=1): the whole expression is undefined and
        # the event does not fire (`_ev_true`) — for the logical operators too, not only arithmetic.
        (isnan(a) || isnan(c)) && return NaN32
        op = b.op
        op === :add && return a + c
        op === :sub && return a - c
        op === :mul && return a * c
        # Divide by zero: FVS flags the result UNDEFINED (algevl.f:332-333 LREG=.TRUE.), not ±Inf — an
        # undefined operand makes the enclosing IF condition false (action skipped). jl has no undefined-flag
        # stack, so return NaN: a NaN comparison is false, approximating FVS's "condition does not fire" for the
        # common `IF a/0 > k` case. (Full LREG propagation — e.g. NOT(undefined) — is not modeled; niche.)
        op === :div && return c == 0f0 ? NaN32 : a / c
        op === :pow && return a ^ c                          # ** (algevl.f:339 XREG**XREG)
        op === :and && return (a != 0f0 && c != 0f0) ? 1f0 : 0f0
        op === :or  && return (a != 0f0 || c != 0f0) ? 1f0 : 0f0
        r = op === :gt ? a >  c : op === :ge ? a >= c :
            op === :lt ? a <  c : op === :le ? a <= c :
            op === :eq ? a == c : a != c               # :ne
        return r ? 1f0 : 0f0
    end
end

"""
    snapshot_compute!(s, year, cycle) -> Vector{Tuple{String,Float32}}

The COMPUTE definitions DONE in this cycle (EVTSTV OPDONE, in EVMON phase 1 or 2) with the values computed then, in
declaration order — the per-cycle row for the DBS FVS_Compute table (dbscmpu.f). `cycle` is the 0-based FVSjl cycle.
"""
function snapshot_compute!(s::StandState, year::Integer, cycle::Integer)
    defs = s.control.compute_defs
    isempty(defs) && return Tuple{String,Float32}[]
    fvscyc = Int32(Int(cycle) + 1)
    snap = Tuple{String,Float32}[]
    for (k, (_, nm, _)) in enumerate(defs)
        d = get(s.control.compute_done, k, nothing)
        (d !== nothing && d[1] == fvscyc) && push!(snap, (nm, d[2]))
    end
    return snap
end
"""
    _compute_due(cd, s, yr, fvscyc) -> Bool

Whether a COMPUTE def scheduled for date `cd` fires this cycle (mirrors OPNEW/OPCYCL): `cd == 0`
= all cycles; `0 < cd < 1000` = a 1-based CYCLE number (fire when the current cycle == cd); else a
calendar year (fire in the cycle whose [start,end) range contains it).
"""
function _compute_due(cd::Integer, s::StandState, yr::Integer, fvscyc::Integer)::Bool
    cd == 0 && return true
    (0 < cd < 1000) && return Int(cd) == Int(fvscyc)
    cyc0 = Int(s.control.cycle)
    cs = cycle_year_at(s.control, cyc0); ce = cycle_year_at(s.control, cyc0 + 1)
    ce <= cs && (ce = cs + 1)
    return cs <= Int(cd) < ce
end

"Resolve an event-monitor variable to its current value. Extend as scenarios need."
function _event_var(name::AbstractString, ctx::EventCtx)::Float32
    if ctx.state !== nothing                       # COMPUTE user variables (checked first)
        cv = ctx.state.control.compute_vars
        (!isempty(cv) && haskey(cv, name)) && return cv[name]
        # a COMPUTE variable whose activity has not run yet is UNDEFINED (evtstv.f: its LREG status) — NaN here
        name in ctx.state.control.compute_names && return NaN32
    end
    tv = _ev_table(name, ctx)
    tv === nothing || return tv
    name == "CYCLE" ? Float32(ctx.cycle) :
    name == "YEAR"  ? Float32(ctx.year) :
    (name == "NO" || name == "ALL") ? 0f0 :    # constant 0.0 (evtstv.f:82,281, code 112)
    name == "YES" ? 1f0 :                       # constant 1.0 (evtstv.f:81, code 111)
    name == "BBA"  ? stand_ba(ctx.state) / ctx.state.plot.gross_space :
    name == "BSDI" ? _event_bsdi(ctx.state) :                       # SDIBC (Reineke SDI, evtstv.f:116)
    name == "LOCCODE" ? Float32(stand_kodfor(ctx.state)) :          # evtstv.f TSTV1(60)=KODFOR (code 160, FVS 60c3adeb)
    # SILVAH (NE only; 0 elsewhere): BRDEN2 = TSTV1(18) = RDCLS2(0,0.,999.,1,CRD,0)/GROSPC — the before-cut SILVAH
    # relative density over PROB (evtstv.f:294-295, code 118); SILVAHFT = TSTV1(48) = ISILFT from SILFTY
    # (evtstv.f:322, code 148). Both read the pre-thin stand, as FVS's phase-1 load does.
    name == "BRDEN2" ? silvah_rdcls2(ctx.state, ctx.state.trees.tpa, 0, 0f0, 999f0) / ctx.state.plot.gross_space :
    name == "SILVAHFT" ? Float32(silvah_forest_type(ctx.state)) :
    # SSTAGE structural-stage event vars (evtstv.f:203-229; need STRCLASS on). The conditions
    # evaluate pre-thin, so the before/after-thin pairs read the same current stand here.
    (name == "BSCLASS" || name == "ASCLASS") ? Float32(structure_class(ctx.state).class) :
    (name == "BSTRDBH" || name == "ASTRDBH") ? Float32(structure_class(ctx.state).strdbh) :
    (name == "BCANCOV" || name == "ACANCOV") ? Float32(structure_class(ctx.state).cover) :
    name == "TPA"  ? stand_tpa(ctx.state) / ctx.state.plot.gross_space :
    # AGE = initial stand age + ELAPSED years (evtstv.f:260 TSTV1(2)=IAGE+IY(ICYC)−IY(1)); `stand_age` is
    # the fixed inventory age, so add (current year − inventory year), exactly as the .sum age does
    # (summary.jl). Was the bare `stand_age` — it omitted the elapsed term (a GAP; untested keyword path).
    name == "AGE"  ? Float32(Int(ctx.state.plot.stand_age) + (ctx.year - Int(ctx.state.control.cycle_year[1]))) :
    # --- PPE MXHRVP multistand-policy variables (hvaloc.f:212-223 PTSTV1 + SELECTED) ---
    # Resolved from ctx.harvest; 0.0 when no harvest context (matching zeroed PTSTV1).
    name == "AVBTPA"   ? (ctx.harvest === nothing ? 0f0 : ctx.harvest.avbtpa)   :
    name == "AVBTCUFT" ? (ctx.harvest === nothing ? 0f0 : ctx.harvest.avbtcuft) :
    name == "AVBMCUFT" ? (ctx.harvest === nothing ? 0f0 : ctx.harvest.avbmcuft) :
    name == "AVBBDFT"  ? (ctx.harvest === nothing ? 0f0 : ctx.harvest.avbbdft)  :
    name == "AVBBA"    ? (ctx.harvest === nothing ? 0f0 : ctx.harvest.avbba)     :
    name == "AVBACC"   ? (ctx.harvest === nothing ? 0f0 : ctx.harvest.avbacc)    :
    name == "AVBMORT"  ? (ctx.harvest === nothing ? 0f0 : ctx.harvest.avbmort)   :
    name == "TOTALWT"  ? (ctx.harvest === nothing ? 0f0 : ctx.harvest.totalwt)   :
    name == "OLDTARG"  ? (ctx.harvest === nothing ? 0f0 : ctx.harvest.oldtarg)   :
    name == "SELECTED" ? (ctx.harvest === nothing ? 0f0 : ctx.harvest.selected)  :
    (ac = _ev_alpha_const(name, ctx.state)) !== nothing ? ac :
    error("event-monitor variable not yet ported: $name")
end

# ============================================================================================================
# EVTSTV test-variable tables (evtstv.f). Group 1 (TSTV1, "before thin", known in both phases) and group 3 (TSTV3,
# known from cycle 2) are loaded at EVMON phase 1; group 2 (TSTV2, "after thin") at phase 2, after CUTS. A group-2
# variable read in phase 1, or a group-3 one in cycle 1, is UNDEFINED (evldx.f:91-99 GOTO 1001 ⇒ ALGEVL IRC=1).
# ============================================================================================================
const _EV_G2 = Set(["ATPA", "ATCUFT", "AMCUFT", "ABDFT", "ABA", "ACCF", "ATOPHT", "AADBH", "RTPA", "RTCUFT", "RMCUFT",
                    "RBDFT", "ASDIMAX", "ASDI", "ARDEN", "ADBHWTBA", "ARDEN2", "ASDI2", "AHTWTBA", "ASCUFT", "RSCUFT"])
const _EV_G3 = Set(["ACC", "MORT", "PAI", "DTPA", "DTPA%", "DBA", "DBA%", "DCCF", "DCCF%"])

# DENSE's stand sums (dense.f:155-297): TPROB, BA, RELDEN, RMSQD, AVH — as jl's .sum rows compute them.
function _ev_dense(s::StandState; cycle0::Bool = false)
    t = s.trees; tprob = 0f0
    @inbounds for i in _dense_order(s); tprob += t.tpa[i]; end
    avh = stand_top_height(s; cratet_ind = cycle0 && _fvs_ind_lifecycle(s.variant))
    return (tprob = tprob, ba = stand_ba(s), relden = stand_ccf(s), rmsqd = stand_qmd(s), avh = avh)
end

# TADWBA/BA and TAHWBA/BA (evtstv.f:443-458, :537-549): Σ DBH**3·0.0054542·PROB and Σ HT·DBH**2·0.0054542·PROB in record
# order, over the FVS BA (not /GROSPC); 0 without BA.
function _ev_wtba(s::StandState, ba::Float32)
    t = s.trees; tad = 0f0; tah = 0f0
    @inbounds for i in 1:t.n
        d = t.dbh[i]
        tad = tad + fpow(d, 3f0) * 0.0054542f0 * t.tpa[i]
    end
    @inbounds for i in 1:t.n
        d = t.dbh[i]
        tah = tah + t.height[i] * (d * d) * 0.0054542f0 * t.tpa[i]
    end
    ok = ba > 0f0 && s.plot.gross_space > 0f0
    return (ok ? tad / ba : 0f0, ok ? tah / ba : 0f0)
end

# SDIBC2/SDIAC2 (sdical.f ZSDI): the Zeide summation Σ (D/10)**1.605·PROB over D ≥ DBHZEIDE, IND1 order.
function _ev_sdi_zeide(s::StandState)
    t = s.trees; thr = s.control.dbh_zeide; z = 0f0
    @inbounds for i in _ind1_order(s)
        d = t.dbh[i]
        d >= thr && (z += t.tpa[i] * fpow(d / 10f0, 1.605f0))
    end
    return z
end

_ev_rden(ba_g::Float32, rmsqd::Float32) = rmsqd == 0f0 ? 0f0 : ba_g / fpow(rmsqd, 0.5f0)   # TSTV1(17)/TSTV2(15)

# ICAGE (disply.f:233-283, the inventory DISPLY only — LSTART): the PROB-weighted mean ABIRTH of the trees of the stand's
# size class — ISZCL 3: DBH < 5"; 2: softwood (FIA < 300) 5-9" / hardwood 5-11"; 1: softwood ≥ 9" / hardwood ≥ 11"
# (FIA code from FIAJSP, '-' ⇒ 998); ISZCL 0 or > 3 ⇒ 0. IFIX of the mean.
function _ev_icage!(s::StandState)
    p = s.plot; t = s.trees; sz = Int(p.size_class)
    (sz == 0 || sz > 3) && (p.computed_age = 0; return)
    sumage = 0f0; knt = 0f0
    @inbounds for i in 1:t.n
        d = t.dbh[i]
        if sz == 3
            d < 5f0 || continue
        else
            f = s.species.fia[t.species[i]]
            ifia = startswith(f, "-") ? 998 : something(tryparse(Int, strip(first(f, 4))), 0)
            ok = sz == 2 ? ((ifia < 300 && d >= 5f0 && d < 9f0) || (ifia >= 300 && d >= 5f0 && d < 11f0)) :
                           ((ifia < 300 && d >= 9f0) || (ifia >= 300 && d >= 11f0))
            ok || continue
        end
        sumage += t.birth_age[i] * t.tpa[i]; knt += t.tpa[i]
    end
    p.computed_age = knt > 0f0 ? unsafe_trunc(Int32, sumage / knt) : Int32(0)
    return
end

function _ev_load_g1!(s::StandState, fvscyc::Int, yr::Int)
    c = s.control; p = s.plot; g = p.gross_space
    d = c.ev_tstv; empty!(d); c.ev_tstv_cycle = Int32(fvscyc)
    dn = _ev_dense(s; cycle0 = fvscyc == 1)
    d["YEAR"] = Float32(yr)
    d["AGE"] = Float32(Int(p.stand_age) + (yr - Int(c.cycle_year[1])))       # TSTV1(2) = IAGE+IY(ICYC)−IY(1)
    d["BTPA"] = dn.tprob / g
    sf = c.ev_sumf
    for k in (:rem_tpa, :rem_cuft, :rem_mcuft, :rem_scuft, :rem_bdft); delete!(sf, k); end   # this cycle's CUTS fills them
    if !isempty(sf)                                                            # OCVCUR(7)… (PCTILE totals of this row)
        haskey(sf, :cuft_vol)       && (d["BTCUFT"] = sf[:cuft_vol] / g)
        haskey(sf, :merch_cuft_vol) && (d["BMCUFT"] = sf[:merch_cuft_vol] / g)
        haskey(sf, :bdft_vol)       && (d["BBDFT"]  = sf[:bdft_vol] / g)
        haskey(sf, :saw_cuft_vol)   && (d["BSCUFT"] = sf[:saw_cuft_vol] / g)
    end
    d["BBA"] = dn.ba / g
    d["BCCF"] = dn.relden                                                      # TSTV1(8) = RELDEN (no /GROSPC)
    d["BTOPHT"] = dn.avh
    d["BADBH"] = dn.rmsqd
    d["YES"] = 1f0; d["NO"] = 0f0; d["ALL"] = 0f0
    d["CYCLE"] = Float32(fvscyc)
    d["NUMTREES"] = Float32(s.trees.n)
    d["BSDIMAX"] = s.trees.n > 0 ? stand_sdimax(s) : 0f0                       # BTSDIX = SDICAL (grincr.f:243)
    d["BSDI"] = stand_sdi_reineke(s)                                           # SDIBC
    d["BRDEN"] = _ev_rden(d["BBA"], dn.rmsqd)
    d["BRDEN2"] = silvah_rdcls2(s, s.trees.tpa, 0, 0f0, 999f0) / g
    bdw, bhw = _ev_wtba(s, dn.ba)
    d["BHTWTBA"] = bhw; d["BDBHWTBA"] = bdw
    d["SLOPE"] = Float32(p.slope_raw); d["ASPECT"] = Float32(p.aspect_deg)      # set while ICYC ≤ 1, then kept
    d["ELEV"] = p.elevation * 100f0; d["SAMPWT"] = p.sample_weight
    d["INVYEAR"] = Float32(c.cycle_year[1])
    d["LAT"] = p.latitude; d["LONG"] = p.longitude
    d["STATE"] = Float32(p.state); d["COUNTY"] = Float32(p.county)
    d["CENDYEAR"] = Float32(cycle_year_at(c, Int(c.cycle) + 1) - 1)
    d["EVPHASE"] = 1f0
    # TSTV1(35) = STNDSI if ISISP > 0 — STNDSI = SITEAR(ISISP) (initre.f:470 after SITSET; grincr.f:196 SETSITE)
    d["SITE"] = (1 <= p.site_species <= length(p.sp_site_index)) ? p.sp_site_index[p.site_species] : 0f0
    d["CUT"] = 0f0
    d["FORTYP"] = Float32(p.forest_type); d["SIZCLS"] = Float32(p.size_class); d["STKCLS"] = Float32(p.stocking_class)
    d["PROPSTK"] = 1f0 / g
    fvscyc == 1 && _ev_icage!(s)
    d["AGECMP"] = Float32(p.computed_age)
    d["SILVAHFT"] = Float32(silvah_forest_type(s))
    d["BSDI2"] = _ev_sdi_zeide(s)                                              # SDIBC2
    d["LOCCODE"] = Float32(stand_kodfor(s))
    r = c.ev_row
    r === nothing || (d["MAI"] = Float32(r.mai))                               # TSTV1(45) = BCYMAI(ICYC)
    q = c.ev_prev_row                                                          # group 3 (evtstv.f:466-480), ICYC ≥ 2
    if fvscyc >= 2 && q !== nothing
        d["ACC"] = Float32(q.accretion); d["MORT"] = Float32(q.mortality)
        d["PAI"] = d["ACC"] - d["MORT"]
        tg = dn.tprob / g; bg = dn.ba / g; rg = dn.relden / g
        x = Float32(q.tpa); d["DTPA"] = tg - x; d["DTPA%"] = x > 0f0 ? tg / x * 100f0 : 0f0
        x = Float32(q.ba);  d["DBA"]  = bg - x; d["DBA%"]  = x > 0f0 ? bg / x * 100f0 : 0f0
        x = Float32(q.ccf); d["DCCF"] = rg - x; d["DCCF%"] = x > 0f0 ? rg / x * 100f0 : 0f0
    end
    return
end

# EVTSTV phase 2 (evtstv.f:481-549): the after-thin TSTV2 (`rem` = the CUTS removals, ONTREM/OCVREM/…), and the group-1
# entries that change between phases (EVPHASE, NUMTREES, CUT, SILVAHFT).
function _ev_load_g2!(s::StandState, rem)
    c = s.control; g = s.plot.gross_space; d = c.ev_tstv
    dn = _ev_dense(s)
    d["EVPHASE"] = 2f0
    d["SILVAHFT"] = Float32(silvah_forest_type(s))
    d["NUMTREES"] = Float32(s.trees.n)
    rem.tpa > 0f0 && (d["CUT"] = 1f0)
    d["ATPA"] = dn.tprob / g
    d["ABA"] = dn.ba / g
    d["ACCF"] = dn.relden
    d["ATOPHT"] = dn.avh
    d["AADBH"] = dn.rmsqd
    sf = c.ev_sumf
    # ONTREM(7)/OCVREM(7)/OMCREM(7)/OBFREM(7)/OSCREM(7): the PCTILE removal totals of this CUTS (cuts.f:1772-1786)
    rt = get(sf, :rem_tpa, 0f0); rc = get(sf, :rem_cuft, 0f0); rm = get(sf, :rem_mcuft, 0f0)
    rb = get(sf, :rem_bdft, 0f0); rs = get(sf, :rem_scuft, 0f0)
    rem.tpa > 0f0 || (rt = 0f0; rc = 0f0; rm = 0f0; rb = 0f0; rs = 0f0)
    d["RTPA"] = rt / g; d["RTCUFT"] = rc / g; d["RMCUFT"] = rm / g
    d["RBDFT"] = rb / g; d["RSCUFT"] = rs / g
    d["ASDIMAX"] = s.trees.n > 0 ? stand_sdimax(s) : 0f0                       # ATSDIX (grincr.f:332)
    d["ASDI"] = stand_sdi_reineke(s)                                           # SDIAC
    d["ASDI2"] = _ev_sdi_zeide(s)                                              # SDIAC2
    d["ARDEN"] = _ev_rden(d["ABA"], dn.rmsqd)
    haskey(sf, :cuft_vol)       && (d["ATCUFT"] = (sf[:cuft_vol] - rc) / g)
    haskey(sf, :merch_cuft_vol) && (d["AMCUFT"] = (sf[:merch_cuft_vol] - rm) / g)
    haskey(sf, :bdft_vol)       && (d["ABDFT"]  = (sf[:bdft_vol] - rb) / g)
    haskey(sf, :saw_cuft_vol)   && (d["ASCUFT"] = (sf[:saw_cuft_vol] - rs) / g)
    adw, ahw = _ev_wtba(s, dn.ba)
    d["ADBHWTBA"] = adw; d["AHTWTBA"] = ahw
    d["ARDEN2"] = silvah_rdcls2(s, s.trees.tpa, 0, 0f0, 999f0) / g
    return
end

# The EVTSTV table entry for `name` in this cycle, `nothing` when the table holds no such variable; NaN32 = undefined.
function _ev_table(name::AbstractString, ctx::EventCtx)
    st = ctx.state
    st === nothing && return nothing
    c = st.control
    c.ev_tstv_cycle == Int32(ctx.cycle) || return nothing
    v = get(c.ev_tstv, name, nothing)
    v === nothing || return v
    (name in _EV_G2 && c.ev_phase < 2) && return NaN32                       # evldx.f:91-92
    (name in _EV_G3 && ctx.cycle < 2) && return NaN32                         # evldx.f:95-96
    return nothing
end

# ALGSPP / ALGPTG (algspp.f, algptg.f): a token that is a species alpha code (NSP(I,1)(1:2)) is the species index I, an
# SPGROUP name the group −I, a PTGROUP name the point group −I — the species/point arguments of SPMCDBH and friends.
function _ev_alpha_const(name::AbstractString, st)
    st === nothing && return nothing
    key = length(name) == 1 ? " " * name : name
    @inbounds for i in 1:nspecies(st.variant)
        rpad(st.species.alpha[i], 2)[1:2] == key && return Float32(i)
    end
    gk = findfirst(==(name), st.control.sp_group_names)
    gk === nothing || return Float32(-gk)
    g = ptgdecd(st, name)
    g > 0 && return Float32(-g)
    return nothing
end

# SPMCDBH (evldx.f:139-430, MYSTR 10600): a class sum over the live records I=1..ITRN (record order) — attribute L of
# species J (0 all, −g SPGROUP g), management code K (0 all, else IMC), DBH in [x4,x5), HT in [x6,x7); x8 = 3 "residual"
# (phase 2 only; PROB after CUTS); x9 = an inventory point (→ its sequential index; TPA·(PI−NONSTK)) or −PTGROUP (each
# tree on one of the group's points, the per-acre sums divided by the group's point count). Ported attributes:
#  1 TPA, 2 BA, 3 total cuft, 4 board ft, 5 QMD, 6 mean HT, 9 merch (west) / sawtimber (east) cuft, 11 STAGE SDI,
#  12 SILVAH RD (NE; /GROSPC per tree), 13 Zeide SDI, 14 Lu Curtis RD, 15 cubic sawlog. 1-4 and 9 are /GROSPC.
# Invalid arguments are an ALGEVL error (IRC > 1); a residual/cut request before CUTS is undefined.
function _ev_spmcdbh(ctx::EventCtx, x::Vector{Float32})::Float32
    st = ctx.state
    st === nothing && return NaN32
    s = st::StandState; t = s.trees; c = s.control; p = s.plot
    na = length(x)
    na < 3 && error("SPMCDBH needs at least 3 arguments")
    L = unsafe_trunc(Int, x[1] + 0.5f0)
    J = x[2] >= 0f0 ? unsafe_trunc(Int, x[2] + 0.5f0) : unsafe_trunc(Int, x[2] - 0.5f0)
    K = unsafe_trunc(Int, x[3] + 0.5f0)
    (1 <= L <= 15) || error("SPMCDBH attribute $L out of range")
    J > nspecies(s.variant) && error("SPMCDBH species $J out of range")
    (J < 0 && length(c.sp_groups) < -J) && error("SPMCDBH species group $(-J) undefined")
    (0 <= K <= 3) || error("SPMCDBH management code $K out of range")
    L in (7, 8, 10) && error("SPMCDBH attribute $L not yet ported")
    xldbh = na >= 4 ? x[4] : 0f0; xhdbh = na >= 5 ? x[5] : 1f30
    xlht = na >= 6 ? x[6] : 0f0;  xhht = na >= 7 ? x[7] : 1f30
    kind = na >= 8 ? x[8] : 0f0
    (kind == 1f0 || kind == 2f0 || kind == 4f0) && error("SPMCDBH dead/cut/infected option not yet ported")
    res = kind == 3f0
    jpnum = 0; jptgrp = 0
    if na >= 9
        jpnum = x[9] < 0f0 ? unsafe_trunc(Int, x[9] - 0.5f0) : unsafe_trunc(Int, x[9] + 0.5f0)
        jpnum < 0 && (jptgrp = -jpnum)
    end
    if jpnum > 0                                              # inventory point ⇒ FVS sequential point (ITHNPI)
        k = _pt_seq_index(s, jpnum)
        k == 0 && return 0f0                                  # GO TO 1000 with XLDREG(1) = 0
        jpnum = k
    end
    (res && c.ev_phase < 2) && return NaN32                   # evldx.f:257-258 GOTO 1001
    stagea = 0f0; stageb = 0f0; tfac = 0f0; dfac = 0f0
    if L == 11                                                # SDICLS(0,0.,999.,1,…) STAGE A/B over the stand
        ord = _ind1_order(s); thr = c.dbh_stage; sprob = 0f0; sdsq = 0f0
        @inbounds for i in ord
            d = t.dbh[i]; d < thr && continue
            sdsq += fpow(d, 2f0) * t.tpa[i]; sprob += t.tpa[i]
        end
        if sprob > 0f0
            stagea = fpow(10f0, -1.605f0) * (1f0 - 1.605f0 / 2f0) * fpow(sdsq / sprob, 1.605f0 / 2f0)
            stageb = fpow(10f0, -1.605f0) * (1.605f0 / 2f0) * fpow(sdsq / sprob, 1.605f0 / 2f0 - 1f0)
        end
    elseif L == 14                                            # RDCLS(0,0.,999.,1,…) CRDTFAC/CRDDFAC
        _, tfac, dfac, _, _ = _rdcls(s, t.tpa, 0, 0f0, 999f0)
    end
    pins = p.pi - Float32(p.nonstockable)
    g = p.gross_space
    acc = 0f0; sump = 0f0
    grps = c.sp_groups
    @inbounds for i in 1:t.n
        sp = Int(t.species[i])
        lincl = J == 0 || J == sp || (J < 0 && sp in grps[-J])
        jp = jpnum
        if jptgrp > 0
            found = false
            cnt = Int(c.ptgroup_assign[jptgrp, 1])
            for jj in 2:cnt+1
                gp = Int(c.ptgroup_assign[jptgrp, jj])
                if c.ithnpi == Int32(1)
                    pid = s.control.ipvec                 # IPVEC (evldx.f), carried COMMON
                    (1 <= t.plot_id[i] <= length(pid) && gp == pid[t.plot_id[i]]) && (jp = Int(t.plot_id[i]); found = true; break)
                else
                    gp == t.plot_id[i] && (jp = Int(t.plot_id[i]); found = true; break)
                end
            end
            found || (lincl = false)
        end
        (jp > 0 && jp != t.plot_id[i]) && (lincl = false)
        d = t.dbh[i]; h = t.height[i]
        (lincl && (K == 0 || K == t.mort_code[i]) && d >= xldbh && d < xhdbh && h >= xlht && h < xhht) || continue
        tpa = t.tpa[i]
        jp > 0 && (tpa = tpa * pins)
        sump += tpa
        if L == 1;      acc += tpa
        elseif L == 2;  acc += tpa * d * d * 0.005454154f0
        elseif L == 3;  acc += tpa * t.cuft_vol[i]
        elseif L == 4;  acc += tpa * t.bdft_vol[i]
        elseif L == 5;  acc += tpa * d * d
        elseif L == 6;  acc += tpa * h
        elseif L == 9;  acc += tpa * t.merch_cuft_vol[i]
        elseif L == 11; d < c.dbh_stage || (acc += (stagea + stageb * fpow(d, 2f0)) * tpa)
        elseif L == 12; acc += (tpa * silvah_treerd(s, sp, d)) / g
        elseif L == 13; d < c.dbh_zeide || (acc += fpow(d / 10f0, 1.605f0) * tpa)
        elseif L == 14; d < c.dbh_stage || (acc += (tfac + dfac * fpow(d, 2f0)) * tpa)
        elseif L == 15; acc += tpa * t.saw_cuft_vol[i]
        end
    end
    if ((1 <= L <= 4) || L == 9 || (11 <= L <= 14)) && jptgrp > 0 && c.ptgroup_assign[jptgrp, 1] > 0
        acc = acc / Float32(c.ptgroup_assign[jptgrp, 1])
    end
    if L == 5 || L == 6
        acc = sump > 0.0001f0 ? (L == 5 ? sqrt(acc / sump) : acc / sump) : 0f0
    elseif (1 <= L <= 4) || L == 9
        acc = acc / g
    end
    return acc
end

# BSDI = SDIBC (evtstv.f:116) = the before-cut REINEKE stand density index — the
# `SDIC = SPROB·A + B·SDSQ` Taylor form (sdical.f:281-327, via SDICLS). This is a DIFFERENT
# SDI from the reported `.sum` column (SDIBC2 = Zeide summation) AND the mortality SDImax —
# FVS keeps all three. The event monitor reports SDIBC RAW (NOT divided by GROSPC, unlike
# BBA/TPA — evtstv.f:285 has no /GROSPC), so `t.tpa` is used directly (already gross-scaled).
# (Earlier this returned the BA — a copy-paste bug from BBA.)
function _event_bsdi(s::StandState)::Float32
    t = s.trees
    sprob = 0f0; sdsq = 0f0
    @inbounds for i in 1:t.n
        sprob += t.tpa[i]; sdsq += t.dbh[i]^2 * t.tpa[i]
    end
    sprob <= 0f0 && return 0f0
    mdsq = sdsq / sprob
    a = 10f0^(-1.605f0) * (1f0 - 1.605f0 / 2f0) * mdsq^(1.605f0 / 2f0)
    b = 10f0^(-1.605f0) * (1.605f0 / 2f0) * mdsq^(1.605f0 / 2f0 - 1f0)
    return sprob * a + b * sdsq
end

# --- tokenizer --------------------------------------------------------------
function _ev_tokens(s::AbstractString)
    toks = String[]; i = 1; n = lastindex(s)
    while i <= n
        c = s[i]
        if isspace(c)
            i = nextind(s, i)
        elseif c == '*' && i < n && s[nextind(s, i)] == '*'   # ** exponentiation (algcmp.f:103, precedence 8)
            push!(toks, "**"); i = nextind(s, nextind(s, i))
        elseif c in ('(', ')', ',', '+', '-', '*', '/')
            push!(toks, string(c)); i = nextind(s, i)
        elseif c in ('<', '>', '=', '!', '&', '|')
            # Symbolic relational/logical operators (FVS 5d725206, algcmp.f:264-289 + algkey.f CTAB1/CTAB2): a 1-char
            # token, or 2 chars when the next is one of '=&|'. '<','<=','>','>=','==','!=','!','&&','||' map to the
            # LT/LE/GT/GE/EQ/NE/NOT/AND/OR opcodes; anything else ('=', '&', '|', '<&', …, and a 3rd operator char or
            # '!<'/'!>', which ALGCMP rejects at 460) stays an unrecognized token, i.e. an expression error.
            j = nextind(s, i)
            if j <= n && s[j] in ('=', '&', '|')
                tok = string(c, s[j]); j = nextind(s, j)
                (j <= n && s[j] in ('<', '>', '=', '&', '|')) && (tok *= "?")
            else
                tok = string(c)
                (c == '!' && j <= n && s[j] in ('<', '>')) && (tok *= "?")
            end
            push!(toks, get(_EV_SYMOP, tok, tok)); i = j
        elseif isdigit(c) || c == '.'
            j = i
            while j <= n && (isdigit(s[j]) || s[j] == '.' || s[j] == 'E' || s[j] == 'e'); j = nextind(s, j); end
            push!(toks, s[i:prevind(s, j)]); i = j
        else
            j = i
            while j <= n && (isletter(s[j]) || isdigit(s[j]) || s[j] == '%'); j = nextind(s, j); end   # DTPA%, ORG%CC
            j == i && (j = nextind(s, j))
            push!(toks, uppercase(s[i:prevind(s, j)])); i = j
        end
    end
    return toks
end

const _EV_SYMOP = Dict("<"=>"LT", "<="=>"LE", ">"=>"GT", ">="=>"GE", "=="=>"EQ", "!="=>"NE",
                       "!"=>"NOT", "&&"=>"AND", "||"=>"OR")
const _EV_CMP = Dict("GT"=>:gt, "GE"=>:ge, "LT"=>:lt, "LE"=>:le, "EQ"=>:eq, "NE"=>:ne)
const _EV_FUN = Dict("FRAC"=>:FRAC, "INT"=>:INT, "MOD"=>:MOD, "EXP"=>:EXP,
                     "SQRT"=>:SQRT, "ALOG"=>:ALOG, "ABS"=>:ABS, "RANN"=>:RANN)

# --- recursive-descent parser → AST -----------------------------------------
mutable struct _EvP; toks::Vector{String}; pos::Int; end
_peek(p) = p.pos <= length(p.toks) ? p.toks[p.pos] : ""
_next!(p) = (t = _peek(p); p.pos += 1; t)

function _ev_or(p)
    a = _ev_and(p)
    while _peek(p) == "OR"; _next!(p); a = EvBin(:or, a, _ev_and(p)); end
    return a
end
function _ev_and(p)
    a = _ev_not(p)
    while _peek(p) == "AND"; _next!(p); a = EvBin(:and, a, _ev_not(p)); end
    return a
end
function _ev_not(p)
    # Only NOT is the negation operator (algkey.f CTAB3). `NO`/`ALL` are NOT operators — they are the
    # constant 0.0 (test-var code 112, evtstv.f:82,281), resolved as a variable below.
    _peek(p) == "NOT" && (_next!(p); return EvUn(:not, _ev_not(p)))
    return _ev_cmp(p)
end
function _ev_cmp(p)
    a = _ev_add(p); op = _peek(p)
    haskey(_EV_CMP, op) && (_next!(p); return EvBin(_EV_CMP[op], a, _ev_add(p)))
    return a
end
function _ev_add(p)
    a = _ev_mul(p)
    while _peek(p) in ("+", "-"); op = _next!(p); a = EvBin(op == "+" ? :add : :sub, a, _ev_mul(p)); end
    return a
end
function _ev_mul(p)
    a = _ev_unary(p)
    while _peek(p) in ("*", "/"); op = _next!(p); a = EvBin(op == "*" ? :mul : :div, a, _ev_unary(p)); end
    return a
end
function _ev_unary(p)
    _peek(p) == "-" && (_next!(p); return EvUn(:neg, _ev_unary(p)))
    _peek(p) == "+" && (_next!(p); return _ev_unary(p))
    return _ev_pow(p)
end
# Exponentiation `**` (algcmp.f:103 precedence 8 — binds TIGHTER than unary minus `7`, so `-a**b` = `-(a**b)`;
# RIGHT-associative like Fortran, and the exponent may carry a unary sign, e.g. `a**-2`). algevl.f:339.
function _ev_pow(p)
    a = _ev_atom(p)
    _peek(p) == "**" && (_next!(p); return EvBin(:pow, a, _ev_unary(p)))
    return a
end
function _ev_atom(p)
    t = _next!(p)
    if t == "("
        a = _ev_or(p); _peek(p) == ")" && _next!(p); return a
    elseif t == "TIME"                       # variadic year-step fn (algevl.f:303) — keep ALL args
        _peek(p) == "(" && _next!(p)
        args = EvNode[_ev_or(p)]
        while _peek(p) == ","; _next!(p); push!(args, _ev_or(p)); end
        _peek(p) == ")" && _next!(p)
        return EvTime(args)
    elseif t == "SPMCDBH"                    # variadic: SPMCDBH(attr, species, mgmt[, dbhlo, dbhhi, htlo, hthi, kind, point])
        _peek(p) == "(" && _next!(p)
        args = EvNode[_ev_or(p)]
        while _peek(p) == ","; _next!(p); push!(args, _ev_or(p)); end
        _peek(p) == ")" && _next!(p)
        return EvCall(:SPMCDBH, args)
    elseif haskey(_EV_FUN, t)
        _peek(p) == "(" && _next!(p)
        a = _ev_or(p); b = EvNum(0f0)
        while _peek(p) == ","; _next!(p); b = _ev_or(p); end
        _peek(p) == ")" && _next!(p)
        return EvFun(_EV_FUN[t], a, b)
    else
        num = tryparse(Float32, t)
        return num !== nothing ? EvNum(num) : EvVar(t)
    end
end

"Parse an IF condition expression into an `EvNode` AST."
parse_event_condition(expr::AbstractString) = _ev_or(_EvP(_ev_tokens(expr), 1))

# ALGCMP rejects an operator-character token that is not one of the symbolic operators (algcmp.f GOTO 460 / ALGKEY
# miss: a lone '=', '&' or '|', '!<', a 3-char run, …) ⇒ EVCOMP reports FVS12 and the IF event is dropped. Since FVS
# 5d725206 such a character always splits tokens (COPS gained '<>=!&|'), so e.g. `BBA > 100 & CYCLE > 1` (a mid-line '&'
# is no longer a continuation) is a compile error.
_ev_bad_symop(expr::AbstractString) = any(t -> !isempty(t) && all(in("<>=!&|?"), t), _ev_tokens(expr))

"""
    evmon!(s)

EVMON phase 1 (evmon.f; grincr.f:270, before CUTS and ECSTATUS(…,0)), once per cycle:
  * EVAGE (evage.f, ICYC > 1): an event posted in year P re-arms once P + IWAIT ≤ IY(ICYC);
  * the COMPUTE variables due this cycle are evaluated before the conditions that read them;
  * every armed event whose condition is true is posted (EVPOST, IEVNTS(,2) = IY(ICYC)) and its first activity group
    scheduled (OPSCHD, opadd.f): each activity dated IY(ICYC) + its delay, a tally (427-429) or COMPUTE (33) activity
    with PRMS(1) = IY(ICYC);
  * the IPASS loop (MXPASS 50): after scheduling, EVTSTV(1) evaluates the COMPUTE activities just added to this cycle and
    the still-armed events are tested again.
"""
function evmon!(s::StandState)
    fvscyc = Int(s.control.cycle) + 1
    s.control.evmon_cycle == Int32(fvscyc) && return
    conds = s.control.conditionals
    (isempty(conds) && isempty(s.control.compute_defs)) && return      # LEVUSE (no IF, no COMPUTE)
    s.control.evmon_cycle = Int32(fvscyc)
    yr = Int(current_cycle_year(s))
    s.control.ev_phase = Int32(1)
    _ev_load_g1!(s, fvscyc, yr)                         # EVTSTV(0) phase 1: TSTV1 + TSTV3
    if fvscyc > 1                                       # EVAGE (evmon.f: not in cycle 1, not in phase 2)
        for c in conds
            (c.posted >= 0 && Int(c.posted) + Int(c.iwait) <= yr) && (c.posted = Int32(-1))
        end
    end
    _ev_run!(s, fvscyc, yr)
    s.variant isa Ontario && (s.control.evmon_err_cycle = Int32(fvscyc))
    return
end

"""
    evmon2!(s, rem)

EVMON phase 2 (grincr.f:367, after CUTS): EVTSTV loads the after-thin group-2 variables (TSTV2 — ATPA, ABA, ARDEN,
RTPA, …; `rem` = the CUTS removal totals) and resets EVPHASE/CUT/NUMTREES; the COMPUTEs of this cycle still undone (an
undefined after-thin variable in phase 1) are evaluated, and every still-armed event is tested again (no EVAGE).
"""
function evmon2!(s::StandState, rem)
    fvscyc = Int(s.control.cycle) + 1
    s.control.evmon_cycle == Int32(fvscyc) || return    # phase 1 did not run (no event monitor use)
    s.control.ev_phase == Int32(2) && return
    yr = Int(current_cycle_year(s))
    s.control.ev_phase = Int32(2)
    # CUTS has run for this cycle: a cut activity an event schedules now, dated inside this cycle, is never done (it stays
    # "NOT DONE" in its cycle's bucket — live FVSsn_up activity summary), so grow_cycle!'s own cuts! call must not pick
    # it up. (Growth/mortality modifiers scheduled here still act: DGDRIV/HTGF/MORTS run after EVMON(2).)
    push!(s.control.years_cut, Int32(yr))
    _ev_load_g2!(s, rem)
    _ev_run!(s, fvscyc, yr)
    return
end

# The EVMON pass loop of one phase: the COMPUTEs due and not yet done, then the IPASS loop (MXPASS 50) — every armed event
# whose condition is defined and true is posted and its first activity group scheduled; after any scheduling EVTSTV(1)
# re-evaluates the still-undone COMPUTEs and the armed events are tested again.
function _ev_run!(s::StandState, fvscyc::Int, yr::Int)
    conds = s.control.conditionals
    ctx = EventCtx(fvscyc, yr, s)
    _ev_computes!(s, ctx, fvscyc, yr)
    on_err = s.variant isa Ontario && s.control.evmon_err_cycle != Int32(fvscyc)
    for _ in 1:50                                       # MXPASS
        nsched = 0
        for c in conds
            c.posted == Int32(-1) || continue
            if s.variant isa Ontario && _ev_has_cmp(c.cond)
                # ON (metric build) ALGEVL: a comparison/logical IF condition reports FVS21 twice per cycle (EVMON phases 1+2) and the
                # event never fires (see _ev_has_cmp); recorded once per IF block on the first look of each cycle.
                on_err && (errgro!(s, 21); errgro!(s, 21))
                continue
            end
            _ev_true(eval_event(c.cond, ctx)) || continue
            c.posted = Int32(yr)
            nsched += _ev_schedule!(s, c, yr)
        end
        on_err = false
        nsched == 0 && break
        _ev_computes!(s, ctx, fvscyc, yr)               # EVTSTV(1)
    end
    return
end

# EVTSTV's COMPUTE step (evtstv.f:576-631): every COMPUTE (activity 33) of this cycle not yet done, in order — a defined
# result is stored (LTSTV5 true) and the activity marked done (OPDONE, with its value for FVS_Compute); an undefined one
# (IRC=1: it reads a variable not known yet) leaves the variable UNDEFINED and stays pending for the next pass/phase.
function _ev_computes!(s::StandState, ctx::EventCtx, fvscyc::Int, yr::Int)
    defs = s.control.compute_defs; done = s.control.compute_done
    k = 0
    while k < length(defs)                              # a def may add none here, but index explicitly (defs can grow)
        k += 1
        cd, nm, ast = defs[k]
        _compute_due(Int(cd), s, yr, fvscyc) || continue
        d = get(done, k, nothing)
        (d !== nothing && d[1] == Int32(fvscyc)) && continue
        v = eval_event(ast, ctx)
        s.control.compute_vars[nm] = v
        isnan(v) || (done[k] = (Int32(fvscyc), v))
    end
    return
end

# EVMON fires on LREG(1) .AND. IRC.EQ.0 (evmon.f): a defined, nonzero result.
_ev_true(x::Float32) = !isnan(x) && x != 0f0

# OPSCHD (opadd.f) for one fired event: its activities go to their normal stores dated IY(ICYC) + delay.
function _ev_schedule!(s::StandState, c, yr::Int)
    n = 0
    ce = Int(cycle_year_at(s.control, Int(s.control.cycle) + 1))
    for a in c.acts
        # SETSITE (120) is processed at the top of GRINCR (grincr.f:92 OPFIND), ahead of this EVMON: one dated inside the
        # current cycle is never accomplished (OPFIND searches only the current cycle's bucket; the cycle is past it).
        (a.icflag == Int32(120) && yr + Int(a.year) < ce) && continue
        p = a.params
        # opadd.f OPSCHD ISPACT (33, 427, 428, 429): PRMS(1) = IY(ICYC) (the tally's date of disturbance)
        Int32(427) <= a.icflag <= Int32(429) && (p = (Float32(yr), p[2], p[3], p[4], p[5], p[6]))
        push!(s.control.schedule, ScheduledActivity(Int32(yr) + a.year, a.icflag, p, a.aux))
        n += 1
    end
    for (k, x) in c.items
        _ev_put!(s, k, x, Int32(yr)); n += 1
    end
    return n
end

_ev_redate(a::ScheduledActivity, yr::Int32) = ScheduledActivity(yr + a.year, a.icflag, a.params, a.aux)

function _ev_put!(s::StandState, k::Symbol, x, yr::Int32)
    cc = s.control
    if k === :multipliers
        push!(cc.multipliers, GrowthMultiplier(x.kind, yr + x.year, x.species, x.value, x.d1, x.d2, x.oneshot))
    elseif k === :htgstp;    push!(cc.htgstp_events, _ev_redate(x, yr))
    elseif k === :fixmort;   push!(cc.fixmort_events, _ev_redate(x, yr))
    elseif k === :fertilize; push!(cc.fertilize_events, _ev_redate(x, yr))
    elseif k === :volume;    push!(cc.volume_events, _ev_redate(x, yr))
    elseif k === :mistpinf;  push!(cc.mistpinf, _ev_redate(x, yr))
    elseif k === :mistpref;  push!(cc.mistpref, (yr + x[1], x[2], x[3]))
    elseif k === :lists
        push!(cc.list_acts, ListActivity(x.code, yr + x.idt, copy(x.params), Int32(length(cc.list_acts) + 1)))
    elseif k === :compute
        push!(cc.compute_defs, (yr + x[1], x[2], x[3]))
    elseif k === :fire
        fs = s.fire
        push!(fs.fire_schedule, (Float32(yr) + x[1], x[2], x[3], x[4], x[5], x[6], x[7]))
        _fire_sync!(fs)
    elseif k === :addtrees
        push!(s.estab.addtrees, AddTreesActivity(yr + x.idt, x.iyr1, x.cmdln, false))
    elseif k === :econ
        ec = s.econ.calc
        push!(ec.events, EconEvent(x.code, Int32(yr + x.date), Int32(length(ec.events) + 1), copy(x.params), Int32(0)))
    else
        error("event monitor: no scheduler for activity store $k")
    end
    return
end
