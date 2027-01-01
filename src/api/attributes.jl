# =============================================================================
# attributes.jl — the FVS API (base/apisubs.f) on a stand: dimensions, summary, tree, species, event monitor, SVS and FFE
# attributes, species codes, stand ids, activities, added trees, unit conversions.
#
# Every routine has the Fortran name and returns the Fortran return code; what Fortran returns through its other arguments
# is the rest of the tuple, or is written into the caller's vector. The first argument says where the stand is: an
# `ApiView`, or an `FvsSession` (session.jl), from which `api_view` makes one. The names with a final C are the bind(C)
# forms, which differ from the plain ones in how they check the length of a name.
# =============================================================================

const API_MXSUM = 22                     # IOSUM(22,MAXCY1), OUTCOM.F77

"""
    ApiCommon

What the API reads or writes and FVS keeps in COMMON from one stand to the next: IOSUM, the event monitor's TSTV1..TSTV3 by
name, and WK6. `EvExtra.api` holds it while the API drives a stand; without it (`nothing`) the engine keeps none of this.
"""
mutable struct ApiCommon
    iosum::Matrix{Int32}                 # IOSUM(22,MAXCY1)
    tstv::Dict{String,Float32}           # TSTV1..TSTV3
    set4::Dict{String,Float32}           # TSTV4 values set by the caller, until the engine sets the variable
    names5::Vector{String}               # CTSTV5(1:ITST5) that the caller made
    pct6::Vector{Float32}                # PCT and PTBALT of GRADD's DENSE before stop point 6, which the engine does not run there
    pbal6::Vector{Float32}
    ba6::Float32
    flive1::Union{Nothing,NTuple{2,Float32}}     # FLIVE between SVSTART's FMCBA and the first FMMAIN
    sdi::NTuple{3,Float32}               # BTSDIX, SDIBC, SDIBC2 (from stop point 3 on ATSDIX, SDIAC, SDIAC2)
    cfv5::Vector{Float32}                # CFV when UPDATE takes the mortality, before the new volumes
    wk6::Vector{Float32}                 # WK6(MAXTRE), a work array several routines write to by slot; no record's move takes its slot along
end
ApiCommon(v::AbstractVariant) = ApiCommon(zeros(Int32, API_MXSUM, MAXCYC + 1), Dict{String,Float32}(), Dict{String,Float32}(), String[], Float32[], Float32[], 0f0,
                        nothing, (0f0, 0f0, 0f0), Float32[], zeros(Float32, variant_maxtre(v)))

"""
    ApiView(state, common; stop = 0, grow = nothing)

A stand as the API sees it. `stop` is the stop point it stands at (0 = not stopped, 7, 1 … 6, 100 = end of the stand); `grow`
is the `GrowCycle` of a cycle stopped at point 5, where UPDATE has not yet taken the mortality out of PROB. `state` is
`nothing` before the first stand: the values are then those COMMON starts with.
"""
struct ApiView{S<:Union{Nothing,StandState},V<:AbstractVariant,G}
    s::S
    variant::V
    common::ApiCommon
    stop::Int
    grow::G
end
ApiView(s::StandState, common::ApiCommon = ApiCommon(s.variant); stop::Integer = 0, grow = nothing) =
    ApiView(s, s.variant, common, Int(stop), grow)
ApiView(v::AbstractVariant, common::ApiCommon = ApiCommon(v)) = ApiView(nothing, v, common, 0, nothing)

"The API's view of `x`; `session.jl` adds the method for a session."
api_view(v::ApiView) = v

_api_n(v::ApiView) = v.s === nothing ? 0 : Int(v.s.trees.n)
_api_int(x::Real) = Base.unsafe_trunc(Int32, x)                          # INT(attr,4)

# ── sizes and summary ────────────────────────────────────────────────────────

"""
    fvsDimSizes(x) -> (; ntrees, ncycles, nplots, maxtrees, maxspecies, maxplots, maxcycles)
"""
function fvsDimSizes(x)
    v = api_view(x); s = v.s
    return (ntrees = _api_n(v), ncycles = s === nothing ? 0 : _api_ncyc(s), nplots = s === nothing ? 0 : Int(s.plot.points_inv),
            maxtrees = variant_maxtre(v.variant), maxspecies = nspecies(v.variant), maxplots = v.variant isa Union{BritishColumbia,Ontario,Teton} ? 200 : MAXPLT, maxcycles = MAXCYC)
end
_api_ncyc(s::StandState) = Int(s.control.ncycle_eff) > 0 ? Int(s.control.ncycle_eff) : Int(s.control.ncycle)      # NCYC

"""
    fvsSummary(x, icycle) -> (rtn, summary, ncycles, maxrow, maxcol)

`summary` is IOSUM(1:22,icycle): year, age, trees, total, merchantable and board foot volume, the removals (trees, total,
merchantable, board feet), basal area, CCF and top height after treatment, period, accretion, mortality, sample weight, forest
type, size and stocking class, sawlog volume and its removal. Per acre, in imperial units, whatever the variant. `rtn` 1: no
such cycle (`summary` empty).
"""
function fvsSummary(x, icycle::Integer)
    v = api_view(x); n = v.s === nothing ? 0 : _api_ncyc(v.s)
    (icycle <= 0 || icycle > n + 1) && return 1, Int32[], n, MAXCYC + 1, API_MXSUM
    return 0, v.common.iosum[:, icycle], n, MAXCYC + 1, API_MXSUM
end

# DISPLY (vbase/disply.f:297-306) at the end of a cycle, and of the inventory: columns 1, 3-6, 18-21 of the row that begins.
function api_sum_begin!(a::ApiCommon, k::Integer, r)
    m = a.iosum
    m[1, k] = r.year; m[3, k] = r.tpa; m[4, k] = r.cuft; m[5, k] = r.mcuft; m[6, k] = r.bdft; m[21, k] = r.scuft
    m[18, k] = r.fortype; m[19, k] = r.sizecls; m[20, k] = r.stockcls
    return
end
# … and :316-363 the other columns of the row that the cycle completes (`last`: :382-387, the row after the last cycle).
function api_sum_end!(a::ApiCommon, k::Integer, r, samwt::Float32)
    m = a.iosum
    m[2, k] = r.age; m[3, k] = r.tpa
    m[7, k] = r.rem_tpa; m[8, k] = r.rem_cuft; m[9, k] = r.rem_mcuft; m[10, k] = r.rem_bdft; m[22, k] = r.rem_scuft
    m[11, k] = r.at_ba; m[12, k] = r.at_ccf; m[13, k] = r.at_topht
    m[14, k] = r.period; m[15, k] = r.accretion; m[16, k] = r.mortality
    m[17, k] = samwt >= 0.99999f0 ? _api_int(samwt + 0.0001f0) : _api_int(samwt * 100000f0 + 0.5f0)      # ISWT
    return
end

# ── trees ────────────────────────────────────────────────────────────────────

# WK6 at the stop points: the engine keeps such values in their own places, so these write to the array what FVS's routines leave in it.
# SSTAGE (base/sstage.f:236-277): the crown area of each record with more than 1E-5 trees.
function _wk6_sstage!(w::Vector{Float32}, s::StandState)
    s.control.strclass_on || return
    for i in 1:s.trees.n
        p = s.trees.tpa[i]; p > 0.00001f0 || continue
        c = stored_crwdth(s, i); w[i] = c * c * p * 0.785398f0
    end
    return
