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
# logical AND OR NOT (truth = nonzero), the one-argument intrinsics (SQRT EXP ALOG ALOG10 FRAC INT SIN COS TAN ARCSIN
# ARCCOS ARCTAN ABS), the functions of several arguments (TIME, MOD, DECADE, … EVLDX's stand/FFE functions; `_EV_CALL`),
# and variables resolved by `_event_var` (EVTSTV tables, COMPUTE variables, RANN).
# =============================================================================

# --- AST node types (EvNode declared in core/state.jl) ----------------------
struct EvNum <: EvNode; v::Float32; end
struct EvVar <: EvNode; name::String; end
struct EvUn  <: EvNode; op::Symbol; a::EvNode; end
struct EvBin <: EvNode; op::Symbol; a::EvNode; b::EvNode; end
struct EvFun <: EvNode; name::Symbol; a::EvNode; b::EvNode; end   # one-argument intrinsic (b unused)
struct EvAlpha <: EvNode; v::Float32; end                         # a species, SPGROUP or PTGROUP name (a negative instruction, algevl.f:119-131: no EVLDX)
struct EvLeft <: EvNode; loc::Int; end                              # the condition of an IF that did not compile: what stands in IEVCOD from `loc` on
struct EvTime <: EvNode; args::Vector{EvNode}; end                # TIME(v0,y1,v1,…) variadic year-step fn
struct EvCall <: EvNode; name::Symbol; args::Vector{EvNode}; end
struct EvSql <: EvNode; act::Int32; sql::String; end                # a scheduled SQLIN (101) / SQLOUT (102) — dbsevm.f, run by EVTSTV   # functions of several arguments (algevl.f 300-410, evldx.f)

"Per-cycle context the condition reads (extend as variables are needed)."
struct EventCtx
    cycle::Int        # FVS CYCLE: 1-based cycle index
    year::Int         # calendar year of this cycle
    state             # StandState, for stand variables (BBA/SDI/TPA/…)
end

# True when the IF condition contains a comparison / logical operator (EQ NE GT GE LT LE AND OR) — the operators whose ALGEVL result the
# canada/on (metric) build reports as an error (FVS21; MEASURED FVSon_tiered kwcov_on eventmon: every IF with a comparison, `(CYCLE EQ 2)`,
# `(BBA GT 10)`, `(1 EQ 1)`, `(A AND B)`, errors twice per cycle and never fires; `IF (BBA)` and COMPUTE evaluate normally).
_ev_has_cmp(n::EvNode)::Bool = n isa EvCall ? any(_ev_has_cmp, n.args) : n isa EvBin ? (n.op in (:gt, :ge, :lt, :le, :eq, :ne, :and, :or) || _ev_has_cmp(n.a) || _ev_has_cmp(n.b)) :
                               n isa EvUn ? _ev_has_cmp(n.a) : n isa EvFun ? (_ev_has_cmp(n.a) || _ev_has_cmp(n.b)) :
                               n isa EvTime ? any(_ev_has_cmp, n.args) : n isa EvPostfix ? any(_ev_has_cmp, n.items) : false

# --- evaluator (single recursive function, no closures) ---------------------
# ALGEVL (algevl.f) keeps a status bit per stack value: an UNDEFINED value (a variable not known yet, a function's EVLDX
# GOTO 1001, a division by zero) propagates through arithmetic, and DECADE/TIME/INDEX may pick a defined argument past an
# undefined one. jl carries that status as NaN32. Two conditions end the evaluation at once, and are raised as EvAbort:
#   irc 1 — a comparison with an undefined operand (algevl.f:204 GOTO 2010): the whole expression is undefined;
#   irc 2 — an undecipherable code / an EVLDX argument error (evldx.f GOTO 1002, algevl.f GOTO 2020); irc 4 — a stack
#           error (BOUND without 3 arguments, MININDEX/MAXINDEX finding nothing below/above ±1E30; GOTO 2040).
# The early exit matters: operands after it are never evaluated (no RANN/NORMAL draws). A COMPUTE with irc > 1 is deleted
# for the cycle (OPDEL1); an IF condition with irc > 1 is an FVS21 error (evmon.f ERRGRO 21).
# Not modelled: a DEFINED NaN (SQRT/ALOG/ARCSIN of an out-of-domain operand) — the strict oracles trap those (FPE), and
# jl reads such a NaN as undefined.
struct EvAbort <: Exception
    irc::Int
end

"""
    eval_event_rc(n, ctx; compute=false, event=false) -> (value, irc)

ALGEVL (algevl.f) on the expression's postfix code: a REAL register stack XREG with its per-entry "undefined" flags and a
LOGICAL stack LREG. Return code 0 defined, 1 undefined (value NaN32: an undefined result, or a comparison reading an
undefined operand — which exits at once), 2 undecipherable / EVLDX argument error, 3 values left over, 4 stack
under/overflow (e.g. arithmetic on a comparison's result). The value is LREG(1) as 1/0 when the expression ends logical,
else XREG(1); `compute=true` returns XREG(1) regardless — what EVTSTV stores for a COMPUTE (for a logical expression
that is the last value that sat at the bottom of the register stack). `event=true` returns LREG(1) regardless — what EVMON
tests: an expression without a logical result leaves there what an earlier evaluation did.

XREG is COMMON (OPCOM.F77): its values persist from one evaluation to the next, and an undefined operand leaves its
register's old value in place (EVLDX GOTO 1001 does not store). That stale value is what an EVLDX function receives for
an undefined LAST argument — algevl.f:223 checks the definedness of arguments 1..J−1 only (FVS bug, kept). The stand's
register file is `ev_x.xreg`, which run_keyfile copies on to the next stand; LREG (`ev_x.lreg`, `ev_x.xureg`) likewise.
"""
function eval_event_rc(n::EvNode, ctx::EventCtx; compute::Bool = false, event::Bool = false, tr = nothing)::Tuple{Float32,Int}
    m = ctx.state === nothing ? _EvMach(Float32[], Bool[], Bool[], 0, 0, tr) : _EvMach(ctx.state, tr)
    try
        _ev_push!(m, n, ctx)
        tr === nothing || dbg_alg!(m)                        # the closing instruction 0
    catch e
        e isa EvAbort || rethrow()
        return (NaN32, e.irc)
    end
    irc = m.il + m.ix == 1 ? 0 : 3                           # algevl.f 1020: one value left
    (!isempty(m.xu) && m.xu[1]) && return (NaN32, 1)         # LREG(MXL): XREG(1) undefined ⇒ 2010
    irc == 0 || return (NaN32, irc)
    event && return (!isempty(m.l) && m.l[1] ? 1f0 : 0f0, 0)
    (compute || m.il == 0) && return (m.x[1], 0)
    return (m.l[1] ? 1f0 : 0f0, 0)
end

"The expression's value; NaN32 when it is undefined or in error (see `eval_event_rc`)."
eval_event(n::EvNode, ctx::EventCtx)::Float32 = eval_event_rc(n, ctx)[1]

# ALGEVL's registers: `x` = XREG (the persistent register file), `xu` = its undefined flags LREG(MXL−k+1), `l` = the
# logical stack LREG(1…).
mutable struct _EvMach
    x::Vector{Float32}
    xu::Vector{Bool}
    l::Vector{Bool}
    ix::Int
    il::Int
    tr::Any                                                  # a DbgAlg while ALGEVL or EVLDX is traced, else nothing
end
_EvMach(s, tr = nothing) = (e = s.control.ev_x; _EvMach(e.xreg, e.xureg, e.lreg, 0, 0, tr))

function _ev_grow!(m::_EvMach, k::Int)
    while length(m.x) < k; push!(m.x, 0f0); end
    while length(m.xu) < k; push!(m.xu, false); end
    return
end
function _ev_setx!(m::_EvMach, k::Int, v::Float32, u::Bool)
    _ev_grow!(m, k)
    m.x[k] = v; m.xu[k] = u
    return
end
# push a value; NaN32 = undefined: the flag is set and the register keeps its old value (EVLDX GOTO 1001 stores nothing)
function _ev_pushx!(m::_EvMach, v::Float32)
    m.ix += 1
    if isnan(v)
        _ev_grow!(m, m.ix); m.xu[m.ix] = true
    else
        _ev_setx!(m, m.ix, v, false)
    end
    return
end
function _ev_setl!(m::_EvMach, k::Int, b::Bool)
    while length(m.l) < k; push!(m.l, false); end
    m.l[k] = b
    return
end

const _EV_CMPOPS = (:gt, :ge, :lt, :le, :eq, :ne)

function _ev_push!(m::_EvMach, n::EvNode, ctx::EventCtx)
    if n isa EvHole                                          # an operand already on the stack (EvPostfix operator)
        return
    elseif n isa EvPostfix                                   # a malformed postfix (ALGCMP): run it as compiled
        for it in n.items; _ev_push!(m, it, ctx); end
    elseif n isa EvBad                                       # a compile error (only reachable through PPE's ALGEVL)
        throw(EvAbort(2))
    elseif n isa EvNum
        # A literal is a PARMS constant: ALGCMP files it from the top of the pool down (ITCONS = ITOPRM = MAXPRM = 7999,
        # algcmp.f:392-395; opinit.f:26), so its load code is 1000+slot ≥ 7000. The metric builds (ON, BC) link
        # metric/base/evldx.f, whose constant load stops at INSTR < 7000 (evldx.f:77; base: < 9000) — every literal falls
        # through to `IF (INSTR.LE.10000) GOTO 1002`, an argument error (MEASURED instrumented FVSon_up: codes 8995-8999 all
        # IRC=2). So in ON/BC any expression that loads a number is in error: a COMPUTE is left undefined, an IF is FVS21.
        met = ctx.state !== nothing && _metric_variant(ctx.state.variant)
        if m.tr !== nothing
            dbg_alg!(m)
            if _dbg_instr(m.tr) > 0
                dbg_ldx_in!(m, 1); _ev_grow!(m, m.ix + 1); dbg_ldx_out!(m, met ? 2 : 0, met ? m.x[m.ix+1] : n.v)
            end
        end
        met && (_ev_grow!(m, m.ix + 1); m.xu[m.ix+1] = true; throw(EvAbort(2)))      # algevl.f:351 sets the flag first
        _ev_pushx!(m, n.v)
    elseif n isa EvAlpha
        m.tr === nothing || dbg_alg!(m)
        _ev_pushx!(m, n.v)
    elseif n isa EvVar
        # RANN (algkey.f opcode 900 ⇒ evldx.f:126 CALL RANN): one draw from the main stream at each evaluation.
        m.tr === nothing || (dbg_alg!(m); dbg_ldx_in!(m, 1); _ev_grow!(m, m.ix + 1))
        v = try
            (n.name == "RANN" && ctx.state !== nothing) ? rann!(ctx.state.rng) : _event_var(n.name, ctx)
        catch
            _ev_grow!(m, m.ix + 1); m.xu[m.ix+1] = true
            m.tr === nothing || dbg_ldx_out!(m, 2, m.x[m.ix+1]); rethrow()
        end
        _ev_pushx!(m, v)
        m.tr === nothing || dbg_ldx_out!(m, isnan(v) ? 1 : 0, m.x[m.ix])
    elseif n isa EvUn
        _ev_push!(m, n.a, ctx); m.tr === nothing || dbg_alg!(m)
        if n.op === :not                                     # opcode 10: NOT on LREG(ILSTK)
            m.il == 0 && throw(EvAbort(4))
            m.l[m.il] = !m.l[m.il]
        else                                                 # opcode 16: unary minus on XREG(IXSTK)
            m.ix == 0 && throw(EvAbort(4))
            m.xu[m.ix] || _ev_setx!(m, m.ix, -m.x[m.ix], false)
        end
    elseif n isa EvFun                                       # one-argument intrinsics (algevl.f:70-84), REAL*4 libm
        _ev_push!(m, n.a, ctx); m.tr === nothing || dbg_alg!(m)
        m.ix == 0 && throw(EvAbort(4))
        m.xu[m.ix] && return
        x = m.x[m.ix]; nm = n.name
        r = nm === :SQRT ? sqrt(x) : nm === :EXP ? expf(x) : nm === :ALOG ? logf(x) : nm === :ALOG10 ? log10f(x) :
            nm === :FRAC ? x - trunc(x) : nm === :INT ? trunc(x) :            # X − AINT(X), AINT
            nm === :SIN ? fsin(x) : nm === :COS ? fcos(x) : nm === :TAN ? ftan(x) :
            nm === :ARCSIN ? fasin(x) : nm === :ARCCOS ? facos(x) : nm === :ARCTAN ? fatan(x) :
            nm === :ABS ? abs(x) : throw(EvAbort(2))
        isnan(r) ? (m.xu[m.ix] = true) : (m.x[m.ix] = r)    # (a NaN result traps in the strict build; undefined here)
    elseif n isa EvCall || n isa EvTime
        args = n.args
        for a in args; _ev_push!(m, a, ctx); end
        m.tr === nothing || dbg_alg!(m)
        j = length(args)
        m.ix < j && throw(EvAbort(4))
        k0 = m.ix - j + 1
        x = Float32[m.xu[k] ? NaN32 : m.x[k] for k in k0:m.ix]
        ctx.state === nothing || (ctx.state.control.ev_x.ldx_k0 = k0)   # EVLDX(XREG(IXSTK),…): XLDREG(k) = XREG(k0+k−1)
        ldx = m.tr !== nothing && _dbg_isldx(_dbg_instr(m.tr)) && !any(k -> m.xu[k], k0:m.ix-1)
        ldx && dbg_ldx_in!(m, 400 - k0 + 1)
        r = try
            n isa EvTime ? _ev_time(x, ctx.year) : _ev_call(n.name, x, ctx, m.x[m.ix])
        catch e
            e isa EvAbort && e.irc == 2 && (m.xu[k0] = true)
            ldx && dbg_ldx_out!(m, 2, m.x[k0]); rethrow()
        end
        n isa EvCall && n.name === :PARMS && return _ev_parms_regs!(m, j)
        m.ix = k0 - 1
        _ev_pushx!(m, r)
        ldx && dbg_ldx_out!(m, isnan(r) ? 1 : 0, m.x[m.ix])
    else
        b = n::EvBin; op = b.op
        _ev_push!(m, b.a, ctx); _ev_push!(m, b.b, ctx); m.tr === nothing || dbg_alg!(m)
        if op in _EV_CMPOPS                                  # opcodes 2-7: pop two values, push a logical
            m.ix -= 2
            m.ix < 0 && throw(EvAbort(4))
            (m.xu[m.ix+1] || m.xu[m.ix+2]) && throw(EvAbort(1))   # IF EITHER OPERAND IS NOT DEFINED, BRANCH TO EXIT
            a = m.x[m.ix+1]; c = m.x[m.ix+2]
            m.il += 1
            _ev_setl!(m, m.il, op === :gt ? a > c : op === :ge ? a >= c : op === :lt ? a < c :
                               op === :le ? a <= c : op === :eq ? a == c : a != c)
        elseif op === :and || op === :or                     # opcodes 8-9 on the two top logicals
            m.il <= 1 && throw(EvAbort(4))
            m.il -= 1
            m.l[m.il] = op === :and ? (m.l[m.il+1] && m.l[m.il]) : (m.l[m.il+1] || m.l[m.il])
        else                                                 # opcodes 11-15
            m.ix -= 1
            m.ix <= 0 && throw(EvAbort(4))
            u = m.xu[m.ix] || m.xu[m.ix+1]
            if u
                _ev_setx!(m, m.ix, 0f0, true)
                return
            end
            a = m.x[m.ix]; c = m.x[m.ix+1]
            if op === :div && c == 0f0                       # algevl.f:332-333 divide by zero ⇒ undefined
                _ev_setx!(m, m.ix, a, true)
                return
            end
            r = op === :add ? a + c : op === :sub ? a - c : op === :mul ? a * c : op === :div ? a / c :
                powf(a, c)                                   # ** (XREG**XREG, REAL*4 powf)
            _ev_setx!(m, m.ix, r, false)
        end
    end
    return
end

# The instruction PARMS (algevl.f:398-409): the arguments move up by one behind their number, and LREG(1) says whether all are defined.
# It takes them from the first register whatever stands below them.
function _ev_parms_regs!(m::_EvMach, j::Int)
    _ev_grow!(m, j + 1); _ev_setl!(m, j + 1, false); ok = true
    for i in j+1:-1:2
        m.x[i] = m.x[i-1]; m.l[i] = m.xu[j+2-i]; ok &= !m.l[i]
    end
    m.l[1] = ok; m.x[1] = j; m.xu[1] = !ok; m.ix -= j - 1
    return
end

# TIME(v0,y1,v1,y2,v2,…) (algevl.f:303-320): v0 while YEAR < y1, else the vk of the last critical year yk ≤ YEAR (years
# assumed increasing; stop at the first yk > YEAR). The result carries the picked value's status; an undefined year that
# is followed by a value makes the result undefined. ≤ 2 arguments ⇒ v0. NOT the current year — that is YEAR.
function _ev_time(x::Vector{Float32}, iyrcur::Int)::Float32
    j = length(x)
    r = x[1]
    j <= 2 && return r
    k = 2
    while k <= j
        r = x[k - 1]
        if k + 1 <= j
            isnan(x[k]) && return NaN32
            iyrcur >= unsafe_trunc(Int, x[k]) || return r     # IYRCUR.GE.IFIX(year)
            r = x[k + 1]
        end
        k += 2
    end
    return r
end

# Functions of more than one argument (algevl.f:300-410; EVLDX for the stand/extension functions) on their evaluated
# arguments (NaN32 = undefined; postfix order), deciding how undefined arguments propagate.
function _ev_call(nm::Symbol, x::Vector{Float32}, ctx::EventCtx, xlast::Float32 = x[end])::Float32
    j = length(x)
    if nm === :MOD                                            # 301: AMOD; undefined argument or divisor 0 ⇒ undefined
        (j < 2 || isnan(x[1]) || isnan(x[2]) || x[2] == 0f0) && return NaN32
        return rem(x[1], x[2])
    elseif nm === :DECADE                                     # 302: the NDC-th argument, NDC = (IYRCUR−IY(1))/10 + 1
        ndc = clamp(div(ctx.year - _ev_iyr1(ctx), 10) + 1, 1, j)
        return x[ndc]
    elseif nm === :PARMS                                      # 350: the argument count; defined when every argument is
        return any(isnan, x) ? NaN32 : Float32(j)
    elseif nm === :LININT                                     # 360: LININT(x, x1..xn, y1..yn), n ≥ 2 ⇒ ALGSLP
        (j >= 5 && iseven(j - 1)) || return NaN32
        any(isnan, x) && return NaN32
        np = (j - 1) ÷ 2
        return algslp(x[1], view(x, 2:np + 1), view(x, np + 2:j))
    elseif nm === :MIN || nm === :MAX                         # 370: pairwise AMIN1/AMAX1; any undefined ⇒ undefined
        any(isnan, x) && return NaN32
        r = x[1]
        for k in 2:j
            r = nm === :MIN ? min(r, x[k]) : max(r, x[k])
        end
        return r
    elseif nm === :BOUND                                      # 380: BOUND(lo, x, hi) = AMIN1(AMAX1(lo,x),hi)
        j == 3 || throw(EvAbort(4))
        (any(isnan, x) || x[1] >= x[3]) && return NaN32
        return min(max(x[1], x[2]), x[3])
    elseif nm === :MININDEX || nm === :MAXINDEX               # 390: index of the first minimum / maximum
        if j == 1
            return isnan(x[1]) ? NaN32 : 1f0
        end
        any(isnan, x) && return NaN32
        mn = nm === :MININDEX; nk = 0; xv = mn ? 1f30 : -1f30
        for k in 1:j
            (mn ? x[k] < xv : x[k] > xv) && (nk = k; xv = x[k])
        end
        nk == 0 && throw(EvAbort(4))
        return Float32(nk)
    elseif nm === :NORMAL                                     # 400: exactly two defined arguments ⇒ BACHLO(mean, sd, RANN)
        (j != 2 || isnan(x[1]) || isnan(x[2])) && return NaN32
        return bachlo(ctx.state.rng, x[1], x[2])
    elseif nm === :INDEX                                      # 410: INDEX(k, a1..an) = a_k, k = IFIX(.5+k) bounded to [1,n]
        (j < 2 || isnan(x[1])) && return NaN32
        k = clamp(unsafe_trunc(Int, x[1] + 0.5f0), 1, j - 1)
        return x[k + 1]
    end
    # 340 (algevl.f:222-227): EVLDX runs unless one of arguments 1..J−1 is undefined; the LAST argument is not checked
    # (FVS bug, kept) and arrives as its register's stale value.
    for k in 1:j-1; isnan(x[k]) && return NaN32; end
    x[j] = xlast
    return _ev_evldx(nm, ctx, x)
end

# IY(1) (ALGEVL's IYR1): the first year of the simulation.
_ev_iyr1(ctx::EventCtx) = ctx.state === nothing ? ctx.year : Int(ctx.state.control.cycle_year[1])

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
    for (k, (_, nm, ast)) in enumerate(defs)
        ast isa EvSql && continue                         # SQLIN/SQLOUT activities are not COMPUTEs (dbscmpu.f IACT 33)
        d = get(s.control.compute_done, k, nothing)
        (d !== nothing && d[1] == fvscyc) && push!(snap, (nm, d[2]))
    end
    return snap
end
# Every name ALGKEY knows (algkey.f:270-420: operators, functions, the EVTSTV variable groups). A name outside it (and
# not a species / SPGROUP / point-group constant) compiles as a user variable that stays UNDEFINED until a COMPUTE sets
# it (evusrv.f) — FVS_Compute even gets its column.
const _EV_KNOWN_NAMES = Set{String}([
    "AABVBIO", "AABVCRB", "AADBH", "ABA", "ABDFT", "ABS", "ACANCOV", "ACC", "ACCF", "ACCFSP", "ACORNS", "ADBHWTBA",
    "AFOLBIO", "AFOLCRB", "AGE", "AGECMP", "AGMD", "AHTWTBA", "ALL", "ALOG", "ALOG10", "AMAXHS", "AMCUFT", "AMERBIO",
    "AMERCRB", "AMINHS", "AND", "ANUMSS", "ARCCOS", "ARCSIN", "ARCTAN", "ARDEN", "ARDEN2", "ASAWBIO", "ASAWCRB",
    "ASCLASS", "ASCUFT", "ASDI", "ASDI2", "ASDIMAX", "ASPECT", "ASTRDBH", "ATCUFT", "ATOPHT", "ATPA", "AVACC",
    "AVBBA", "AVBBDFT", "AVBMCUFT", "AVBTCUFT", "AVBTPA", "AVMORT", "BABVBIO", "BABVCRB", "BADBH", "BBA", "BBDFT",
    "BCANCOV", "BCCF", "BCCFSP", "BDBHWTBA", "BFOLBIO", "BFOLCRB", "BGMD", "BHTWTBA", "BMAXHS", "BMCUFT", "BMERBIO",
    "BMERCRB", "BMINHS", "BNUMSS", "BOUND", "BRDEN", "BRDEN2", "BSAWBIO", "BSAWCRB", "BSCLASS", "BSCUFT", "BSDI",
    "BSDI2", "BSDIMAX", "BSTRDBH", "BTCUFT", "BTOPHT", "BTPA", "BW%STND", "CARBSTAT", "CENDYEAR", "CLSPVIAB", "COS",
    "COUNTY", "CRBASEHT", "CRBULKDN", "CROWNIDX", "CUT", "CYCLE", "DBA", "DBA%", "DBHDIST", "DCCF", "DCCF%",
    "DECADE", "DISCCOST", "DISCRATE", "DISCREVN", "DTPA", "DTPA%", "DWDVAL", "ECBDFT", "ECCUFT", "ELEV", "EQ",
    "EVPHASE", "EXP", "FIRE", "FIREYEAR", "FISHERIN", "FORSTVAL", "FORTYP", "FRAC", "FUELLOAD", "FUELMODS", "GE",
    "GT", "HABTYPE", "HARVCOST", "HARVREVN", "HERBSHRB", "HTDIST", "INDEX", "INT", "INVYEAR", "IRR", "LAT", "LE",
    "LININT", "LOCCODE", "LONG", "LT", "MAI", "MAX", "MAXINDEX", "MIN", "MININDEX", "MINSOIL", "MOD", "MORT",
    "MPBPROB", "MPBTPAK", "MSPERIOD", "NE", "NO", "NORMAL", "NOT", "NUMTREES", "OLDTARG", "OR", "ORG%CC", "ORGAHT",
    "PAI", "PARMS", "PCTCOST", "PNV", "POINTID", "POTFLEN", "POTFMORT", "POTFTYPE", "POTREINT", "POTSRATE",
    "PROPSTK", "RABVBIO", "RABVCRB", "RANN", "RBDFT", "RFOLBIO", "RFOLCRB", "RMCUFT", "RMERBIO", "RMERCRB",
    "RPRODVAL", "RSAWBIO", "RSAWCRB", "RSCUFT", "RTCUFT", "RTPA", "SALVVOL", "SAMPWT", "SEV", "SILVAHFT", "SIN",
    "SITE", "SIZCLS", "SLOPE", "SMR", "SNAGS", "SPMCDBH", "SQRT", "STATE", "STKCLS", "STRSTAT", "SUMSTAT", "TAN",
    "TIME", "TM%DF", "TM%GF", "TM%STND", "TORCHIDX", "TOTALWT", "TREEBIO", "UNDISCST", "UNDISRVN", "YEAR", "YES"])

