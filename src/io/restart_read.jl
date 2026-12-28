# =============================================================================
# restart_read.jl — a run that goes on from a stand's record of the restart file, as GETSTD (pg/getstd.f) does.
#
# FVS reads its COMMON blocks and goes on. FVSjl has containers of its own for the activities, events and extensions, so the stand is first made the
# usual way, from the cards the record stands for (restart_cards.jl), with the trees of the record; then every value of the record replaces what that made
# (`_r_…`, the reverse of the `_w_…` of restart_state.jl). What only FVSjl keeps and is the same for the whole projection comes from the setup.
# =============================================================================

_rst_from(::Type{Bool}, y) = y != 0
_rst_from(::Type{T}, y) where {T<:Integer} = y isa AbstractFloat ? unsafe_trunc(T, y) : T(y)
_rst_from(::Type{T}, y) where {T<:AbstractFloat} = T(y)
"The values of `a` into field `g` of `o`."
function _rst_load!(o, g::Symbol, a::AbstractArray)
    x = getfield(o, g)
    if !(x isa AbstractArray); setfield!(o, g, _rst_from(fieldtype(typeof(o), g), a[1])); return; end
    T = eltype(x)
    if ndims(x) == 1 || ndims(a) == 1 || ndims(a) != ndims(x)
        for i in 1:min(length(x), length(a)); x[i] = _rst_from(T, a[i]); end
    else
        for i in CartesianIndices(ntuple(k -> 1:min(size(x, k), size(a, k)), ndims(x))); x[i] = _rst_from(T, a[i]); end
    end
    return
end

"The cards of a stand: who it is, when, where, and its option processor."
function stand_cards(c::FvsCommon, v::String)::Vector{String}
    iy = c[:IY]; n = Int(val(c, :NCYC))
    L = String["STDIDENT", string(rpad(fstr(c, :NPLT), 26), fstr(c, :ITITLE)), "MGMTID", fstr(c, :MGMID), _card("INVYEAR", iy[1]), _card("NUMCYCLE", n)]
    for i in 1:n; push!(L, _card("TIMEINT", i, iy[i+1] - iy[i])); end
    push!(L, _card("STDINFO", val(c, :KODFOR), val(c, :KODTYP)))
    append!(L, _cards_events(c, v in ("bc", "on")))
    return push!(L, "PROCESS")
end

"The names of the files a run writes to, for the keyword file of the record."
struct RestartRun
    key::String
    stem::String
    stem2::String
    date::String
    time::String
end

"The run of the stand `c`, stopped at `code`: ready for `sum_advance!` (or, at stop point 7, `run_start!`)."
function run_of(c::FvsCommon, variant::AbstractVariant, code::Int, r::RestartRun; case::Int = 1)::KeyRun
    v = lowercase(variant_code(variant))
    kr = KeywordReader(IOBuffer(join(stand_cards(c, v), '\n') * "\n")); kr.name = _keyfn(r.stem)
    rd = StandReader(kr, r.stem2, variant, true, nothing, true, case - 1, false, (r.date, r.time), UInt8[], Int32(0))
    lists = ListUnits(kr, r.stem); lists.base = r.stem2
    K = KeyRun(rd, lists, r.key, r.stem, r.stem, :mainout; date = r.date, time = r.time); K.case = case - 1
    run_next!(K) === :stand || error("restart file: the stand cannot be made")
    s = K.s::StandState; x = s.control
    x.dbs_out_file = ""
    _r_state!(K, c, code); run_schedule!(K); _r_state!(K, c, code)
    if code != 7
        setup_calibrate!(s); compute_volumes!(s); _r_state!(K, c, code)
        # `stand_collect!` writes the stand's case and the tables of the inventory, which the program that stopped has done: here they go nowhere.
        out = x.dbs_out_file; x.dbs_out_file = ":memory:"
        K.col = stand_collect!(s, inventory_stats(s); case = K.case, kwfile = K.kwfile, date = K.date, time = K.time)
        x.dbs_out_file = out; K.col.dbo.path = out; K.sio = IOBuffer()
        K.run = sum_begin(K.sio, s; period = K.period, stand_id = String(strip(s.plot.stand_id)), mgmt_id = String(strip(s.plot.mgmt_id)),
                          variant = variant_code(s.variant), date = K.date, time = K.time, K.col.kw...)
        _r_state!(K, c, code); _r_run!(K, c, code)
    end
    e = _mrep(s).e; take!(_mrep(s).out); e[:itable] = Int.(vec(c[:ITABLE])); e[:displayed] = true
    empty!(x.error_msgs); empty!(x.error_sids); x.dbs_err_done = 0; x.error_code = Int32(0)
    return K