end
# PTBAL, from DENSE (vbase/ptbal.f:21 EQUIVALENCE (WK6,IPNDX), :101-125): the records before each point, as integers.
function _wk6_ptbal!(w::Vector{Float32}, s::StandState)
    t = s.trees; n = Int(t.n)
    (n == 0 || s.variant isa Union{CentralStates,LakeStates,Northeast,Ontario}) && return
    np = maximum(Int(t.plot_id[i]) for i in 1:n); np > 1 || (w[1] = 0f0; return)      # :115 IPNDX(1)=0
    k = zeros(Int32, np); for i in 1:n; k[t.plot_id[i]] += Int32(1); end
    c = Int32(0); for q in 1:np; w[q] = reinterpret(Float32, c); c += k[q]; end
    return
end
# UPDATE (base/update.f:72-74), when PROB has the mortality out already.
function _wk6_update!(w::Vector{Float32}, s::StandState, cfv::Vector{Float32})
    t = s.trees; c = Int(s.control.cycle); fint = Float32(cycle_year_at(s.control, c + 1) - cycle_year_at(s.control, c))
    for i in 1:t.n; w[i] = min(t.mort_pa[i], t.tpa[i] + t.mort_pa[i]) * (i <= length(cfv) ? cfv[i] : 0f0) / fint; end
    return
end

# PROB(I) between GRINCR's TRIPLE and UPDATE, where the engine holds the survivors already: the PROB of the start of the
# cycle, or TRIPLE's share of it (base/triple.f:67, :130; ITFN = NL+2I-1).
function _api_prob(v::ApiView, i::Int)::Float32
    g = v.grow; t = v.s.trees
    g === nothing && return t.tpa[i]
    p0 = g.old_tpa; nl = length(p0); n = t.n
    (nl == n || i > 3nl) && return p0[i]
    n == 3nl || return i <= nl ? p0[i] : t.tpa[i] + t.mort_pa[i]
    i <= nl && return p0[i] * 0.60f0
    k = i - nl
    return p0[(k + 1) >> 1] * (isodd(k) ? 0.25f0 : 0.15f0)
end
# A new PROB or WK2 at stop point 5: UPDATE's PROB - MIN(WK2,PROB) (base/update.f:71-76) once more.
function _api_take_mort!(v::ApiView, prob::Vector{Float32})
    t = v.s.trees; v.grow.old_tpa = prob
    for i in 1:t.n; t.tpa[i] = max(0f0, prob[i] - min(t.mort_pa[i], prob[i])); end
    return
end
_api_probs(v::ApiView) = Float32[_api_prob(v, i) for i in 1:v.s.trees.n]

# name => (get(view, i), set!(view, i, value)): one entry per CASE of fvsTreeAttr (apisubs.f:143-240)
_api_field(f::Symbol) = ((v, i) -> Float64(getfield(v.s.trees, f)[i]), (v, i, x) -> (getfield(v.s.trees, f)[i] = Float32(x)))
_api_ifield(f::Symbol) = ((v, i) -> Float64(getfield(v.s.trees, f)[i]), (v, i, x) -> (getfield(v.s.trees, f)[i] = _api_int(x)))
_api_crown(k::Int) = ((v, i) -> Float64(v.s.trees.ffe_crownw[k+1, i]), (v, i, x) -> (v.s.trees.ffe_crownw[k+1, i] = Float32(x)))
# DG(I) before the first cycle's growth: the measured one, or the calibration's (dgdriv.f DO 220)
_api_dg(v::ApiView, i::Int)::Float32 = (t = v.s.trees; v.s.control.cycle == 0 && 1 <= v.stop <= 4 ?
                                        something(_cycle1_do220_dg(v.s, i), t.diam_growth[i]) : t.diam_growth[i])
# WK2(I): the dead of the last cycle. Before the first cycle's growth it is what the calibration has left there.
_api_wk2(v::ApiView, i::Int)::Float32 = (s = v.s; w = s.calib.dub_wk2;
                                         s.control.cycle == 0 && 1 <= v.stop <= 4 && length(w) == s.trees.n && w[i] != DG_DONE ? w[i] : s.trees.mort_pa[i])
# ICR(I) after the fire model and before CROWN: negative where FMKILL has set it (fire/base/fmkill.f:92-94), which CROWN then keeps (crown.f,
# "ICR(I) WAS CALCULATED ELSEWHERE"). The engine holds that crown in `crown_bypass`; a positive value of the caller takes the mark away.
_api_burned(v::ApiView, i::Int) = (f = v.s.fire; (v.stop == 5 || v.stop == 6) && f !== nothing && i <= length(f.crown_bypass) && f.crown_bypass[i] != 0)
# (OC at stop point 6: CROWN is still to come, but the engine has taken the ORGANON crown already where it triples nothing.)
_api_oc6(v::ApiView, i::Int = 1) = v.stop == 6 && v.s isa StandState && v.s.variant isa OregonCoast && oc_inline(v.s) && i <= length(v.s.calib.oc_cr0)
_api_icr(v::ApiView, i::Int) = Float64(_api_burned(v, i) ? -v.s.fire.crown_bypass[i] : _api_oc6(v, i) ? v.s.calib.oc_cr0[i] : v.s.trees.crown_pct[i])
function _api_set_icr!(v::ApiView, i::Int, x::Real)
    k = _api_int(x); b = _api_burned(v, i)
    b && (v.s.fire.crown_bypass[i] = max(-k, Int32(0)))
    _api_oc6(v, i) && (v.s.calib.oc_cr0[i] = k)
    v.s.trees.crown_pct[i] = b ? abs(k) : k
    return
end
# At stop point 5 UPDATE and CROWN are still to come (base/gradd.f:170, :180, :250). OC has applied them already where it triples nothing: `f`, which
# reads or sets the trees, gets the values of before, and with `set` both are done again from what it leaves.
function _api_before_update(f, v::ApiView, set::Bool)
    s = v.s
    (v.stop == 5 && s isa StandState && s.variant isa OregonCoast && oc_inline(s)) || return f()
    return set ? oc_pest_stage!(f, s, 5f0) : _oc_with_pre_dims(f, s)             # (DG is that of the whole cycle by now: base/gradd.f:67-90)
end
function _api_set_dense!(v::ApiView, i::Int, x::Real, pbal::Bool)
    d = v.s.density; a = pbal ? v.common.pbal6 : v.common.pct6; b = pbal ? d.ptbal_stale : d.pct_stale
    isempty(a) || (a[i] = Float32(x); return)
    v.stop == 7 && return
    (pbal ? d.point_bal : v.s.trees.crown_ratio)[i] = Float32(x)
    d.ptbal_stale_n >= 0 && i <= length(b) && (b[i] = Float32(x))
    return
