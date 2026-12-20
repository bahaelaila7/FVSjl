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
_ev_has_cmp(n::EvNode)::Bool = n isa EvBin ? (n.op in (:gt, :ge, :lt, :le, :eq, :ne, :and, :or) || _ev_has_cmp(n.a) || _ev_has_cmp(n.b)) :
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

Evaluate the COMPUTE definitions active at `year` (date ≤ year) against the current
(start-of-cycle) stand, updating `control.compute_vars`, and return the active variables in
declaration order — the per-cycle row for the DBS FVS_Compute table (dbscmpu.f). Mirrors the
COMPUTE evaluation in `cuts!` (same start-of-cycle values), so the IF conditions and the table
agree. `cycle` is the 0-based FVSjl cycle (the event monitor's CYCLE is `cycle + 1`).
"""
function snapshot_compute!(s::StandState, year::Integer, cycle::Integer)
    defs = s.control.compute_defs
    isempty(defs) && return Tuple{String,Float32}[]
    ctx = EventCtx(Int(cycle) + 1, Int(year), s)
    fvscyc = Int(cycle) + 1
    snap = Tuple{String,Float32}[]
    for (cd, nm, ast) in defs
        # A COMPUTE block is a scheduled activity (EVUSRV → OPNEW act 33) that fires ONLY at its
        # date (IDT default 1 = cycle 1; IDT=0 = all cycles), NOT every cycle. So a default
        # `COMPUTE  MYCYC = CYCLE` evaluates once (MYCYC frozen at 1), it does NOT track the cycle.
        # The variable then persists in compute_vars for later IF conditions. (Debug-stamp of live
        # evmon proved MYCYC stays 1 ⇒ FRAC(MYCYC/3)=0.333 ⇒ its THEN thin never fires.)
        _compute_due(Int(cd), s, Int(year), fvscyc) || continue
        v = eval_event(ast, ctx)
        s.control.compute_vars[nm] = v
        push!(snap, (nm, v))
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
    error("event-monitor variable not yet ported: $name")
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
            while j <= n && (isletter(s[j]) || isdigit(s[j])); j = nextind(s, j); end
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
    conds = s.control.conditionals
    isempty(conds) && return
    fvscyc = Int(s.control.cycle) + 1
    s.control.evmon_cycle == Int32(fvscyc) && return
    s.control.evmon_cycle = Int32(fvscyc)
    yr = Int(current_cycle_year(s))
    if fvscyc > 1                                       # EVAGE (evmon.f: not in cycle 1)
        for c in conds
            (c.posted >= 0 && Int(c.posted) + Int(c.iwait) <= yr) && (c.posted = Int32(-1))
        end
    end
    ctx = EventCtx(fvscyc, yr, s)
    # COMPUTE: evaluate event-monitor user variables this cycle BEFORE the IF conditions
    # read them (defs are in declaration order, so a later one may use an earlier one).
    ncd = length(s.control.compute_defs)
    @inbounds for (cd, nm, ast) in s.control.compute_defs
        # COMPUTE fires only at its scheduled date (default cycle 1; 0 = all cycles), then persists —
        # NOT every cycle from the date. See snapshot_compute! / _compute_due.
        _compute_due(Int(cd), s, yr, fvscyc) && (s.control.compute_vars[nm] = eval_event(ast, ctx))
    end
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
        # EVTSTV(1): the COMPUTE activities this pass scheduled into the current cycle
        n2 = length(s.control.compute_defs)
        n2 > ncd || continue
        @inbounds for k in ncd+1:n2
            cd, nm, ast = s.control.compute_defs[k]
            _compute_due(Int(cd), s, yr, fvscyc) && (s.control.compute_vars[nm] = eval_event(ast, ctx))
        end
        ncd = n2
    end
    s.variant isa Ontario && (s.control.evmon_err_cycle = Int32(fvscyc))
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
