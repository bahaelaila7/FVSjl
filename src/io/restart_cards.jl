# =============================================================================
# restart_cards.jl — the option processor of a stand's record as keyword cards.
#
# FVSjl keeps the activities in containers of its own (thins, multipliers, plantings, fires, …), each filled by the handler of its keyword. To fill them
# from a restart file the activities (IACT, IDATE, PARMS), the events (IEVNTS, IEVACT, IEVCOD) and the COMPUTE definitions are written as the cards that make
# them, and go through the same handlers. What the handlers stored in the activity list is then checked against the record (`_check_cards`).
# =============================================================================

# ── expressions: the codes of IEVCOD back to the text of an expression ──
const _EVCODES = Ref{Union{Nothing,Dict{Int,String}}}(nothing)
function _ev_codes()
    _EVCODES[] === nothing || return _EVCODES[]::Dict{Int,String}
    nm = _ev_names(); d = Dict{Int,String}()
    for (k, v) in sort!(collect(nm); by = x -> (length(x[1]), x[1]), rev = true); v < 17 || (d[v] = k); end
    return _EVCODES[] = d
end
const _EV_OPTEXT = Dict(2 => " AND ", 3 => " OR ", 4 => " EQ ", 5 => " NE ", 6 => " GT ", 7 => " GE ", 8 => " LT ", 9 => " LE ", 11 => "+", 12 => "-", 13 => "*", 14 => "/", 15 => "**")
"A number as FVS reads it on a card or in an expression, exact when it fits in `n` characters."
function _num(x::Float32, n::Int = 20)::String
    isfinite(x) || return "0"
    x == trunc(x) && abs(x) < 1f8 && return string(Int(x))
    s = string(x); s = replace(s, "f" => "E"); length(s) <= n && !('e' in s) && return s
    s = replace(@sprintf("%.*f", 12, x), r"0+$" => "", r"^(-?)0\." => s"\1."); (length(s) <= n && parse(Float32, s) == x) && return s
    for d in 9:-1:1
        s = replace(uppercase(@sprintf("%.*e", d - 1, x)), r"E([+-])0*(\d+)" => s"E\1\2"); length(s) <= n && return s
    end
    return first(s, n)
end
"The expression whose codes start at `k` (those of a list of arguments end with `PARMS`)."
function _expr_text(c::FvsCommon, k::Int)::String
    cod = c[:IEVCOD]; p = c[:PARMS]; nm = _ev_codes(); st = String[]
    pop(n) = (n <= length(st) || return fill("0", n); a = st[end-n+1:end]; resize!(st, length(st) - n); a)      # too few operands: `_malformed`
    while (i = Int(cod[k])) != 0
        k += 1
        if i < 0; push!(st, i > -1000 ? string(-i) : string("(", i + (i > -2000 ? 1000 : 2000), ")"))      # a species, a group of species or points (algevl.f:112-122)
        elseif i == 1; push!(st, "(NOT " * pop(1)[1] * ")")
        elseif i == 16; push!(st, "(-" * pop(1)[1] * ")")
        elseif haskey(_EV_OPTEXT, i); (a, b) = pop(2); push!(st, string("(", a, _EV_OPTEXT[i], b, ")"))
        elseif 22 <= i <= 34; push!(st, string(nm[i], "(", pop(1)[1], ")"))
        elseif i == 900; push!(st, "RANN")
        elseif 500 < i < 900; push!(st, fstr(c, :CTSTV5, i - 500))
        elseif i >= 10000; n = i % 100; push!(st, string(nm[i-n], "(", join(pop(n), ","), ")"))
        elseif i > 1000; x = p[i-1000]; push!(st, x < 0f0 ? string("(", _num(x), ")") : _num(x))
        else push!(st, get(nm, i, "NO"))
        end
    end
    return isempty(st) ? "NO" : st[end]
