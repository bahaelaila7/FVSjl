# ffe_acts.jl — OPFIND/OPGET/OPDONE semantics for the FMIN activities (opfind.f, opmerg.f, opexpn.f, opcycl.f).
#
# FVS schedules every dated FFE keyword as an activity (OPNEW) and each FFE routine asks OPFIND for the activities of ITS code
# in the CURRENT cycle — NOT the ones whose date equals the year it is called in (the `IF (JYR .NE. IYR)` tests in fmburn.f are
# commented out). A date ≤ MAXCYC is a CYCLE number converted to that cycle's start year (opexpn.f:40-44); a calendar date is
# bucketed into the cycle that contains it (opcycl.f:58-64); a date before the first cycle belongs to cycle 1. Activities are
# returned in date order, ties in keyword order (OPSORT), and a done one (OPDONE) is not returned again.

"True when the activity date `date` falls in the current cycle of `s`, or in cycle `cyc` (0-based) (`opexpn_due`)."
function act_due(s::StandState, date::Integer, cyc::Int = Int(s.control.cycle))::Bool
    c = s.control
    cs = cycle_year_at(c, cyc); ce = cycle_year_at(c, cyc + 1); ce <= cs && (ce = cs + 1)
    return opexpn_due(c, date, cs, ce, cyc + 1)
end

"The activity's date as OPEXPN leaves it for the current cycle: a cycle number → that cycle's start year; a date ≤ 0 (a
copy in every cycle, opexpn.f:50-100) → this cycle's start year IY(ICYC); else the calendar year."
act_year(s::StandState, date::Integer)::Int =
    date <= 0 ? Int(current_cycle_year(s)) : expn_date(s.control, date)

"OPNEW for an FFE keyword: schedule activity `code` at `date` with parameter vector `params`."
function ffe_schedule!(s::StandState, code::Integer, date::Integer, params::AbstractVector{<:Real})
    u = s.fire.user
    push!(u.acts, FFEAct(Int32(code), Int32(date), Int32(length(u.acts) + 1), Int32(-1), Float32.(params)))
    return nothing
end

"""
    ffe_schedule_db_fuels!(s)

dbsstandin.f:1053-1075: the FVS_STANDINIT PHOTO_REF/PHOTO_CODE pair is OPNEW'd as a FUELFOTO (2548, 2 parms), then the FUEL_* row
as a FUELINIT (2521, 12 parms) and/or FUELSOFT (2553, 9 parms) activity, each dated cycle 1 at the moment the DATABASE block's STANDSQL is read (dbsin.f:330), i.e. in keyword order. jl's activity
list lives in the FFE state, so a DB read that precedes FMIN parks the parms in `plot.ffe_fuel_hard/soft` and kw_fmin! schedules
them when it creates the state — still ahead of every FMIN card, as in FVS. Clears the parked parms once scheduled.
"""
function ffe_schedule_db_fuels!(s::StandState)
    s.fire === nothing && return nothing
    s.control.ev_open isa EvOpen && s.control.ev_x.fmin_in_event && return nothing      # `_ev_capture!` does it after the block
    p = s.plot
    isempty(p.ffe_fuel_photo) || (ffe_schedule!(s, 2548, 1, p.ffe_fuel_photo); p.ffe_fuel_photo = Float32[])   # :1055
    isempty(p.ffe_fuel_hard) || (ffe_schedule!(s, 2521, 1, p.ffe_fuel_hard); p.ffe_fuel_hard = Float32[])
    isempty(p.ffe_fuel_soft) || (ffe_schedule!(s, 2553, 1, p.ffe_fuel_soft); p.ffe_fuel_soft = Float32[])
    p.fuel_model_input == typemin(Int32) || (ffe_schedule!(s, 2538, 1, Float32[p.fuel_model_input]); p.fuel_model_input = typemin(Int32))        # :1082 FUELMODL
    return nothing
end

"OPFIND(1, code, NTODO) + the OPGET loop: this cycle's not-done activities of `code`, in date order (ties: keyword order)."
ffe_find(s::StandState, code::Integer)::Vector{FFEAct} = s.fire === nothing ? FFEAct[] : acts_find(s, s.fire.user.acts, code)