# ALGKEY's token order at compile time (algkey.f:950-958): a name not in the keyword tables that is a species alpha code,
# an SPGROUP or a PTGROUP name already defined becomes that constant (ALGSPP/ALGPTG) — ahead of any user variable of the
# same name; one defined only later stays a user variable (EVKEY/EVMKV).
function _ev_resolve_consts(s, n::EvNode)
    if n isa EvVar
        n.name in _EV_KNOWN_NAMES && return n
        c = _ev_alpha_const(n.name, s)
        return c === nothing ? n : EvAlpha(c)
    elseif n isa EvCall
        return EvCall(n.name, EvNode[_ev_resolve_consts(s, a) for a in n.args])
    elseif n isa EvTime
        return EvTime(EvNode[_ev_resolve_consts(s, a) for a in n.args])
    elseif n isa EvBin
        return EvBin(n.op, _ev_resolve_consts(s, n.a), _ev_resolve_consts(s, n.b))
    elseif n isa EvUn
        return EvUn(n.op, _ev_resolve_consts(s, n.a))
    elseif n isa EvFun
        return EvFun(n.name, _ev_resolve_consts(s, n.a), n.b)
    elseif n isa EvPostfix
        return EvPostfix(EvNode[_ev_resolve_consts(s, a) for a in n.items])
    end
    return n
end

# EVUSRV's registration of the user variables a COMPUTE expression reads but nobody defined yet (in expression order),
# after the assigned name: FVS_Compute carries a column for each.
_ev_known(s, nm) = nm in _EV_KNOWN_NAMES || (s.control.ev_x.ppe !== nothing && haskey(_EV_PPE4, nm)) || nm in s.control.compute_names || _ev_alpha_const(nm, s) !== nothing
const _EV_MXTST5 = 399                                 # places in CTSTV5 (OPCOM.F77)
"What EVMKV (evmkv.f) writes when CTSTV5 has no place for another name."
_ev_table_full!(s) = (errgro!(s, 10); errgro!(s, 12); rptl(s, "ISSUED IN EVMKV"); nothing)
function _ev_register_unknown!(s, n::EvNode)
    if n isa EvVar
        nm = n.name
        _ev_known(s, nm) || push!(s.control.compute_names, nm)
    elseif n isa EvCall || n isa EvTime
        for a in n.args; _ev_register_unknown!(s, a); end
    elseif n isa EvBin
        _ev_register_unknown!(s, n.a); _ev_register_unknown!(s, n.b)
    elseif n isa EvUn
        _ev_register_unknown!(s, n.a)
    elseif n isa EvFun
        _ev_register_unknown!(s, n.a)
    elseif n isa EvPostfix
        for a in n.items; _ev_register_unknown!(s, a); end
    end
    return
end

"Resolve an event-monitor variable to its current value. Extend as scenarios need."
# metric/base/evldx.f (the ON/BC builds) converts every test variable as it loads it (evldx.f:89-170 GOTO tables by slot,
# imperial → metric). The slot tables are kept verbatim, quirks included: LAT (TSTV1(37)), BHTWTBA and BSCUFT are divided
# by ACRtoHA, while ACCF/ASDI/ASDIMAX/ARDEN (TSTV2 6, 13-15) are not converted at all; BSTRDBH/ASTRDBH (TSTV4 18-19) are
# ·INtoCM and CROWNIDX (TSTV4 22) ·FTtoM. Slots past each table's end (TSTV1 > 40,
# TSTV2 > 25, TSTV3 > 20, TSTV4 > 25) fall through to the unconverted load.
#   :ha ÷ACRtoHA   :v3 ·FT3pACRtoM3pHA   :b2 ·FT2pACRtoM2pHA   :m ·FTtoM   :cm ·INtoCM
const _EV_METRIC_VAR = Dict{String,Symbol}(
    # TSTV1 (codes 101-160)
    "BTPA" => :ha, "BTCUFT" => :v3, "BMCUFT" => :v3, "BBA" => :b2, "BCCF" => :ha, "BTOPHT" => :m, "BADBH" => :cm,
    "BSDIMAX" => :ha, "BSDI" => :ha, "BRDEN" => :ha, "BRDEN2" => :ha, "BHTWTBA" => :ha, "BSCUFT" => :ha,
    "ELEV" => :m, "SITE" => :m, "LAT" => :ha,
    # TSTV2 (codes 201-238)
    "ATPA" => :ha, "ATCUFT" => :v3, "AMCUFT" => :v3, "ABA" => :b2, "ATOPHT" => :m, "AADBH" => :cm,
    "RTPA" => :ha, "RTCUFT" => :v3, "RMCUFT" => :v3, "AMERBIO" => :ha,
    # TSTV3 (codes 301-312)
    "ACC" => :v3, "MORT" => :v3, "PAI" => :v3, "DTPA" => :ha, "DBA" => :b2,
    # TSTV4 (codes 401-428)
    "BSTRDBH" => :cm, "ASTRDBH" => :cm, "CROWNIDX" => :m)
# The PPE constants AVBTPA…MSPERIOD (algkey.f codes 7001-7010) load through the PARMS branch in base/evldx.f (< 9000); the
# metric branch ends at 7000, so in ON/BC they are argument errors (GOTO 1002).
const _EV_PPE7 = ("AVBTPA", "AVBTCUFT", "AVBMCUFT", "AVBBDFT", "AVBBA", "AVACC", "AVMORT", "TOTALWT", "OLDTARG", "MSPERIOD")

@inline function _ev_metric_cv(k::Symbol, v::Float32)::Float32
    k === :ha && return v / ACRE_TO_HA
    k === :v3 && return v * FT3PACRE_TO_M3PHA
    k === :b2 && return v * FT2PACRE_TO_M2PHA
    k === :m  && return v * _EV_FTtoM
    k === :cm && return v * _EV_INtoCM
    return v
end
const _EV_FTtoM = 0.3048f0; const _EV_INtoCM = 2.54f0; const _EV_CMtoIN = 0.3937f0; const _EV_MtoFT = 3.28084f0
const _EV_HAtoACR = 2.471f0; const _EV_TItoTM = 0.90718f0                       # common/METRIC.F77 PARAMETERs

function _event_var(name::AbstractString, ctx::EventCtx)::Float32
    v = _event_var_raw(name, ctx)
    st = ctx.state
    (st === nothing || !_metric_variant(st.variant)) && return v
    cv = st.control.compute_vars                    # a user variable (TSTV5) is loaded as stored
    ((!isempty(cv) && haskey(cv, name)) || name in st.control.compute_names) && return v
    name in _EV_PPE7 && throw(EvAbort(2))
    k = get(_EV_METRIC_VAR, name, :none)
    return k === :none ? v : _ev_metric_cv(k, v)
end

function _event_var_raw(name::AbstractString, ctx::EventCtx)::Float32
    if ctx.state !== nothing                       # COMPUTE user variables (checked first)
        cv = ctx.state.control.compute_vars
        (!isempty(cv) && haskey(cv, name)) && return cv[name]
        # a COMPUTE variable whose activity has not run yet is UNDEFINED (evtstv.f: its LREG status) — NaN here
        name in ctx.state.control.compute_names && return NaN32
        if ctx.state.control.ev_x.ppe !== nothing                               # a stand of a landscape run
            pv = ppe_ldx(name, ctx.state); pv === nothing || return pv
        end
    end
    tv = _ev_table(name, ctx)
    tv === nothing || return tv
    if ctx.state !== nothing && (name in _EV_FFE_VARS || name == "FIRE" || name == "MINSOIL" || name == "FIREYEAR")
        return name in _EV_FFE_VARS ? _ev_ffe_var(name, ctx.state) : _ev_fire_var(name, ctx.state)
    end
    name == "CYCLE" ? Float32(ctx.cycle) :
    name == "YEAR"  ? Float32(ctx.year) :
    (name == "NO" || name == "ALL") ? 0f0 :    # constant 0.0 (evtstv.f:82,281, code 112)
    name == "YES" ? 1f0 :                       # constant 1.0 (evtstv.f:81, code 111)
    name == "BBA"  ? stand_ba(ctx.state) / ctx.state.plot.gross_space :
    name == "BSDI" ? stand_sdi_reineke(ctx.state) :                 # SDIBC (Reineke SDI, evtstv.f:116)
    name == "LOCCODE" ? Float32(stand_kodfor(ctx.state)) :          # evtstv.f TSTV1(60)=KODFOR (code 160, FVS 60c3adeb)
    # SILVAH (NE only; 0 elsewhere): BRDEN2 = TSTV1(18) = RDCLS2(0,0.,999.,1,CRD,0)/GROSPC — the before-cut SILVAH
    # relative density over PROB (evtstv.f:294-295, code 118); SILVAHFT = TSTV1(48) = ISILFT from SILFTY
    # (evtstv.f:322, code 148). Both read the pre-thin stand, as FVS's phase-1 load does.
    name == "BRDEN2" ? silvah_rdcls2(ctx.state, ctx.state.trees.tpa, 0, 0f0, 999f0) / ctx.state.plot.gross_space :
    name == "SILVAHFT" ? Float32(silvah_forest_type(ctx.state)) :
    # SSTAGE structural-stage event vars (sstage.f:617-650; need STRCLASS on): see `_ev_sstv!`.
    name in _EV_SST_NAMES ? (ctx.state === nothing ? NaN32 : _ev_sst_var(name, ctx)) :
    name == "TPA"  ? stand_tpa(ctx.state) / ctx.state.plot.gross_space :
    # AGE = initial stand age + ELAPSED years (evtstv.f:260 TSTV1(2)=IAGE+IY(ICYC)−IY(1)); `stand_age` is
    # the fixed inventory age, so add (current year − inventory year), exactly as the .sum age does
    # (summary.jl). Was the bare `stand_age` — it omitted the elapsed term (a GAP; untested keyword path).
    name == "AGE"  ? Float32(stand_iage(ctx.state) + (ctx.year - Int(ctx.state.control.cycle_year[1]))) :
    # PPE's variables (algkey.f 7001-7010, TSTV4 9): `ppe_ldx` above answers in a landscape run. Without PPE, EVLDX loads them as constants
    # PARMS(INSTR-1000) (evldx.f:47-52), an unused PARMS slot, 0.
    (name in _EV_PPE7 || name == "SELECTED" || name == "AVBACC" || name == "AVBMORT") ? 0f0 :
    # TM%STND/TM%DF/TM%GF (TSTV4 1-3): no routine EVSET4s them (the DFTM model never registers its defoliation), so
    # LTSTV4 stays .FALSE. ⇒ undefined (evldx.f:65).
    (name == "TM%STND" || name == "TM%DF" || name == "TM%GF") ? NaN32 :
    # Extension-set TSTV4 variables (evtstv.f:649-660): defined only while the extension's EVSET4 holds (EVUST4 clears).
    (i4 = get(_EV_TSTV4, name, 0)) > 0 ? (ctx.state === nothing ? NaN32 : get(ctx.state.control.ev_x.tstv4, i4, NaN32)) :
    (ac = _ev_alpha_const(name, ctx.state)) !== nothing ? ac :
    # Unreachable for a name EVMON loaded: every _EV_KNOWN_NAMES variable is set in the EVTSTV tables or handled
    # above (checked by COMPUTE/IF-ing each one on an SN stand). A hit means a variable lost its loader.
    name in _EV_KNOWN_NAMES ? error("event-monitor variable has no loader: $name") :
    NaN32                                      # a name FVS does not know is a never-computed user variable (EVUSRV)
end

# TSTV4 slots set by the extensions through EVSET4 / cleared by EVUST4 (evtstv.f:198-238): MPB (4, 6), budworm (5),
# ECON (30-39, 46-50).
const _EV_TSTV4 = Dict("MPBTPAK" => 4, "BW%STND" => 5, "MPBPROB" => 6,
                       "DISCCOST" => 30, "DISCREVN" => 31, "FORSTVAL" => 32, "HARVCOST" => 33, "HARVREVN" => 34,
                       "IRR" => 35, "PCTCOST" => 36, "PNV" => 37, "RPRODVAL" => 38, "SEV" => 39, "DISCRATE" => 46,
                       "UNDISCST" => 47, "UNDISRVN" => 48, "ECCUFT" => 49, "ECBDFT" => 50)
ev_set4!(s::StandState, i::Int, v::Float32) = (s.control.ev_x.tstv4[i] = v; nothing)     # EVSET4 (evtstv.f:649)
ev_unset4!(s::StandState, i::Int) = (delete!(s.control.ev_x.tstv4, i); nothing)          # EVUST4 (evtstv.f:654)

# ============================================================================================================
# EVTSTV test-variable tables (evtstv.f). Group 1 (TSTV1, "before thin", known in both phases) and group 3 (TSTV3,
# known from cycle 2) are loaded at EVMON phase 1; group 2 (TSTV2, "after thin") at phase 2, after CUTS. A group-2
# variable read in phase 1, or a group-3 one in cycle 1, is UNDEFINED (evldx.f:91-99 GOTO 1001 ⇒ ALGEVL IRC=1).
# ============================================================================================================
# The FIA-NVB biomass/carbon variables (evtstv.f:271-278 TSTV1(51-58), :518-551 TSTV2(22-37)): tons/acre from the
# OAGBIOCUR… / OAGBIOREM… PCTILE totals, which only LFIANVB (the FIAVBC keyword) fills (gradd.f:323, cuts.f:1792);
# fvs.f:253's inventory pass and the COMMON zero leave them 0 otherwise.
const _EV_BIO_B = ("BABVBIO", "BMERBIO", "BSAWBIO", "BFOLBIO", "BABVCRB", "BMERCRB", "BSAWCRB", "BFOLCRB")
const _EV_BIO_AR = ("AABVBIO", "RABVBIO", "AMERBIO", "RMERBIO", "ASAWBIO", "RSAWBIO", "AABVCRB", "RABVCRB", "AMERCRB",
                    "RMERCRB", "ASAWCRB", "RSAWCRB", "AFOLBIO", "RFOLBIO", "AFOLCRB", "RFOLCRB")
const _EV_G2 = Set(["ATPA", "ATCUFT", "AMCUFT", "ABDFT", "ABA", "ACCF", "ATOPHT", "AADBH", "RTPA", "RTCUFT", "RMCUFT",
                    "RBDFT", "ASDIMAX", "ASDI", "ARDEN", "ADBHWTBA", "ARDEN2", "ASDI2", "AHTWTBA", "ASCUFT", "RSCUFT", "AGMD",
                    _EV_BIO_AR...])
# ORG%CC / ORGAHT = TSTV3(11/12) (evtstv.f:485-488): group 3, GETORGV (organon/getorgv.f OCC/OAHT; base/exorganon.f 0).
const _EV_G3 = Set(["ACC", "MORT", "PAI", "DTPA", "DTPA%", "DBA", "DBA%", "DCCF", "DCCF%", "ORG%CC", "ORGAHT"])

# DENSE's stand sums (dense.f:155-297): TPROB, BA, RELDEN, RMSQD, AVH — as jl's .sum rows compute them.
function _ev_dense(s::StandState; cycle0::Bool = false)
    x = s.control.ev_x.api_dense
    x === nothing || return (tprob = x.tprob, ba = x.ba, relden = x.relden, rmsqd = x.rmsqd, avh = x.avh)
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

# DR016 (dense.f:166-251): Zeide's generalized mean diameter (ΣPROB·D^1.605 over D ≥ DBHSDI, species-major IND1
# order) / TPROB, ^(1/1.605); 0 with no trees or TPROB 0.
function _ev_dr016(s::StandState, tprob::Float32)::Float32
    t = s.trees; thr = s.control.dbh_zeide; z = 0f0
    (t.n > 0 && tprob > 0f0) || return 0f0
    @inbounds for i in _ind1_order(s)
        d = t.dbh[i]
        d >= thr && (z = z + t.tpa[i] * fpow(d, 1.605f0))
    end
    return fpow(z / tprob, 1f0 / 1.605f0)
end

# SMR (evtstv.f:324-339): the PROB-weighted mean dwarf-mistletoe rating (MISGET; 0 without the mistletoe model).
function _ev_smr(s::StandState)::Float32
    t = s.trees
    t.n >= 1 || return 0f0
    prb = 0f0; dmr = 0f0
    @inbounds for i in 1:t.n
        prb = prb + t.tpa[i]
        dmr = dmr + Float32(_ev_misget(s, i)) * t.tpa[i]
    end
    return prb < 0.000001f0 ? 0f0 : dmr / prb
end

_ev_rden(ba_g::Float32, rmsqd::Float32) = rmsqd == 0f0 ? 0f0 : ba_g / fpow(rmsqd, 0.5f0)   # TSTV1(17)/TSTV2(15)

# FISHER (vbase/evpred.f:35-187): the R5 fisher resting-habitat suitability index FINDX — 0 unless FFE is active and the
# stand is an R5 California forest (NC except IFOR 4/5, CA/OC IFOR < 6, SO 3 < IFOR < 10, all of WS) with trees. Canopy
# cover of the trees at least half the height of the record where the PROB from the tallest down first exceeds 10% of
# TPROB (DBH ≥ 1, ICR ≥ 31; RDPSRT(HT) order), small-tree BA 5-20.0787", the PROB-weighted hardwood DBH, the largest live
# DBH, the slope and FMEVMSN's largest softwood snag DBH (fmevmon.f:980-990) in a logistic. REAL*4 throughout.
function _ev_fisher(s::StandState, tprob::Float32)::Float32
    D = dbg(s, "FISHER"); D && rpt(s, "(' ENTERING SUBROUTINE EVPDEF, ENTRY FISHER, CYCLE =',I4)", dbg_icyc(s))
    none() = (D && rptl(s, " LEAVING FISHER, TEMP,FINDX= ", 0f0, 0f0); 0f0)
    _ev_fmatv(s) || return none()
    v = s.variant; ifor = Int(s.plot.forest_idx)
    ok = v isa Klamath ? (ifor != 4 && ifor != 5) : (v isa CentralCalifornia || v isa OregonCoast) ? ifor < 6 :
         v isa SouthCentralOregon ? (ifor > 3 && ifor < 10) : v isa WestSierra
    ok || return none()
    t = s.trees; n = t.n
    n <= 0 && return none()
    idx = Vector{Int32}(undef, n)
    rdpsrt!(n, t.height, idx, true)
    ccpct = 0f0; sumpin = 0f0; htmax = 0f0
    D && rptl(s, " INDEX = ", idx...)
    @inbounds for k in 1:n
        i = Int(idx[k]); p = t.tpa[i]
        D && rptl(s, " IN FISHER CCPCT1, SUMPIN,ISRTI,P,HT,HTMAX,TPROB= ", sumpin, i, p, t.height[i], htmax, tprob)
        (t.dbh[i] < 1f0 || t.crown_pct[i] < 31) && continue
        if t.height[i] >= htmax
            ccpct = ccpct + p * fpow(stored_crwdth(s, i), 2f0)
            sumpin = sumpin + p
            D && rptl(s, " ISRTI,P,CRWDTH,CCPCT,SUMPIN= ", i, p, stored_crwdth(s, i), ccpct, sumpin)
        end
        (sumpin > tprob * 0.10f0 && htmax == 0f0) && (htmax = t.height[i] * 0.50f0)
    end
    ccpct = 100f0 * ccpct * 0.785398f0 / 43560f0
    basm = 0f0; adhw = 0f0; sumtpa = 0f0; dmax = 0f0
    @inbounds for i in 1:n
        sp = Int(t.species[i]); d = t.dbh[i]; p = t.tpa[i]
        d > dmax && (dmax = d)
        (d >= 5f0 && d < 20.0787f0) && (basm = basm + 0.0054542f0 * p * d * d)
        hw = v isa WestSierra ? (sp == 7 || sp == 11) : v isa Klamath ? (sp == 5 || sp == 7 || sp == 8 || sp == 11) :
             (v isa CentralCalifornia || v isa OregonCoast) ? sp >= 26 :
             v isa SouthCentralOregon ? ((21 <= sp <= 31) || sp == 33) : false
        hw && (adhw = adhw + d * p; sumtpa = sumtpa + p)
    end
    D && rptl(s, " IN FISHER DMAX,ADHS,SUMTPA,BASM,CCPCT= ", dmax, adhw, sumtpa, basm, ccpct)
    dsnmax = 0f0                                           # FMEVMSN: largest softwood (LSW) snag DBH over NSNAG
    sn = s.fire.snags
    @inbounds for i in eachindex(sn.sp)
        fm_canopy_lsw(Int(sn.sp[i]), v) && sn.dbh[i] > dsnmax && (dsnmax = sn.dbh[i])
    end
    D && rptl(s, " IN FISHER DSNMAX= ", dsnmax)
    dmax = dmax * 2.54f0; dsnmax = dsnmax * 2.54f0
    adhw = sumtpa > 0f0 ? (adhw / sumtpa) * 2.54f0 : 0f0
    basm = basm * 0.2295643f0
    slope = s.plot.slope
    D && rptl(s, " IN FISHER, CCPCT,BASM,ADHW,DMAX,SLOPE,DSNMAX= ", ccpct, basm, adhw, dmax, slope, dsnmax)
    x1 = ccpct > 0f0 ? log10f(ccpct) : 0f0
    x2 = basm > 0f0 ? log10f(basm) : 0f0
    x3 = adhw > 0f0 ? log10f(adhw) : 0f0
    x4 = dmax > 0f0 ? log10f(dmax) : 0f0
    x5 = slope > 0f0 ? log10f(slope * 100f0) : 0f0
    temp = -22.1217941f0 + 2.461062f0 * x1 + 2.15615937f0 * x2 + 0.47133361f0 * x3 + 4.55271635f0 * x4 +
           2.16130549f0 * x5 + 0.00793579f0 * dsnmax
    x = expf(temp) / (1f0 + expf(temp))
    D && rptl(s, " LEAVING FISHER, TEMP,FINDX= ", temp, x)
    return x