end
const _API_TREE = Dict{String,Tuple{Function,Function}}(
    "tpa" => ((v, i) -> Float64(_api_prob(v, i)), (v, i, x) -> (v.s.trees.tpa[i] = Float32(x))),
    "mort" => ((v, i) -> Float64(_api_wk2(v, i)), (v, i, x) -> (v.s.trees.mort_pa[i] = Float32(x))), "dbh" => _api_field(:dbh),
    "dg" => ((v, i) -> Float64(_api_dg(v, i)), _api_field(:diam_growth)[2]), "ht" => _api_field(:height),
    "htg" => _api_field(:ht_growth), "crwdth" => _api_field(:crown_width), "cratio" => (_api_icr, _api_set_icr!),
    "species" => _api_ifield(:species), "age" => _api_field(:birth_age), "plot" => _api_ifield(:plot_id),
    "tcuft" => _api_field(:cuft_vol), "mcuft" => _api_field(:merch_cuft_vol), "scuft" => _api_field(:saw_cuft_vol),
    "bdft" => _api_field(:bdft_vol), "defect" => _api_ifield(:defect),
    "ptbalt" => ((v, i) -> Float64((isempty(v.common.pbal6) ? v.s.density.point_bal : v.common.pbal6)[i]), (v, i, x) -> _api_set_dense!(v, i, x, true)),
    "mgmtcd" => _api_ifield(:mort_code),
    # (apisubs.f:203, :206 set PLTSIZ and PCT through INT: docs/patches/unapplied_apisubs_small_faults.patch)
    "plotsize" => (_api_field(:plot_size)[1], (v, i, x) -> (v.s.trees.plot_size[i] = Float32(x))),
    # (before CRATET's DENSE, crown_ratio is the engine's own)
    "bapctile" => ((v, i) -> v.stop == 7 ? 0.0 : Float64((isempty(v.common.pct6) ? v.s.trees.crown_ratio : v.common.pct6)[i]),
                   (v, i, x) -> _api_set_dense!(v, i, Float32(x), false)),
    "crownwt0" => _api_crown(0), "crownwt1" => _api_crown(1), "crownwt2" => _api_crown(2), "crownwt3" => _api_crown(3),
    "crownwt4" => _api_crown(4), "crownwt5" => _api_crown(5), "id" => _api_ifield(:tree_id), "special" => _api_ifield(:special),
    "kutkod" => _api_ifield(:cut_code),
    "wk6" => ((v, i) -> Float64(v.common.wk6[i]), (v, i, x) -> (v.common.wk6[i] = Float32(x))))
const API_TREE_NAMES = ["tpa", "mort", "dbh", "dg", "ht", "htg", "crwdth", "cratio", "species", "age", "plot", "tcuft", "mcuft",
    "scuft", "bdft", "defect", "ptbalt", "mgmtcd", "plotsize", "bapctile", "crownwt0", "crownwt1", "crownwt2", "crownwt3",
    "crownwt4", "crownwt5", "id", "special", "kutkod", "wk6"]

_api_name(name::AbstractString, nch::Integer) = rstrip(first(name, max(0, Int(nch))))                       # name = name(1:nch)
_api_action(a::AbstractString) = (b = rstrip(first(a, 3)); b == "get" ? :get : b == "set" ? :set : :none)   # action(1:3)

"""
    fvsTreeAttr(x, name, action, attr; nch = length(name)) -> rtn

Get into, or set from, `attr::Vector{Float64}` a tree attribute (`API_TREE_NAMES`). 0: done; 1: no such name; 2: `attr` is
longer than maxtrees; 3: `attr` has another length than the tree list. With 1, 2 and 3 `attr` is set to 0, for "set" too. Any
other action than "get" and "set" does nothing and returns 0.
"""
function fvsTreeAttr(x, name::AbstractString, action::AbstractString, attr::AbstractVector{Float64}; nch::Integer = length(name))
    v = api_view(x); act = _api_action(action); nm = _api_name(name, nch)
    length(attr) > variant_maxtre(v.variant) && (fill!(attr, 0.0); return 2)
    length(attr) == _api_n(v) || (fill!(attr, 0.0); return 3)
    f = get(_API_TREE, nm, nothing)
    f === nothing && (fill!(attr, 0.0); return 1)
    (act === :none || v.s === nothing) && return 0
    if act === :get
        _api_before_update(() -> for i in eachindex(attr); attr[i] = f[1](v, i); end, v, false)
        return 0
    end
    api_keep_dense!(v)
    late = v.grow !== nothing && nm in ("tpa", "mort")
    prob = late ? (nm == "tpa" ? Float32.(attr) : _api_probs(v)) : Float32[]
    if !(late && nm == "tpa")
        _api_before_update(() -> for i in eachindex(attr); f[2](v, i, attr[i]); end, v, nm in ("dbh", "ht", "cratio", "dg", "htg", "species"))
    end
    nm == "species" && spesrt_reorder!(v.s.trees)                         # SPESRT, as after added trees (docs/patches/treeattr_species_sort.patch)
    late && _api_take_mort!(v, prob)
    _api_oc6(v) && oc_recrown!(v.s)
    return 0
end
"""
    fvsTreeAttrC(x, name, action, attr; nch) -> rtn

As `fvsTreeAttr`; an action that begins with "s" sets, any other gets, and 4 says that `nch` is 0 or more than 10.
"""
fvsTreeAttrC(x, name::AbstractString, action::AbstractString, attr::AbstractVector{Float64}; nch::Integer = length(name)) =
    (nch == 0 || nch > 10) ? 4 : fvsTreeAttr(x, name, _api_actionc(action), attr; nch)
_api_actionc(a::AbstractString) = startswith(a, "s") ? "set" : "get"