"The same over any activity list (`ffe_find`: the FFE's; `clim_acts!`: Climate-FVS's)."
function acts_find(s::StandState, acts::Vector{FFEAct}, code::Integer)::Vector{FFEAct}
    out = FFEAct[]
    cyc = Int32(s.control.cycle)
    for a in acts
        (a.code == code && a.dcyc != cyc && (a.dcyc < 0 || a.date <= 0) && act_due(s, a.date)) && push!(out, a)
    end
    sort!(out; by = a -> (act_year(s, a.date), a.date <= 0 ? 1 : 0, a.seq))   # OPSORT: every-cycle copies after originals
    return out
end

"OPDONE: mark `a` done for this cycle."
function ffe_done!(s::StandState, a::FFEAct; ok::Bool = true, rank::Integer = _OP_OWN)
    a.dcyc = Int32(s.control.cycle)
    m = _mrep(s)
    (m !== nothing && haskey(m.e, :fmcba_svstart)) || op_act!(s, a.code, a.params, ok ? Int(current_cycle_year(s)) : -1; rank)      # the report's OPDONE / OPDEL1
    return nothing
end

# ---------------------------------------------------------------------------------------------------------------------------
# FMUSRFM (fmusrfm.f): FIRECALC (2549), FUELMODL (2538) and FUELTRET (2525) activities of the current cycle → the persistent
# FMCOM state (IFLOGIC/…, LUSRFM + FMDUSR/FWTUSR, IFTYR/FTREAT/HARTYP/DPMOD). FMUSRFM runs at every FMCFMD call; every cycle's
# call comes through `ffe_cycle_acts!`, so a keyword whose cycle has no fire still takes effect (and the activity is never
# looked at again once its cycle is past).

# fmusrfm.f:60-94 — the model numbers FMUSRFM refuses (no such standard model): LUSRFM stays FALSE
_usrfm_bad(m::Int) = (31 <= m <= 100) || (110 <= m <= 120) || (125 <= m <= 140) || (150 <= m <= 160) ||
                     (166 <= m <= 180) || (190 <= m <= 200) || (205 <= m <= 256)
const _DPMULT = ((1.0f0, 1.3f0, 1.6f0), (0.83f0, 0.83f0, 0.83f0), (0.75f0, 0.75f0, 0.75f0))   # DPMULT(HARTYP, FTREAT+1) by FTREAT

function _fmusrfm_update!(s::StandState)
    fs = s.fire; fs === nothing && return
    u = fs.user
    for a in ffe_find(s, 2549)                                   # FIRECALC (fmusrfm.f:37-52): the last one of the cycle stands
        p = a.params
        u.iflogic = Int32(trunc(p[1])); u.ifmset = Int32(trunc(p[2]))
        u.usav = (p[3], p[4], p[5]); u.ubd = (p[6], p[7]); u.ulhv = p[8]
        ffe_done!(s, a)
    end
    for a in ffe_find(s, 2538)                                   # FUELMODL
        p = a.params; np = length(p)
        if np <= 0 || p[1] == 0f0
            u.lusrfm = false; ffe_done!(s, a)
        elseif any(p[i] > 256f0 for i in (1, 3, 5, 7) if i <= np) ||
               any(_usrfm_bad(Int(trunc(p[i]))) for i in (1, 3, 5, 7) if i <= np)
            u.lusrfm = false                                     # refused: not marked done, LUSRFM off
        else
            ffe_done!(s, a); u.lusrfm = true
            q = Float32[p[1:np]...]; isodd(np) && (push!(q, 1f0); np += 1)      # fmusrfm.f: the default weight is 1
            sm = 0f0
            for i in 2:2:np; q[i] <= 0f0 && (q[i] = 1f0); sm += q[i]; end
            sm = 1f0 / sm
            for i in 2:2:np; q[i] = q[i] * sm; end
            fill!(u.fmdusr, Int32(0)); fill!(u.fwtusr, 0f0)
            j = 0
            for i in 1:2:np-1
                j += 1; j > 4 && break
                u.fmdusr[j] = Int32(trunc(q[i])); u.fwtusr[j] = q[i + 1]
            end
        end
    end
    for a in ffe_find(s, 2525)                                   # FUELTRET (fmusrfm.f:187-214)
        p = a.params
        lok = !(p[1] < 0f0 || p[1] > 2f0 || p[2] < 1f0 || p[2] > 3f0)
        if lok
            u.ftreat = Int32(trunc(p[1])); u.hartyp = Int32(trunc(p[2]))
            u.dpmod = p[3]
            u.dpmod < 0f0 && (u.dpmod = _DPMULT[Int(u.ftreat) + 1][Int(u.hartyp)])
            u.iftyr = Int32(current_cycle_year(s))
        end
        ffe_done!(s, a; ok = lok)                                # OPDONE, or OPDEL1 for an invalid card
    end
    if u.iftyr > 0
        if Int(current_cycle_year(s)) - Int(u.iftyr) > 5
            u.iftyr = Int32(0); u.ftreat = Int32(0); u.hartyp = Int32(0); u.dpmod = 1f0
        end
    else
        u.ftreat = Int32(0); u.hartyp = Int32(0); u.dpmod = 1f0
    end
    return