end

# GETORGV(1|2) (evtstv.f:485-488): ORGANON's OCC/OAHT (organon/getorgv.f) — the crown closure 100·(1−e^(−CC/100)) and
# HT40 EXECUTE2 set at the start of its last growth (execute2.f:343-363); base/exorganon.f's stub gives 0 elsewhere.
"""
    ev_organon_sog!(s, buf, spgrp, cch, ib)

organon/execute2.f:343-363 — the event-monitor ORGANON variables at the start of growth: OCC2 = 100·(1−EXP(−0.01·CC)),
CC = CCH(1) of CRNCLO(0, 0.0, …) (`cch`, the variant's crown-closure profile of the SOG tree list), and OAHT2 = HT40,
HTFORTY(0.0, VERSION, IB, …) (statsorg.f:69-113: the expansion-weighted height of the 40 largest big-6 trees per acre in
1-inch DBH classes, IB = 5 SWO / 3 NWO). EXECUTE hands them back as OCC/OAHT (oc/op dgdriv.f), which GETORGV gives the
next EVMON (evtstv.f:485-487).
"""
function ev_organon_sog!(s::StandState, buf, spgrp::AbstractVector{Int32}, cch::AbstractVector{Float32}, ib::Int)
    ex = s.control.ev_x
    htcl = zeros(Float32, 100); trcl = zeros(Float32, 100)
    @inbounds for i in 1:buf.ntrees
        Int(spgrp[i]) <= ib || continue
        id = min(unsafe_trunc(Int, buf.dbh1[i]) + 1, 100)
        e = buf.expan1[i]
        htcl[id] = htcl[id] + buf.ht1or[i] * e
        trcl[id] = trcl[id] + e
    end
    totht = 0f0; tottr = 0f0
    @inbounds for i in 100:-1:1
        totht = totht + htcl[i]; tottr = tottr + trcl[i]
        if tottr > 40f0
            trdiff = trcl[i] - (tottr - 40f0)
            totht = totht - htcl[i] + ((htcl[i] / trcl[i]) * trdiff)
            tottr = 40f0
            break
        end
    end
    ex.org_oaht = tottr > 0f0 ? totht / tottr : 0f0
    ex.org_occ = 100f0 * (1f0 - expf(-0.01f0 * cch[1]))
    return
end
_ev_wants_org(s::StandState) = !isempty(s.control.conditionals) || !isempty(s.control.compute_defs)

_ev_getorgv(s::StandState) = (s.variant isa OregonCoast || s.variant isa Olympic) ?
                             (s.control.ev_x.org_occ, s.control.ev_x.org_oaht) : (0f0, 0f0)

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
    d = c.ev_tstv
    c.ev_x.api === nothing || api_tstv!(c.ev_x.api::ApiCommon, s)                # an API caller still sees the last cycle's values
    empty!(d); c.ev_tstv_cycle = Int32(fvscyc)
    dn = _ev_dense(s; cycle0 = fvscyc == 1)
    d["YEAR"] = Float32(yr)
    d["AGE"] = Float32(stand_iage(s) + (yr - Int(c.cycle_year[1])))       # TSTV1(2) = IAGE+IY(ICYC)−IY(1)
    d["BTPA"] = dn.tprob / g
    sf = c.ev_sumf
    for k in (:rem_tpa, :rem_cuft, :rem_mcuft, :rem_scuft, :rem_bdft); delete!(sf, k); end   # this cycle's CUTS fills them
    if !isempty(sf)                                                            # OCVCUR(7)… (PCTILE totals of this row)
        haskey(sf, :cuft_vol)       && (d["BTCUFT"] = sf[:cuft_vol] / g)
        haskey(sf, :merch_cuft_vol) && (d["BMCUFT"] = sf[:merch_cuft_vol] / g)
        haskey(sf, :bdft_vol)       && (d["BBDFT"]  = sf[:bdft_vol] / g)
        haskey(sf, :saw_cuft_vol)   && (d["BSCUFT"] = sf[:saw_cuft_vol] / g)
    end
    if _metric_variant(s.variant)
        # The metric vols.f (canada/on, canada/bc) never load MCFV/SCFV (merch lives in WK1) and BC zeroes BFV (bc/vols.f:238),
        # so OMCCUR(7)/OSCCUR(7) — and BC's OBFCUR(7) — are 0 (MEASURED FVSon_up/FVSbc_up BMCUFT = BSCUFT = BBDFT = 0).
        d["BMCUFT"] = 0f0; d["BSCUFT"] = 0f0
        haskey(sf, :bdft_vol) || (d["BBDFT"] = 0f0)
    end
    d["BBA"] = dn.ba / g
    d["BCCF"] = dn.relden                                                      # TSTV1(8) = RELDEN (no /GROSPC)
    d["BTOPHT"] = dn.avh
    d["BADBH"] = dn.rmsqd
    d[" TPROB"] = dn.tprob; d[" BA"] = dn.ba        # this DENSE's raw TPROB/BA for phase 2 without removal (no FVS name has a blank)
    d["YES"] = 1f0; d["NO"] = 0f0; d["ALL"] = 0f0
    d["CYCLE"] = Float32(fvscyc)
    d["NUMTREES"] = Float32(s.trees.n)
    d["BSDIMAX"] = sdical_xmax(s)                                            # BTSDIX = SDICAL (grincr.f:243)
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
    d["HABTYPE"] = ev_icl5(s)                                                   # TSTV1(26) = ICL5 (evtstv.f:310)
    d["SITE"] = stndsi(s)                                                       # TSTV1(35)
    d["CUT"] = 0f0
    d["FORTYP"] = Float32(p.forest_type); d["SIZCLS"] = Float32(p.size_class); d["STKCLS"] = Float32(p.stocking_class)
    d["PROPSTK"] = 1f0 / g
    fvscyc == 1 && _ev_icage!(s)
    d["AGECMP"] = Float32(p.computed_age)
    d["SILVAHFT"] = Float32(silvah_forest_type(s))
    d["BSDI2"] = _ev_sdi_zeide(s)                                              # SDIBC2
    d["BGMD"] = _ev_dr016(s, dn.tprob)                                         # TSTV1(59) = DR016
    d["FISHERIN"] = _ev_fisher(s, dn.tprob)                                   # TSTV1(49) = FISHER(FINDX)
    d["SMR"] = _ev_smr(s)                                                      # TSTV1(34)
    d["LOCCODE"] = Float32(stand_kodfor(s))
    for nm in _EV_BIO_B; d[nm] = 0f0; end                                     # TSTV1(51-58): 0 without LFIANVB
    c.fia_nvb && fiavbc_ev_before!(d, s)                                       # (OAGBIOCUR(7)/GROSPC)/2000 … (FIAVBC)
    r = c.ev_row
    r === nothing || (d["MAI"] = Float32(r.mai))                               # TSTV1(45) = BCYMAI(ICYC)
    ex = c.ev_x                                                                # SUMSTAT's IOSUM rows, BCCFSP
    while length(ex.rows) < fvscyc; push!(ex.rows, nothing); end
    ex.rows[fvscyc] = r
    ex.cur = _ev_iosum_cur(r)
    _ev_scan_uses!(s)
    ex.ifmyr1 = Int32(-1)                                                      # FMSDIT (grincr.f:230): IFMYR1 = −1
    ex.salv = nothing                                                          # this cycle's CUTS runs FMSALV afresh
    empty!(ex.cutrecs); ex.wk2cut = nothing                                    # cuts.f:356-357 WK3 = 0 at every CUTS
    :BCCFSP in ex.uses && (ex.bccfsp = _ev_reldsp(s))
    ex.cut = false                                                             # cuts.f:324 zeroes the removal dists
    @views fill!(ex.dist[:, 7:11], 0f0); @views fill!(ex.dist[:, 13], 0f0)
    if :DBHDIST in ex.uses                                                     # ONTCUR/OCVCUR/… = GRADD's (fvs.f:244)
        _ev_cur_dists!(s)
    end
    ex.api === nothing ? _ev_sstage!(s, 1) : _api_ev_stale!(s, 1)              # (the API has had SSTAGE run before stop point 1)
    q = c.ev_prev_row                                                          # group 3 (evtstv.f:466-480), ICYC ≥ 2
    if fvscyc >= 2
        occ, oaht = _ev_getorgv(s)
        d["ORG%CC"] = occ; d["ORGAHT"] = oaht
    end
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

# SSTAGE(1) (grincr.f:251): OSTRST, EVSET4 B*, EVUST4 A*; SSTAGE(2) (grincr.f:355)
function _ev_sstage!(s::StandState, k::Int)
    ex = s.control.ev_x; on = s.control.strclass_on
    (on && :STRSTAT in ex.uses) && _ev_ostrst!(s, k)
    if :SSTAGEVAR in ex.uses
        k == 1 && @views fill!(ex.sstv[:, 2], NaN32)
        on && _ev_sstv!(s, k)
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
    rem.tpa > 0f0 && (d["FISHERIN"] = _ev_fisher(s, dn.tprob))               # evtstv.f:499-502 (ONTREM(7) > 0)
    d["ATPA"] = dn.tprob / g
    d["ABA"] = dn.ba / g
    d["ACCF"] = dn.relden
    d["ATOPHT"] = dn.avh
    d["AADBH"] = dn.rmsqd
    # grincr.f:318-321: DENSE re-runs after CUTS only when ONTREM(7) > 0, so with nothing removed ATTPA/ATBA/ATCCF/ATAVH/
    # ATAVD (:324-329) are the LAST DENSE's — the phase-1 B-values. A cut method that removed nothing has still compacted
    # the zero-PROB records (cuts.f:255-275), and re-summing over that order moved ATPA 1 ULP (MEASURED FVSne_autstk
    # 66746760010538 THINAUTO, no removal: A3 2025 1362.2269 live vs 1362.2268).
    nodense = !(rem.tpa > 0f0) && haskey(d, " TPROB")
    if nodense
        d["ATPA"] = d["BTPA"]; d["ABA"] = d["BBA"]; d["ACCF"] = d["BCCF"]
        d["ATOPHT"] = d["BTOPHT"]; d["AADBH"] = d["BADBH"]
        dn = (tprob = d[" TPROB"], ba = d[" BA"], relden = d["BCCF"], rmsqd = d["BADBH"], avh = d["BTOPHT"])
    end
    sf = c.ev_sumf
    # ONTREM(7)/OCVREM(7)/OMCREM(7)/OBFREM(7)/OSCREM(7): the PCTILE removal totals of this CUTS (cuts.f:1772-1786)
    rt = get(sf, :rem_tpa, 0f0); rc = get(sf, :rem_cuft, 0f0); rm = get(sf, :rem_mcuft, 0f0)
    rb = get(sf, :rem_bdft, 0f0); rs = get(sf, :rem_scuft, 0f0)
    rem.tpa > 0f0 || (rt = 0f0; rc = 0f0; rm = 0f0; rb = 0f0; rs = 0f0)
    met = _metric_variant(s.variant)
    met && (rm = 0f0; rs = 0f0)                                                # CMCUT = Σ PREM·MCFV with MCFV ≡ 0 (metric vols.f)
    d["RTPA"] = rt / g; d["RTCUFT"] = rc / g; d["RMCUFT"] = rm / g
    d["RBDFT"] = rb / g; d["RSCUFT"] = rs / g
    d["ASDIMAX"] = sdical_xmax(s)                                            # ATSDIX (grincr.f:332)
    d["ASDI"] = stand_sdi_reineke(s)                                           # SDIAC
    d["ASDI2"] = _ev_sdi_zeide(s)                                              # SDIAC2
    d["ARDEN"] = _ev_rden(d["ABA"], dn.rmsqd)
    haskey(sf, :cuft_vol)       && (d["ATCUFT"] = (sf[:cuft_vol] - rc) / g)
    haskey(sf, :merch_cuft_vol) && (d["AMCUFT"] = (sf[:merch_cuft_vol] - rm) / g)
    haskey(sf, :bdft_vol)       && (d["ABDFT"]  = (sf[:bdft_vol] - rb) / g)
    haskey(sf, :saw_cuft_vol)   && (d["ASCUFT"] = (sf[:saw_cuft_vol] - rs) / g)
    if met                                                                     # OMCCUR/OSCCUR (and BC's OBFCUR) ≡ 0
        d["AMCUFT"] = 0f0; d["ASCUFT"] = 0f0
        haskey(sf, :bdft_vol) || (d["ABDFT"] = 0f0)
    end
    adw, ahw = _ev_wtba(s, dn.ba)
    d["ADBHWTBA"] = adw; d["AHTWTBA"] = ahw
    d["ARDEN2"] = silvah_rdcls2(s, s.trees.tpa, 0, 0f0, 999f0) / g
    d["AGMD"] = nodense ? d["BGMD"] : _ev_dr016(s, dn.tprob)                  # TSTV2(38) = DR016 (post-CUTS DENSE)
    for nm in _EV_BIO_AR; d[nm] = 0f0; end                                    # TSTV2(22-37): 0 without LFIANVB
    c.fia_nvb && fiavbc_ev_after!(d, s, rem.tpa > 0f0)                         # (OAGBIO(CUR−REM)(7)/GROSPC)/2000 … (FIAVBC)
    ex = c.ev_x
    :ACCFSP in ex.uses && (ex.accfsp = _ev_reldsp(s))                          # ACCFSP = RELDSP after CUTS (evtstv.f:528)
    (:DBHDIST in ex.uses && ex.cut) && _ev_res_dist!(s)                        # ONTRES (cuts.f:1845)
    ex.api === nothing ? _ev_sstage!(s, 2) : _api_ev_stale!(s, 2)              # (… and before stop point 3)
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

# ============================================================================================================
# EVLDX functions (evldx.f, MYSTR codes algkey.f:280-330). Each returns NaN32 for evldx.f GOTO 1001 (undefined) and
# throws EvAbort(2) for GOTO 1002 (an argument error ⇒ ALGEVL IRC=2). Arguments arrive defined (algevl.f:340-345).
# ============================================================================================================
_ev_ispc(x::Float32) = x >= 0f0 ? unsafe_trunc(Int, x + 0.5f0) : unsafe_trunc(Int, x - 0.5f0)   # IFIX(X±.5)
_ev_nint(x::Float32) = unsafe_trunc(Int, x + 0.5f0)                                               # IFIX(X+.5)
# species J > MAXSP, or an SPGROUP −J beyond NSPGRP (evldx.f GOTO 1002)
_ev_bad_species(s, J::Int) = J > nspecies(s.variant) || (J < 0 && length(s.control.sp_groups) < -J)
# J = 0 all species, J > 0 the species, J < 0 a member of SPGROUP −J (the LINCL test of evldx.f / fmevmon.f)
_ev_in_species(s, J::Int, sp::Integer) = J == 0 || J == sp || (J < 0 && Int32(sp) in s.control.sp_groups[-J])

function _ev_evldx(nm::Symbol, ctx::EventCtx, x::Vector{Float32})::Float32
    ctx.state === nothing && return NaN32
    s = ctx.state::StandState
    _metric_variant(s.variant) && return _ev_evldx_metric(nm, ctx, s, x)
    return _ev_evldx_imp(nm, ctx, s, x)
end

# metric/base/evldx.f (ON, BC): the function blocks take their DBH/height bounds in cm/m (·CMtoIN, ·MtoFT before the call)
# and convert the result to metric; the argument checks that differ from base are SPMCDBH L ≤ 14 (no sawlog attribute,
# evldx.f:248), DBHDIST I ≤ 11 (no OSCCUR/OSCREM, :589) and SUMSTAT J ≤ 17 (:641). Results are converted only when
# defined (an undefined result is GOTO 1001 before the conversion). Conversions follow the Fortran statement order:
# `RVAL * TItoTM / ACRtoHA` is (RVAL·TItoTM)/ACRtoHA.
function _ev_evldx_metric(nm::Symbol, ctx::EventCtx, s::StandState, x::Vector{Float32})::Float32
    na = length(x)
    _cv(f, r) = isnan(r) ? r : f(r)
    if nm === :SPMCDBH                                        # evldx.f:281-284 bounds; :491-535 result by attribute L
        y = copy(x)
        na >= 4 && (y[4] = x[4] * _EV_CMtoIN); na >= 5 && (y[5] = x[5] * _EV_CMtoIN)
        na >= 6 && (y[6] = x[6] * _EV_MtoFT);  na >= 7 && (y[7] = x[7] * _EV_MtoFT)
        r = _ev_spmcdbh(ctx, y)
        isnan(r) && return r
        L = unsafe_trunc(Int, x[1] + 0.5f0)
        k = L == 1 ? :ha : L == 2 ? :b2 : L == 3 ? :v3 : L == 5 ? :cm : L == 6 ? :m : L == 9 ? :v3 : L == 10 ? :cm :
            11 <= L <= 14 ? :ha : :none                       # 4 (board ft), 7 (cover %), 8 (DMR) unconverted
        return _ev_metric_cv(k, r)
    elseif nm === :SUMSTAT                                    # evldx.f:636-662
        na < 2 && throw(EvAbort(2))
        i = _ev_nint(x[1]); j = _ev_nint(x[2])
        (i <= 0 || i > MAXCY1) && return NaN32
        (j <= 0 || j > 17) && throw(EvAbort(2))
        r = _ev_sumstat(s, ctx, x)
        k = (j == 3 || j == 7) ? :ha : (j == 4 || j == 5 || j == 8 || j == 9 || j == 15 || j == 16) ? :v3 :
            j == 11 ? :b2 : j == 13 ? :m : :none
        return _cv(v -> _ev_metric_cv(k, v), r)
    elseif nm === :DBHDIST                                    # evldx.f:586-634: every attribute ·INtoCM (sic)
        na < 2 && throw(EvAbort(2))
        i = _ev_nint(x[1]); (i <= 0 || i > 11) && throw(EvAbort(2))
        return _cv(v -> v * _EV_INtoCM, _ev_dbhdist(s, x))
    elseif nm === :HTDIST                                     # evldx.f:1117 XLDREG(1) = HT(ISRTI)·FTtoM
        return _cv(v -> v * _EV_FTtoM, _ev_htdist(s, x))
    elseif nm === :ACORNS                                     # evldx.f:1295 ·LBtoKG/ACRtoHA
        return _cv(v -> (v * LB_TO_KG) / ACRE_TO_HA, _ev_acorns(s, x))
    elseif nm === :STRSTAT                                    # evldx.f:890-899 X by attribute L
        r = _ev_strstat(s, x)
        L = _ev_nint(x[1])
        f = (L == 1 || L == 11 || L == 21) ? _EV_INtoCM : (2 <= L <= 5 || 12 <= L <= 15 || 22 <= L <= 25) ? _EV_FTtoM :
            (L == 10 || L == 20 || L == 30) ? _EV_HAtoACR : 1f0
        return _cv(v -> v * f, r)
    elseif nm in _EV_FFE_FUNS
        y = x
        if nm === :SNAGS                                      # evldx.f:737-740 bounds (args 4-7)
            y = copy(x)
            na >= 4 && (y[4] = x[4] * _EV_CMtoIN); na >= 5 && (y[5] = x[5] * _EV_CMtoIN)
            na >= 6 && (y[6] = x[6] * _EV_MtoFT);  na >= 7 && (y[7] = x[7] * _EV_MtoFT)
        elseif nm === :SALVVOL                                # evldx.f:856-857 (args 2-3)
            y = copy(x)
            na >= 2 && (y[2] = x[2] * _EV_CMtoIN); na >= 3 && (y[3] = x[3] * _EV_CMtoIN)
        elseif nm === :TREEBIO                                # evldx.f:1048-1051 (args 5-8)
            y = copy(x)
            na >= 5 && (y[5] = x[5] * _EV_CMtoIN); na >= 6 && (y[6] = x[6] * _EV_CMtoIN)
            na >= 7 && (y[7] = x[7] * _EV_MtoFT);  na >= 8 && (y[8] = x[8] * _EV_MtoFT)
        end
        r = _ev_ffe(nm, s, y)
        isnan(r) && return r
        tons(v) = (v * _EV_TItoTM) / ACRE_TO_HA
        nm === :FUELLOAD && return tons(r)                    # :690
        nm === :SNAGS    && return r * FT3PACRE_TO_M3PHA      # :744
        nm === :POTFLEN  && return r * _EV_FTtoM              # :772
        nm === :POTFMORT && return _ev_nint(x[1]) <= 2 ? r : r * FT3PACRE_TO_M3PHA   # :798-802
        nm === :SALVVOL  && return r * FT3PACRE_TO_M3PHA      # :861
        nm === :POTSRATE && return r * _EV_FTtoM              # :949
        nm === :POTREINT && return (r * BTU_TO_KJ) / FT2_TO_M2   # :975
        nm === :TREEBIO  && return tons(r)                    # :1055
        nm === :HERBSHRB && return tons(r)                    # :1131
        nm === :DWDVAL   && return _ev_nint(x[1]) == 1 ? r * FT3PACRE_TO_M3PHA : r   # :1180
        return r                                              # FUELMODS, POTFTYPE, CARBSTAT: unconverted
    end
    return _ev_evldx_imp(nm, ctx, s, x)                       # BCCFSP/ACCFSP, POINTID, CLSPVIAB: unconverted
end

function _ev_evldx_imp(nm::Symbol, ctx::EventCtx, s::StandState, x::Vector{Float32})::Float32
    nm === :SPMCDBH  && return _ev_spmcdbh(ctx, x)
    nm === :SUMSTAT  && return _ev_sumstat(s, ctx, x)
    (nm === :BCCFSP || nm === :ACCFSP) && return _ev_ccfsp(s, nm === :ACCFSP, x)
    nm === :POINTID  && return _ev_pointid(s, x)
    nm === :HTDIST   && return _ev_htdist(s, x)
    nm === :ACORNS   && return _ev_acorns(s, x)
    nm === :DBHDIST  && return _ev_dbhdist(s, x)
    nm === :STRSTAT  && return _ev_strstat(s, x)
    nm in _EV_FFE_FUNS && return _ev_ffe(nm, s, x)
    nm === :CLSPVIAB && return _ev_clspviab(s, ctx, x)
    # Unreachable: _ev_call handles MOD…INDEX and every other _EV_CALL function has a branch above or in _EV_FFE_FUNS.
    error("event-monitor function has no EVLDX branch: $nm")
end

# SUMSTAT(I, J) (evldx.f MYSTR 10400): IOSUM(J, I), the summary-table row I (I ≤ ICYC+1) column J (1-22).
function _ev_sumstat(s::StandState, ctx::EventCtx, x::Vector{Float32})::Float32
    dbg_iosum!(s, ctx.cycle, length(x))
    length(x) < 2 && throw(EvAbort(2))
    i = _ev_nint(x[1]); j = _ev_nint(x[2])
    (i <= 0 || i > MAXCY1) && return NaN32
    (j <= 0 || j > 22) && throw(EvAbort(2))
    i > ctx.cycle + 1 && return NaN32
    return Float32(_ev_iosum(s, ctx.cycle, i, j))
end

# IOSUM(J, I) as COMMON holds it during FVS cycle `icyc`: rows before it complete (disply.f both halves), row ICYC only
# its start-of-cycle half (year, TPA, volumes, forest type/size/stocking class — `ev_x.cur`), later rows 0.
function _ev_iosum(s::StandState, icyc::Int, i::Int, j::Int)::Int
    ex = s.control.ev_x
    i == icyc && return ex.cur[j]
    (i > icyc || i > length(ex.rows) || ex.rows[i] === nothing) && return 0
    return _ev_iosum_row(s, ex.rows[i], j)