"""
    fvsAddTrees(x, dbh, species, ht, cratio, plot, tpa) -> rtn

Append tree records (base/apisubs.f:868-971). 1: none given, or no room for them. The new records get a crown width, age 5, an
id of 10000000 + 10000·cycle + record number and no volume, damage or growth.
"""
function fvsAddTrees(x, dbh::AbstractVector, species::AbstractVector, ht::AbstractVector, cratio::AbstractVector,
                     plot::AbstractVector, tpa::AbstractVector)
    v = api_view(x); s = v.s; k = length(dbh); n0 = _api_n(v)
    (k == 0 || k + n0 > variant_maxtre(v.variant)) && return 1
    s === nothing && return 1
    t = s.trees; nd = Int(t.ndead)
    k + n0 + nd > length(t.dbh) && return 1
    v.stop in 1:2 && _preseed_oldpct!(s)
    api_keep_dense!(v)
    for j in nd:-1:1; move_dead_record!(t, n0 + k + j, n0 + j); end              # the inventory's dead records stay behind the live ones
    prob = v.grow === nothing ? Float32[] : _api_probs(v)
    ba = s.plot.basal_area; v.stop == 6 && (s.plot.basal_area = v.common.ba6)     # the BA of DENSE for CWCALC
    icyc = v.stop == 7 ? 1 : v.stop == 0 ? 0 : Int(s.control.cycle) + 1
    for i in 1:k
        n = t.n + 1; t.n = n
        for f in (:diam_growth, :ht_growth, :crown_ratio, :old_crown_pct, :dg_prev, :wk1, :mort_pa, :htimlt, :cuft_vol, :merch_cuft_vol,
                  :saw_cuft_vol, :bdft_vol, :cull, :abvgrd_bio, :merch_bio, :cubsaw_bio, :foliage_bio, :abvgrd_carb, :merch_carb,
                  :cubsaw_carb, :foliage_carb, :carbon_frac, :old_random, :prev_cuft, :prev_merch, :prev_bdft, :prev_dbh, :prev_ht)
            getfield(t, f)[n] = 0f0
        end
        for f in (:trunc, :norm_ht, :decay_code, :woodland_stems, :iestat, :defect, :special, :dmr)
            getfield(t, f)[n] = Int32(0)
        end
        t.dbh[n] = Float32(dbh[i]); t.species[n] = _api_int(species[i]); t.height[n] = Float32(ht[i])
        t.crown_pct[n] = _api_int(cratio[i]); t.plot_id[n] = _api_int(plot[i]); t.tpa[n] = Float32(tpa[i])
        t.mort_code[n] = Int32(2); t.birth_age[n] = 5f0; t.age_known[n] = false; t.lbirth[n] = false; t.zrand[n] = -999f0
        t.tree_id[n] = Int32(10000000 + icyc * 10000 + n)
        wpbr_brestb!(s, n, 5)                                             # BRESTB, as for the trees of ESTAB (docs/patches/addtrees_blister_rust.patch)
        s.density.point_bal[n] = 0f0
        isempty(v.common.pct6) || (push!(v.common.pct6, 0f0); push!(v.common.pbal6, 0f0))
        s.density.ptbal_stale_n == n - 1 && (s.density.ptbal_stale[n] = 0f0; s.density.ptbal_stale_n = n; push!(s.density.pct_stale, 0f0))
        t.cut_code[n] = 0; t.plot_size[n] = 0f0; t.merch_top_cf[n] = 0f0; t.merch_top_bf[n] = 0f0      # (apisubs.f:849-866 sets none of them)
        t.crown_width[n] = cwcalc_crwdth(s, Int(t.species[n]), t.dbh[n], t.height[n], t.crown_pct[n])
        dbg_any(s) && dbg_at_stop(() -> dbg_cwcalc!(s, t.species[n], t.dbh[n]), s)
        v.grow === nothing || push!(prob, t.tpa[n])
        c = s.calib                                                       # OC at stop point 5: these are the values before UPDATE (`_api_before_update`)
        if v.stop == 5 && s.variant isa OregonCoast && oc_inline(s) && length(c.oc_dbh0) == length(c.oc_direct) == n - 1
            push!(c.oc_dbh0, t.dbh[n]); push!(c.oc_ht0, reinterpret(Int32, t.height[n])); push!(c.oc_nh0, Int32(0)); push!(c.oc_cr0, t.crown_pct[n])
            push!(c.oc_direct, false); push!(c.oc_crnew, 0f0)
        end
    end
    v.stop == 6 && (s.plot.basal_area = ba)
    v.grow === nothing || (v.grow.old_tpa = prob)
    (icyc == 1 && 1 <= v.stop <= 4 && (n0 == 0 || !isempty(s.calib.dub_wk2))) && dg_done!(s)      # they have grown nothing so far
    rd_estb_sync!(s)                                                      # RDESTB: the root disease model knows them, as it knows those of ESTAB
    mr_ifst!(s)                                                           # IFST = 1
    spesrt_reorder!(t)                                                    # SPESRT; RDPSRT(...,.TRUE.)
    s.density.ind_resorted = true
    d = s.control.ev_x.api_dense
    d === nothing || (s.control.ev_x.api_dense = merge(d, (ind = _rdpsrt!(view(t.dbh, 1:t.n), Vector{Int32}(undef, t.n)),)))
    return 0
end

# ── species ──────────────────────────────────────────────────────────────────

"""
    fvsSpeciesCode(x, indx) -> (rtn, fvs_code, fia_code, plant_code)

1: `indx` is 0 or larger than the number of species.
"""
function fvsSpeciesCode(x, indx::Integer)
    v = api_view(x)
    (indx <= 0 || indx > nspecies(v.variant)) && return 1, "", "", ""
    c = coefficients(v.variant); i = Int(indx)
    pl = v.s === nothing ? c.code_plants[i] : v.s.species.plants[i]
    return 0, _jsp(c, i), _api_fia(c.code_fia[i]), String(rstrip(pl))
end
_api_fia(c) = (x = String(rstrip(c)); isempty(x) ? x : lpad(x, 3, '0'))
"As `fvsSpeciesCode`, without a return code (apisubs.f:1015-1053)."
fvsSpeciesCodeC(x, indx::Integer) = fvsSpeciesCode(x, indx)[2:4]

_api_ctl(f::Symbol) = ((s, i) -> Float64(getfield(s.control, f)[i]), (s, i, x) -> (getfield(s.control, f)[i] = Float32(x)))
_api_plt(f::Symbol) = ((s, i) -> Float64(getfield(s.plot, f)[i]), (s, i, x) -> (getfield(s.plot, f)[i] = Float32(x)))
_api_ictl(f::Symbol) = ((s, i) -> Float64(getfield(s.control, f)[i]), (s, i, x) -> (getfield(s.control, f)[i] = _api_int(x)))
_api_cap(k::Int) = ((s, i) -> Float64(s.control.sp_size_cap[i, k]), (s, i, x) -> (s.control.sp_size_cap[i, k] = Float32(x)))
const _API_SPECIES = Dict{String,Tuple{Function,Function}}(
    "spccf" => _api_plt(:sp_relden), "spsiteindx" => _api_plt(:sp_site_index), "spsdi" => _api_plt(:sp_sdi_def),
    "bfmind" => _api_ctl(:sp_bf_dbhmin), "bftopd" => _api_ctl(:sp_bf_topd), "bfstmp" => _api_ctl(:sp_bf_stump),
    "frmcls" => _api_ctl(:sp_form_class), "bfmeth" => _api_ictl(:sp_methb), "mcmind" => _api_ctl(:sp_dbh_min),
    "mctopd" => _api_ctl(:sp_top_diam), "mcstmp" => _api_ctl(:sp_stump_ht), "mcmeth" => _api_ictl(:sp_methc),
    "scfmind" => _api_ctl(:sp_scf_dbhmin), "scftopd" => _api_ctl(:sp_scf_topd), "scfstmp" => _api_ctl(:sp_scf_stump),
    "maxdbh" => _api_cap(1), "minmort" => _api_cap(2), "maxdbhcd" => _api_cap(3), "maxht" => _api_cap(4))
# the /MULTCM/ arrays: name => (activity kind, which value of the card, GRINIT's value)
const _API_MULT = Dict{String,Tuple{Symbol,Symbol,Float32}}(
    "baimult" => (:bai, :value, 1f0), "htgmult" => (:htg, :value, 1f0), "regdmult" => (:regd, :value, 1f0),
    "reghmult" => (:regh, :value, 1f0), "mortmult" => (:mort, :value, 1f0), "mortdia1" => (:mort, :d1, 0f0),
    "mortdia2" => (:mort, :d2, 99999f0))
const API_SPECIES_NAMES = ["spccf", "spsiteindx", "spsdi", "bfmind", "bftopd", "bfstmp", "frmcls", "bfmeth", "mcmind", "mctopd",
    "mcstmp", "mcmeth", "scfmind", "scftopd", "scfstmp", "baimult", "htgmult", "mortmult", "mortdia1", "mortdia2", "regdmult",
    "reghmult", "maxdbh", "minmort", "maxdbhcd", "maxht"]
const _API_CUBIC = ("mcmind", "mctopd", "mcstmp", "mcmeth", "scfmind", "scftopd", "scfstmp")