end
"""The code at `k` as ALGCMP leaves a malformed expression, `1/`, `AND`, `3 4`, which no other card gives exactly, or one that `_expr_text` makes
too long for a card with its brackets; `nothing` for any other."""
function _malformed(c::FvsCommon, k0::Int)::Union{Nothing,EvNode}
    k = k0; cod = c[:IEVCOD]; nm = _ev_codes(); h = EvHole(); r = EvNode[]; n = 0; bad = false
    while (i = Int(cod[k])) != 0
        k += 1; na = i in (1, 16) || 22 <= i <= 34 ? 1 : haskey(_EV_OPTEXT, i) ? 2 : i >= 10000 ? i % 100 : 0
        bad |= n < na; n += 1 - na
        push!(r, i == 1 ? EvUn(:not, h) : i == 16 ? EvUn(:neg, h) : haskey(_EV_OPTEXT, i) ? EvBin(_ALG_BINSYM[i], h, h) : 22 <= i <= 34 ? EvFun(Symbol(nm[i]), h, EvNum(0f0)) :
                 i >= 10000 ? (nm[i-na] == "TIME" ? EvTime(EvNode[h for _ in 1:na]) : EvCall(_EV_CALL[nm[i-na]], EvNode[h for _ in 1:na])) :
                 i < 0 ? EvNum(i > -1000 ? -i : i + (i > -2000 ? 1000 : 2000)) : i == 900 ? EvVar("RANN") : 500 < i < 900 ? EvVar(fstr(c, :CTSTV5, i - 500)) :
                 i > 1000 ? EvNum(c[:PARMS][i-1000]) : EvVar(get(nm, i, "NO")))
    end
    return bad || n != 1 && !isempty(r) || !_fits(_expr_text(c, k0)) ? EvPostfix(r) : nothing
end
"Within ALGCMP's limits: MXEXPR characters, 50 brackets waiting (algcmp.f)."
_fits(t::String) = length(t) <= 900 && maximum(accumulate(+, (ch == '(' ? 1 : ch == ')' ? -1 : 0 for ch in t)); init = 0) <= 40
"`t` in records of at most `n` characters: a trailing & joins them."
function _wrap(t::String, n::Int = 70)::Vector{String}
    r = String[]
    while length(t) > n
        i = findprev(c -> c in " ,+*(", t, n); i = something(i, n); push!(r, t[1:i] * "&"); t = t[i+1:end]
    end
    push!(r, t); return r
end

# ── cards ────────────────────────────────────────────────────────────
_card(kw::AbstractString, f...) = rstrip(rpad(kw, 10) * join((lpad(x isa AbstractString ? x : x isa Integer ? string(x) : _num(Float32(x), 10), 10) for x in f)))
const _CARD_BLOCK = Dict("ESTB" => "ESTAB", "FIRE" => "FMIN", "MIST" => "MISTOE", "RUST" => "BRUST", "ECON" => "ECON", "CLIM" => "CLIMATE", "COVR" => "COVER", "DBS " => "DATABASE")

"Extension and keyword of the activity `k`."
_act_key(met::Bool, k::Int) = get(met ? _OPLIST_KEY_METRIC : _OPLIST_KEY, k) do; get(_OPLIST_KEY, k, ("BASE", "*UNKNOWN")); end
"The number on a card that the conversion `g` of the keyword makes `q` of."
function _card_value(q::Float32, g)::Float32
    y = q == 0f0 ? q : q / Float32(g(1f0)); q < 0f0 && Float32(g(q)) == q && return q
    for d in (0, 1, -1, 2, -2, 3, -3); x = d >= 0 ? nextfloat(y, d) : prevfloat(y, -d); Float32(g(x)) == q && return x; end
    return y
end
# Keywords whose handlers convert by themselves: SPROUT, FLAMEADJ, SALVAGE of the fire model, DEFULMOD
_card_sav(x) = x / M_TO_FT; _card_load(x) = x * FT2_TO_M2 / LB_TO_KG; _card_depth(x) = x * M_TO_FT
const _CARD_METRIC = Dict(450 => (5 => _on_cm, 6 => _on_cm), 2507 => (3 => _on_m, 5 => _on_m), 2520 => (2 => _on_cm, 3 => _on_cm),
    2539 => (3 => _card_sav, 4 => _card_sav, 5 => _card_sav, 6 => _card_sav, 7 => _card_load, 8 => _card_load, 9 => _card_load, 10 => _card_load, 11 => _card_depth, 13 => _card_sav, 14 => _card_load))