end

function _ev_iosum_row(s::StandState, r, j::Int)::Int
    j == 1  && return r.year;      j == 2  && return r.age;       j == 3  && return r.tpa
    j == 4  && return r.cuft;      j == 5  && return r.mcuft;     j == 6  && return r.bdft
    j == 7  && return r.rem_tpa;   j == 8  && return r.rem_cuft;  j == 9  && return r.rem_mcuft
    j == 10 && return r.rem_bdft;  j == 11 && return r.at_ba;     j == 12 && return r.at_ccf
    j == 13 && return r.at_topht;  j == 14 && return r.period;    j == 15 && return r.accretion
    j == 16 && return r.mortality; j == 17 && return _ev_iswt(s)
    j == 18 && return r.fortype;   j == 19 && return r.sizecls;   j == 20 && return r.stockcls
    j == 21 && return r.scuft
    return r.rem_scuft
end

# ISWT (disply.f:361-363): the sample weight as IOSUM(17) stores it.
function _ev_iswt(s::StandState)::Int
    w = s.plot.sample_weight
    return w >= 0.99999f0 ? unsafe_trunc(Int, w + 0.0001f0) : unsafe_trunc(Int, w * 100000f0 + 0.5f0)
end

# The start-of-cycle half of IOSUM(·, ICYC) (disply.f:297-306) from this cycle's summary row.
_ev_iosum_cur(r) = r === nothing ? ntuple(_ -> 0, 22) :
    ntuple(j -> j == 1 ? r.year : j == 3 ? r.tpa : j == 4 ? r.cuft : j == 5 ? r.mcuft : j == 6 ? r.bdft :
                j == 18 ? r.fortype : j == 19 ? r.sizecls : j == 20 ? r.stockcls : j == 21 ? r.scuft : 0, 22)

_sitear_isisp(s::StandState)::Float32 = (p = s.plot; 1 <= p.site_species <= length(p.sp_site_index) ? p.sp_site_index[p.site_species] : 0f0)
"""
STNDSI, the Event Monitor's SITE: SITEAR(ISISP) as SITSET (initre.f:444) or the last SETSITE (grincr.f:193) left it. CRATET of BC, CI, IE, TT and
UT then changes SITEAR to a base age of 50 years (ut/cratet.f:125-147) without computing it again; 0 while ISISP comes from MBACAL.
"""
stndsi(s::StandState)::Float32 = s.control.site_from_trees ? 0f0 :
    s.variant isa Union{BritishColumbia,CentralIdaho,InlandEmpire,Teton,Utah} ? (s.plot.site_species >= 1 ? s.plot.site_index : 0f0) : _sitear_isisp(s)

# RELDSP(1:MAXSP) (dense.f:151-199): Σ CCFCAL by species, IND1 order — EVTSTV copies it to BCCFSP (phase 1) / ACCFSP (2).
function _ev_reldsp(s::StandState; upto::Int = Int(s.trees.n))::Vector{Float32}
    v = zeros(Float32, nspecies(s.variant)); t = s.trees
    @inbounds for i in _ind1_order(s)
        i <= upto || continue
        sp = Int(t.species[i])
        v[sp] = v[sp] + _tree_ccfp(s, Int(i))
    end
    return v
end
"RELDSP of the last DENSE, before this cycle's mortality: `prob` = PROB of the first records of the list."
function _ev_reldsp(s::StandState, prob::AbstractVector{Float32})::Vector{Float32}
    t = s.trees; n = min(length(prob), t.n); keep = t.tpa[1:t.n]; d = t.dbh[1:n]; h = t.height[1:n]
    copyto!(t.dbh, 1, t.prev_dbh, 1, n); copyto!(t.height, 1, t.prev_ht, 1, n)       # REGENT has changed the DBH of small trees since
    @inbounds for i in 1:t.n; t.tpa[i] = i <= n ? prob[i] : 0f0; end
    v = _ev_reldsp(s; upto = Int(n))                                     # a tree with PROB 0 counts in WS's CCFCAL (`IF(P .GT. 0.)CCFT = CCFT * P`)
    copyto!(t.tpa, keep); copyto!(t.dbh, d); copyto!(t.height, h)
    return v
end

# BCCFSP(I) / ACCFSP(I) (evldx.f MYSTR 11200/11300): the before/after-thin CCF of species I, SPGROUP −I (summed in the
# group's member order) or all species (I = 0, summed 1..MAXSP). ACCFSP is undefined in phase 1.
function _ev_ccfsp(s::StandState, after::Bool, x::Vector{Float32})::Float32
    length(x) == 1 || throw(EvAbort(2))
    i = _ev_ispc(x[1])
    _ev_bad_species(s, i) && throw(EvAbort(2))
    (after && s.control.ev_phase < 2) && return NaN32
    v = after ? s.control.ev_x.accfsp : s.control.ev_x.bccfsp
    isempty(v) && return 0f0
    if i < 0
        acc = 0f0
        for sp in s.control.sp_groups[-i]; acc += v[sp]; end
        return acc
    elseif i == 0
        acc = 0f0
        for sp in 1:length(v); acc += v[sp]; end
        return acc
    end
    return v[i]
end

# POINTID(I) (evldx.f MYSTR 12400): the inventory point number IPVEC(I) of FVS sequential point I (1 ≤ I ≤ IPTINV), else
# undefined. IPVEC is the full COMMON array, including a tail carried from the previous stand of the run.
function _ev_pointid(s::StandState, x::Vector{Float32})::Float32
    length(x) == 1 || throw(EvAbort(2))
    i = _ev_nint(x[1])
    (i <= 0 || i > Int(s.plot.points_inv)) && return NaN32
    return Float32(s.control.ipvec[i])
end

# HTDIST(J) (evldx.f MYSTR 13100): the height below which J% of the TPA lies — the records in RDPSRT order of HT
# (tallest first) accumulate PROB until it exceeds TPROB·(1 − J/100); that record's HT (0 when never exceeded).
function _ev_htdist(s::StandState, x::Vector{Float32})::Float32
    length(x) == 1 || throw(EvAbort(2))
    j = _ev_nint(x[1])
    (j < 1 || j > 100) && throw(EvAbort(2))
    htpct = 1f0 - Float32(j) / 100f0
    t = s.trees; n = t.n
    tprob = _ev_dense(s).tprob
    ind = Vector{Int32}(undef, n)
    rdpsrt!(n, t.height, ind, true)
    sumpin = 0f0; r = 0f0
    @inbounds for k in 1:n
        i = Int(ind[k]); h = t.height[i]
        h >= r && (sumpin += t.tpa[i])
        (sumpin > tprob * htpct && r == 0f0) && (r = h)
    end
    return r
end

# ACORNS(L, J) (evldx.f MYSTR 13400): acorn production of the oaks FIA 802/806/832/833/837 with DBH ≥ 5" in species J
# (0 all, −g SPGROUP) — L = 1 number per acre, 2 pounds per acre. Record order, REAL*4.
function _ev_acorns(s::StandState, x::Vector{Float32})::Float32
    length(x) == 2 || throw(EvAbort(2))
    L = _ev_nint(x[1]); J = _ev_ispc(x[2])
    (L <= 0 || L > 2) && throw(EvAbort(2))
    _ev_bad_species(s, J) && throw(EvAbort(2))
    t = s.trees; r = 0f0
    @inbounds for i in 1:t.n
        sp = Int(t.species[i])
        f = strip(s.species.fia[sp])
        (f == "802" || f == "806" || f == "832" || f == "833" || f == "837") || continue
        _ev_in_species(s, J, sp) || continue
        d = t.dbh[i]
        d >= 5f0 || continue
        dcm = d * 2.54f0; tpa3 = t.tpa[i]
        adiv = L == 1 ? 1f0 : f == "802" ? 140f0 : f == "806" ? 180f0 : f == "832" ? 115f0 : f == "833" ? 100f0 : 160f0
        if f == "837"
            b = 0.4f0 * 0.4f0 * (1f0 - 0.4f0 * 0.4f0) / 2f0
            acrn = (tpa3 * (powf(10f0, 1.06367f0 + 0.03123f0 * dcm + b) - 1f0)) / adiv
        else
            q = f == "806" ? 0.5f0 : 0.6f0
            b = q * q * (1f0 - q * q) / 2f0
            a = f == "802" ? (0.71155f0 + 0.06346f0 * dcm - 0.00034290f0 * dcm * dcm) :
                f == "806" ? (1.16744f0 + 0.05158f0 * dcm - 0.00026797f0 * dcm * dcm) :
                f == "832" ? (0.20984f0 + 0.06029f0 * dcm - 0.00039431f0 * dcm * dcm) :
                             (-0.14836f0 + 0.07539f0 * dcm - 0.00039950f0 * dcm * dcm)
            acrn = (tpa3 * (powf(10f0, a + b) - 1f0)) / adiv
        end
        r = r + acrn
    end
    return r
end

# Which EVLDX functions this stand's COMPUTE expressions / IF conditions call (their per-phase COMMON inputs are only
# built when something reads them).
function _ev_scan_uses!(s::StandState)
    u = s.control.ev_x.uses; empty!(u)
    s.control.ev_x.api === nothing || push!(u, :SSTAGEVAR, :SPMCDBH)             # fvsEvmonAttr and fvsTreeAttr can ask for them
    for (_, _, ast) in s.control.compute_defs; _ev_collect!(u, ast); end
    for c in s.control.conditionals
        _ev_collect!(u, _ev_cond(s, c.cond))
        for (k, x) in c.items; k === :compute && _ev_collect!(u, x[3]); end
    end
    return u
end
function _ev_collect!(u::Set{Symbol}, n::EvNode)
    if n isa EvVar
        n.name in _EV_SST_NAMES && push!(u, :SSTAGEVAR)
    elseif n isa EvCall
        push!(u, n.name); for a in n.args; _ev_collect!(u, a); end
    elseif n isa EvBin
        _ev_collect!(u, n.a); _ev_collect!(u, n.b)
    elseif n isa EvUn
        _ev_collect!(u, n.a)
    elseif n isa EvFun
        _ev_collect!(u, n.a); _ev_collect!(u, n.b)
    elseif n isa EvTime
        for a in n.args; _ev_collect!(u, a); end
    elseif n isa EvPostfix
        for a in n.items; _ev_collect!(u, a); end
    end
    return u
end
_ev_collect!(u::Set{Symbol}, ::Nothing) = u

# PCTILE (pctile.f) + DIST (dist.f): the cumulative share of `ch` from the largest-DBH record down (IND order), then the
# DBH at the 10/30/50/70/90th percentile by binary search, the largest DBH and the total — REAL*4 throughout.
function _ev_pctile_dist(n::Int, ind::AbstractVector{<:Integer}, ch::AbstractVector{Float32},
                         dbh::AbstractVector{Float32}; pick::Union{Nothing,Vector{Int}} = nothing)::NTuple{7,Float32}
    n == 0 && return ntuple(_ -> 0f0, 7)
    tot = ch[1]
    (n == 1 && pick !== nothing) && fill!(pick, Int(ind[1]))                  # `pick`: INS, the records DIST finds
    n == 1 && return (dbh[ind[1]], dbh[ind[1]], dbh[ind[1]], dbh[ind[1]], dbh[ind[1]], dbh[ind[1]], tot)
    pct = Vector{Float32}(undef, length(ch))
    @inbounds begin
        pct[ind[n]] = ch[ind[n]]
        for i in 1:n-1
            j = n - i
            pct[ind[j]] = pct[ind[j+1]] + ch[ind[j]]
        end
        i1 = ind[1]
        tot = pct[i1]
        pct[i1] = tot / 100f0
        if tot > 0f0
            p1 = pct[i1]
            for i in 2:n; pct[ind[i]] = pct[ind[i]] / p1; end
            pct[i1] = 100f0
        end
    end
    a = zeros(Float32, 6)
    itop = 1; pctage = 90f0
    @inbounds for i in 1:5
        j = 6 - i
        if itop != n
            ibot = n + 1
            while true
                iptr = (ibot + itop) ÷ 2
                pct[ind[iptr]] < pctage ? (ibot = iptr) : (itop = iptr)
                itop + 1 < ibot || break
            end
        end
        a[j] = dbh[ind[itop]]
        pick === nothing || (pick[j] = Int(ind[itop]))
        pctage -= 20f0
    end
    pick === nothing || (pick[6] = Int(ind[1]))
    return (a[1], a[2], a[3], a[4], a[5], dbh[ind[1]], tot)
end

function _ev_dbh_order(s::StandState)
    t = s.trees; n = t.n
    ind = Vector{Int32}(undef, n)
    n > 0 && rdpsrt!(n, t.dbh, ind, true)
    return ind
end

_ev_setdist!(ex, k::Int, d::NTuple{7,Float32}) = (for j in 1:7; ex.dist[j, k] = d[j]; end)

# GRADD's current-stand distributions (gradd.f:289-322, fvs.f:244-251): TPA, and the per-acre total/merch cubic, board
# and sawlog cubic volume (CFV·PROB, …) — the tree list as EVMON phase 1 sees it.
function _ev_cur_dists!(s::StandState)
    t = s.trees; n = t.n; ex = s.control.ev_x
    ind = _ev_dbh_order(s)
    tp = view(t.tpa, 1:n)
    _ev_setdist!(ex, 3, _ev_pctile_dist(n, ind, tp, t.dbh))
    _ev_setdist!(ex, 4, _ev_pctile_dist(n, ind, Float32[t.cuft_vol[i] * t.tpa[i] for i in 1:n], t.dbh))
    _ev_setdist!(ex, 6, _ev_pctile_dist(n, ind, Float32[t.bdft_vol[i] * t.tpa[i] for i in 1:n], t.dbh))
    # metric builds: MCFV/SCFV are never loaded (jl's merch_cuft_vol carries ON/BC's WK1) ⇒ OMCCUR/OSCCUR ≡ 0
    met = _metric_variant(s.variant)
    _ev_setdist!(ex, 5, _ev_pctile_dist(n, ind, Float32[met ? 0f0 : t.merch_cuft_vol[i] * t.tpa[i] for i in 1:n], t.dbh))
    _ev_setdist!(ex, 12, _ev_pctile_dist(n, ind, Float32[met ? 0f0 : t.saw_cuft_vol[i] * t.tpa[i] for i in 1:n], t.dbh))
    return
end

# CUTS' removal distributions (cuts.f:1772-1820): removed TPA (WK3), removed total cubic (PREM·CFV), merch/sawlog cubic
# and board feet net of yarding loss (only when some was cut, CMCUT/BFCUT > 0); the max DBH is replaced by DMAX, the
# largest DBH of a record any of which was cut. Called from `_cuts_pctile_removals!` with CUTS' entry IND.
function _ev_removal_dists!(s::StandState, ind::AbstractVector{<:Integer}, wk3::AbstractVector{Float32},
                            prem2::AbstractVector{Float32})   # PREM2 per record (cuts.f:1689-1692: PREM net of yard loss + snag)
    ex = s.control.ev_x
    ex.cut = true
    (:DBHDIST in ex.uses || ex.mrep !== nothing) || return
    t = s.trees; n = t.n
    dmax = 0f0
    @inbounds for i in 1:n; (wk3[i] > 0f0 && t.dbh[i] > dmax) && (dmax = t.dbh[i]); end
    for k in (7, 8, 9, 10, 13); ex.dist[:, k] .= 0f0; end     # cuts.f DO 10: a cut without merchantable volume leaves OMCREM, OSCREM, OBFREM 0
    _dist!(s, 7, n, ind, view(wk3, 1:n), t.dbh)
    _dist!(s, 8, n, ind, Float32[wk3[i] * t.cuft_vol[i] for i in 1:n], t.dbh)
    met = _metric_variant(s.variant)                          # MCFV ≡ 0 in the metric builds (CMCUT stays 0)
    wm = Float32[met ? 0f0 : prem2[i] * t.merch_cuft_vol[i] for i in 1:n]
    if any(>(0f0), wm)
        _dist!(s, 9, n, ind, wm, t.dbh)
        _dist!(s, 13, n, ind, Float32[prem2[i] * t.saw_cuft_vol[i] for i in 1:n], t.dbh)
    end
    wb = Float32[prem2[i] * t.bdft_vol[i] for i in 1:n]
    any(>(0f0), wb) && _dist!(s, 10, n, ind, wb, t.dbh)
    for k in (7, 8, 9, 10, 13); ex.dist[6, k] = dmax; end
    return
end

# ONTRES (cuts.f:1845): the residual TPA distribution after TREDEL.
function _ev_res_dist!(s::StandState)
    t = s.trees; n = t.n
    _ev_setdist!(s.control.ev_x, 11, _ev_pctile_dist(n, _ev_dbh_order(s), view(t.tpa, 1:n), t.dbh))
    return
end

# IND as UPDATE sees it (gradd.f:180): the DBH sort of the last RDPSRT(ITRN,DBH,IND) — every routine that changes the
# record set re-sorts it (gradd.f:186 after UPDATE, esnutr.f:405, cuts.f:302/1840, comcup.f:165) and the DBHs do not
# change in between — over the `nlive` pre-TRIPLE records; a TRIPLE this cycle expands each entry I by REASS
# (reass.f:59-66) into (ITFN, I, ITFN+1), ITFN = IREC1+2I−1.
function _ev_update_ind(s::StandState, nlive::Int, n::Int; ind0::Union{Nothing,Vector{Int32}} = nothing,
                        key::Union{Nothing,Vector{Float32}} = nothing)::Vector{Int32}
    t = s.trees
    if !(n == nlive || n == 3 * nlive)
        ind = Vector{Int32}(undef, n); n > 0 && rdpsrt!(n, t.dbh, ind, true)
        return ind
    end
    # `ind0`: the first cycle's CRATET IND (bm_cratet_ind!, taken by grow_cycle! when no CUTS re-sort intervened);
    # `key`: the pre-REGENT DBH that FVS's last IND sort saw (grow_cycle!).
    if ind0 === nothing || length(ind0) != nlive
        ind0 = Vector{Int32}(undef, nlive)
        nlive > 0 && rdpsrt!(nlive, (key !== nothing && length(key) == nlive) ? key : t.dbh, ind0, true)
    end
    n == nlive && return ind0
    ind = Vector{Int32}(undef, n)
    @inbounds for k in 1:nlive
        i = Int(ind0[k])
        ind[3k-2] = Int32(nlive + 2i - 1); ind[3k-1] = Int32(i); ind[3k] = Int32(nlive + 2i)
    end
    return ind
end

"""
    update_accmort_wk(s, old_cfv, old_tpa, fint, wk5_zero) -> (wk5, wk6)

UPDATE's per-record annual volume mortality and VOLS' per-record annual accretion: update.f:72-75
WK6(I) = MIN(WK2,PROB)·CFV(I)/FINT and vols.f:279-283 WK5(I) = (TCF−CFV(I))·P/FINT (0 when the volume shrank, or P ≤ 0).
`old_cfv` is the start-of-cycle CFV per record; WK2 = `trees.mort_pa`. ORGANON's ORGVOLS leaves WK5 = 0 (`wk5_zero`).
"""
function update_accmort_wk(s::StandState, old_cfv::Vector{Float32}, old_tpa::Vector{Float32}, fint::Float32,
                           wk5_zero::Bool)
    t = s.trees; n = t.n; nl = length(old_tpa)
    wk6 = resize!(s.scratch.accm_wk6, n); wk5 = resize!(s.scratch.accm_wk5, n)     # valid until the next call
    @inbounds for i in 1:n
        m = t.mort_pa[i]
        # MIN(WK2,PROB) (base/update.f:72 and canada/on/update.f) with UPDATE's PROB = the pre-mortality PROB of the record:
        # `old_tpa`, or on a tripling cycle TRIPLE's split of it (triple.f PROB·.60 / ·.25 / ·.15 for I / ITFN / ITFN+1,
        # ITFN = NL+2I−1). WK2 > PROB comes from ON's VARMRT exhaustion (ont_c950, 2004 mortality 1068) and from OC's
        # WK2 = MORTEXP·FINT/5 (oc/morts.f:499) on cycles over 5 years (MEASURED FVSoc_up, TIMEINT 7: Mort 291, uncapped 299).
        pp = nl == n ? old_tpa[i] :
             n != 3nl ? Inf32 :
             i <= nl ? old_tpa[i] * 0.60f0 :
             isodd(i - nl) ? old_tpa[(i - nl + 1) ÷ 2] * 0.25f0 : old_tpa[(i - nl) ÷ 2] * 0.15f0
        m = min(m, pp)
        wk6[i] = m * old_cfv[i] / fint
        p = t.tpa[i]; tcf = t.cuft_vol[i]
        wk5[i] = (wk5_zero || p <= 0f0 || old_cfv[i] > tcf) ? 0f0 : (tcf - old_cfv[i]) * p / fint
    end
    return wk5, wk6
end

"""
    pctile_total(n, ind, ch) -> Float32

PCTILE's TOT (pctile.f): CHAR(1) when N = 1, else the REAL*4 running sum from the last IND entry back to the first
(PERCNT(IND(J)) = PERCNT(IND(J+1)) + CHAR(IND(J))). OACC(7)/OMORT(7) — the .sum accretion/mortality — are these totals,
so their rounding follows the DBH order, not the record order.
"""
function pctile_total(n::Int, ind::AbstractVector{<:Integer}, ch::AbstractVector{Float32})::Float32
    n == 0 && return 0f0
    n == 1 && return ch[1]
    tot = ch[ind[n]]
    @inbounds for j in n-1:-1:1
        tot = tot + ch[ind[j]]
    end
    return tot
end

"""
    ev_accmort_dists!(s, ind, dbh0, wk5, wk6)

OMORT and OACC (DBHDIST attributes 2 and 1), as UPDATE leaves them for the next cycle's EVMON: PCTILE+DIST of
`update_accmort_wk`'s WK6/WK5 over `ind` (UPDATE's IND) on the start-of-cycle DBH `dbh0` (UPDATE moves DBH only after
VOLS, update.f:110).
"""
function ev_accmort_dists!(s::StandState, ind::Vector{Int32}, dbh0::Vector{Float32}, wk5::Vector{Float32},
                           wk6::Vector{Float32})
    n = s.trees.n; ex = s.control.ev_x
    length(ind) == n || return
    _dist!(s, 2, n, ind, wk6, dbh0)
    _dist!(s, 1, n, ind, wk5, dbh0)
    return
end

# DBHDIST(I, J) (evldx.f MYSTR 10500): percentile J (1-5 = 10..90th DBH, 6 max DBH, 7 total) of attribute I (1-13);
# the removal/residual attributes (I ≥ 7) are undefined before CUTS (phase 1).
function _ev_dbhdist(s::StandState, x::Vector{Float32})::Float32
    length(x) < 2 && throw(EvAbort(2))
    i = _ev_nint(x[1]); j = _ev_nint(x[2])
    (i <= 0 || i > 13) && throw(EvAbort(2))
    (i >= 7 && s.control.ev_phase == 1) && return NaN32
    (j <= 0 || j > 7) && throw(EvAbort(2))
    return s.control.ev_x.dist[j, i]
end