"""
    fvsSpeciesAttr(x, name, action, attr; nch = length(name)) -> rtn

Get into, or set from, `attr` (one value per species, `maxspecies` long) a species attribute (`API_SPECIES_NAMES`). 1: no such
name (`attr` is set to 0); 2: a cubic volume specification cannot be set under FIAVBC; 3: `mcmeth` or `bfmeth` cannot change to
or from 10; 4: `nch` is 0 or more than 10.
"""
function fvsSpeciesAttr(x, name::AbstractString, action::AbstractString, attr::AbstractVector{Float64}; nch::Integer = length(name))
    (nch == 0 || nch > 10) && return 4
    v = api_view(x); s = v.s; act = _api_action(action); nm = _api_name(name, nch); nsp = nspecies(v.variant)
    if act === :set && s !== nothing
        (nm in _API_CUBIC && s.control.fia_nvb) && return 2
        if nm == "mcmeth" || nm == "bfmeth"
            old = nm == "mcmeth" ? s.control.sp_methc : s.control.sp_methb
            for i in 1:nsp
                new = _api_int(attr[i])
                (new != old[i] && (new == 10 || old[i] == 10)) && return 3
            end
        end
    end
    m = get(_API_MULT, nm, nothing); f = get(_API_SPECIES, nm, nothing)
    (m === nothing && f === nothing) && (fill!(attr, 0.0); return 1)
    act === :none && return 0
    if s === nothing
        act === :get && fill!(attr, 0.0)
    elseif m !== nothing
        q = Int(s.control.cycle) + (v.stop in (5, 6) ? 1 : 0)             # the cycle whose cards MULTS and MORTS have still to apply
        if act === :get
            for i in 1:nsp; attr[i] = Float64(_api_multiplier(s.control, m[1], m[2], i, q - 1, m[3])); end
        else
            b = s.control.ev_x.api_mult
            b === nothing && (b = s.control.ev_x.api_mult = ApiMult())
            b.val[(m[1], m[2])] = (Int32(q), Float32[Float32(attr[i]) for i in 1:nsp])
        end
    elseif act === :get
        for i in 1:nsp; attr[i] = f[1](s, i); end
    else
        for i in 1:nsp; f[2](s, i, attr[i]); end
    end
    return 0
end
fvsSpeciesAttrC(x, name::AbstractString, action::AbstractString, attr::AbstractVector{Float64}; nch::Integer = length(name)) =
    (nch == 0 || nch > 10) ? 4 : fvsSpeciesAttr(x, name, _api_actionc(action), attr; nch)

"""
    _api_multiplier(control, kind, field, sp, qc, default)

Element `sp` of a /MULTCM/ array after the cards of the cycles up to the 0-based cycle `qc` (-1: before the first cycle): the
value of the last card applied, or what the caller has set since (`ApiMult`).
"""
function _api_multiplier(c::Control, kind::Symbol, field::Symbol, sp::Integer, qc::Integer, default::Float32)::Float32
    b = c.ev_x.api_mult
    base = b === nothing ? nothing : get(b.val, (kind, field), nothing)
    val = default; from = -1
    if qc >= 0 && !isempty(c.multipliers)
        k = _mults_active_index(c, kind, sp, cycle_year_at(c, qc))
        if k > 0
            m = c.multipliers[k]; val = field === :value ? m.value : field === :d1 ? m.d1 : m.d2
            from = _mults_key(c, Int(m.year), k, Int(qc))[1]
        end
    end
    (base !== nothing && from < base[1] && base[1] <= qc + 1) && return base[2][sp]
    return val
end

# ── event monitor ────────────────────────────────────────────────────────────

# The variables of groups 1 to 3 (TSTV1, TSTV2, TSTV3) that fvsEvmonAttr knows, by the event monitor's name. (apisubs.f:739-742 gives
# "agmd" the code of RFOLCRB: docs/patches/unapplied_apisubs_small_faults.patch.)
const _API_EV123 = Set{String}(["year", "age", "btpa", "btcuft", "bmcuft", "bbdft", "bba", "bccf", "btopht", "badbh", "yes", "no",
    "cycle", "numtrees", "bsdimax", "bsdi", "brden", "brden2", "bhtwtba", "bscuft", "habtype", "slope", "aspect", "elev", "sampwt",
    "invyear", "cendyear", "evphase", "smr", "site", "cut", "lat", "long", "state", "county", "fortyp", "sizcls", "stkcls", "propstk",
    "mai", "agecmp", "bdbhwtba", "silvahft", "fisherin", "bsdi2", "babvbio", "bmerbio", "bsawbio", "bfolbio", "babvcrb", "bmercrb",
    "bsawcrb", "bfolcrb", "bgmd", "loccode", "atpa", "atcuft", "amcuft", "abdft", "aba", "accf", "atopht", "aadbh", "rtpa", "rtcuft",
    "rmcuft", "rbdft", "asdimax", "asdi", "arden", "adbhwtba", "arden2", "asdi2", "ahtwtba", "ascuft", "rscuft", "aabvbio", "rabvbio",
    "amerbio", "rmerbio", "asawbio", "rsawbio", "aabvcrb", "rabvcrb", "amercrb", "rmercrb", "asawcrb", "rsawcrb", "afolbio", "rfolbio",
    "afolcrb", "rfolcrb", "agmd", "acc", "mort", "pai", "dtpa", "dtpa%", "dba", "dba%", "dccf", "dccf%"])
const _API_EV4 = Set{String}(["tm%stnd", "tm%df", "tm%gf", "mpbtpak", "bw%stnd", "mpbprob", "bsclass", "asclass", "bstrdbh", "astrdbh",
    "fire", "minsoil", "crownidx", "fireyear", "bcancov", "acancov", "crbaseht", "torchidx", "crbulkdn", "disccost", "discrevn", "forstval",
    "harvcost", "harvrevn", "irr", "pctcost", "pnv", "rprodval", "sev", "bmaxhs", "amaxhs", "bminhs", "aminhs", "bnumss", "anumss",
    "discrate", "undiscst", "undisrvn", "eccuft", "ecbdft"])

"The keyword file or the restart file may name another variant than the session: room for its records."
_api_fit!(a::ApiCommon, v::AbstractVariant) = (append!(a.wk6, zeros(Float32, max(0, variant_maxtre(v) - length(a.wk6)))); nothing)