end

function _r_state!(K::KeyRun, c::FvsCommon, code::Int)
    s = K.s::StandState; t = s.trees; n = Int(val(c, :ITRN)); t.n = n; t.ndead = 0; met = _metric_variant(s.variant)
    for (f, p, g) in _RST_MAP
        haskey(c, f) && f !== :ICL6 && !(p == 'o' && f !== :ICYC) || continue
        _rst_load!(_rst_part(K, p), g, c[f])
    end
    met && _rst_load!(t, :merch_cuft_vol, c[:WK1])
    s.control.cycle = max(val(c, :ICYC) - 1, 0)
    _r_site!(c, s); _r_strings!(c, K); _r_opcom!(c, s); _r_dbs!(c, s); _r_events!(c, s)
    s.rng.s0 = reinterpret(Float64, c[:RSEED][1:2])[1]; s.rng.es0 = reinterpret(Float64, c[:ESSEED][1:2])[1]
    code == 7 || (_r_density!(c, s, code); _r_dist!(c, s))
    return
end

function _r_site!(c::FvsCommon, s::StandState)
    x = s.control; p = s.plot
    p.habitat_code = _rst_from(fieldtype(PlotData, :habitat_code), val(c, :ICL5)); x.ev_x.hab_icl5 = val(c, :ICL5); x.ev_x.hab_kodtyp = val(c, :KODTYP)
    copyto!(x.ipvec, 1, c[:IPVEC], 1, min(length(x.ipvec), length(c[:IPVEC])))
    s.variant isa Kootenai && (p.forest_idx = val(c, :KOTFOR); p.habitat_code = val(c, :KKTYPE))
    s.variant isa CentralIdaho && (p.habitat_input = val(c, :ICINDX); p.ci_itype = val(c, :ITYPE))
    p.forest_type = val(c, :IFORTP); p.size_class = val(c, :ISZCL); p.stocking_class = val(c, :ISTCL); p.computed_age = val(c, :ICAGE)
    s.estab.load = val(c, :LOAD) != 0 || !(val(c, :IPINFO) > 0 && val(c, :IPINFO) != 5)
    return
end

function _r_strings!(c::FvsCommon, K::KeyRun)
    s = K.s::StandState; p = s.plot; x = s.control
    p.stand_id = fstr(c, :NPLT); p.mgmt_id = fstr(c, :MGMID); p.pv_ref = fstr(c, :CPVREF); x.title = fstr(c, :ITITLE); x.case_cn = fstr(c, :DBCN)
    n = Int(val(c, :NSPGRP)); g = c[:ISPGRP]
    empty!(x.sp_group_names); append!(x.sp_group_names, [fstr(c, :NAMGRP, i) for i in 1:n])
    empty!(x.sp_groups); append!(x.sp_groups, [Int32.(g[i, 2:g[i, 1]+1]) for i in 1:n])
    x.dbs_in_file = fstr(c, :DSNIN); x.dbs_out_file = fstr(c, :DSNOUT); x.dbs_caseid = fstr(c, :CASEID)
    return
end

"The activity store, as it is."
function _r_opcom!(c::FvsCommon, s::StandState)
    o = _opcom(s); ex = o.iact[:, 2]
    for (f, p, g) in _RST_MAP; p == 'o' && _rst_load!(o, g, c[f]); end
    for i in eachindex(ex); ex[i] < 0 && (o.iact[i, 2] = ex[i]); end                       # PARMS( ): FVSjl's number of the expressions
    return
end

function _r_dbs!(c::FvsCommon, s::StandState)
    x = s.control
    for (f, g) in _RST_DBS; setfield!(x, g, _rst_from(fieldtype(typeof(x), g), val(c, f))); end
    for (f, g) in _RST_DBS_MODE; val(c, f) == 0 || setfield!(x, g, _rst_from(fieldtype(typeof(x), g), val(c, f))); end
    x.dbs_summary2 = val(c, :ISUMARY) == 2
    if haskey(c, :IVBCSUM); x.fvb.sumdb = val(c, :IVBCSUM); x.fvb.trldb = val(c, :IVBCTRELST); x.fvb.cutdb = val(c, :IVBCCUTLST); x.fvb.atrdb = val(c, :IVBCATRLST); end
    return