# SSTAGE's OSTRST(1:33, IBA) (sstage.f:653-696) from the structural-stage computation; STRSTAT reads it.
function _ev_ostrst!(s::StandState, col::Int)
    o = s.control.ev_x.ostrst
    col == 1 && fill!(o, 0f0)
    for l in 1:33; o[l, col] = 0f0; end
    after_cuts = col == 2
    r = structure_report(s; after_cuts)
    st = _ss_strata(s; after_cuts)
    for (k, z) in enumerate(r.strata)
        k > 3 && break
        b = 10 * (k - 1)
        o[b+1, col] = Float32(z.dbh); o[b+2, col] = Float32(z.nomht); o[b+3, col] = Float32(z.lght)
        o[b+4, col] = Float32(z.smht); o[b+5, col] = Float32(z.crnbase); o[b+6, col] = Float32(_ev_nint(Float32(z.cover)))   # ICRCVk = IFIX(CRSk+.5)
        o[b+7, col] = Float32(z.sp1); o[b+8, col] = Float32(z.sp2); o[b+9, col] = Float32(z.status)
        o[b+10, col] = _ev_stratum_tpa(st, k)
    end
    o[31, col] = Float32(r.nstr); o[32, col] = Float32(_ev_nint(Float32(r.cover)))
    o[33, col] = Float32(r.class)                       # ICOVR = IFIX(COVER+.5), ISTRCL
    return
end

# The SSTAGE event-monitor variables (sstage.f:617-650): IBA = 1 (grincr.f:251, before EVMON phase 1) EVSET4s the
# before-thin B* = (ISTRCL, DBHDOM, ICOVR, IHTLS, IHTSS, NSTR) and EVUST4s the after-thin A*; IBA = 2 (grincr.f:355,
# after CUTS) sets A*. IHTLS/IHTSS are the dominant stratum's large/small heights (0 when no stratum is dominant).
# Without STRCLASS (LCALC false) SSTAGE returns at once and they stay undefined.
const _EV_SST_NAMES = ("BSCLASS", "ASCLASS", "BSTRDBH", "ASTRDBH", "BCANCOV", "ACANCOV", "BMAXHS", "AMAXHS",
                       "BMINHS", "AMINHS", "BNUMSS", "ANUMSS")
function _ev_sstv!(s::StandState, col::Int)
    v = s.control.ev_x.sstv
    after_cuts = col == 2
    sc = structure_class(s; after_cuts); r = structure_report(s; after_cuts)
    dom = findfirst(z -> z.status == 2, r.strata)
    v[1, col] = Float32(sc.class); v[2, col] = Float32(sc.strdbh); v[3, col] = Float32(_ev_nint(Float32(sc.cover)))
    v[4, col] = dom === nothing ? 0f0 : Float32(r.strata[dom].lght)
    v[5, col] = dom === nothing ? 0f0 : Float32(r.strata[dom].smht)
    v[6, col] = Float32(r.nstr)
    return
end
function _ev_sst_var(name::AbstractString, ctx::EventCtx)::Float32
    s = ctx.state::StandState
    k = findfirst(==(name), _EV_SST_NAMES)
    if s.control.ev_tstv_cycle != Int32(ctx.cycle)       # outside an EVMON load (a direct query): the current stand
        k <= 2 && return Float32(structure_class(s).class)
        k <= 4 && return Float32(structure_class(s).strdbh)
        k <= 6 && return Float32(structure_class(s).cover)
    end
    return s.control.ev_x.sstv[(k + 1) ÷ 2, isodd(k) ? 1 : 2]
end

# SSTGHTPA (sstage.f:876-900): the TPA of stratum k over its cover window (gap trees included), in the height order.
function _ev_stratum_tpa(st, k::Int)::Float32
    st.n == 1 && return Float32(st.tpa[st.ord[1]])
    k > length(st.strata) && return 0f0
    _, _, c1, c2 = st.strata[k]
    (c1 == 0 || c2 == 0) && return 0f0
    a = 0f0
    for ii in c1:c2; a += Float32(st.tpa[st.ord[ii]]); end
    return a
end

# STRSTAT(L[, J]) (evldx.f MYSTR 12500): OSTRST(L, J+1) — before (J=0) or after (J=1, undefined in phase 1) thinning.
function _ev_strstat(s::StandState, x::Vector{Float32})::Float32
    s.control.strclass_on || throw(EvAbort(2))
    (length(x) < 1 || length(x) > 2) && throw(EvAbort(2))
    L = _ev_nint(x[1]); J = length(x) == 2 ? _ev_nint(x[2]) : 0
    (L < 1 || L > 33) && throw(EvAbort(2))
    (J < 0 || J > 1) && throw(EvAbort(2))
    (J == 1 && s.control.ev_phase < 2) && return NaN32
    return s.control.ev_x.ostrst[L, J+1]
end

# ============================================================================================================
# FFE functions (evldx.f MYSTR 11700-13300 → fire/base/fmevmon.f). FMATV false (no FFE) ⇒ GOTO 1002. FMSDIT sets
# IFMYR1 = −1 at every cycle start (before EVMON phase 1) and FMMAIN sets it to the cycle year, so the FMEV* entries are
# UNDEFINED in both EVMON phases (an IF on them never fires); FMMAIN's own EVTSTV(IYR) pass (fmmain.f:220, after
# FMPOFL/FMDOUT/FMCRBOUT/FMCHRVOUT, before the annual snag/fuel loop) evaluates the COMPUTEs dated that year, which is
# where they become defined (`ev_fmmain!`).
# ============================================================================================================
const _EV_FFE_FUNS = (:FUELLOAD, :SNAGS, :POTFLEN, :POTFMORT, :FUELMODS, :SALVVOL, :POTFTYPE, :POTSRATE, :POTREINT,
                      :TREEBIO, :CARBSTAT, :HERBSHRB, :DWDVAL)
const _EV_FFE_VARS = ("CROWNIDX", "CRBASEHT", "TORCHIDX", "CRBULKDN")

_ev_fmatv(s::StandState) = s.fire !== nothing && s.fire.active

# Whether this stand's expressions read anything FMMAIN's EVTSTV pass has to supply.
_ev_ffe_used(s::StandState) = s.control.ev_x.api !== nothing || (u = _ev_scan_uses!(s); any(f -> f in u, _EV_FFE_FUNS) || _ev_ffe_vars_used(s))
function _ev_ffe_vars_used(s::StandState)
    hit = Ref(false)
    f(n) = n isa EvVar ? (n.name in _EV_FFE_VARS && (hit[] = true)) :
           n isa EvCall ? foreach(f, n.args) : n isa EvBin ? (f(n.a); f(n.b)) : n isa EvUn ? f(n.a) :
           n isa EvFun ? (f(n.a); f(n.b)) : n isa EvTime ? foreach(f, n.args) : n isa EvPostfix ? foreach(f, n.items) : nothing
    for (_, _, ast) in s.control.compute_defs; f(ast); end
    for c in s.control.conditionals
        f(_ev_cond(s, c.cond))
        for (k, x) in c.items; k === :compute && f(x[3]); end
    end
    return hit[]
end

function _ev_ffe(nm::Symbol, s::StandState, x::Vector{Float32})::Float32
    _ev_fmatv(s) || throw(EvAbort(2))
    ex = s.control.ev_x; na = length(x)
    und = ex.ifmyr1 == Int32(-1) || ex.fm === nothing
    if nm === :FUELLOAD                                    # FMEVCWD: Σ CWD(1:2, ILO:IHI, 1:2, 1:4)
        (na < 1 || na > 2) && throw(EvAbort(2))
        ilo = _ev_nint(x[1]); ihi = na == 1 ? ilo : _ev_nint(x[2])
        (ihi < ilo || ilo < 1 || ihi > 11) && throw(EvAbort(2))
        und && return NaN32
        cwd = ex.fm.cwd; r = 0f0
        for j in ilo:ihi, k in 1:2, m in 1:4; r += cwd[j, k, m]; end
        return r
    elseif nm === :POTFLEN                                 # FMEVFLM: PFLAM(1|3|2|4)
        (na < 1 || na > 2) && throw(EvAbort(2))
        j = _ev_nint(x[1]); (j < 1 || j > 4) && throw(EvAbort(2))
        und && return NaN32
        w = ex.fm.row
        return j == 1 ? w.tot_sev : j == 2 ? w.tot_mod : j == 3 ? w.surf_sev : w.surf_mod
    elseif nm === :POTFMORT                                # FMEVMRT: POTKIL(1|3)·100, POTVOL(1|2)
        na == 1 || throw(EvAbort(2))
        j = _ev_nint(x[1]); (j < 1 || j > 4) && throw(EvAbort(2))
        und && return NaN32
        w = ex.fm.row
        return j == 1 ? w.ev.potkil[1] * 100f0 : j == 2 ? w.ev.potkil[2] * 100f0 : j == 3 ? w.povolk_sev : w.povolk_mod
    elseif nm === :FUELMODS                                # FMEVFMD: FMOD(L) (0 unless FWT(L)>0) / FWT(L)
        (na < 1 || na > 2) && throw(EvAbort(2))
        L = _ev_nint(x[1]); J = na == 2 ? _ev_nint(x[2]) : 0
        (L < 1 || L > 4) && throw(EvAbort(2))
        (J < 1 || J > 2) && throw(EvAbort(2))
        und && return NaN32
        m = ex.fm.row.ev.fmods
        wt = L <= length(m) ? Float32(m[L][2]) : 0f0
        return J == 1 ? (wt > 0f0 ? Float32(m[L][1]) : 0f0) : wt
    elseif nm === :POTFTYPE                                # FMEVTYP: POTTYP(1|2)
        na == 1 || throw(EvAbort(2))
        j = _ev_nint(x[1]); (j < 1 || j > 2) && throw(EvAbort(2))
        und && return NaN32
        return ex.pottyp[j]
    elseif nm === :POTSRATE                                # FMEVSRT: POTFSR = SFRATE(sev, mod), RFINAL(sev, mod)
        na == 1 || throw(EvAbort(2))
        j = _ev_nint(x[1]); (j < 1 || j > 4) && throw(EvAbort(2))
        und && return NaN32
        e = ex.fm.row.ev
        return j <= 2 ? e.sfrate[j] : e.rfinal[j-2]
    elseif nm === :POTREINT                                # FMEVRIN: POTRINT = SXIR(sev, mod)
        na == 1 || throw(EvAbort(2))
        j = _ev_nint(x[1]); (j < 1 || j > 2) && throw(EvAbort(2))
        und && return NaN32
        return ex.fm.row.ev.sxir[j]
    elseif nm === :CARBSTAT                                # FMEVCARB: CARBVAL(1:11) FMCRBOUT, (12:17) FMCHRVOUT
        na == 1 || throw(EvAbort(2))
        j = _ev_nint(x[1]); (j < 1 || j > 17) && throw(EvAbort(2))
        und && return NaN32
        return ex.fm.carb[j]
    elseif nm === :HERBSHRB                                # FMEVLSF: FLIVE(1), FLIVE(2), sum
        na == 1 || throw(EvAbort(2))
        j = _ev_nint(x[1]); (j < 1 || j > 3) && throw(EvAbort(2))
        und && return NaN32
        fl = ex.fm.flive
        return j == 1 ? fl[1] : j == 2 ? fl[2] : fl[1] + fl[2]
    elseif nm === :SNAGS
        na < 3 && throw(EvAbort(2))
        L = _ev_nint(x[1]); J = _ev_ispc(x[2]); K = _ev_nint(x[3])
        (L < 1 || L > 3) && throw(EvAbort(2))
        _ev_bad_species(s, J) && throw(EvAbort(2))
        (K < 0 || K > 2) && throw(EvAbort(2))
        M = na >= 8 ? unsafe_trunc(Int, x[8]) : 0
        (M == 1 && s.control.ev_phase < 2) && return NaN32
        und && return NaN32
        return _ev_snags(s, ex.fm.snags, L, J, K, na >= 4 ? x[4] : 0f0, na >= 5 ? x[5] : 1f30,
                         na >= 6 ? x[6] : 0f0, na >= 7 ? x[7] : 1f30)
    elseif nm === :SALVVOL
        na < 3 && throw(EvAbort(2))
        J = _ev_ispc(x[1]); _ev_bad_species(s, J) && throw(EvAbort(2))
        s.control.ev_phase < 2 && return NaN32
        # FMEVSAL (fmevmon.f:275-338) over FMSALV's list of this cycle's CUTS (SALVSPA = 0 unless a salvage cut): per
        # record in J and [XLDBH,XHDBH), the hard pool SALVSPA(I,1)·FMSVL2(…,HTIH) into XH (XS when not HARDSALV), the
        # soft pool SALVSPA(I,2)·FMSVL2(…,HTIS) into XS; XH + XS. No IFMYR1 check: defined in phase 2.
        sv = ex.salv
        sv === nothing && return 0f0
        xld = x[2]; xhd = x[3]; xh = 0f0; xs = 0f0; tv = dbg_any(s) && _tr_vol_on(s)
        for i in eachindex(sv.sp)
            (_ev_in_species(s, J, Int(sv.sp[i])) && sv.dbh[i] >= xld && sv.dbh[i] < xhd) || continue
            tv && _tr_evsal(s, sv, i, false)
            if sv.spa1[i] > 0f0
                v = sv.spa1[i] * sv.vh[i]
                sv.hard[i] ? (xh = xh + v) : (xs = xs + v)
            end
            sv.spa2[i] > 0f0 && (xs = xs + sv.spa2[i] * sv.vs[i])
        end
        return xh + xs
    elseif nm === :TREEBIO
        na < 3 && throw(EvAbort(2))
        # evldx.f reads XLDREG(4) even with 3 args: the register past the arguments, i.e. whatever value an earlier
        # evaluation left in XREG(IXSTK+3) (MEASURED FVSie_up: TREEBIO(-1,0,-1) after a TREEBIO(1,0,1,-1) in the same run
        # sums species group 1 only).
        xr = s.control.ev_x.xreg; k4 = s.control.ev_x.ldx_k0 + 3
        J = na >= 4 ? _ev_ispc(x[4]) : _ev_ispc(k4 <= length(xr) ? xr[k4] : 0f0)
        _ev_bad_species(s, J) && throw(EvAbort(2))
        und && return NaN32
        i1, i2, i3 = map(v -> v >= 0f0 ? unsafe_trunc(Int, v + 0.5f0) : unsafe_trunc(Int, v - 0.5f0), (x[1], x[2], x[3]))  # evldx.f IFIX(±.5)
        return _ev_treebio(s, i1, i2, i3, J, na >= 5 ? x[5] : 0f0, na >= 6 ? x[6] : 1f30,
                           na >= 7 ? x[7] : 0f0, na >= 8 ? x[8] : 1f30)
    else # :DWDVAL
        na == 4 || throw(EvAbort(2))
        L = _ev_nint(x[1]); J = _ev_nint(x[2]); K = _ev_nint(x[3]); M = _ev_nint(x[4])
        (L < 1 || L > 2 || J < 0 || J > 2 || K < 1 || K > 7 || M < 1 || M > 7 || K > M) && throw(EvAbort(2))
        und && return NaN32
        # FMDWD (fmevmon.f:932-971) on FMDOUT's CWDVOL/CWDCOV(3, size, soft|hard, 5): classes 1-7 = sizes (1:3), 4 … 9
        ilo = K > 1 ? K + 2 : K; ihi = M + 2
        cw = ex.fm.cwd; r = 0f0
        for i in ilo:ihi
            sf = L == 1 ? ffe_cwdvol(cw, i, 1) : ffe_cwdcov(cw, i, 1)
            hd = L == 1 ? ffe_cwdvol(cw, i, 2) : ffe_cwdcov(cw, i, 2)
            r = J == 0 ? (r + sf) + hd : J == 1 ? r + hd : r + sf
        end
        return r
    end
end

# FMPOFL's EVSET4 group-4 variables (fmpofl.f:247-250): CROWNIDX = OACT1(1), CRBASEHT = ACTCBH, TORCHIDX = OINIT1(1),
# CRBULKDN = CBD — EVUST4'd (undefined) by FMSDIT each cycle until FMMAIN's FMPOFL; never set without FFE.
function _ev_ffe_var(name::AbstractString, s::StandState)::Float32
    ex = s.control.ev_x
    (_ev_fmatv(s) && ex.ifmyr1 != Int32(-1) && ex.fm !== nothing) || return NaN32
    w = ex.fm.row
    name == "CROWNIDX" && return Float32(w.crown_index)
    name == "CRBASEHT" && return Float32(w.canopy_ht)
    name == "TORCHIDX" && return Float32(w.torch_index)
    return Float32(w.cbd)
end

# FIRE / MINSOIL / FIREYEAR (TSTV4 20, 21, 23): FMSDIT's cycle-1 EVSET4 gives 0 / −1 / BURNYR (−1, fminit.f:111);
# FMMAIN resets FIRE to 0 each cycle (fmmain.f:57) and only the IE/SO/BC FMCONS set FIRE = 1, FIREYEAR = the burn year
# and MINSOIL = EXPOSR, the mineral-soil exposure (ie/fmcons.f:87-88,245) — on every FMCONS(ICALL=0): a fire that
# carries (fmburn.f:604) or a pile burn (fmtret.f:122). In EVMON a burn of the previous cycle's FMMAIN shows; in
# FMMAIN's own EVTSTV pass, this cycle's.
"""
    _ev_treebio(s, istand, ityp, ipart, J, xldbh, xhdbh, xlht, xhht)

FMEVTBM (fmevmon.f:430-879) at FMMAIN's EVTSTV: the tons/acre of stem (IPART<0), crown (0), whole tree (>0) or foliage
(2) of standing (ISTAND<0), removed (0) or both (>0) dead (ITYP<0), live (0) or both (>0) trees of species J in
[XLDBH,XHDBH) and [XLHT,XHHT). Dead standing = snag stems FMSVOL·DEN·V2T per pool in the height range, plus the snag
crowns Σ(CWD2B+CWD2B2)·P2T × selected/total snag BA; dead removed = this cycle's salvage SALVSPA·FMSVL2·V2T (crowns stay);
live removed = FMTREM's PREMST·VT·V2T and CROWNWC·P2T·PREMCR when ICYCRM = ICYC; live standing = FMPROB·VT·V2T, CROWNW·P2T·FMPROB.
"""
function _ev_treebio(s::StandState, istand::Int, ityp::Int, ipart::Int, J::Int,
                     xld::Float32, xhd::Float32, xlh::Float32, xhh::Float32)::Float32
    ex = s.control.ev_x; fm = ex.fm; tb = fm.tbm
    v2t = coef_col(s.coef, :v2t); v2(sp) = v2t[Int(sp)] / 2000f0
    sngstm = 0f0; totba = 0f0; snbaih = 0f0; snbais = 0f0
    for (sp, d, _, dh, hh, vh, ds, hs, vs) in fm.snags
        totba = totba + 0.005454154f0 * d * d * (dh + ds)
        (_ev_in_species(s, J, Int(sp)) && (ds + dh) > 0f0 && d >= xld && d < xhd) || continue
        snvih = 0f0; snvis = 0f0
        if hh >= xlh && hh < xhh && dh > 0f0
            snbaih = snbaih + 0.005454154f0 * d * d * dh; snvih = vh * dh
        end
        if hs >= xlh && hs < xhh && ds > 0f0
            snbais = snbais + 0.005454154f0 * d * d * ds; snvis = vs * ds
        end
        sngstm = sngstm + (snvis + snvih) * v2(sp)
    end
    totsba = snbais + snbaih
    sngcrn = tb.sngcrn
    totba > 0f0 && (sngcrn = sngcrn * totsba / totba)
    sngsrm = 0f0
    sv = ex.salv
    if istand >= 0 && ityp != 0 && sv !== nothing
        for i in eachindex(sv.sp)
            (_ev_in_species(s, J, Int(sv.sp[i])) && sv.dbh[i] >= xld && sv.dbh[i] < xhd &&
             sv.hh[i] >= xlh && sv.hh[i] < xhh && (sv.spa1[i] + sv.spa2[i]) > 0f0) || continue
            xh = sv.spa1[i] > 0f0 ? sv.spa1[i] * sv.vh[i] : 0f0
            xs = sv.spa2[i] > 0f0 ? sv.spa2[i] * sv.vs[i] : 0f0
            sngsrm = sngsrm + (xs + xh) * v2(sv.sp[i])
        end
    end
    livsrm = 0f0; livcrm = 0f0
    tr = ex.trem
    if tr !== nothing && tr.cyc == Int32(s.control.cycle) && istand >= 0 && ityp >= 0
        for (sp, d, h, pst, vt, pcr, c0, c1, c2, c3, c4, c5) in tr.recs
            (_ev_in_species(s, J, Int(sp)) && d >= xld && d < xhd && h >= xlh && h < xhh) || continue
            livsrm = livsrm + pst * vt * v2(sp)
            for cw in (c0, c1, c2, c3, c4, c5); livcrm = livcrm + cw * _FM_P2T * pcr; end
        end
    end
    livslv = 0f0; livcrn = 0f0; totfol = 0f0
    if istand != 0 && ityp >= 0
        for (sp, d, h, pr, vt, c0, c1, c2, c3, c4, c5) in tb.live
            (_ev_in_species(s, J, Int(sp)) && d >= xld && d < xhd && h >= xlh && h < xhh) || continue
            livslv = livslv + pr * vt * v2(sp)
            for cw in (c0, c1, c2, c3, c4, c5); livcrn = livcrn + cw * _FM_P2T * pr; end
            totfol = totfol + c0 * _FM_P2T * pr
        end
    end
    r = 0f0
    if istand < 0
        if ityp < 0
            r = ipart < 0 ? sngstm : ipart == 0 ? sngcrn : sngstm + sngcrn
        elseif ityp == 0
            r = ipart < 0 ? livslv : ipart == 0 ? livcrn : ipart == 2 ? totfol : livslv + livcrn
        else
            r = ipart < 0 ? livslv + sngstm : ipart == 0 ? livcrn + sngcrn : livslv + livcrn + sngstm + sngcrn
        end
    elseif istand == 0
        if ityp < 0
            r = ipart < 0 ? sngsrm : ipart == 0 ? 0f0 : sngsrm
        elseif ityp == 0
            r = ipart < 0 ? livsrm : ipart == 0 ? livcrm : livsrm + livcrm
        else
            r = ipart < 0 ? livsrm + sngsrm : ipart == 0 ? livcrm : livsrm + livcrm + sngsrm
        end
    else
        if ityp < 0
            r = ipart < 0 ? sngstm + sngsrm : ipart == 0 ? sngcrn : sngstm + sngcrn + sngsrm
        elseif ityp == 0
            r = ipart < 0 ? livslv + livsrm : ipart == 0 ? livcrn + livcrm : livslv + livsrm + livcrn + livcrm
        else
            r = ipart < 0 ? livslv + livsrm + sngstm + sngsrm : ipart == 0 ? livcrn + sngcrn + livcrm :
                livslv + livsrm + livcrn + livcrm + sngstm + sngsrm + sngcrn
        end
    end
    ((istand >= 0 || ityp != 0) && ipart == 2) && (r = 0f0)            # fmevmon.f:866
    dbg_any(s) && tr_sec(() -> _tr_fmevtbm(s, istand, ityp, ipart, J, xld, xhd, xlh, xhh, r), s, :fmmain)
    return r
end

# FMCONS(ICALL=0) EVSET4 20 (FIRE=1), 23 (FIREYEAR=IYR), 21 (MINSOIL=EXPOSR): every build's fmcons.f does it — fire/ie/fmcons.f
# (:87-88, :245) is linked by all 22 US variants but SO, fire/so/fmcons.f (:91-92, :277) by SO, canada/fire/bc/fmcons.f
# (:89-90, :345) by BC and ON. (jl had gated it to IE/SO/BC — the directories that hold an fmcons.f — so a FIRE/FIREYEAR/
# MINSOIL read the cycle after a burn was 0/−1/−1 elsewhere; MEASURED FVSls_up/FVSon_up: 1, the burn year, the exposure.)
function ev_fmcons!(s::StandState, year::Integer, exposr::Float32)
    ex = s.control.ev_x
    ex.fmcons_year = Int32(year); ex.minsoil = exposr
    return