const _CARD_NODATE = (2521, 2522, 2548, 2553)                             # FUELINIT, SNAGINIT, FUELFOTO, FUELSOFT have no date (fmin.f, IDT = 1)
"The parameters of activity `i` in the units of the card."
function _act_prm(c::FvsCommon, i::Int, met::Bool)::Vector{Float32}
    a = Int(c[:IACT][i, 2]); b = Int(c[:IACT][i, 3]); (a > 0 && b >= a) || return Float32[]
    q = c[:PARMS][a:b]; k = Int(c[:IACT][i, 1]); met || return q
    k == 2506 && length(q) >= 3 && return Float32[q[1] / 0.6214f0; q[2]; (q[3] - 32f0) / 1.8f0; q[4:end]]      # SIMFIRE: kilometres per hour and degrees Celsius
    # The conversions of the keywords, not those of the activity summary (metric/base/mcnvrt.f), which has other columns for some
    conv = haskey(_CARD_METRIC, k) ? _CARD_METRIC[k] : get(_ON_KW_METRIC, strip(_act_key(met, k)[2]), ())
    o = k in _CARD_NODATE ? 0 : 1
    for (f, g) in conv; o < f <= length(q) + o && (q[f-o] = _card_value(q[f-o], g)); end
    return q
end

"The string from CACT(k) to the next zero byte (opcact.f)."
_cact(c::FvsCommon, k::Int)::String = (a = vec(c[:CACT]); String(a[k:findnext(iszero, a, k)-1]))
"The SQL command from CACT(k) on, in records of at most 120 characters."
function _sql_lines(c::FvsCommon, k::Int)::Vector{String}
    k > 0 || return [";"]
    t = _cact(c, k); r = String[]
    while length(t) > 120
        i = findprev(i -> t[i] == ' ' && t[i-1] != ' ' && t[i+1] != ' ', 2:119, 118); i === nothing && break
        push!(r, t[1:i]); t = t[i+2:end]
    end
    return push!(r, t)
end
"The cards of activity `i`, dated `date`: (block, lines)."
function _act_cards(c::FvsCommon, i::Int, met::Bool)::Tuple{String,Vector{String}}
    k = Int(c[:IACT][i, 1]); date = Int(c[:IDATE][i]); a = Int(c[:IACT][i, 2])
    if k == 33
        q = _act_prm(c, i, met); v = round(Int, q[2]) - 500; v < 1 && (v += 500)
        e = q[3] > 0f0 ? _expr_text(c, Int(q[3])) : "0"; _fits(e) || (e = "0")
        return ("", [_card("COMPUTE", date); _wrap(string(fstr(c, :CTSTV5, v), " = ", e)); "END"])
    end
    (ext, kw) = _act_key(met, k); ext == "FIRE" && val(c, :LFM) == 0 && return ("", String[])       # fuels of the input database, no fire model
    k in (101, 102) && return ("DATABASE", [_card(k == 101 ? "SQLIN" : "SQLOUT", date); _sql_lines(c, Int(c[:IACT][i, 5])); "EndSQL"])
    ext == "RDIS" && return ("", String[])                                          # `_r_rd!` takes them from the record
    ext == "BASE" || haskey(_CARD_BLOCK, ext) || return ("", String[])               # the insect models: their state is not in the file, FVS goes on without them
    b = get(_CARD_BLOCK, ext, ""); kw = String(strip(kw)); kw == "xSALVAGE" && (kw = "SALVAGE")
    if a < 0                                                                        # PARMS( ): its list of arguments
        t = _expr_text(c, -a); r = _wrap(t, 60)
        return (b, [rpad(rpad(kw, 10) * lpad(date, 10), 20) * r[1]; r[2:end]])
    end
    k == 432 && c[:IACT][i, 5] == 0 && return ("", String[])                          # ADDTREES: its command line on the next record
    q = _act_prm(c, i, met); f = Any[date; q]
    k == 432 && return (b, [_card(kw, f...), _cact(c, Int(c[:IACT][i, 5]))])
    if k == 216 || k == 215; f = Any[date; q[1:min(end, 6)]]                        # MCDEFECT, BFDEFECT
    elseif k == 120 && !isempty(q) && q[1] == 0f0; f[2] = ""                         # SETSITE without a habitat type: a 0 on the card is a code
    elseif k in _CARD_NODATE; f = Any[q...]
    elseif k == 2607 || k == 2608; f = Any[date, "", q[1]]                           # SPECCST, SPECRVN: field 2 is a text
    elseif k == 2538                                                                # FUELMODL: the fourth model in a second record
        q = [q; zeros(Float32, 8 - min(8, length(q)))]; return (b, [_card(kw, date, q[1:6]...), rstrip(join(lpad(_num(p, 10), 10) for p in q[7:8]))])
    elseif k == 2539                                                                # DEFULMOD
        length(q) >= 13 || return ("", String[])
        return (b, [_card(kw, date, q[1:6]...), join(lpad(_num(p, 10), 10) for p in q[7:13])])
    elseif k == 237                                                                 # THINQFA: a second record says what the target is
        met && !haskey(c, Symbol("BEC%REGION")) && (f[7] = _card_value(q[6], q[7] <= 0f0 ? _on_m2 : q[7] <= 1f0 ? _on_ha : x -> x / 0.4046945f0))
        return (b, [_card(kw, f[1:7]...), string(Int(q[7]))])
    elseif k == 2002 || k == 2004 || k == 2005                                      # MISTPREF, MISTHMOD, MISTGMOD: six values in a second record
        return (b, [_card(kw, f[1:2]...), join((_num(q[j]) for j in 2:7), ' ')])
    end
    return (b, [_card(kw, f...)])