"""
    api_stop!(common, state, stop; ffe, thinned)

What FVS has done before stop point `stop` (-1: the end of the last cycle) and the engine does later, or not at all: run whether or
not the run stops there, so that it does not depend on where the caller stops.
"""
function api_stop!(a::ApiCommon, s::StandState, stop::Int; ffe::Bool = false, thinned::Bool = false)
    c = s.control; ex = c.ev_x; d = s.density; n = Int(s.trees.n)
    if stop == 7
        init_merch_standards!(s)                                              # SITSET (initre.f)
        ex.api_dense = nothing; a.flive1 = nothing; empty!(a.pct6); empty!(a.pbal6)
        _api_fit!(a, s.variant); empty!(a.tstv); _api_time!(a, s); a.wk6[1] = 55329f0                    # RANSED(.FALSE.,WK6(1)) (initre.f:181)
    elseif stop == 1
        empty!(a.pct6); empty!(a.pbal6)
        if c.cycle == 0
            @views fill!(d.point_bal[n+1:end], 0f0)                           # the inventory's dead records have their PTBALT elsewhere
            dbg_mute(() -> _ev_load_first!(s), s)                             # EVTSTV(-1) (fvs.f:369); its text is that of dbg_evtstv_first!
            api_tstv!(a, s); empty!(c.ev_tstv); c.ev_tstv_cycle = Int32(-1)
            for k in ("BSDIMAX", "BSDI", "BSDI2", "MAI", "BHTWTBA", "BDBHWTBA"); a.tstv[k] = 0f0; end     # evtstv.f:235-239, :351 RETURN
            fill!(ex.sstv, NaN32)
            if ffe && c.svs_on                                                # FMCBA(IY(1),1) (svstart.f:80)
                q = deepcopy(s); fmcba!(q); a.flive1 = q.fire.flive
            end
        end
        ex.ifmyr1 = Int32(-1)                                                 # FMSDIT: CROWNIDX … undefined
        _api_time!(a, s)
        a.sdi = (sdical_xmax(s), stand_sdi_reineke(s), stand_sdi_zeide(s))     # SDICAL, SDICLS (grincr.f:245-246)
        _ev_scan_uses!(s); _ev_sstage!(s, 1)
        _api_reldsp!(s); _wk6_ptbal!(a.wk6, s)
        c.cycle == 0 && for i in 1:n; a.wk6[i] = reinterpret(Float32, s.trees.plot_id[i]); end       # ESFLTR (esfltr.f:50 EQUIVALENCE (WK6,IPLOT), :62)
        _wk6_sstage!(a.wk6, s)
    elseif stop == 3
        thinned && (_api_reldsp!(s); _wk6_ptbal!(a.wk6, s))
        _wk6_sstage!(a.wk6, s)
        a.sdi = (sdical_xmax(s), stand_sdi_reineke(s), stand_sdi_zeide(s))     # grincr.f:332-333
        _ev_sstage!(s, 2)
    elseif stop == 5
        a.flive1 = nothing; a.cfv5 = s.trees.cuft_vol[1:n]
    elseif stop == 6                                                          # RDPSRT and DENSE (gradd.f:186, :192)
        p = s.plot; pct = s.trees.crown_ratio[1:n]
        keep = (p.basal_area, p.avg_height, p.qmd, p.relative_density, p.site_species, c.site_from_trees); d0 = deepcopy(d)
        _wk6_update!(a.wk6, s, a.cfv5); _wk6_ptbal!(a.wk6, s)
        compute_density!(s); _api_reldsp!(s)
        a.pct6 = s.trees.crown_ratio[1:n]; a.ba6 = p.basal_area; a.pbal6 = s.density.point_bal[1:n]
        s.density = d0; copyto!(s.trees.crown_ratio, 1, pct, 1, n)
        p.basal_area, p.avg_height, p.qmd, p.relative_density, p.site_species, c.site_from_trees = keep
    elseif stop == -1
        empty!(a.pct6); empty!(a.pbal6); _api_reldsp!(s); _ev_sstage!(s, 1)          # SSTAGE(1) after the last cycle (fvs.f:458)
    end
    return
end
_api_reldsp!(s::StandState) = (x = _ev_reldsp(s); copyto!(s.plot.sp_relden, 1, x, 1, length(x)); nothing)
# TSTV1(1), (2) and (13) (fvs.f:189-191, grincr.f:256-258)
function _api_time!(a::ApiCommon, s::StandState)
    y = Int(current_cycle_year(s))
    for d in (a.tstv, s.control.ev_tstv)
        d["YEAR"] = Float32(y); d["AGE"] = Float32(stand_iage(s) + (y - Int(s.control.cycle_year[1])))
        d["CYCLE"] = Float32(s.control.cycle + 1)
    end
    return
end
# EVTSTV takes BTSDIX … and ATSDIX … from COMMON: when the caller has changed the trees since, they are not this list's.
function _api_ev_stale!(s::StandState, k::Int)
    s.control.ev_x.api_dense === nothing && return
    x = (s.control.ev_x.api::ApiCommon).sdi; d = s.control.ev_tstv
    d[k == 1 ? "BSDIMAX" : "ASDIMAX"], d[k == 1 ? "BSDI" : "ASDI"], d[k == 1 ? "BSDI2" : "ASDI2"] = x
    return
end

"""
    api_keep_dense!(view)

Called before the caller's values change the tree list at the stop points 1 to 4, after which FVS runs no DENSE unless trees are
cut or records deleted: keeps what the last DENSE left, for `grow_increments!` (which makes its own) and the event monitor. In the
first cycle it also moves the calibration's DG and WK2 into the records, which are no longer the ones it was made for. At stop
point 6 it keeps the tree list, because the establishment works with the densities from before the change.
"""
function api_keep_dense!(v::ApiView)
    v.s === nothing && return
    (x = v.s.control.ev_x; v.stop == 6 && x.api_trees === nothing) && (x.api_trees = deepcopy(v.s.trees))     # for the establishment (swap_dense_trees!)
    1 <= v.stop <= 4 || return
    s = v.s; ex = s.control.ev_x; d = s.density; t = s.trees; n = Int(t.n)
    if s.control.cycle == 0 && any(!=(DG_DONE), s.calib.dub_wk2)
        g = Float32[_api_dg(v, i) for i in 1:n]; w = Float32[_api_wk2(v, i) for i in 1:n]
        copyto!(t.diam_growth, 1, g, 1, n); copyto!(t.mort_pa, 1, w, 1, n); copyto!(t.dg_prev, 1, g, 1, n)
        dg_done!(s)
    end
    ex.api_dense === nothing || return
    q = _ev_dense(s; cycle0 = s.control.cycle == 0)
    ind = Vector{Int32}(undef, n)                                              # IND: setting DBH does not sort it again
    s.control.cycle == 0 && !d.ind_resorted ? bm_cratet_ind!(s, ind) : _rdpsrt!(view(t.dbh, 1:n), ind)
    ex.api_dense = (q..., dr016 = _ev_dr016(s, q.tprob), ind = ind, sdiac = v.stop >= 3 ? (ex.api::ApiCommon).sdi[2] : NaN32,
                    ontcur = _ontcur_tpa(s), ocvcur = _ocvcur(s))                # CUTS takes the stocking from them (cuts.f:460)
    if d.ptbal_stale_n < 0
        copyto!(d.ptbal_stale, 1, d.point_bal, 1, n); d.ptbal_stale_n = n
        d.pct_stale = t.crown_ratio[1:n]
        point_density!(s)
        d.dense_stale = vcat(Float32[q.ba, q.avh, q.rmsqd, q.relden, q.tprob], d.point_ba, d.point_ccf, d.point_tpa)
    end
    return
end

"The event monitor's tables as they are now, laid over what earlier cycles and stands left (`ApiCommon.tstv`)."
function api_tstv!(a::ApiCommon, s::StandState)
    for (k, x) in s.control.ev_tstv; startswith(k, " ") || (a.tstv[k] = x); end
    return a.tstv
end