end
function _ev_fire_var(name::AbstractString, s::StandState)::Float32
    _ev_fmatv(s) || return NaN32
    ex = s.control.ev_x
    lastb = Int(ex.fmcons_year)
    name == "FIREYEAR" && return Float32(lastb)
    name == "MINSOIL" && return ex.minsoil
    lastb < 0 && return 0f0
    c = Int(s.control.cycle)                               # 0-based current cycle
    k = ex.fmmain_cycle == Int32(c) ? c : c - 1            # the FMMAIN cycle whose FIRE is in force
    k < 0 && return 0f0
    lo = cycle_year_at(s.control, k); hi = cycle_year_at(s.control, k + 1)
    return (lo <= lastb < hi) ? 1f0 : 0f0
end

"""
    ev_fm_snap!(s, carb_entry, hrv)

FMMAIN's report-time FFE COMMON the event-monitor functions read — the down-wood CWD pools and live FLIVE as FMCBA/
FMDOUT leave them (before the annual FMSNAG/FMCWD loop), and CARBVAL from FMCRBOUT (`carb_entry`, the stand carbon
report row) and FMCHRVOUT (`hrv`).
"""
function ev_fm_snap!(s::StandState, crb, released::Float32, hrv; vtrip::Bool = false)
    fs = s.fire; ex = s.control.ev_x
    cv = zeros(Float32, 17)
    if crb !== nothing
        cv[1] = crb.aboveground; cv[2] = crb.merch; cv[3] = crb.belowground
        cv[4] = (fs !== nothing ? fs.user.crdcay : _FM_CRDCAY) > 0f0 ? crb.belowground_dead : -1f0   # fmcrbout.f:181
        cv[5] = crb.standing_dead; cv[6] = crb.down_wood; cv[7] = crb.forest_floor; cv[8] = crb.shrub_herb
        cv[9] = crb.total; cv[10] = crb.removed; cv[11] = released
    end
    if hrv !== nothing
        cv[12] = hrv.products; cv[13] = hrv.landfill; cv[14] = hrv.energy
        cv[15] = hrv.emissions; cv[16] = hrv.stored; cv[17] = hrv.removed
    end
    ex.fm = (; row = ex.fm === nothing ? nothing : ex.fm.row, cwd = copy(fs.cwd), flive = fs.flive, carb = cv,
             snags = (:SNAGS in ex.uses || :TREEBIO in ex.uses) ? _ev_snag_snap(s) : nothing,
             tbm = :TREEBIO in ex.uses ? _ev_tbm_snap(s, vtrip) : nothing)
    return
end

# FMEVTBM's view of FMMAIN's COMMON (fmevmon.f:430-879): the snag crowns ΣP2T·(CWD2B+CWD2B2) (ISZ 0-5, IDC 1-4, ITM
# 1-TFMAX), and per live record I=1..ITRN (species, DBH, HT, FMPROB, the FMSVL2 'L' LMERCH=.FALSE. stem VT, CROWNW(I,0:5)).
function _ev_tbm_snap(s::StandState, vtrip::Bool)
    fs = s.fire; t = s.trees
    c2 = fs.cwd2b; c22 = fs.cwd2b2; tfm = size(c2, 3)
    crn = 0f0
    @inbounds for isz in 0:5, idc in 1:4, itm in 1:tfm
        crn = crn + _FM_P2T * (c2[idc, isz + 1, itm] + c22[idc, isz + 1, itm])
    end
    live = Vector{NTuple{11,Float32}}()
    _fm_record_walk(t, vtrip) do i, pr
        sp = Int(t.species[i]); d = t.dbh[i]; h = t.height[i]
        xv = _ffe_crownw(s, i, sp, d, h, Int(round(t.crown_pct[i])))
        push!(live, (Float32(sp), d, h, pr, _fmsvl2_live_total(s, i, sp, d, h), xv[1], xv[2], xv[3], xv[4], xv[5], xv[6]))
    end
    dt = dbg_any(s) ? _tr_tbm_extra(s, live) : (Float32[], Float32[])    # HTDEAD, PROB
    return (; sngcrn = crn, live, htdead = dt[1], prob = dt[2])
end

"""
    ev_fmtrem!(s, recs)

FMTREM (fmevmon.f:376-424, cuts.f:1827 after FMSCUT, before TREDEL): per cut record I in record order, PREMST =
MAX(0, WK3−SSNG−DSNG), PREMCR = TKCRWN (each < 1E-5 ⇒ 0) with the record's species, DBH, HT and CROWNW, stamped with
ICYCRM = ICYC. Only kept when an expression reads TREEBIO.
"""
function ev_fmtrem!(s::StandState, recs, acc)
    ex = s.control.ev_x
    :TREEBIO in ex.uses || return
    t = s.trees
    out = Vector{NTuple{12,Float32}}(); all = Vector{NTuple{12,Float32}}(); de = dbg_any(s)
    for i in (de ? (1:t.n) : recs)
        if de && !haskey(acc, i)                                         # FMTREM keeps every record; the text shows them all
            sp = Int(t.species[i]); d = t.dbh[i]; h = t.height[i]; xv = _ffe_crownw(s, i, sp, d, h, Int(round(t.crown_pct[i])))
            push!(all, (Float32(sp), d, h, 0f0, _fmsvl2_live_total(s, i, sp, d, h), 0f0, xv[1], xv[2], xv[3], xv[4], xv[5], xv[6]))
            continue
        end
        wk3, ssng, dsng, _, tkcrwn = acc[i]
        sp = Int(t.species[i]); d = t.dbh[i]; h = t.height[i]
        pst = max(0f0, (wk3 - ssng) - dsng); pcr = tkcrwn
        pcr < 0.00001f0 && (pcr = 0f0); pst < 0.00001f0 && (pst = 0f0)
        xv = _ffe_crownw(s, i, sp, d, h, Int(round(t.crown_pct[i])))
        push!(out, (Float32(sp), d, h, pst, _fmsvl2_live_total(s, i, sp, d, h), pcr, xv[1], xv[2], xv[3], xv[4], xv[5], xv[6]))
        de && push!(all, out[end])
    end
    ex.trem = (; cyc = Int32(s.control.cycle), recs = out, all)
    return
end

# FMSVOL(I, H, VOL, .FALSE.) of snag record i at pool height h — FMSVL2(SPS,DBHS,HTDEAD,H,…,'D',.FALSE.).
function _ev_fmsvol(s::StandState, i::Integer, h::Float32)::Float32
    sn = s.fire.snags; sp = Int(sn.sp[i]); d = sn.dbh[i]
    return _ffe_west_vol(s.variant) ? ffe_west_snag_vol_at(s, sp, d, sn.height[i], h; always = true) :
           _snag_east_vol(s.variant) ? ffe_east_snag_vol_at(s, sp, d, sn.height[i], h) :
           _snag_merch_cuft_on(s, sp, d, h)
end

# FMEVSNG's view of the snag list at FMMAIN's EVTSTV (after FMSOUT, before the annual FMSNAG loop): per record
# (species, DBHS, HARD, DENIH, HTIH, FMSVOL(HTIH), DENIS, HTIS, FMSVOL(HTIS)) — the FMSVOL of fmsout.f (LMERCH .FALSE.).
function _ev_snag_snap(s::StandState)
    sn = s.fire.snags; iyr = Int(current_cycle_year(s))
    out = Vector{NTuple{9,Float32}}()
    for i in eachindex(sn.sp)
        sp = Int(sn.sp[i]); d = sn.dbh[i]
        vol_at(h) = _ev_fmsvol(s, i, h)
        dh = sn.den_hard[i]; ds = sn.den_soft[i]; hh = sn.htcur[i]; hs = sn.htcur_soft[i]
        push!(out, (Float32(sp), d, _snag_hard_flag(s, i, iyr) ? 1f0 : 0f0, dh, hh, dh > 0f0 ? vol_at(hh) : 0f0,
                    ds, hs, ds > 0f0 ? vol_at(hs) : 0f0))
    end
    return out
end

# FMEVSNG (fmevmon.f:172-262): TPA (L=1), BA (2) or volume (3) of the snags of species J in [XLDBH,XHDBH) whose pool
# height is in [XLHT,XHHT); the initially-hard pool counts hard while HARD, the initially-soft pool always soft;
# K = 1 hard, 2 soft, else both.
function _ev_snags(s::StandState, recs, L::Int, J::Int, K::Int, xld::Float32, xhd::Float32, xlh::Float32, xhh::Float32)
    xh = 0f0; xs = 0f0; tv = L == 3 && dbg_any(s) && _tr_vol_on(s)
    for (i, r) in enumerate(recs)
        (sp, d, hard, dh, hh, vh, ds, hs, vs) = r
        (_ev_in_species(s, J, Int(sp)) && d >= xld && d < xhd) || continue
        if dh > 0f0 && hh >= xlh && hh < xhh
            tv && _tr_evsng(s, i, hh)
            x = L == 1 ? dh : L == 2 ? dh * d * d * 0.005454154f0 : dh * vh
            hard != 0f0 ? (xh = xh + x) : (xs = xs + x)
        end
        if ds > 0f0 && hs >= xlh && hs < xhh
            tv && _tr_evsng(s, i, hs)
            xs = xs + (L == 1 ? ds : L == 2 ? ds * d * d * 0.005454154f0 : ds * vs)
        end
    end
    return K == 1 ? xh : K == 2 ? xs : xh + xs
end

"""
    ev_fmmain!(s, year, row)

FMMAIN's EVTSTV(IYR) (fmmain.f:220): with FMPOFL's `row` now complete, IFMYR1 = IYR and the COMPUTEs dated IYR that
are still pending (undefined in EVMON — typically because they read an FFE function) are evaluated, phase 2.
"""
function ev_fmmain!(s::StandState, year::Integer, row)
    ex = s.control.ev_x
    e = row.ev
    pt = ntuple(k -> e.cftype[k] == "SURFACE" ? 1f0 : e.cftype[k] == "COND_CRN" ? 4f0 :
                     e.cftype[k] == "PASSIVE" ? 2f0 : e.cftype[k] == "ACTIVE" ? 3f0 : ex.pottyp[k], 2)
    ex.pottyp = pt                                         # fmpofl.f:209-217 (unmatched CFTYPE keeps POTTYP)
    ex.fm = ex.fm === nothing ? (; row, cwd = copy(s.fire.cwd), flive = s.fire.flive, carb = zeros(Float32, 17)) :
            merge(ex.fm, (; row))
    ex.ifmyr1 = Int32(year)
    return ev_fmmain_pass!(s, year)
end

"""
    ev_fmmain_pass!(s, year)

The EVTSTV(IYR) of every FMMAIN (fmmain.f:220; IUSERV=IYR ⇒ phase 2, evtstv.f:575/595): the COMPUTE / SQLOUT / SQLIN
activities dated exactly IYR that are still pending — undefined in both EVMON phases, or a statement that failed to
PREPARE (dbsexecsql.f: IRC stays 1, no OPDONE) because the table it reads was not written yet.
"""
function ev_fmmain_pass!(s::StandState, year::Integer)
    fvscyc = Int(s.control.cycle) + 1
    ctx = EventCtx(fvscyc, Int(year), s)
    dbg_any(s) && dbg_evtstv_open!(s, Int(year), 2)
    _ev_computes!(s, ctx, fvscyc, Int(year); only_year = Int(year))
    return
end

# CLSPVIAB(I) (evldx.f MYSTR 13500 → clauestb.f CLSPVIAB): the Climate-FVS viability score of species IFIX(I) at
# IY(ICYC)+FINT/2 (ALGSLP over the climate years); no Climate-FVS, a species out of range or without a score ⇒ GOTO 1002.
function _ev_clspviab(s::StandState, ctx::EventCtx, x::Vector{Float32})::Float32
    c = s.climate
    (c === nothing || !c.active) && throw(EvAbort(2))
    length(x) == 1 || throw(EvAbort(2))
    isp = unsafe_trunc(Int, x[1])
    (isp <= 0 || isp > nspecies(s.variant) || isp > length(c.plant_symbols)) && throw(EvAbort(2))
    col = findfirst(==(c.plant_symbols[isp]), c.data.labels)
    col === nothing && throw(EvAbort(2))
    cyc = Int(s.control.cycle)
    fint = Float32(cycle_year_at(s.control, cyc + 1) - cycle_year_at(s.control, cyc))
    thisyr = Float32(cycle_year_at(s.control, cyc)) + fint / 2f0
    return algslp(thisyr, c.data.years, view(c.data.attrs, :, col))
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
    s = st::StandState; t = s.trees; c = s.control; p = s.plot; ex = c.ev_x
    na = length(x)
    na < 3 && throw(EvAbort(2))
    L = unsafe_trunc(Int, x[1] + 0.5f0)
    J = _ev_ispc(x[2])
    K = unsafe_trunc(Int, x[3] + 0.5f0)
    met = _metric_variant(s.variant)
    (1 <= L <= (met ? 14 : 15)) || throw(EvAbort(2))          # evldx.f GOTO 1002: attribute out of range (metric: no 15)
    _ev_bad_species(s, J) && throw(EvAbort(2))                # species > MAXSP / undefined SPGROUP
    (0 <= K <= 3) || throw(EvAbort(2))                        # management code out of range
    xldbh = na >= 4 ? x[4] : 0f0; xhdbh = na >= 5 ? x[5] : 1f30
    xlht = na >= 6 ? x[6] : 0f0;  xhht = na >= 7 ? x[7] : 1f30
    kind = na >= 8 ? x[8] : 0f0                               # evldx.f:217-220: exactly 1 dead, 2 cut, 3 residual, 4 infected
    dead = kind == 1f0; cut = kind == 2f0; res = kind == 3f0; idmi = kind == 4f0
    jpnum = 0; jptgrp = 0
    if na >= 9
        jpnum = x[9] < 0f0 ? unsafe_trunc(Int, x[9] - 0.5f0) : unsafe_trunc(Int, x[9] + 0.5f0)
        jpnum < 0 && (jptgrp = -jpnum)
    end
    if dbg_any(s)                                             # evldx.f:193-195, before the test of the point
        L == 11 && dbg_sdicls!(s, 0, 0f0, 999f0, 1, 0); L == 14 && dbg_rdcls!(s, 0, 0f0, 999f0, 1, 0)
    end
    if jpnum > 0                                              # inventory point ⇒ FVS sequential point (ITHNPI)
        k = _pt_seq_index(s, jpnum)
        k == 0 && return 0f0                                  # GO TO 1000 with XLDREG(1) = 0
        jpnum = k
    end
    D = dbg(s, "EVLDX"); D && rptl(s, " AFTER POINT PROCESSING JPNUM= ", jpnum)
    if (cut || res) && c.ev_phase < 2                         # evldx.f:256-257 GOTO 1001, after XLDREG(1)=0.0 (:232)
        1 <= ex.ldx_k0 <= length(ex.xreg) && (ex.xreg[ex.ldx_k0] = 0f0)
        return NaN32
    end
    D |= dbg_any(s)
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
    work1 = L == 7 ? Float32[] : _EV_NOF32                    # WORK1: crown areas for COVOLP (L = 7)
    grps = c.sp_groups
    # CUT (evldx.f:259): I = 1..MAXTRE over WK4 = CUTS's WK3 (grincr.f:306-309) on the post-TREDEL slots — the cut
    # records `ev_x.cutrecs` (in that slot order) carry every attribute the sum reads; the other slots have WK4 = 0.
    nrec = cut ? length(ex.cutrecs) : t.n
    fvscyc = Int(c.cycle) + 1
    # After the cuts (phase 2) the records without trees are gone: TREDEL at the entry of CUTS (cuts.f:255-275) put the last ones in their
    # slots, which changes the order of the sum. MEASURED FVScs CS-1-45 2101: 163.2480 against SPMCDBH(1,0,0) = 163.2479 before the cuts.
    ord2 = !cut && c.ev_phase >= 2 ? _tredel_order(t) : nothing
    ord2 === nothing || (nrec = length(ord2))
    @inbounds for r0 in 1:nrec
        r = ord2 === nothing ? r0 : ord2[r0]
        if cut
            cr = ex.cutrecs[r]
            sp = Int(cr.sp); d = cr.dbh; h = cr.ht; imc = Int(cr.imc); pid = Int(cr.plot)
        else
            sp = Int(t.species[r]); d = t.dbh[r]; h = t.height[r]; imc = Int(t.mort_code[r]); pid = Int(t.plot_id[r])
        end
        lincl = J == 0 || J == sp || (J < 0 && sp in grps[-J])
        jp = jpnum
        if jptgrp > 0
            found = false
            cnt = Int(c.ptgroup_assign[jptgrp, 1])
            for jj in 2:cnt+1
                gp = Int(c.ptgroup_assign[jptgrp, jj])
                if c.ithnpi == Int32(1)
                    pv = s.control.ipvec                  # IPVEC (evldx.f), carried COMMON
                    (1 <= pid <= length(pv) && gp == pv[pid]) && (jp = pid; found = true; break)
                else
                    gp == pid && (jp = pid; found = true; break)
                end
            end
            found || (lincl = false)
        end
        (jp > 0 && jp != pid) && (lincl = false)
        (lincl && (K == 0 || K == imc) && d >= xldbh && d < xhdbh && h >= xlht && h < xhht) || continue
        # evldx.f:306-318: TPA = PROB, or WK2 (dead; 0 in cycle 1), WK4 (cut), PROB of a DMR > 0 record (infected)
        tpa = cut ? ex.cutrecs[r].tpa : dead ? (fvscyc <= 1 ? 0f0 : _ev_wk2(s, r)) : t.tpa[r]
        idmi && (cut ? ex.cutrecs[r].dmr : _ev_misget(s, r)) == 0 && (tpa = 0f0)
        jp > 0 && (tpa = tpa * pins)
        sump += tpa
        if L == 1;      acc += tpa
        elseif L == 2;  acc += tpa * d * d * 0.005454154f0
        elseif L == 3;  acc += tpa * (cut ? ex.cutrecs[r].cfv : dead ? t.prev_cuft[r] : t.cuft_vol[r])
        elseif L == 4;  acc += tpa * (cut ? ex.cutrecs[r].bfv : dead ? t.prev_bdft[r] : t.bdft_vol[r])
        elseif L == 5;  acc += tpa * d * d
        elseif L == 6;  acc += tpa * h
        elseif L == 7                                         # evldx.f:351-358 WORK1 = CRWDTH²·TPA·0.785398
            cw = cut ? ex.cutrecs[r].crw : stored_crwdth(s, r)
            push!(work1, cw * cw * tpa * 0.785398f0)
        elseif L == 8;  acc += Float32(cut ? ex.cutrecs[r].dmr : _ev_misget(s, r)) * tpa   # MISGET IDMR (evldx.f:360-362)
        # metric evldx.f:428-434: WK1 for live/cut — jl's ON/BC merch_cuft_vol — and PMRCFV for dead: ON's base/grincr.f:386
        # PMRCFV = MCFV ≡ 0, BC's own canada/bc/grincr.f:381 PMRCFV = WK1 (MEASURED FVSbc_up Fir.20 2040: 0.0151 m³/ha)
        elseif L == 9;  acc += tpa * (cut ? ex.cutrecs[r].mcfv :
                                      dead ? (s.variant isa Ontario ? 0f0 : t.prev_merch[r]) : t.merch_cuft_vol[r])
        elseif L == 10; acc += tpa * (cut ? ex.cutrecs[r].dg : _ev_dg(s, r))        # DG(I) (evldx.f:370-372)
        elseif L == 11; d < c.dbh_stage || (acc += (stagea + stageb * fpow(d, 2f0)) * tpa)
        elseif L == 12; D && dbg_rdsltr!(s, sp, r, d); acc += (tpa * silvah_treerd(s, sp, d)) / g
        elseif L == 13; d < c.dbh_zeide || (acc += fpow(d / 10f0, 1.605f0) * tpa)
        elseif L == 14; d < c.dbh_stage || (acc += (tfac + dfac * fpow(d, 2f0)) * tpa)
        elseif L == 15; acc += tpa * (cut ? ex.cutrecs[r].scfv : dead ? t.prev_saw[r] : t.saw_cuft_vol[r])
        end
    end
    if ((1 <= L <= 4) || L == 9 || (11 <= L <= 14)) && jptgrp > 0 && c.ptgroup_assign[jptgrp, 1] > 0
        acc = acc / Float32(c.ptgroup_assign[jptgrp, 1])
    end
    if L == 5 || L == 6 || L == 8 || L == 10
        acc = sump > 0.0001f0 ? (L == 5 ? sqrt(acc / sump) : acc / sump) : 0f0
    elseif L == 7                                             # COVOLP (covolp.f): PCCU = CCCOEF·(ΣWORK1/43560)
        sm = 0f0; for w in work1; sm = sm + w; end
        acc = isempty(work1) ? 0f0 : covolp(Float32(c.cc_coef), sm)   # evldx.f:429 CALL COVOLP
        dbg(s, "EVLDX") && dbg_covolp!(s, work1, 1:length(work1), Float32(c.cc_coef))
    elseif (1 <= L <= 4) || L == 9
        acc = acc / g
    end
    return acc
end
const _EV_NOF32 = Float32[]
"The slots of the live records as TREDEL leaves them (tredel.f: the lowest vacated slot takes the highest surviving record), `nothing` = no change."
function _tredel_order(t)
    n = t.n; any(i -> t.tpa[i] <= 1f-10, 1:n) || return nothing
    o = Int[]; hi = n
    for i in 1:n
        i > hi && break
        t.tpa[i] > 1f-10 && (push!(o, i); continue)
        while hi > i && t.tpa[hi] <= 1f-10; hi -= 1; end
        hi > i || break
        push!(o, hi); hi -= 1
    end
    return o
end
# MISGET(I,IDMR): IMIST(I) in the builds that link mistoe/misget.f, IDMR = 0 from base/exmist.f in the rest (SN/CS/LS/NE/ON
# source lists). MEASURED FVSne_up: a .tre DMR column leaves SPMCDBH(8,…) = 0 (jl had read the input rating).
@inline _ev_misget(s::StandState, i::Int) = _dm_report_variant(s.variant) ? Int(s.trees.dmr[i]) : 0
# DG(I) at the event monitor: the previous cycle's increment, or at the first cycle the DG CRATET's LSTART DO 220 left
# (measured increment, else the calibration dub — _cycle1_do220_dg).
_ev_dg(s::StandState, i::Int) =
    s.control.cycle == 0 ? something(_cycle1_do220_dg(s, i), s.trees.diam_growth[i]) : s.trees.diam_growth[i]