end

"fmburn.f:127-228: one DEFULMOD activity into the fuel model table; false when one of its checks fails and nothing changes."
function _defulmod_due!(s::StandState, fs::FireState, a)::Bool
    p = a.params                                             # PRMS(1:13): model, SAV(3), live-woody SAV, loads, depth, mext, herb SAV/load
    ifmd = Int(trunc(p[1]))
    (1 <= ifmd <= 256) || return false                     # MXDFMD
    load0, sav0, depth0, mext0 = fuel_model_resolved(s, ifmd)
    xsur = zeros(Float32, 2, 3); xfml = zeros(Float32, 2, 3)
    for i in 2:4; xsur[1, i - 1] = p[i] < 0f0 ? sav0[1, i - 1] : p[i]; end
    xsur[2, 1] = p[5] < 0f0 ? sav0[2, 1] : p[5]
    xsur[2, 2] = p[12] < 0f0 ? sav0[2, 2] : p[12]
    sum(xsur) <= 0.0001f0 && return false                        # LOK = FALSE ⇒ OPDEL1
    for i in 6:8; xfml[1, i - 5] = p[i] < 0f0 ? load0[1, i - 5] : p[i]; end
    xfml[2, 1] = p[9] < 0f0 ? load0[2, 1] : p[9]
    xfml[2, 2] = p[13] < 0f0 ? load0[2, 2] : p[13]
    indd = count(>(0f0), xfml[1, :]); inl = count(>(0f0), xfml[2, :])
    (indd <= 0 && inl <= 0) && return false
    xdep = p[10] < 0f0 ? depth0 : p[10]; xdep < 0f0 && return false
    xext = p[11] < 0f0 ? mext0 : p[11]; (xext < 0f0 || xext > 1f0) && return false
    load = copy(load0); sav = copy(sav0)
    for j in 1:3; sav[1, j] = Float32(trunc(Int, xsur[1, j])); load[1, j] = xfml[1, j]; end    # SURFVL is INTEGER (fmburn.f:225)
    sav[2, 1] = Float32(trunc(Int, xsur[2, 1])); sav[2, 2] = Float32(trunc(Int, xsur[2, 2]))
    load[2, 1] = xfml[2, 1]; load[2, 2] = xfml[2, 2]
    fs.defulmod[Int32(ifmd)] = (load, sav, xdep, xext)
    return true
end

# FMBURN's per-cycle activity handling that runs whether or not a fire is scheduled (fmburn.f:88-249): DROUGHT (2529) → IDRYB/IDRYE
# (the FIRST one of the cycle only, fmburn.f:123 GOTO 406) and DEFULMOD (2539) → the SURFVL/FMLOAD/FMDEP/MOISEX table entries.
function _fmburn_acts!(s::StandState)
    fs = s.fire; fs === nothing && return
    u = fs.user
    for a in ffe_find(s, 2529)
        d = act_card_date(s, 2529, Int(act_year(s, a.date)), a.params)      # JYR
        if !(s.variant isa Union{InlandEmpire,Kootenai,BritishColumbia})     # there IDRYB holds the dryness class of the habitat, which
            u.idryb = Int32(d); u.idrye = Int32(trunc(Float32(d) + a.params[1] - 1f0))      # FVS overwrites: docs/patches/drought_dry_class.patch
        end
        ffe_done!(s, a)
        break
    end
    for a in ffe_find(s, 2539)
        ffe_done!(s, a; ok = _defulmod_due!(s, fs, a))           # fmburn.f:222-227 OPDONE, or OPDEL1 when a check fails
    end
    return
end