end

"What the event monitor has found so far."
function _r_events!(c::FvsCommon, s::StandState)
    x = s.control; ex = x.ev_x; n = Int(val(c, :ITST5))
    empty!(x.compute_names); append!(x.compute_names, [fstr(c, :CTSTV5, i) for i in 1:n])
    for (i, v) in enumerate(x.compute_names); c[:LTSTV5][i] != 0 ? (x.compute_vars[v] = c[:TSTV5][i]) : delete!(x.compute_vars, v); end
    for (i, e) in enumerate(x.conditionals); e.posted = c[:IEVNTS][i, 2]; end
    nm = _ev_codes()
    for (k, f) in ((100, :TSTV1), (200, :TSTV2), (300, :TSTV3)), i in eachindex(c[f]); haskey(nm, k + i) && (x.ev_tstv[nm[k+i]] = c[f][i]); end
    for i in eachindex(c[:LTSTV4]); c[:LTSTV4][i] != 0 && (ex.tstv4[i] = c[:TSTV4][i]); end
    return
end

function _r_density!(c::FvsCommon, s::StandState, code::Int)
    p = s.plot; d = s.density; n = Int(s.trees.n); k = s.calib; m = _mrep(s)
    p.basal_area = val(c, :BA); p.relative_density = val(c, :RELDEN); p.avg_height = val(c, :AVH); p.qmd = val(c, :RMSQD)
    m.before = Tuple(val(c, f) for f in (:ORMSQD, :OLDTPA, :OLDBA, :OLDAVH, :RELDM1)); m.after = Tuple(val(c, f) for f in (:ATAVD, :ATTPA, :ATBA, :ATAVH, :ATCCF))
    g = c[:WCI]; cor = c[:COR]; dh = c[:DIFH]
    for i in 1:min(length(g), length(k.htg_cor_init)); k.htg_cor_init[i] = dh[i] + g[i]; k.dg_cor_present[i] = cor[i] != 0f0 || g[i] != 0f0; end
    if code >= 5; copyto!(s.trees.mort_pa, 1, c[:WK2], 1, n); end
    return
end

function _r_dist!(c::FvsCommon, s::StandState)
    m = _mrep(s); d = s.control.ev_x.dist
    for (k, f) in enumerate(_RST_DIST); copyto!(d, 7k - 6, c[f], 1, 7); end
    for (k, f) in _RST_COMP; g = Symbol(:I, f); m.comp[k] = ntuple(i -> (c[f][i], rpad(fstr(c, g, i), 3)), 4); end
    m.ifst = val(c, :IFST); m.trm = val(c, :TRM); copyto!(m.ins, c[:INS]); m.ontrem = c[:ONTREM][7]
    m.samp = Any[(rpad(fstr(c, :IONSP, i), size(c[:IONSP], 1)), c[:DBHIO][i], c[:HTIO][i], Int(c[:IOICR][i]), c[:DGIO][i], c[:PCTIO][i], c[:PRBIO][i]) for i in 1:6]
    return
end

"Row `i` of the summary."
function _r_row(c::FvsCommon, s::StandState, i::Int)::SummaryRow
    io = reinterpret(Int32, c[:ROSUM]); q(j) = (k = 22 * (i - 1) + j; k <= length(io) ? Int(io[k]) : 0); f = x -> Float64(x)
    return SummaryRow(; year = q(1), age = q(2), tpa = q(3), ba = c[:IOLDBA][i], sdi = c[:ISDI][i], ccf = c[:IBTCCF][i], topht = c[:IBTAVH][i], qmd = f(c[:QSDBT][i]),
        cuft = q(4), mcuft = q(5), scuft = q(21), bdft = q(6), rem_tpa = q(7), rem_cuft = q(8), rem_mcuft = q(9), rem_scuft = q(22), rem_bdft = q(10),
        at_ba = q(11), at_sdi = c[:ISDIAT][i], at_ccf = q(12), at_topht = q(13), at_qmd = f(c[:QDBHAT][i]), period = q(14), accretion = q(15), mortality = q(16),
        mai = f(c[:BCYMAI][i]), fortype = q(18), sizecls = q(19), stockcls = q(20))