end

"""The activities outside the events, those still to be done in the order of FVS (IOPSRT): a keyword for all cycles has its last ones at its first
places, in reverse. OPDONE has given the others new numbers in that order: they keep their places. `f` runs with them so, and then they go back: the
place decides between two activities of the same date and number (opsort.f)."""
function _in_order(f, c::FvsCommon)
    r = _act_order(c); issorted(r) || _move_acts!(c, r); y = f(); issorted(r) || _move_acts!(c, invperm(r))
    return y
end
function _act_order(c::FvsCommon)::Vector{Int}
    n = Int(val(c, :IMGL)) - 1; r = collect(1:n); o = Int.(c[:IOPSRT][1:n]); isperm(o) || return r
    todo(i) = c[:IACT][i, 4] == 0
    r[filter(todo, 1:n)] = filter(todo, o); return r
end
function _move_acts!(c::FvsCommon, r::Vector{Int})
    n = length(r); c[:IACT][1:n, :] = c[:IACT][r, :]; for f in (:IDATE, :ISEQ); c[f][1:n] = c[f][r]; end
    z = invperm(r); for f in (:IOPSRT, :IOPCYC), i in 1:n; k = c[f][i]; 1 <= k <= n && (c[f][i] = z[k]); end                    # places of activities (opcset.f)
    return
end
"The cards of all activities and events of the record; `Vector{(block, lines)}` joined into one text, each block opened once per run of activities."
function _cards_events(c::FvsCommon, met::Bool)::Vector{String}
    out = String[]; open = Ref("")
    function put(b, l)
        if b != open[]; isempty(open[]) || push!(out, "END"); isempty(b) || push!(out, b); open[] = b; end
        append!(out, l)
    end
    done() = put("", String[])
    for i in 1:Int(val(c, :IMGL))-1; put(_act_cards(c, i, met)...); end
    done()
    val(c, :LBSETS) != 0 && Int(val(c, :LENSLS)) > 0 && append!(out, ["SPLABEL"; _wrap(first(fstr(c, :SLSET), Int(val(c, :LENSLS))))])
    g = 1; ng = Int(val(c, :IEVA)) - 1
    for e in 1:Int(val(c, :IEVT))-1
        push!(out, _card("IF", c[:IEVNTS][e, 3])); k0 = Int(c[:IEVNTS][e, 1])
        append!(out, c[:IEVCOD][k0] == 0 || !_fits(_expr_text(c, k0)) ? ["1 EQ 2"] : _wrap(_expr_text(c, k0))); leg = 0            # no codes: `_exact_exprs!`
        while g <= ng && c[:IEVACT][g, 1] == e
            leg += 1; push!(out, leg == 1 ? "THEN" : "ALSOTRY")
            n = Int(c[:LENAGL][g]); n > 0 && append!(out, ["AGPLABEL"; _wrap(first(fstr(c, :AGLSET, g), n))])
            a = Int(c[:IEVACT][g, 4]); b = Int(c[:IEVACT][g, 5])
            a > 0 && for i in a:-1:b; put(_act_cards(c, i, met)...); end
            done(); g += 1
        end
        push!(out, "ENDIF")
    end
    return out
end

