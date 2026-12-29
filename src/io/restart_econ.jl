# =============================================================================
# restart_econ.jl — ECON in the restart file (ECNPUT, pg/ecnput.f; /ECNCOM/, /ECONSAVE/) ⇄ EconCalc.
# ECVOL stores the logs of every tree; FVSjl has them only when a price by log is given (HRVRVN units 4, 5), the only thing FVS reads them for.
# =============================================================================
const _RST_EC = (:ECONSTARTYEAR => :econ_start_year, :DISCOUNTRATE => :discount_pct, :SEVINPUT => :sev_input, :DOSEV => :do_sev, :NOOUTPUTTABLES => :no_output_tables,
                 :NOLOGSTOCKTABLE => :no_log_stock_table, :PCTMINDBH => :pct_min_dbh, :PCTMINUNITS => :pct_min_units, :PCTMINVOLUME => :pct_min_volume, :ISFIRSTECON => :is_first_econ,
                 :STARTYEAR => :start_year, :RATE => :rate, :COSTDISC => :cost_disc, :COSTUNDISC => :cost_undisc, :REVDISC => :rev_disc, :REVUNDISC => :rev_undisc,
                 :SEVANNCST => :sev_ann_cst, :SEVANNRVN => :sev_ann_rvn, :SPECCSTCNT => :spec_cst_cnt, :SPECRVNCNT => :spec_rvn_cnt, :MECHCNT => :mech_cnt, :BURNCNT => :burn_cnt,
                 :PRETENDSTARTYEAR => :pretend_start_year, :PRETENDENDYEAR => :pretend_end_year, :ISPRETENDACTIVE => :is_pretend_active, :DBHSQ => :dbh_sq)
const _RST_ECV = (:UNDISCCOST => :undisc_cost, :UNDISCREV => :undisc_rev, :HARVEST => :harvest, :HRVCOSTBF => :hrv_cost_bf, :HRVCOSTFT3 => :hrv_cost_ft3, :HRVCOSTTPA => :hrv_cost_tpa,
                  :PCTBF => :pct_bf, :PCTFT3 => :pct_ft3, :PCTTPA => :pct_tpa, :REVVOLUME => :rev_volume, :HASREVAMT => :has_rev_amt, :LBSFT3AMT => :lbs_ft3)
const _RST_ECK = (:ANNCOST => :ann_cost, :ANNREV => :ann_rev, :FIXHRV => :fix_hrv, :FIXPCT => :fix_pct, :VARHRV => :var_hrv, :VARPCT => :var_pct, :PLNTCOST => :plant)
const _RST_ECL = ((:LOGBFVOL, :LOGDIBBF, :tree_logs_bf), (:LOGFT3VOL, :LOGDIBFT3, :tree_logs_ft3))
const _RST_ECCST = (:HRVCSTTIME, :HRVCSTTYP, :HRVCSTKEYWD, :HRVCSTAMT)
const _RST_ECRVN = (:HRVRVNTIME, :HRVRVNSP, :HRVRVNUNITS, :HRVRVNKEYWD, :HRVRVNAMT)

function _w_econ!(c::FvsCommon, s::StandState)
    ec = s.econ; (ec isa EconState && ec.active && ec.calc !== nothing && haskey(c, :ISECONTOBE)) || return
    q = ec.calc::EconCalc; setval!(c, :ISECONTOBE, true); setval!(c, :IDBSECON, q.dbs_econ)
    for (f, g) in _RST_EC; setval!(c, f, getfield(q, g)); end
    for (f, g) in _RST_ECV; a = c[f]; for (i, y) in enumerate(getfield(q, g)); a[i] = y; end; end
    for (p, g) in _RST_ECK
        v = getfield(q, g); setval!(c, Symbol(p, :CNT), length(v)); (am, ra, du) = (c[Symbol(p, :AMT)], c[Symbol(p, :RATE)], c[Symbol(p, :DUR)])
        for (k, y) in enumerate(v)
            am[k] = y.amt; ra[k, :] .= y.sched.rates; du[k, :] .= y.sched.durs
            y isa EconAmtKw || (c[Symbol(p, :UNITS)][k] = y.units); y isa EconVarKw && ((c[Symbol(p, :DBHLO)][k], c[Symbol(p, :DBHHI)][k]) = (y.lo, y.hi))
        end
    end
    for (p, y) in (:BURNCOST => q.burn, :MECHCOST => q.mech); setval!(c, Symbol(p, :AMT), y.amt); copyto!(c[Symbol(p, :RATE)], y.sched.rates); copyto!(c[Symbol(p, :DUR)], y.sched.durs); end
    for I in CartesianIndices(q.rev)
        v = q.rev[I]; o = q.rev_idx[I]; length(o) == length(v) || (o = collect(1:length(v)); rdpsrt!(length(v), [r.dia for r in v], o, false))      # before cycle 1: ECSETP to come
        c[:HRVREVCNT][I] = length(v); for (k, y) in enumerate(o); c[:HRVREVDIAINDX][I, k] = y; end
        for (k, y) in enumerate(v); (c[:HRVREVPRICE][I, k], c[:HRVREVDIA][I, k]) = (y.price, y.dia); c[:HRVREVRATE][I, k, :] .= y.sched.rates; c[:HRVREVDUR][I, k, :] .= y.sched.durs; end
    end
    setval!(c, :HRVCSTCNT, length(q.hrv_cst)); for (j, f) in enumerate(_RST_ECCST), (i, y) in enumerate(q.hrv_cst); c[f][i] = y[j]; end
    setval!(c, :HRVRVNCNT, length(q.hrv_rvn)); for (j, f) in enumerate(_RST_ECRVN), (i, y) in enumerate(q.hrv_rvn); c[f][i] = y[j]; end
    for (f, d, g) in _RST_ECL, (i, v) in getfield(q, g)
        i <= size(c[f], 1) && for (j, y) in enumerate(v); j <= size(c[f], 2) && ((c[d][i, j], c[f][i, j]) = y); end
    end
    return