"""
    ev_cut_records!(s, wk3)

The SPMCDBH cut option's view of CUTS (grincr.f:306-309 WK4 = WK3 over MAXTRE): the records this CUTS removed from
(WK3 > 0), with their attributes, in the slot order TREDEL leaves them (tredel.f: the lowest vacated slot takes the
highest surviving record — TREMOV swaps the two — so a fully cut record ends in a survivor's old slot).
"""
function ev_cut_records!(s::StandState, wk3::AbstractVector{Float32})
    ex = s.control.ev_x
    :SPMCDBH in ex.uses || return
    t = s.trees; n = t.n
    perm = collect(1:n)                                    # slot → record after tredel_compact!(t) (thresh 0)
    iv = 1; ir = n
    while true
        while iv <= n && t.tpa[perm[iv]] > 0f0; iv += 1; end
        while ir >= 1 && t.tpa[perm[ir]] <= 0f0; ir -= 1; end
        iv >= ir && break
        perm[iv], perm[ir] = perm[ir], perm[iv]; iv += 1; ir -= 1
    end
    empty!(ex.cutrecs)
    for k in 1:n
        i = perm[k]
        (i <= length(wk3) && wk3[i] > 0f0) || continue
        push!(ex.cutrecs, (sp = t.species[i], dbh = t.dbh[i], ht = t.height[i], imc = t.mort_code[i], plot = t.plot_id[i],
                           tpa = wk3[i], cfv = t.cuft_vol[i], bfv = t.bdft_vol[i], mcfv = t.merch_cuft_vol[i],
                           scfv = t.saw_cuft_vol[i], crw = stored_crwdth(s, i), dg = _ev_dg(s, i), dmr = _ev_misget(s, i)))
    end
    return
end

# CUTS's WK2 (cuts.f:1604/1686): each DO 1700 pass zeroes it and stores PREM·CFV of every record it cuts; TREMOV carries
# it through CUTS's TREDEL, and the phase-2 SPMCDBH dead option reads it as "TPA" (evldx.f:309-313). MEASURED FVSsn_up:
# SPMCDBH(1,…,1) forced into phase 2 in a THINBBA year = 36.34 vs 46.43 in phase 1. `nothing` unless SPMCDBH is used.
function ev_wk2cut_start!(s::StandState)
    ex = s.control.ev_x
    :SPMCDBH in ex.uses || return nothing
    w = ex.wk2cut
    w === nothing && (w = ex.wk2cut = Float32[])
    resize!(w, s.trees.n); fill!(w, 0f0)
    return w
end

# TREMOV (tremov.f:111-114,154-157) swaps WK2 of the moved and the deleted record.
function ev_wk2_move!(ex, iv::Int, ir::Int)
    w = ex.wk2cut
    (w !== nothing && iv <= length(w) && ir <= length(w)) && ((w[iv], w[ir]) = (w[ir], w[iv]))
    return
end

# WK2(I) as SPMCDBH's dead option reads it (evldx.f:309-313): the previous cycle's per-record mortality (MortPA),
# or — after this cycle's CUTS ran a thinning — the removal priorities CUTS left in WK2 (cuts.f:1017-1102).
_ev_wk2(s::StandState, i::Int) = (w = s.control.ev_x.wk2cut; w === nothing ? s.trees.mort_pa[i] : (i <= length(w) ? w[i] : 0f0))

# One-argument intrinsics (algkey.f opcodes 22-34) and the functions of several arguments (opcodes 101NN-135NN; NN = the
# argument count ALGCMP counts). RANN (opcode 900) is a variable: a fresh draw each time it is loaded.
const _EV_FUN = Dict("SQRT"=>:SQRT, "EXP"=>:EXP, "ALOG"=>:ALOG, "ALOG10"=>:ALOG10, "FRAC"=>:FRAC, "INT"=>:INT,
                     "SIN"=>:SIN, "COS"=>:COS, "TAN"=>:TAN, "ARCSIN"=>:ARCSIN, "ARCCOS"=>:ARCCOS, "ARCTAN"=>:ARCTAN,
                     "ABS"=>:ABS)
const _EV_CALL = Dict(f => Symbol(f) for f in ("MOD", "DECADE", "SUMSTAT", "DBHDIST", "SPMCDBH", "PARMS", "LININT",
                      "MIN", "MAX", "BOUND", "BCCFSP", "ACCFSP", "MININDEX", "MAXINDEX", "NORMAL", "FUELLOAD", "SNAGS",
                      "POTFLEN", "INDEX", "POTFMORT", "FUELMODS", "SALVVOL", "POINTID", "STRSTAT", "POTFTYPE", "POTSRATE",
                      "POTREINT", "TREEBIO", "CARBSTAT", "HTDIST", "HERBSHRB", "DWDVAL", "ACORNS", "CLSPVIAB"))

# --- ALGCMP (base/algcmp.f) -------------------------------------------------------------------------------------------
# The expression compiler, ported as FVS runs it, so that every expression FVS accepts — well-formed or not — yields the
# same postfix code ALGEVL executes:
#  * scan (algcmp.f:150-421): '(' ',' and the logical/relational operators leave LSTONE true (a following '-' is UNARY,
#    a '+' is dropped); every other token sets it false — so `2*-3`, `2--3` and `2**-2` are a BINARY minus after an
#    operator (an operand short ⇒ ALGEVL stack underflow ⇒ undefined, MEASURED FVSsn_up). COPS '()+-*/, <>=!&|' ends a
#    token; a token starting with a digit or '.' is a number (an 'E' may be followed by its sign); a token of ≥ MXTOK=20
#    characters is error 460. Words go to ALGKEY: NOT AND OR EQ NE GT GE LT LE (opcodes 1-9) are OPERATORS wherever they
#    stand (`XX = AND` compiles; it underflows), intrinsics (22-34) and functions (101NN-135NN) are operators of
#    precedence 9, anything else loads an operand (EVMKV makes an unknown name a user variable).
#  * infix → postfix (algcmp.f:422-640), the shunting yard as coded: precedences IPRMAP 3,2,1,4×6,·,5,5,6,6,8,7 (NOT AND
#    OR EQ…LE · + - * / ** unary-), 9 for functions; an operator of precedence ≤ the stack top's pops it, and on EQUAL
#    precedence (or a one-deep stack) it takes its place without re-checking — so `2**3**2` = (2**3)**2 = 64 and a prefix
#    `EQ 3 4` compiles to 3 4 EQ. A ')' or ',' with no '(' on the stack pops everything but leaves NTMP = J = 1 (the DO
#    variable after a full loop), so the bottom operator is emitted again at the end. Functions carry the comma count of
#    their enclosing context (ISYM+NCOMMA) and emit NCOMMA+1 arguments.
#  * errors: 410 parentheses (IRC 2), 440/446 commas (5), 460 token (6), 470 illegal variable (7), 480 the LIF check —
#    relational operators ≠ AND/OR + 1 (8), 490 empty (9). EVUSRV / EVCOMP turn IRC > 0 into FVS12.
# A well-formed postfix is rebuilt into the AST the evaluator walks (children pushed first = the same ALGEVL sequence);
# a malformed one becomes `EvPostfix`, whose operators are `EvHole`-operand nodes applied to the stack as it stands.
struct EvHole <: EvNode; end
struct EvPostfix <: EvNode; items::Vector{EvNode}; end
struct EvBad <: EvNode; irc::Int; msg::Int; end     # an ALGCMP compile error (IRC > 0) and its message (`_ALGCMP_MSG`)

const _ALG_COPS = "()+-*/, <>=!&|"
const _ALG_OPWORD = Dict("NOT"=>1, "AND"=>2, "OR"=>3, "EQ"=>4, "NE"=>5, "GT"=>6, "GE"=>7, "LT"=>8, "LE"=>9)
# algkey.f CTAB1/CTAB2 symbolic forms ('/=' is unreachable: '/' is the division operator before ALGKEY sees it).
const _ALG_SYMOP = Dict(">"=>6, "<"=>8, "!"=>1, ">="=>7, "<="=>9, "=="=>4, "!="=>5, "||"=>3, "&&"=>2)
const _ALG_IPRMAP = (3, 2, 1, 4, 4, 4, 4, 4, 4, 0, 5, 5, 6, 6, 8, 7)
const _ALG_BINSYM = Dict(2=>:and, 3=>:or, 4=>:eq, 5=>:ne, 6=>:gt, 7=>:ge, 8=>:lt, 9=>:le,
                         11=>:add, 12=>:sub, 13=>:mul, 14=>:div, 15=>:pow)

# scan item: (kind, code, payload, saved-NCOMMA). kind ∈ :load (payload = leaf), :op (code 1-16), :intr (payload =
# Symbol), :fn (payload = name), :lpar, :rpar, :comma.
const _AlgItem = Tuple{Symbol,Int,Any,Int}
_alg_prec(it::_AlgItem) = it[1] === :op ? _ALG_IPRMAP[it[2]] : 9

"""
    ev_compile(expr; lif=false, s=nothing) -> (node, irc, leaves)

ALGCMP on `expr`: the AST (or `EvPostfix` for a malformed postfix), IRC (0 ok; > 0 ⇒ `node` is `EvBad`), and the operand
leaves met in scan order (EVMKV registers the unknown names among them even when the compile then fails). `lif` = the
IF-condition check (algcmp.f:647-664). `s` = the stand it is compiled for: the names its table still takes (error 470) and, from its
option processor's store, the free places for instructions (IEVCOD, error 400) and for constants (PARMS, from the top down to the
parameters of the activities, 450). The 500 places of ISTACK and the 50 of ITMP (430) hold for every expression.
"""
function ev_compile(expr::AbstractString; lif::Bool = false, s = nothing)
    store = s === nothing ? nothing : _opcom(s)
    c = collect(uppercase(expr)); n = length(c)
    items = _AlgItem[]; leaves = EvNode[]
    bad(irc, msg = irc) = (EvBad(irc, msg), irc, leaves)
    consts = Float32[]; names = String[]               # those new in this expression
    function name!(nm)                                 # EVMKV: false when the table is full
        (s === nothing || nm in names || _ev_known(s, nm)) && return true
        length(s.control.compute_names) + length(names) < _EV_MXTST5 || (_ev_table_full!(s); return false)
        push!(names, nm); return true
    end
    room(k) = store === nothing || store.icod + k <= _OP_MAXCOD
    function const!(v)                                 # algcmp.f:352-398: false when ILCONS > ITCONS
        store === nothing && return true
        top = store.itoprm - length(consts)
        store.impl > top && return false
        (v in consts || any(j -> store.parms[j] == v, store.itoprm+1:_OP_MAXPRM)) || push!(consts, v)
        return true
    end
    lstone = true; i = 1
    while i <= n
        length(items) >= _OP_MXPTDO && return bad(4)   # ITOP > MXSTCK (algcmp.f:327, :419)
        ch = c[i]
        if ch == '('
            push!(items, (:lpar, 0, nothing, 0)); lstone = true; i += 1
        elseif ch == ')'
            push!(items, (:rpar, 0, nothing, 0)); lstone = false; i += 1
        elseif ch == ','
            push!(items, (:comma, 0, nothing, 0)); lstone = true; i += 1
        elseif ch == '+'
            lstone ? (lstone = false) : push!(items, (:op, 11, nothing, 0)); i += 1
        elseif ch == '-'
            push!(items, (:op, lstone ? 16 : 12, nothing, 0)); lstone = false; i += 1
        elseif ch == '/'
            push!(items, (:op, 14, nothing, 0)); lstone = false; i += 1
        elseif ch == '*'
            if i < n && c[i+1] == '*'
                push!(items, (:op, 15, nothing, 0)); i += 2
            else
                push!(items, (:op, 13, nothing, 0)); i += 1
            end
            lstone = false
        elseif ch == ' ' || ch == '\t'
            i += 1
        elseif ch in "<>=!&|"                         # algcmp.f:264-289
            tok = string(ch); i += 1
            if i <= n
                if c[i] in "=&|"
                    tok *= c[i]; i += 1
                    (i <= n && c[i] in "<>=&|") && return bad(6)
                elseif ch == '!' && c[i] in "<>"
                    return bad(6)
                end
            end
            code = get(_ALG_SYMOP, tok, 0)
            if code == 0                               # ALGKEY miss ('=', '&', '|', …): EVMKV makes it a user variable, an operand (algcmp.f:410-418)
                name!(tok) || return bad(7)
                leaf = EvVar(tok); push!(items, (:load, 0, leaf, 0)); push!(leaves, leaf); lstone = false
                continue
            end
            push!(items, (:op, code, nothing, 0)); lstone = true
        else                                           # algcmp.f:291-324: a number or a word
            lnumb = ch in "0123456789."
            buf = Char[]
            while true
                cc = c[i]
                if lnumb && cc == 'E'
                    push!(buf, cc); length(buf) >= 20 && return bad(6); i += 1
                    i > n && break
                    cc = c[i]
                    if cc == '+' || cc == '-'
                        push!(buf, cc); length(buf) >= 20 && return bad(6); i += 1
                        i > n && break
                        continue
                    end
                end
                cc in _ALG_COPS && break
                push!(buf, cc); length(buf) >= 20 && return bad(6); i += 1
                i > n && break
            end
            tok = String(buf)
            if lnumb
                # algcmp.f:340-344 appends '.' to a token without one, so an exponent without a point ("1E-1." / "3E.")
                # makes READ(G20.0) abort the run — an FVS crash; the private FVS<v>_algfix (docs/patches/
                # algcmp_number_read.patch) appends it only when there is no 'E' either, and an unreadable token is 470.
                v = tryparse(Float32, ('.' in tok || 'E' in tok) ? tok : tok * ".")
                v === nothing && return bad(7)
                const!(v) || return bad(6, 60)
                leaf = EvNum(v); push!(items, (:load, 0, leaf, 0)); push!(leaves, leaf); lstone = false
            elseif (code = get(_ALG_OPWORD, tok, 0)) > 0
                push!(items, (:op, code, nothing, 0)); lstone = true
            elseif haskey(_EV_FUN, tok)
                push!(items, (:intr, 0, _EV_FUN[tok], 0)); lstone = false
            elseif tok == "TIME" || haskey(_EV_CALL, tok)
                push!(items, (:fn, 0, tok, 0)); lstone = false
            else
                name!(tok) || return bad(7)
                leaf = EvVar(tok); push!(items, (:load, 0, leaf, 0)); push!(leaves, leaf); lstone = false
            end
        end
    end
    length(items) >= _OP_MXPTDO && return bad(4)
    isempty(items) && return bad(9)
    # infix → postfix (algcmp.f:432-640)
    out = _AlgItem[]; tmp = _AlgItem[]; ncomma = 0
    function emit!(it::_AlgItem)
        if it[1] === :fn                              # ITMP > 10000: NCOMMA+1 operands, restore the saved count
            push!(out, (:fn, ncomma + 1, it[3], 0)); ncomma = it[4]
        else
            push!(out, it)
        end
    end
    pushfn(it) = it[1] === :fn ? (q = (:fn, 0, it[3], ncomma); ncomma = 0; q) : it
    for it in items
        room(length(out)) || return bad(1)             # IOPS > MXOPS after the item before
        length(tmp) > 50 && return bad(4)              # NTMP > MXTMP
        if it[1] === :load
            push!(out, it)
        elseif isempty(tmp) || it[1] === :lpar
            (it[1] === :rpar || it[1] === :comma) && return bad(2)
            push!(tmp, pushfn(it))
        elseif it[1] === :rpar || it[1] === :comma
            j = 0
            for k in 1:length(tmp)
                j = length(tmp) - k + 1
                if tmp[j][1] !== :lpar
                    emit!(tmp[j]); room(length(out)) || return bad(1)
                else
                    if it[1] === :comma
                        ncomma += 1; ncomma > 98 && return bad(5, 50)
                    else
                        j -= 1
                    end
                    break
                end
            end
            resize!(tmp, j)                            # NTMP = J (1 after a loop that found no '(')
        else
            while true                                 # label 330
                if tmp[end][1] === :lpar
                    push!(tmp, pushfn(it)); break
                end
                jp = _alg_prec(it); itest = _alg_prec(tmp[end])
                if jp <= itest
                    emit!(tmp[end]); room(length(out)) || return bad(1)
                    if length(tmp) == 1 || jp == itest
                        tmp[end] = it                  # no ISYM+NCOMMA here (algcmp.f:577)
                        break
                    end
                    pop!(tmp)
                else
                    push!(tmp, pushfn(it)); break
                end
            end
        end
    end
    room(length(out)) || return bad(1)
    length(tmp) > 50 && return bad(4)
    for j in length(tmp):-1:1
        tmp[j][1] === :lpar && return bad(2)
        emit!(tmp[j]); room(length(out)) || return bad(1)
    end
    ncomma > 0 && return bad(5)
    if lif
        nrel = count(it -> it[1] === :op && 4 <= it[2] <= 9, out)
        nbool = count(it -> it[1] === :op && 2 <= it[2] <= 3, out)
        nrel - 1 == nbool || return bad(8)
    end
    room(length(out) + 1) || return bad(1)             # the 0 at the end, and IOPS=IOPS+1 behind it (algcmp.f:730)
    # postfix → AST; a malformed postfix (underflow / values left) runs as EvPostfix
    st = EvNode[]; ok = true
    for it in out
        k = it[1]
        if k === :load
            push!(st, it[3])
        elseif k === :op && (it[2] == 1 || it[2] == 16)
            isempty(st) && (ok = false; break)
            push!(st, EvUn(it[2] == 1 ? :not : :neg, pop!(st)))
        elseif k === :op
            length(st) < 2 && (ok = false; break)
            b = pop!(st); a = pop!(st); push!(st, EvBin(_ALG_BINSYM[it[2]], a, b))
        elseif k === :intr
            isempty(st) && (ok = false; break)
            push!(st, EvFun(it[3], pop!(st), EvNum(0f0)))
        else                                           # :fn with it[2] arguments
            na = it[2]
            length(st) < na && (ok = false; break)
            args = EvNode[st[end-na+1:end]...]; resize!(st, length(st) - na)
            push!(st, it[3] == "TIME" ? EvTime(args) : EvCall(_EV_CALL[it[3]], args))
        end
    end
    (ok && length(st) == 1) && return (st[1], 0, leaves)
    h = EvHole()
    seq = EvNode[it[1] === :load ? it[3] :
                 it[1] === :op ? (it[2] == 1 ? EvUn(:not, h) : it[2] == 16 ? EvUn(:neg, h) : EvBin(_ALG_BINSYM[it[2]], h, h)) :
                 it[1] === :intr ? EvFun(it[3], h, EvNum(0f0)) :
                 it[3] == "TIME" ? EvTime(EvNode[h for _ in 1:it[2]]) : EvCall(_EV_CALL[it[3]], EvNode[h for _ in 1:it[2]])
                 for it in out]
    return (EvPostfix(seq), 0, leaves)
end

"""
IEVCOD and the constants among PARMS as ALGCMP leaves them (`algcmp_code!`), for the IF whose expression does not compile. EVIF gives the
event its place in IEVCOD before the expression is compiled (evif.f:65) and nothing takes the event back, so EVMON evaluates what stands
there: what ALGCMP had written before the error, or the code of the next expressions, which start at the same place; behind those the code
of the stands before, as OPINIT does not clear the array. `_EVC_NONE` (NaN in `con`) = a place this stand has not written yet.
"""
mutable struct EvCode
    cod::Vector{Int32}; con::Vector{Float32}
    icod::Int; itoprm::Int
    tst5::Vector{Float32}                              # TSTV5 of the stands before (NaN: undefined), for the places this stand has no name for
end
const _EVC_NONE = typemin(Int32)
EvCode() = EvCode(fill(_EVC_NONE, _OP_MAXCOD), fill(NaN32, _OP_MAXPRM), 1, _OP_MAXPRM, fill(NaN32, _EV_MXTST5))
_ev_code!(s) = (x = s.control.ev_x; x.code === nothing && (x.code = EvCode()); x.code::EvCode)

"What the stand `s` finds of `prev`, the stand before it, in COMMON /OPCOM/: the registers of ALGEVL and the compiled code."
function ev_carry!(s, prev)
    x = s.control.ev_x; p = prev.control.ev_x
    x.xreg = copy(p.xreg); x.lreg = copy(p.lreg); x.xureg = copy(p.xureg)
    grown = prev.density.sdi_cycle >= 0; x.sumprb_set = p.sumprb_set
    x.atsdix0 = grown ? prev.density.atsdix : p.atsdix0; x.fmkod0 = grown && prev.fire !== nothing && prev.fire.active ? p.hab_kodtyp : p.fmkod0
    p.code === nothing && return
    q = p.code::EvCode; e = _ev_code!(s)
    ev_tst5!(q, prev); copyto!(e.tst5, q.tst5)
    ev_code_fill!(e, q)
    return
end
function ev_code_fill!(e::EvCode, q::EvCode)
    for i in eachindex(e.cod); e.cod[i] == _EVC_NONE && (e.cod[i] = q.cod[i]); end
    for i in eachindex(e.con); isnan(e.con[i]) && (e.con[i] = q.con[i]); end
    return
end
ev_tst5!(e::EvCode, s) = (for (i, nm) in enumerate(s.control.compute_names); i <= _EV_MXTST5 && (e.tst5[i] = get(s.control.compute_vars, nm, NaN32)); end)

"The instructions that stand in IEVCOD from `loc` up to the first 0."
function _ev_left_codes(s, loc::Int)
    c = _ev_code!(s).cod; j = loc
    while j <= _OP_MAXCOD && c[j] != 0 && c[j] != _EVC_NONE; j += 1; end
    return Int.(view(c, loc:j-1))
end
"The condition of an event as EVMON evaluates it."
_ev_cond(s, n::EvNode) = n isa EvLeft ? _ev_decode(s, _ev_left_codes(s, n.loc)) : n
function _ev_decode(s, codes::Vector{Int})
    h = EvHole(); names = s.control.compute_names; e = _ev_code!(s)
    fv(x) = isnan(x) ? 0f0 : x
    return EvPostfix(EvNode[
        k < 0 ? EvAlpha(Float32(k < -2000 ? k + 2000 : -2000 < k < -1000 ? k + 1000 : -k)) :
        k == 1 ? EvUn(:not, h) : k == 16 ? EvUn(:neg, h) : k <= 15 ? EvBin(_ALG_BINSYM[k], h, h) :
        k <= 34 ? EvFun(_EV_FUN[_EV_KEYNAME[k]], h, EvNum(0f0)) :
        500 < k < 900 ? (k - 500 <= length(names) ? EvVar(names[k-500]) : EvAlpha(e.tst5[k-500])) :
        k > 10000 ? (nm = _EV_KEYNAME[k÷100*100]; a = EvNode[h for _ in 1:k%100]; nm == "TIME" ? EvTime(a) : EvCall(_EV_CALL[nm], a)) :
        haskey(_EV_KEYNAME, k) ? EvVar(_EV_KEYNAME[k]) : EvNum(fv(e.con[k-1000])) for k in codes])
end
"EVMON's ALGEVL for the event `c` (evmon.f:98): LREG(1) as 1 or 0, and IRC."
function _ev_test(s, c, ctx::EventCtx, D::Bool)
    n = c.cond
    n isa EvLeft && D && dbg_left_codes!(s, n)
    return eval_event_rc(_ev_cond(s, n), ctx; event = true, tr = D ? dbg_algevl_open!(s, n, dbg(s, "ALGEVL")) : nothing)
end