end

"The projection's own state: its rows, what the parts of a cycle hand to each other."
function _r_run!(K::KeyRun, c::FvsCommon, code::Int)
    s = K.s::StandState; run = K.run::SumRun; ic = Int(val(c, :ICYC)); x = s.control; m = _mrep(s); met = _metric_variant(s.variant); g = s.plot.gross_space
    x.cycle = ic - 1; run.c = ic - 1; run.part = code + 1
    for i in 1:ic-1
        r = _r_row(c, s, i); q = met ? metric_sumout(r) : r
        write_sum_row(run.io, q; metric = met); push!(m.sumrows, q); K.col.kw.collect_rows === nothing || push!(K.col.kw.collect_rows, q)
        i == ic - 1 && (run.prev_rem_scuft = r.rem_scuft; x.ev_prev_row = r)
    end
    # the row of this cycle: DISPLY makes it at the end of the cycle, from the stand before CUTS and what CUTS took
    per = Int(cycle_period_at(x, ic - 1)); di(y) = trunc(Int, y + 0.5f0); d = x.ev_x.dist
    r = _r_row(c, s, ic); r.period = per; r.year = cycle_year_at(x, ic - 1); r.age = stand_age_at(s, r.year)
    (qmd, tpa, ba, avh, ccf) = code <= 2 ? (val(c, :RMSQD), val(c, :TPROB), val(c, :BA), val(c, :AVH), val(c, :RELDEN)) : m.before
    r.qmd = qmd; r.ba = di(ba / g); r.topht = di(avh / g); r.ccf = di(ccf / g); r.sdi = di((s.control.zeide_sdi ? val(c, :SDIBC2) : val(c, :SDIBC)) / g)
    (r.at_qmd, r.at_ba, r.at_topht, r.at_ccf, r.at_sdi) = (r.qmd, r.ba, r.topht, r.ccf, r.sdi)
    rem = code >= 3 ? NamedTuple{(:tpa, :cuft, :mcuft, :scuft, :bdft)}(Tuple(c[f][7] for f in (:ONTREM, :OCVREM, :OMCREM, :OSCREM, :OBFREM))) : nothing
    if rem !== nothing && rem.tpa > 0f0
        (q, _, b, h, f) = m.after
        r.tpa = di(tpa / g); r.rem_tpa = di(rem.tpa / g); r.rem_cuft = di(rem.cuft / g); r.rem_bdft = di(rem.bdft / g)
        met || (r.rem_mcuft = di(rem.mcuft / g); r.rem_scuft = di(rem.scuft / g))
        r.at_qmd = q; r.at_ba = di(b / g); r.at_topht = di(h); r.at_ccf = di(f / g); r.at_sdi = di((s.control.zeide_sdi ? val(c, :SDIAC2) : val(c, :SDIAC)) / g)
    end
    x.ev_row = r; run.row = r; run.per = per; run.rem = rem
    clear = rem !== nothing && rem.tpa > 0f0 && r.at_ba == 0 && r.at_ccf == 0 && r.at_sdi == 0
    run.maiflg = val(c, :MAIFLG) != 0; run.newstd = val(c, :NEWSTD) != 0; run.agelst = trunc(Int, val(c, :AGELST)); run.totrem = val(c, :TOTREM)
    run.held = (; run.maiflg, run.newstd, run.agelst, run.totrem, run.s2pend, cc_prev = clear, prev_increment = rem === nothing ? 0f0 : Float32(r.rem_mcuft), run.s2b,
                run.s2a, run.snaginit_pending)
    if code >= 5
        t = s.trees; n = Int(t.n); lt = val(c, :LTRIP) != 0 && n % 3 == 0; nl = lt ? n ÷ 3 : n
        old = code == 5 ? c[:PROB][1:n] : Float32[t.tpa[i] + t.mort_pa[i] for i in 1:n]
        lt && (old = Float32[old[i] + old[nl+2i-1] + old[nl+2i] for i in 1:nl])
        code == 5 && for i in 1:n; t.tpa[i] = c[:PROB][i] - t.mort_pa[i]; end
        key = Float32[t.prev_dbh[i] for i in 1:n]
        run.gc = GrowCycle(Float32(per), nl, old, key, nothing, lt, false, false, m.after[4], m.after[3], m.after[5], val(c, :SDIAC), 0f0, 0f0)
    end
    return
end
