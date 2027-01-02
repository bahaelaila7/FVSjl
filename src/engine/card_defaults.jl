# What the blank fields of an activity card stand for, in one table. The plain cards, their text in the report and a PARMS( ) list that ends
# before the last field all take them from here.

"A field that the card must have."
const REQ = NaN32

"""
    blank_prms(s, kw) -> Vector{Float32}

PRMS(1), PRMS(2), … (fields 2, 3, …) of the activity of card `kw` when the fields are blank, in the units of the model; `REQ`: the card needs the
field. A list of values that is longer than this one is complete: THINPRSC's second, FLAMEADJ's fourth and the weights of FUELMODL count as not given.
"""
function blank_prms(s::StandState, kw::AbstractString)::Vector{Float32}
    c = s.control; eff = c.cut_eff                                                  # EFF: 1, or the last CUTEFF read
    met = _metric_variant(s.variant); on = s.variant isa Ontario
    d = on ? 999f0 * CM_TO_IN : 999f0                                               # no upper limit of the diameter
    # vbase/initre.f, canada/bc/initre.f, metric/vbase/initre.f
    if kw == "THINAUTO"; return Float32[c.auto_min, c.auto_max, eff]
    elseif kw in ("THINBTA", "THINATA", "THINBBA", "THINABA"); return Float32[REQ, eff, 0, d, 0, on ? 999f0 * M_TO_FT : 999f0]
    elseif kw == "THINPRSC"; return Float32[eff]
    elseif kw in ("THINDBH", "THINHT"); return Float32[0, d, eff, 0, 0, 0]
    elseif kw in ("THINSDI", "THINCC", "THINRDEN", "THINPT", "THINRDSL")            # EFF only with a method in field 7
        return Float32[REQ, 0, 0, 0, met && kw in ("THINSDI", "THINPT") ? d * CM_TO_IN : d, 0]      # (two cards convert after the default)
    elseif kw == "THINMIST"; return Float32[0, 0, d, eff]
    elseif kw == "THINQFA"; return Float32[0, 24, 0, 1.4, 2, 0, 0]
    elseif kw == "SETPTHIN"; return Float32[c.ithnpn, REQ]
    elseif kw == "SPECPREF"; return Float32[0, REQ]
    elseif kw in ("SPLEAVE", "LEAVESP"); return Float32[REQ, 1]
    elseif kw in ("MINHARV", "TCONDMLT"); return zeros(Float32, met && kw == "MINHARV" ? 4 : 5)
    elseif kw == "YARDLOSS"; return Float32[0, 0, 1]
    elseif kw == "PRUNE"; return Float32[2, 0, 0.5, 0, 0, met ? 99f0 * CM_TO_IN : 99f0]
    elseif kw in ("BAIMULT", "HTGMULT", "REGHMULT", "REGDMULT"); return Float32[0, 1]
    elseif kw in ("MORTMULT", "FIXDG", "FIXHTG"); return Float32[0, 1, 0, d]
    elseif kw == "FIXCW"; return Float32[0, 1, 0, met ? 999f0 * CM_TO_IN : 999f0]
    elseif kw == "FIXMORT"; return Float32[0, 0, 0, d, 0, 0]
    elseif kw == "HTGSTOP"; return Float32[0, 0, 0, 0, 1, 0]
    elseif kw in ("TOPKILL", "SETSITE"); return zeros(Float32, 6)
    elseif kw == "CRNMULT"; return Float32[0, 1, 0, 0, 0]                           # the last 0: no upper limit given (crown.f). Multiplier: docs/patches/initre_crnmult_blank.patch
    elseif kw == "FERTILIZ"; return Float32[200, 0, 0, 1]                           # base/ffin.f
    elseif kw in ("MCDEFECT", "BFDEFECT"); return fill(REQ, 6)                      # volkey.f:59-65 takes all six or none
    # fire/base/fmin.f, metric/fire/base/fmin.f
    elseif kw == "SALVSP"; return Float32[0, 0]
    elseif kw == "MOISTURE"; return zeros(Float32, 7)                               # the seventh: as the sixth (`parms_text!`)
    elseif kw == "SIMFIRE"; return Float32[20, 1, 70, 1, 100, 1]
    elseif kw == "FLAMEADJ"; return Float32[1, -1, -1]
    elseif kw == "SALVAGE"; return Float32[0, 999, 5, 1, 0.9, 0]
    elseif kw == "PILEBURN"; return Float32[1, 70, 10, 80, 0]                       # of a pile burn; `JACKPOT`: of any other type
    elseif kw == "FUELTRET"; return Float32[0, 1, -1]
    elseif kw == "FUELMOVE"; return Float32[6, 11, 0, 0, 9999, 0]
    elseif kw == "DEFULMOD"; return Float32[REQ; fill(-1f0, 12)]                    # -1: the value of the model (fmburn.f:148-217)
    elseif kw == "FIRECALC" && s.fire !== nothing
        u = s.fire.user; return Float32[u.iflogic, u.ifmset, u.usav[1], u.usav[2], u.usav[3], u.ubd[1], u.ubd[2], u.ulhv]
    elseif kw == "FMODLIST"; return Float32[1, -1]
    elseif kw == "FMORTMLT"; return Float32[0, 0, 0, 999]
    # strp/esin.f, estb/esin.f, metric/strp/esin.f, metric/estb/esin.f
    elseif kw in ("PLANT", "NATURAL"); return Float32[0, REQ, 100, 0, 0, 0]
    elseif kw in ("SPECMULT", "HTADJ"); return Float32[0, REQ]
    elseif kw == "SPROUT"; return Float32[0, 1, 1, 0, met ? 999f0 * CM_TO_IN : 999f0]
    # clim/base/clin.f: the readers take this number of values or do nothing (clmorts.f:40, clauestb.f:39, clgmult.f:40, clmaxden.f:40)
    elseif kw in ("CLMORTMULT", "CLAUTOESTB"); return fill(REQ, 3)
    elseif kw == "CLGROWMULT"; return fill(REQ, 2)
    elseif kw == "CLMXDENMLT"; return fill(REQ, 1)
    end
    return Float32[]