"""
    fvsEvmonAttr(x, name, action, value = 0.0; nch = length(name)) -> (rtn, value)

Get or set an event monitor variable: one of the monitor's own by its lower-case name, "shrubwt" and "herbwt" (FFE's live
fuels), or any other name for a user variable (COMPUTE), in either case. 1: "get" of a variable that is not defined, or no room
for a new one.
"""
function fvsEvmonAttr(x, name::AbstractString, action::AbstractString, value::Real = 0.0; nch::Integer = length(name))
    v = api_view(x); s = v.s; act = _api_action(action); nm = String(first(_api_name(name, nch), 8)); val = Float64(value)
    act === :get && (val = 0.0)
    if nm == "shrubwt" || nm == "herbwt"                                  # FLIVE(1), FLIVE(2)
        k = nm == "shrubwt" ? 1 : 2
        (s === nothing || s.fire === nothing) && return 0, val
        f1 = v.common.flive1
        act === :get && (val = Float64((f1 === nothing ? s.fire.flive : f1)[k]))
        (act === :set && f1 !== nothing) && (v.common.flive1 = Base.setindex(f1, Float32(val), k))
        act === :set && (s.fire.flive = Base.setindex(s.fire.flive, Float32(val), k))
        return 0, val
    end
    up = uppercase(nm)
    if nm in _API_EV123
        if act === :get
            s === nothing || api_tstv!(v.common, s)
            val = Float64(get(v.common.tstv, up, 0f0))
        elseif act === :set
            v.common.tstv[up] = Float32(val)
            s === nothing || (s.control.ev_tstv[up] = Float32(val))
        end
        return 0, val
    elseif nm in _API_EV4
        if act === :get
            y = s === nothing ? NaN32 : _api_ev4(v, up)
            isnan(y) ? (return 1, val) : (val = Float64(y))
        elseif act === :set && s !== nothing
            haskey(_EV_TSTV4, up) ? ev_set4!(s, _EV_TSTV4[up], Float32(val)) : (v.common.set4[up] = Float32(val))
        end
        return 0, val
    end
    s === nothing && return 1, val
    c = s.control
    if haskey(c.compute_vars, up) || up in c.compute_names
        if act === :get
            y = get(c.compute_vars, up, NaN32)
            return isnan(y) ? (1, val) : (0, Float64(y))
        elseif act === :set
            c.compute_vars[up] = Float32(val)
            return 0, val
        end
        return 1, val
    end
    (act === :set && length(c.compute_names) + count(k -> !(k in c.compute_names), keys(c.compute_vars)) < _API_MXTST5) || return 1, val
    c.compute_vars[up] = Float32(val)
    return 0, val
end
const _API_MXTST5 = 399                                                    # OPCOM.F77 MXTST5
function _api_ev4(v::ApiView, up::String)::Float32
    haskey(v.common.set4, up) && return v.common.set4[up]
    s = v.s
    v.stop == 7 && return NaN32                                            # OPINIT has cleared LTSTV4 (opinit.f:36)
    k = findfirst(==(up), _EV_SST_NAMES)
    k === nothing || return s.control.ev_x.sstv[(k + 1) ÷ 2, isodd(k) ? 1 : 2]
    try
        return _event_var_raw(up, EventCtx(Int(s.control.cycle) + 1, Int(current_cycle_year(s)), s))
    catch e
        e isa EvAbort || rethrow()
        return NaN32
    end
end
fvsEvmonAttrC(x, name::AbstractString, action::AbstractString, value::Real = 0.0; nch::Integer = length(name)) =
    (nch == 0 || nch > 9) ? (4, Float64(value)) : fvsEvmonAttr(x, name, _api_actionc(action), value; nch)

# ── SVS and FFE ──────────────────────────────────────────────────────────────

"""
    fvsSVSDimSizes(x) -> (; nsvsobjs, ndeadobjs, ncwdobjs, mxsvsobjs, mxdeadobjs, mxcwdobjs)
"""
function fvsSVSDimSizes(x)
    v = api_view(x); sv = v.s === nothing ? nothing : v.s.svs
    on = sv isa SVSState
    return (nsvsobjs = on ? sv.nsvobj : 0, ndeadobjs = on ? sv.ndead : 0, ncwdobjs = on ? sv.ncwd : 0,
            mxsvsobjs = _SV_MXSVOB, mxdeadobjs = _SV_MXDEAD, mxcwdobjs = _SV_MXCWD)
end

const _API_SVS = Dict{String,Tuple{Symbol,Symbol}}(                        # name => (which count, field)
    "objtype" => (:obj, :iobjtp), "objindex" => (:obj, :is2f), "xloc" => (:obj, :xsloc), "yloc" => (:obj, :ysloc),
    "snagdbh" => (:snag, :sngdia), "snaglen" => (:snag, :snglen), "snagyear" => (:snag, :iyrcod), "snagspp" => (:snag, :isnsp),
    "snagfdir" => (:snag, :falldir), "snagstat" => (:snag, :istatus),
    "snagwt0" => (:snag, :sngcnwt), "snagwt1" => (:snag, :sngcnwt), "snagwt2" => (:snag, :sngcnwt), "snagwt3" => (:snag, :sngcnwt),
    "cwddia" => (:cwd, :cwddia), "cwdlen" => (:cwd, :cwdlen), "cwdpil" => (:cwd, :cwdpil), "cwddir" => (:cwd, :cwddir),
    "cwdwt" => (:cwd, :cwdwt))
const API_SVS_NAMES = ["objtype", "objindex", "xloc", "yloc", "snagdbh", "snaglen", "snagyear", "snagspp", "snagfdir", "snagstat",
    "snagwt0", "snagwt1", "snagwt2", "snagwt3", "cwddia", "cwdlen", "cwdpil", "cwddir", "cwdwt"]

"""
    fvsSVSObjData(x, name, action, attr; nch = length(name)) -> rtn

Get into, or set from, `attr` one attribute (`API_SVS_NAMES`) of the objects, snags or down logs of the Stand Visualization
System. 1: no such name; 2: `attr` is longer than the largest number; 3: `attr` has another length than there are; 4: `nch` is
0 or more than 10. With 1, 2 and 3 `attr` is set to 0.
"""
function fvsSVSObjData(x, name::AbstractString, action::AbstractString, attr::AbstractVector{Float64}; nch::Integer = length(name))
    (nch == 0 || nch > 10) && return 4
    v = api_view(x); act = _api_action(action); nm = _api_name(name, nch); d = fvsSVSDimSizes(v)
    f = get(_API_SVS, nm, nothing)
    f === nothing && (fill!(attr, 0.0); return 1)
    n, mx = f[1] === :obj ? (d.nsvsobjs, d.mxsvsobjs) : f[1] === :snag ? (d.ndeadobjs, d.mxdeadobjs) : (d.ncwdobjs, d.mxcwdobjs)
    length(attr) > mx && (fill!(attr, 0.0); return 2)
    length(attr) == n || (fill!(attr, 0.0); return 3)
    (act === :none || n == 0) && return 0
    a = getfield(v.s.svs, f[2])
    k = f[2] === :sngcnwt ? parse(Int, nm[end:end]) * size(a, 1) : 0
    if act === :get
        for i in 1:n; attr[i] = Float64(a[k+i]); end
    else
        T = eltype(a)
        for i in 1:n; a[k+i] = T <: Integer ? T(_api_int(attr[i])) : T(Float32(attr[i])); end
    end
    return 0
end
fvsSVSObjDataC(x, name::AbstractString, action::AbstractString, attr::AbstractVector{Float64}; nch::Integer = length(name)) =
    (nch == 0 || nch > 10) ? 4 : fvsSVSObjData(x, name, _api_actionc(action), attr; nch)