"The place of the codes of each COMPUTE and IF, and the malformed expressions: an IF without a proper one never happens (`EvLeft`)."
function _exact_exprs!(c::FvsCommon, s::StandState)
    x = s.control; a = c[:IACT]; P = c[:PARMS]; k = 0; cod = _opcom(s).codes
    function expr(i, d)
        a[i, 1] == 33 && a[i, 3] - a[i, 2] >= 2 && P[a[i, 2]+2] > 0f0 || return d
        q = Int(P[a[i, 2]+2]); y = something(_malformed(c, q), d[3]); cod[y] = (q, _codes_at(c, q)); return (d[1], d[2], y)
    end
    for i in _act_order(c)
        a[i, 1] in (33, 101, 102) || continue; (k += 1) <= length(x.compute_defs) || return
        x.compute_defs[k] = expr(i, x.compute_defs[k])
    end
    g = 1; ng = Int(val(c, :IEVA)) - 1
    for (e, q) in enumerate(x.conditionals)
        k0 = Int(c[:IEVNTS][e, 1]); (q.cond isa EvLeft || c[:IEVCOD][k0] == 0 || _malformed(c, k0) !== nothing) && (q.cond = EvLeft(k0); c[:IEVNTS][e, 2] = q.posted = _EV_NEVER); leg = 0      # 0: what EVCOMP has rejected was behind ICOD, where the file ends
        cod[q.cond] = (k0, _codes_at(c, k0))
        while g <= ng && c[:IEVACT][g, 1] == e
            leg += 1; l = Int(c[:IEVACT][g, 4]) > 0 && leg <= length(q.legs) ? Int(c[:IEVACT][g, 4]) + 1 : 0
            l > 0 && for (j, (kind, z)) in enumerate(q.legs[leg].items)
                kind === :compute || continue; l = something(findprev(i -> a[i, 1] in (33, 101, 102), axes(a, 1), l - 1), 0); l < Int(c[:IEVACT][g, 5]) && break
                q.legs[leg].items[j] = :compute => expr(l, z)
            end
            g += 1
        end
    end
    return
end

"The numbers of the record in place of those the handlers made of the cards, where a card of 10 characters or its unit has lost the last digit."
function _exact_acts!(c::FvsCommon, s::StandState)
    _exact_exprs!(c, s); x = s.control; a = c[:IACT]; near(p, q) = p != q && isapprox(p, q; rtol = 1f-5)
    lists = Vector{ScheduledActivity}[getfield(o, f) for o in (x, x.acts, x.ev_x) for f in fieldnames(typeof(o)) if fieldtype(typeof(o), f) === Vector{ScheduledActivity}]
    for i in 1:size(a, 1)
        (a[i, 2] > 0 && a[i, 3] >= a[i, 2] && (i < val(c, :IMGL) || i > val(c, :IEPT))) || continue
        q = c[:PARMS][Int(a[i, 2]):Int(a[i, 3])]; d = c[:IDATE][i]
        exact(p) = (p in q || (j = findfirst(z -> near(p, z), q)) === nothing) ? p : q[j]           # the containers have an order, and codes, of their own
        for l in lists, (k, e) in enumerate(l)
            e.year == d && any(p -> exact(p) != p, e.params) && all(p -> p == 0f0 || exact(p) in q, e.params) || continue
            l[k] = ScheduledActivity(e.year, e.icflag, map(exact, e.params), exact(e.aux))
        end
        a[i, 1] == 2506 && s.fire !== nothing && for (k, e) in enumerate(s.fire.fire_schedule); e[1] == d && (s.fire.fire_schedule[k] = map(exact, e)); end
        a[i, 1] == 2538 && s.fire !== nothing && for (k, e) in enumerate(s.fire.fuelmodl); e[1] == d && (s.fire.fuelmodl[k] = (e[1], [(m, exact(w)) for (m, w) in e[2]])); end
        s.fire !== nothing && for e in s.fire.user.acts; e.code == a[i, 1] && (e.date == d || e.code in _CARD_NODATE) && all(near(z, w) || z == w for (z, w) in zip(e.params, q)) && (for j in 1:min(length(q), length(e.params)); e.params[j] = q[j]; end); end
        length(q) >= 2 && for (k, e) in enumerate(x.multipliers)
            (e.year == d && e.species == trunc(Int32, q[1]) && (near(e.value, q[2]) || length(q) >= 4 && (near(e.d1, q[3]) || near(e.d2, q[4])))) || continue
            x.multipliers[k] = GrowthMultiplier(e.kind, e.year, e.species, near(e.value, q[2]) ? q[2] : e.value, length(q) >= 4 && near(e.d1, q[3]) ? q[3] : e.d1, length(q) >= 4 && near(e.d2, q[4]) ? q[4] : e.d2, e.oneshot)
        end
    end
    return
end