end
const JACKPOT = Float32[0, 100, 30, 60, 0]

"The values of an activity card: each field as given, a blank one as `blank_prms` has it."
function card_prms(s::StandState, r::KeywordRecord, kw::AbstractString = strip(r.name); d = blank_prms(s, kw))::Vector{Float32}
    return Float32[i < length(r.present) && r.present[i+1] ? r.values[i+1] : d[i] for i in eachindex(d)]
end

"The number on the card from which `parms_to_us!` makes `x`, the value of parameter `i`."
function _card_number(us::Vector{Pair{Int,CardUnit}}, i::Int, x::Float32)
    k = findfirst(u -> u.first == i, us)
    (k === nothing || (x == 0f0 && us[k].second.add == 0f0)) && return x
    u = us[k].second; back(y) = u.add == 0f0 ? y * (1f0 / u.list) : to_model(u, y)
    y = u.add == 0f0 ? x * u.list : (x - u.add) / u.mul
    while back(y) < x; y = nextfloat(y); end
    while back(y) > x; y = prevfloat(y); end
    return y
end
_num_text(x::Float32) = isinteger(x) ? string(Int(x)) : string(x)

"""
    parms_text!(s, kw, txt) -> String or nothing

The expression `PARMS(v1, v2, …)` of card `kw` with the values that are missing at its end: those of the card's blank fields (Event Monitor manual,
INT-GTR-275, p. 6, rule 4 and example 3), in the units of the card, as constants. The report names them. `nothing`: too few values for an activity.
"""
function parms_text!(s::StandState, kw::AbstractString, txt::AbstractString)
    a = findfirst('(', txt)
    (a === nothing || strip(txt[1:prevind(txt, a)]) != "PARMS") && return txt
    args = String[]; depth = 1; from = k = nextind(txt, a); stop = 0
    while k <= ncodeunits(txt)
        ch = txt[k]
        if ch == '('; depth += 1
        elseif depth == 1 && (ch == ')' || ch == ',')
            push!(args, strip(txt[from:prevind(txt, k)])); from = nextind(txt, k)
            ch == ')' && (stop = k; break)
        elseif ch == ')'; depth -= 1
        end
        k = nextind(txt, k)
    end
    d = blank_prms(s, kw); n = length(args); need = something(findlast(isnan, d), 0)
    (stop == 0 || any(isempty, args)) && return txt                                 # ALGCMP has something to say
    if n < need || (n > need == length(d) && startswith(kw, "CL"))
        rpt(s, "(T12,'THE LIST HAS',I3,' VALUES, THE KEYWORD NEEDS',I3,'. THE ACTIVITY IS NOT DONE.')", n, need); return nothing
    end
    n >= length(d) && return txt
    us = _metric_variant(s.variant) ? activity_units(Int(_parms_code(kw)), Float32[]) : _NO_UNITS
    add = map(n+1:length(d)) do i
        kw == "MOISTURE" && i == 7 && n == 6 ? args[6] :
        kw == "PILEBURN" && d[i] != JACKPOT[i] ? string("LININT(", args[1], ",1,2,", _num_text(d[i]), ",", _num_text(JACKPOT[i]), ")") :
        _num_text(_card_number(us, i, d[i]))
    end
    n + 1 == length(d) ? rpt(s, "(T12,'FIELD',I3,' HAS NO VALUE AND IS TAKEN AS BLANK.')", n + 2) :
                         rpt(s, "(T12,'FIELDS',I3,' TO',I3,' HAVE NO VALUE AND ARE TAKEN AS BLANK.')", n + 2, length(d) + 1)
    return string(txt[1:prevind(txt, stop)], ",", join(add, ","), txt[stop:end])
end