const API_FFE_NAMES = ["fallyrs0", "fallyrs1", "fallyrs2", "fallyrs3", "fallyrs4", "fallyrs5"]
"""
    fvsFFEAttrs(x, name, action, attr; nch = length(name)) -> rtn

Get into, or set from, `attr` (one value per species) the years within which the dead foliage ("fallyrs0") or branches of size 1
to 5 fall (FFE's TFALL). 1: no such name; 3: `attr` is not `maxspecies` long; 4: `nch` is 0 or more than 10.
"""
function fvsFFEAttrs(x, name::AbstractString, action::AbstractString, attr::AbstractVector{Float64}; nch::Integer = length(name))
    (nch == 0 || nch > 10) && return 4
    v = api_view(x); s = v.s; act = _api_action(action); nm = _api_name(name, nch)
    nm in API_FFE_NAMES || (fill!(attr, 0.0); return 1)
    length(attr) == nspecies(v.variant) || (fill!(attr, 0.0); return 3)
    k = parse(Int, nm[end:end])
    if act === :get
        for i in eachindex(attr); attr[i] = s === nothing ? 0.0 : Float64(fm_tfall(s, i, k)); end
    elseif act === :set && s !== nothing
        x = s.control.ev_x
        x.api_tfall === nothing && (x.api_tfall = Float32[fm_tfall(s, i, j) for i in 1:nspecies(v.variant), j in 0:5])
        for i in eachindex(attr); x.api_tfall[i, k+1] = Float32(attr[i]); end
    end
    return 0
end
fvsFFEAttrsC(x, name::AbstractString, action::AbstractString, attr::AbstractVector{Float64}; nch::Integer = length(name)) =
    (nch == 0 || nch > 10) ? 4 : fvsFFEAttrs(x, name, _api_actionc(action), attr; nch)

# ── identity, activities, the rest ───────────────────────────────────────────

"""
    fvsStandID(x) -> (; stand_id, stand_cn, mgmt_id, case_id)

`case_id` is the key of the stand in the output database, "" as long as it has no case there.
"""
function fvsStandID(x)
    s = api_view(x).s
    s === nothing && return (stand_id = "", stand_cn = "", mgmt_id = "", case_id = "")
    return (stand_id = String(rstrip(s.plot.stand_id)), stand_cn = String(rstrip(s.control.stand_cn)),
            mgmt_id = String(rstrip(first(s.plot.mgmt_id, 4))), case_id = _api_caseid(s, api_view(x).stop))
end
function _api_caseid(s::StandState, stop::Int)
    c = s.control
    isempty(c.dbs_caseid) || return c.dbs_caseid
    return stop == 7 && isempty(c.error_msgs) && !_ppe_dbs_wanted(s) ? "" : dbs_new_caseid(s, c.dbs_case_no)       # (DBSREFERENCE: fvs.f:321)
end

"""
    fvsCloseFile(x, name)

Fortran closes `name` if FVS has it open. FVSjl opens its files only while it writes to them, so there is nothing to do.
"""
fvsCloseFile(x, name::AbstractString) = nothing

"""
    fvsCutTrees(x, p_to_cut) -> rtn

Not written in FVS (base/apisubs.f:1057-1077): it sets `p_to_cut` to 0, says so on standard output, and returns 1.
"""
function fvsCutTrees(x, p_to_cut::AbstractVector{Float64})
    v = api_view(x); n = length(p_to_cut); fill!(p_to_cut, 0.0)
    (n == 0 || n > variant_maxtre(v.variant)) && return 1
    println(" Not yet implemented"); flush(stdout)
    return 1
end

"""
    fvsAddActivity(x, idt, iactk, prms) -> rtn

Schedule activity `iactk` (base/oplist.f; e.g. 228 is THINDBH) in year `idt` with the parameters `prms` (at most 20). 1: `idt` is
not positive; 2: `idt` is before this cycle or not before the end of the projection; 3: no stand in progress; 4: `iactk` is not
an activity code, or is COMPUTE's. Give all values of the activity: one that is missing at the end is 0, not that of the keyword's
blank field.
"""
function fvsAddActivity(x, idt::Integer, iactk::Integer, prms::AbstractVector{<:Real} = Float64[])
    v = api_view(x); s = v.s
    (s === nothing || v.stop == 0) && return 3
    c = s.control; k = v.stop == 7 ? 0 : v.stop == 100 ? _api_ncyc(s) : Int(c.cycle)
    (idt < cycle_year_at(c, k) || idt >= cycle_year_at(c, _api_ncyc(s))) && return 2
    (iactk == 33 || !haskey(_OPLIST_KEY, Int(iactk))) && return 4
    idt <= 0 && return 1
    dbg_at_stop(() -> api_opadd!(s, Int(idt), Int(iactk), Float32[Float32(p) for p in first(prms, 20)]), s)
    op_incr!(s, _op_iy(s), k + 1, _api_ncyc(s))
    return 0
end
"OPADD (base/opadd.f): the activity goes to the store its keyword would have filled."
function api_opadd!(s::StandState, idt::Int, code::Int, prms::Vector{Float32})
    c = s.control
    if code in (80, 198, 199)                                              # TREELIST, ATRTLIST, CUTLIST
        op_add!(s, idt, code, 0, prms)
        push!(c.list_acts, ListActivity(Int32(code), run_dated(idt), prms, _list_seq(c)))
    else
        ppe_opadd!(s, idt, code, prms)
    end
    o = _opcom(s)                                                          # its running number is right as it is (mr_oplist! sorts those of the engine again)
    o === nothing || o.imgl == 1 || (o.phase[o.imgl-1] = (Int32(0), Int32(0)))
    return
end

const _API_UNITS = Dict{String,Float32}("CMtoIN" => 0.3937f0, "CMtoFT" => 0.0328084f0, "MtoIN" => 39.37f0, "MtoFT" => 3.28084f0,
    "KMtoMI" => 0.6214f0, "M2toFT2" => 10.763867f0, "HAtoACR" => 2.471f0, "M3toFT3" => 35.314455f0, "KGtoLB" => 2.2046226f0,
    "TMtoTI" => 1.102311f0, "CtoF1" => 1.8f0, "CtoF2" => 32f0, "INtoCM" => 2.54f0, "FTtoCM" => 30.48f0, "INtoM" => 0.0254001f0,
    "FTtoM" => 0.3048f0, "MItoKM" => 1.609f0, "FT2toM2" => 0.0929034f0, "ACRtoHA" => 0.4046945f0, "FT3toM3" => 0.028317f0,
    "LBtoKG" => 0.4535924f0, "TItoTM" => 0.90718f0, "FtoC1" => 0.554f0, "FtoC2" => -17.7f0, "BTUtoKJ" => 1.0550559f0,
    "M2pHAtoFT2pACR" => 4.3560773f0, "M3pHAtoFT3pACR" => 14.291564f0, "FT2pACRtoM2pHA" => 0.2295643f0,
    "FT3pACRtoM3pHA" => 0.0699713f0)                                       # common/METRIC.F77
"""
    fvsUnitConversion(name; nch = length(name)) -> (rtn, value)

One of FVS's unit conversion constants (METRIC.F77), e.g. "CMtoIN". 1: no such name (`value` is `nothing`).
"""
function fvsUnitConversion(name::AbstractString; nch::Integer = length(name))
    y = (nch <= 0 || nch > 15) ? nothing : get(_API_UNITS, _api_name(name, nch), nothing)
    return y === nothing ? (1, nothing) : (0, Float64(y))
end
fvsUnitConversionC(name::AbstractString; nch::Integer = length(name)) = fvsUnitConversion(name; nch)