"Compile an event-monitor expression (ALGCMP) into an `EvNode`; a compile error gives `EvBad`."
parse_event_condition(expr::AbstractString; s = nothing) = ev_compile(expr; s)[1]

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
    mr_op_cycle!(s)                                     # OPCSET (grincr.f:73): the report's activity store
    s.control.evmon_cycle == Int32(fvscyc) && return
    conds = s.control.conditionals
    (isempty(conds) && isempty(s.control.compute_defs) && isempty(s.control.ev_x.parms_acts) && s.control.ev_x.ppe === nothing &&
     s.control.ev_x.api === nothing) && !_dbg_evtstv_on(s) && (mr_op_setsite!(s); return)   # LEVUSE
    s.control.evmon_cycle = Int32(fvscyc)
    yr = Int(current_cycle_year(s))
    ev_opeval!(s, :grincr)                              # PARMS SETSITE/PRMFROST: OPGET at the top of GRINCR (grincr.f:92/206)
    apply_setsite!(s)                                   # top of GRINCR (grincr.f:92-200), before EVMON (grincr.f:270)
    mr_op_setsite!(s)
    s.control.ev_phase = Int32(1)
    dbg_any(s) && dbg_evtstv_open!(s, 0, 1)
    _ev_load_g1!(s, fvscyc, yr)                         # EVTSTV(0) phase 1: TSTV1 + TSTV3
    dbg_any(s) && dbg_evtstv_g1!(s, yr)
    if fvscyc > 1                                       # EVAGE (evmon.f: not in cycle 1, not in phase 2)
        for c in conds
            (c.posted >= 0 && Int(c.posted) + Int(c.iwait) <= yr) && (c.posted = Int32(-1))
        end
    end
    _ev_run!(s, fvscyc, yr)
    s.variant isa Ontario && (s.control.evmon_err_cycle = Int32(fvscyc))
    ev_opeval!(s, :cut)                                 # CUTS's OPGET (grincr.f:302) follows this phase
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
    dbg_any(s) && dbg_evtstv_open!(s, 0, 2)
    _ev_load_g2!(s, rem)
    dbg_evtstv_g2!(s)
    _ev_run!(s, fvscyc, yr)
    ev_opeval!(s, :mult)                                # DGDRIV/HTGF/REGENT/MORTS's MULTS OPGETs follow this phase
    return
end

"""
    ev_opeval!(s, phase; cyc = s.control.cycle)

OPGET → OPEVAL (opfind.f:83-86, opeval.f) for the PARMS activities due in cycle `cyc` (0-based) whose consumer runs at
`phase` (see `_PARMS_KW`): ALGEVL over the current event-monitor registers; every argument defined ⇒ PRMS(1..NP) = their
values and the activity is stored as its keyword's OPNEW would have stored those PRMS (`_parms_store!`); otherwise (an
undefined or erroneous argument) the activity is deleted with FVS21 (opeval.f:72-77). A PRMS beyond NP reads 0 (FVS reads
the consumer's uninitialised local — the strict oracles trap on it; keyfiles should supply every parameter). An activity
dated ≤ 0 (every cycle, opexpn.f) is evaluated afresh each cycle.
"""
function ev_opeval!(s::StandState, phase::Symbol; cyc::Integer = s.control.cycle, every::Bool = true)
    pa = s.control.ev_x.parms_acts
    isempty(pa) && return
    if phase === :grincr                                  # once per cycle (EVMON's, or grow_cycle!'s when EVMON is later)
        s.control.acts.grincr_cycle == Int32(cyc + 1) && return
        s.control.acts.grincr_cycle = Int32(cyc + 1)
    end
    c0 = s.control.cycle
    s.control.cycle = Int32(cyc)
    try
        ctx = phase === :grincr ? ev_stale_ctx(s) : EventCtx(Int(cyc) + 1, Int(current_cycle_year(s)), s)
        k = 0
        while k < length(pa)
            k += 1
            a = pa[k]
            sp = _parms_spec(a.kw)
            (sp[1] === phase && phase !== :resage && act_due(s, a.idt)) || continue
            rep = a.idt <= 0
            rep && !every && continue
            rep || (deleteat!(pa, k); k -= 1)
            vals, bad = _ev_parms(s, a.args, ctx)
            if bad                                        # opeval.f:72-77 FVS21, the activity deleted
                errgro!(s, 21); op_parms!(s, a.args, nothing)
                if a.kw == "SIMFIRE" && (k2 = _simfire_slot(s.fire, a.seq)) !== nothing
                    deleteat!(s.fire.fire_schedule, k2); _fire_sync!(s.fire)
                end
                continue
            end
            a.kw == "FMODLIST" || op_parms!(s, a.args, vals)          # fmcfmd2.f reads it only with FIRECALC 1
            # the activity keeps its own year (OPGET's IDT)
            _parms_store!(s, a.kw, sp[2], a.idt <= 0 ? run_dated(current_cycle_year(s)) : a.idt, vals; pos = a.pos, seq = a.seq)
        end
        _op_order!(s)
    finally
        s.control.cycle = c0
    end
    return
end

# ALGEVL on PARMS(…): its arguments one after the other on one set of registers. An undefined one does not end the evaluation.
function _ev_parms(s::StandState, args::Vector{EvNode}, ctx::EventCtx)::Tuple{Vector{Float32},Bool}
    tr = dbg_any(s) ? dbg_opeval_open!(s, args) : nothing
    m = _EvMach(s, tr); irc = 0; n = length(args); vals = Float32[]
    try
        for a in args; _ev_push!(m, a, ctx); end
        tr === nothing || dbg_alg!(m)
        m.ix < n && throw(EvAbort(4))
        ok = m.ix == n && m.il == 0; _ev_parms_regs!(m, n)                 # the instruction PARMS
        tr === nothing || dbg_alg!(m)
        irc = m.xu[1] ? 1 : ok ? 0 : 3
        irc == 0 && (vals = m.x[2:n+1])
    catch e
        e isa EvAbort || rethrow()
        irc = e.irc
    end
    tr === nothing || dbg_opeval_end!(s, m, irc)
    return (vals, irc != 0)
end

# ALGEVL reads the EVTSTV registers as the last load left them (TSTV1…): an evaluation before this cycle's EVMON (the top
# of GRINCR, SSTAGE(1)) sees the previous cycle's table — evaluate against that table's cycle.
function ev_stale_ctx(s::StandState)
    tc = Int(s.control.ev_tstv_cycle)
    return EventCtx(tc >= 1 ? tc : Int(s.control.cycle) + 1, Int(current_cycle_year(s)), s)
end

# The activity a PARMS keyword's evaluated PRMS(1..NP) make, in the store its non-PARMS form fills.
function _parms_store!(s::StandState, kw::String, tag, idt::Integer, vals::Vector{Float32}; pos::Int = typemax(Int),
                       seq::Int = 0)
    c = s.control
    p(i) = i <= length(vals) ? vals[i] : 0f0
    idt = Int32(idt)
    if tag isa Int32                                      # a CUTS activity (ICFLAG): PRMS(1..6) + PRMS(7)
        # OPSORT orders a cycle's activities by date, then ISEQ (input order): the evaluated activity takes the keyword's
        # place among the schedule's cards (`pos` = cards read before it; earlier PARMS insertions shift it).
        ins = c.acts.parms_ins
        k = min(pos + count(<=(pos), ins) + 1, length(c.schedule) + 1)
        q = tag == 7 || tag == 9 ? (p(1), p(2), length(vals) == 1 ? 1f0 : 2f0, 0f0, 0f0, 0f0) : ntuple(p, 6)      # THINPRSC: NPS counts (_thinprsc!)
        insert!(c.schedule, k, ScheduledActivity(idt, tag, q, p(7)))
        push!(ins, pos)
    elseif tag isa Tuple && tag[1] === :clim              # a Climate-FVS activity
        s.climate === nothing || push!(s.climate.acts, FFEAct(tag[2], idt, Int32(seq), Int32(-1), vals))
    elseif tag isa Tuple && tag[1] === :econ
        ev = s.econ.calc.events
        push!(ev, EconEvent(tag[2], idt, Int32(length(ev) + 1), Float32[p(1)], Int32(0)))
    elseif tag isa Tuple                                  # (:ffe, code): an FFE activity, PRMS(1..NP) raw
        ffe_schedule!(s, tag[2], idt, vals)
    elseif tag === :simfire                               # fmburn.f:285-291 SWIND, INT, INT, NINT, PSBURN, NINT
        fc = unsafe_trunc(Int32, p(2))
        fs = s.fire; k = _simfire_slot(fs, seq)
        fyear = k !== nothing ? Int(fs.fire_schedule[k][1]) : expn_date(c, idt)
        ev = (Float32(fyear), p(1), Float32((Int32(1) <= fc <= Int32(4)) ? fc : Int32(0)),
              Float32(unsafe_trunc(Int32, p(3))), Float32(round(Int32, p(4), RoundNearestTiesAway)),
              p(5), Float32(round(Int32, p(6), RoundNearestTiesAway)))
        k === nothing ? push!(fs.fire_schedule, ev) : (fs.fire_schedule[k] = ev)
        _fire_sync!(fs)
    elseif tag === :fmortmlt                              # fmmain.f:79-90 PRMS = (multiplier, species IFIX, DBH lo, DBH hi)
        push!(c.multipliers, GrowthMultiplier(:fmort, idt, unsafe_trunc(Int32, p(2)), p(1), p(3), p(4), false))
    elseif tag === :mort
        push!(c.multipliers, GrowthMultiplier(:mort, idt, unsafe_trunc(Int32, p(1)), p(2), p(3), p(4), false))
    elseif tag === :fixdg || tag === :fixhtg              # grincr.f:463-525 reads PRM(1..4)
        push!(c.multipliers, GrowthMultiplier(tag, idt, unsafe_trunc(Int32, p(1)), p(2), p(3), p(4)))
    elseif tag === :crn                                   # crown.f:114-145 reads PRM(1..5)
        push!(c.multipliers, GrowthMultiplier(:crn, idt, unsafe_trunc(Int32, p(1)), p(2), p(3), p(4), p(5) > 0f0))
    elseif tag === :fixmort                               # morts.f:785 OPGET(…,6,…,NP,PRM): NP = the argument count
        push!(c.fixmort_events, ScheduledActivity(idt, Int32(97), ntuple(p, 6), Float32(length(vals))))
    elseif tag === :htgstop || tag === :topkill           # htgstp.f OPGET(…,6,…,WK6)
        push!(c.htgstp_events, ScheduledActivity(idt, Int32(tag === :htgstop ? 110 : 111), ntuple(p, 6)))
    elseif tag === :fertiliz                              # ffert.f:73 OPGET(NTODO,4,…,FFPRMS): N, P, K, efficacy
        push!(c.fertilize_events, ScheduledActivity(idt, Int32(260), (p(4), 0f0, 0f0, 0f0, 0f0, 0f0)))
    elseif tag === :mcdefect || tag === :bfdefect         # volkey.f:59-67 OPGET(I,12,…): NP < 6 ⇒ OPDEL1
        length(vals) >= 6 && push!(c.volume_events,
            ScheduledActivity(idt, Int32(tag === :mcdefect ? 215 : 216), ntuple(p, 6), 0f0))
    elseif tag === :fixcw                                 # cwidth.f OPGET(…,4,…,PRM)
        push!(c.acts.fixcw, ScheduledActivity(idt, Int32(90), (p(1), p(2), p(3), p(4), 0f0, 0f0)))
    elseif tag === :setsite                               # grincr.f:95 OPGET(…,6,…,PRM); PRM(1) is HABTYP's own code
        push!(c.schedule, ScheduledActivity(idt, Int32(120), ntuple(p, 6), p(1)))
    elseif tag === :prmfrost                              # grincr.f:209 OPGET(…,1,…,PRM)
        push!(c.acts.permafrost, ScheduledActivity(idt, Int32(445), (p(1), 0f0, 0f0, 0f0, 0f0, 0f0)))
    elseif tag === :resage                                # resage.f IAGE = IFIX(PRMS(1)) − IDT + IY(1)
        push!(c.acts.resage, ScheduledActivity(idt, Int32(443), (p(1), Float32(seq), 0f0, 0f0, 0f0, 0f0), Float32(length(vals))))
    elseif tag === :ccadj                                 # sstage.f UPDATECCCOEF OPGET(…,1,…,NP,PRM)
        push!(c.acts.ccadj, ScheduledActivity(idt, Int32(444), (p(1), Float32(seq), 0f0, 0f0, 0f0, 0f0), length(vals) == 1 ? 1f0 : 0f0))      # OPGET(…,1,…): NP < 0 when there are more
    else                                                  # MULTS: PRM(1) species, PRM(2) value
        push!(c.multipliers, GrowthMultiplier(tag, idt, unsafe_trunc(Int32, p(1)), p(2)))
    end
    return
end

# The EVMON pass loop of one phase: the COMPUTEs due and not yet done, then the IPASS loop (MXPASS 50) — every armed event
# whose condition is defined and true is posted and its first activity group scheduled; after any scheduling EVTSTV(1)
# re-evaluates the still-undone COMPUTEs and the armed events are tested again.
function _ev_run!(s::StandState, fvscyc::Int, yr::Int)
    s.control.ev_x.ppe === nothing || return _ppe_ev_run!(s, fvscyc, yr)
    conds = s.control.conditionals
    ctx = EventCtx(fvscyc, yr, s)
    _ev_computes!(s, ctx, fvscyc, yr)
    D = dbg_any(s); fired = NTuple{4,Int}[]; mae = Tuple{Int,Int}[]
    for pass in 1:50                                    # MXPASS
        nsched = 0
        for c in conds
            c.posted == Int32(-1) || continue
            v, irc = _ev_test(s, c, ctx, D)
            irc > 1 && errgro!(s, 21)                    # evmon.f: IF (IRC.GT.1) CALL ERRGRO (.TRUE.,21)
            go = irc == 0 && v != 0f0                    # LREG(1) .AND. IRC.EQ.0
            k = 0; go && (c.posted = Int32(yr); k = _ev_schedule!(s, c, yr); nsched += k)
            D && dbg_evmon_event!(s, c, irc, fired, k)
            go && mr_op_event!(s, c, yr)
        end
        D && !isempty(conds) && dbg_evmon_pass!(s, fired, mae)
        nsched == 0 && break
        D && dbg_evtstv_open!(s, 1, Int(s.control.ev_phase))
        _ev_computes!(s, ctx, fvscyc, yr)               # EVTSTV(1)
        D && dbg(s, "EVMON") && rpt(s, "(' IN EVMON: IPASS=',I5)", pass)
    end
    return
end

# EVTSTV's COMPUTE step (evtstv.f:576-631): every COMPUTE (activity 33) of this cycle not yet done, in order — a defined
# result is stored (LTSTV5 true) and the activity marked done (OPDONE, with its value for FVS_Compute); an undefined one
# (IRC=1: it reads a variable not known yet) leaves the variable UNDEFINED and stays pending for the next pass/phase; an
# ALGEVL error (IRC>1) leaves it undefined and deletes this cycle's activity (OPDEL1) — no FVS21. `only_year` (FMMAIN's
# EVTSTV(IYR), fmmain.f:220): only the COMPUTEs scheduled for exactly that year (evtstv.f:591 IUSERV.NE.IDAT).
function _ev_computes!(s::StandState, ctx::EventCtx, fvscyc::Int, yr::Int; only_year::Int = 0)
    defs = s.control.compute_defs; done = s.control.compute_done; dele = s.control.ev_x.deleted
    D = dbg_any(s); E = D && dbg(s, "EVTSTV"); it = 0
    E && rpt(s, "(/' IN EVTSTV; NTODO: ',I4)", op_find!(s, 33, 101, 102))
    order = [k for k in eachindex(defs) if act_due(s, defs[k][1])]        # OPFIND: by date, every-cycle copies behind the dated, then card
    length(order) > 1 && sort!(order; by = k -> (act_year(s, defs[k][1]), defs[k][1] <= 0), alg = MergeSort)
    for k in order
        cd, nm, ast = defs[k]
        d = get(done, k, nothing)
        (d !== nothing && d[1] == Int32(fvscyc)) && continue
        get(dele, k, Int32(-1)) == Int32(fvscyc) && continue
        it += 1
        (only_year > 0 && act_year(s, cd) != only_year) && continue
        E && rpt(s, "(' IN EVTSTV: ITODO=',I4,' IACTK=',I4)", it, ast isa EvSql ? ast.act : 33)
        if ast isa EvSql                                # evtstv.f:640-641 → dbsevm.f: run it, OPDONE when IRC 0
            dbsexecsql!(s, ast.act, ast.sql, true; ctx = ctx) == 0 && (done[k] = (Int32(fvscyc), NaN32); mr_op_compute!(s, ast.act, k, yr, NaN32; fm = only_year > 0))
            continue
        end
        v, irc = eval_event_rc(ast, ctx; compute = true, tr = D ? dbg_algevl_open!(s, ast, dbg(s, "ALGEVL")) : nothing)
        s.control.compute_vars[nm] = v
        E && dbg_evtstv_var!(s, nm, ast, v, irc)
        if irc == 0
            done[k] = (Int32(fvscyc), v); mr_op_compute!(s, 33, k, only_year > 0 ? only_year : yr, v; fm = only_year > 0)
        elseif irc > 1
            dele[k] = Int32(fvscyc); mr_op_compute!(s, 33, k, nothing, v)
        end
    end
    return
end

# EVMON fires on LREG(1) .AND. IRC.EQ.0 (evmon.f): a defined, nonzero result.
_ev_true(x::Float32) = !isnan(x) && x != 0f0

# OPSCHD (opadd.f) for one fired event: its activities go to their normal stores dated IY(ICYC) + delay.
_ev_schedule!(s::StandState, c, yr::Int) = _ev_schedule!(s, c.acts, c.items, yr)
function _ev_schedule!(s::StandState, acts::Vector{ScheduledActivity}, items, yr::Int)
    n = 0
    ce = Int(cycle_year_at(s.control, Int(s.control.cycle) + 1))
    base = length(s.control.schedule) - length(s.control.acts.parms_ins); kept = Int[]      # (`pos` does not count what PARMS cards inserted)
    for a in acts
        # SETSITE (120) is processed at the top of GRINCR (grincr.f:92 OPFIND), ahead of this EVMON: one dated inside the
        # current cycle is never accomplished (OPFIND searches only the current cycle's bucket; the cycle is past it).
        (a.icflag == Int32(120) && yr + Int(a.year) < ce) && (push!(kept, 0); continue)
        push!(kept, 1)
        p = a.params
        # opadd.f OPSCHD ISPACT (33, 427, 428, 429): PRMS(1) = IY(ICYC) (the tally's date of disturbance)
        Int32(427) <= a.icflag <= Int32(429) && (p = (Float32(yr), p[2], p[3], p[4], p[5], p[6]))
        push!(s.control.schedule, ScheduledActivity(run_dated(Int32(yr) + a.year), a.icflag, p, a.aux))
        n += 1
    end
    for (k, x) in items
        _ev_put!(s, k, k === :parms ? merge(x, (pos = base + sum(kept[1:min(x.pos, end)]; init = 0),)) : x, Int32(yr)); n += 1
    end
    return n
end

_ev_redate(a::ScheduledActivity, yr::Int32) = ScheduledActivity(run_dated(yr + a.year), a.icflag, a.params, a.aux)

"The next number behind those of the listed tree lists."
_list_seq(c) = maximum(a -> Int(a.seq), c.list_acts; init = 0) + 1

function _ev_put!(s::StandState, k::Symbol, x, yr::Int32)
    cc = s.control
    sch!(v) = push!(v, _ev_redate(x, yr))
    # its ISEQ (RESETAGE, CCADJ keep it with their parameters)
    seq!(v) = (q = (cc.acts.seq += Int32(1)); a = _ev_redate(x, yr);
               push!(v, ScheduledActivity(a.year, a.icflag, (a.params[1], Float32(q), a.params[3:6]...), a.aux)))
    if k === :multipliers
        push!(cc.multipliers, GrowthMultiplier(x.kind, run_dated(yr + x.year), x.species, x.value, x.d1, x.d2, x.oneshot))
    elseif k === :htgstp;    sch!(cc.htgstp_events)
    elseif k === :fixmort;   sch!(cc.fixmort_events)
    elseif k === :fertilize; sch!(cc.fertilize_events)
    elseif k === :volume;    sch!(cc.volume_events)
    elseif k === :mistpinf;  sch!(cc.mistpinf)
    elseif k === :fixcw;      sch!(cc.acts.fixcw)
    elseif k === :permafrost; sch!(cc.acts.permafrost)
    elseif k === :resage;     seq!(cc.acts.resage)
    elseif k === :ccadj;      seq!(cc.acts.ccadj)
    elseif k === :mismod;     sch!(cc.acts.mismod)
    elseif k === :climate
        push!(s.climate.acts, FFEAct(x.code, run_dated(yr + x.date), (cc.acts.seq += Int32(1)), Int32(-1), copy(x.params)))
    elseif k === :mistpref;  push!(cc.mistpref, (run_dated(yr + x[1]), x[2], x[3]))
    elseif k === :lists
        push!(cc.list_acts, ListActivity(x.code, run_dated(yr + x.idt), copy(x.params), _list_seq(cc)))
    elseif k === :compute
        push!(cc.compute_defs, (run_dated(yr + x[1]), x[2], x[3]))
    elseif k === :fire
        fs = s.fire
        push!(fs.fire_schedule, (Float32(yr) + x[1], x[2], x[3], x[4], x[5], x[6], x[7]))
        _fire_sync!(fs)
    elseif k === :addtrees
        push!(s.estab.addtrees, AddTreesActivity(run_dated(yr + x.idt), x.iyr1, x.cmdln, false))
    elseif k === :parms
        push!(cc.ev_x.parms_acts, (kw = x.kw, idt = run_dated(yr + x.idt), args = x.args, seq = x.kw == "SIMFIRE" ? x.seq : Int((cc.acts.seq += Int32(1))),      # (its number leads to its place among the fires)
                                   pos = x.pos))
    elseif k === :econ
        ec = s.econ.calc
        push!(ec.events, EconEvent(x.code, Int32(run_dated(yr + x.date)), maximum(y -> Int(y.seq), ec.events; init = 0) + 1, copy(x.params), Int32(0)))
    elseif k === :ffe;      push!(s.fire.user.acts, FFEAct(x.code, Int32(run_dated(yr + x.date)), (cc.acts.seq += Int32(1)), Int32(-1), copy(x.params)))
    elseif k === :snaginit; cc.cycle == 0 && push!(s.fire.snaginit, x)      # fmsnag.f: OPFIND in the first year only
    elseif k === :rd || k === :wpbr
        m = k === :rd ? s.root_disease : s.wpbr
        push!(k === :rd ? m.acts : m.activities, (Int(run_dated(yr + x[1])), x[2], copy(x[3]))); push!(m.act_done, false)      # (what comes behind it is not done yet)
    elseif k === :dfb;      push!(s.dfb.mansched_years, run_dated(yr + x))
    elseif k === :dfbwin;   push!(s.dfb.windthr, (run_dated(yr + x[1]), x[2], x[3]))
    elseif k === :dftm      # DFTMGO's OPGET2 wants them by date
        a = s.dftm.acts; y = Int(run_dated(yr + x)); insert!(a, searchsortedlast(a, (y, 810, false); by = first) + 1, (y, 810, false))
    elseif k === :mpb;      push!(s.mpb.outbreak_years, run_dated(yr + x))
    elseif k === :defol;    push!(s.wsbwe.defol_sched, (Float32(run_dated(yr + trunc(Int32, x[1]))), Base.tail(x)...))
    elseif k === :setprbio; push!(s.wsbwe.setprb, (Float32(run_dated(yr + trunc(Int32, x[1]))), Base.tail(x)...))
    elseif k === :bwspray;  push!(s.wsbwe.com.sprayw, (Float32(run_dated(yr + trunc(Int32, x[1]))), x[2], x[3]))
    elseif k === :wwpb;     push!(s.wwpb.outreqs, WwpbOutReq(x.myact, run_dated(yr + x.idt), x.nyears, x.incr))
    elseif k === :cover;    push!(s.cover.idts, run_dated(yr + x))
    elseif k === :newmist
        a = s.mistletoe.acts
        push!(a, DMActivity(run_dated(yr + x.date), x.code, x.p1, x.p2, maximum(q -> Int(q.seq), a; init = 0) + 1))
    else
        error("event monitor: no scheduler for activity store $k")
    end
    return
end