"Per-cycle FFE keyword activities (FMBURN/FMUSRFM) — call once per cycle before the fire."
function ffe_cycle_acts!(s::StandState)
    fs = s.fire
    (fs === nothing || !fs.active) && return
    let yr = Int(current_cycle_year(s))
        op_done_all!(s, yr, 2554); op_done_all!(s, yr, 2506)      # FMMAIN's FMORTMLT and FMBURN's SIMFIRE requests: every one of the cycle
        s.control.cycle == Int32(0) && op_done_all!(s, yr, 2522)  # FMSNAG's SNAGINIT, the first year only
    end
    _fmburn_acts!(s)
    _fmusrfm_update!(s)
    # FMBURN calls FMCFMD3, and with FIRECALC 1 that calls FMCFMD2, every cycle, with or without a fire (fmburn.f:246; fmcfmd2.f, which
    # returns before FMODLIST when the user gave the models)
    _fmodlist_read(fs) && (ev_opeval!(s, :fmcfmd2); ffe_fmodlist!(s))
    return
end
_fmodlist_read(fs) = fs.user.iflogic == Int32(1) && !fs.user.lusrfm

# ---------------------------------------------------------------------------------------------------------------------------
# FUELFOTO photo series (fmphotoval.f, byte-identical in every FVS build): FOTOVAL(1:11) hard + FOTOVALS(1:9) soft tons/ac per (reference, code),
# -1 = not listed in the guide. Data generated from the oracle source (data/fire/photo_series.csv, test/harness/fmphoto/README.txt).
function _load_photo(path::AbstractString)
    d = Dict{Tuple{Int,Int},Tuple{NTuple{11,Float32},NTuple{9,Float32}}}()
    for line in eachline(path)
        (isempty(line) || line[1] == '#' || startswith(line, "ref,")) && continue
        f = split(strip(line), ',')
        length(f) >= 22 || continue
        v = Float32[parse(Float32, f[i]) for i in 3:22]
        d[(parse(Int, f[1]), parse(Int, f[2]))] = (ntuple(i -> v[i], 11), ntuple(i -> v[11 + i], 9))
    end
    d
end
const _PHOTO = _load_photo(data_path("fire", "photo_series.csv"))

# FMPHOTOCODE (fire/base/fmphotocode.f) code tables: reference ⇒ (compare width L, REFnCOD(1:N) padded to L). From
# data/fire/photo_codes.csv (test/harness/fmphoto/gen_codes.py over the oracle source).
function _load_photo_codes(path::AbstractString)
    d = Dict{Int,Tuple{Int,Vector{String}}}()
    for line in eachline(path)
        (isempty(line) || line[1] == '#' || startswith(line, "ref,")) && continue
        f = split(line, ',')
        ref = parse(Int, f[1]); L = parse(Int, f[2]); i = parse(Int, f[3])
        _, v = get!(d, ref, (L, String[]))
        length(v) + 1 == i || error("photo_codes.csv: reference $ref index $i out of order")
        push!(v, rpad(f[4], L))
    end
    return d
end
const _PHOTO_CODES = _load_photo_codes(data_path("fire", "photo_codes.csv"))

# fmphotocode.f:353-364, in place in the caller's string: 13 characters, upper-cased, the dashes squeezed out.
function fmphoto_squeeze(code::AbstractString)::String
    c = collect(rpad(first(code, 13), 13))
    for i in 1:13
        ('a' <= c[i] <= 'z') && (c[i] = uppercase(c[i]))                    # UPCASE (base/upcase.f): a-z only
        if c[i] == '-'
            deleteat!(c, i); push!(c, ' ')                                   # CFOTOTMP(1:I-1)//CFOTOTMP(I+1:), blank-padded
        end
    end
    return String(c)
end

"""
    fmphotocode(ref, code) -> Int

FMPHOTOCODE(FOTOREF, CFOTOCODE(1:13), FOTOCODE, ICALL=1) (fmphotocode.f:349-640): the photo index of a photo-series code
string, −1 when the reference has no such code. The 13-character code is upper-cased one character at a time and each
'-' squeezed out as it is met (:353-364) — the character that slides into the dash's place is not itself upper-cased or
re-tested, exactly as the DO I=1,13 loop does — then CFOTOCODE(1:L) is matched against the reference's REFnCOD list.
"""
function fmphotocode(ref::Integer, code::AbstractString)::Int
    c = collect(fmphoto_squeeze(code))
    tab = get(_PHOTO_CODES, Int(ref), nothing)
    tab === nothing && return -1                                             # no CASE for the reference
    L, codes = tab
    key = String(c[1:L])
    for (i, v) in enumerate(codes)
        key == v && return i
    end
    return -1
end