end

function _r_econ!(c::FvsCommon, s::StandState)
    haskey(c, :ISECONTOBE) && val(c, :ISECONTOBE) != 0 || return
    s.econ.active = true; q = _ec_calc!(s); q.dbs_econ = val(c, :IDBSECON)
    for (f, g) in _RST_EC; setfield!(q, g, _rst_from(fieldtype(EconCalc, g), val(c, f))); end
    for (f, g) in _RST_ECV; a = getfield(q, g); for i in 1:min(length(a), length(c[f])); a[i] = _rst_from(eltype(a), c[f][i]); end; end
    sched(p, k...) = EconSched(c[Symbol(p, :RATE)][k..., :], Int32.(c[Symbol(p, :DUR)][k..., :]))
    for (p, g) in _RST_ECK
        v = empty!(getfield(q, g)); am = c[Symbol(p, :AMT)]
        for k in 1:Int(val(c, Symbol(p, :CNT)))
            push!(v, eltype(v) === EconAmtKw ? EconAmtKw(am[k], sched(p, k)) : eltype(v) === EconPlantKw ? EconPlantKw(am[k], c[Symbol(p, :UNITS)][k], sched(p, k)) :
                     EconVarKw(am[k], c[Symbol(p, :UNITS)][k], c[Symbol(p, :DBHLO)][k], c[Symbol(p, :DBHHI)][k], sched(p, k)))
        end
    end
    q.burn = EconAmtKw(val(c, :BURNCOSTAMT), sched(:BURNCOST)); q.mech = EconAmtKw(val(c, :MECHCOSTAMT), sched(:MECHCOST))
    for I in CartesianIndices(q.rev)
        n = Int(c[:HRVREVCNT][I]); q.rev[I] = [EconRevKw(c[:HRVREVPRICE][I, k], c[:HRVREVDIA][I, k], sched(:HRVREV, I, k)) for k in 1:n]
        q.rev_idx[I] = Int[c[:HRVREVDIAINDX][I, k] for k in 1:n]
    end
    q.hrv_cst = [ntuple(j -> Float32(c[_RST_ECCST[j]][i]), 4) for i in 1:Int(val(c, :HRVCSTCNT))]; q.hrv_rvn = [ntuple(j -> Float32(c[_RST_ECRVN[j]][i]), 5) for i in 1:Int(val(c, :HRVRVNCNT))]
    for (f, d, g) in _RST_ECL
        t = empty!(getfield(q, g))
        for i in 1:Int(s.trees.n); m = something(findfirst(!(>(0f0)), view(c[d], i, :)), size(c[d], 2) + 1) - 1; m > 0 && (t[i] = [(c[d][i, j], c[f][i, j]) for j in 1:m]); end
    end
    k = 0                                                                                 # the cards made one event of every ECON activity, in their order
    for i in 1:Int(val(c, :IMGL))-1
        (2605 <= c[:IACT][i, 1] <= 2609 && c[:IACT][i, 2] >= 0) || continue
        k += 1; k <= length(q.events) && q.events[k].code == c[:IACT][i, 1] && (q.events[k].done = c[:IACT][i, 4])
    end
    return
end
