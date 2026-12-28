# =============================================================================
# restart_ak.jl — what Alaska's establishment model (ak/estab.f) keeps from one call to the next (/ESCOMN/, /CALDEN/, ak/varput.f) ⇄ AKEstabState.
# =============================================================================
const _RST_AK = (:IFT0 => :ift0, :ESDRAW => :esdraw, :KDTOLD => :kdtold, :ESB => :esb, :ESA => :esa, :ZMECH => :zmech, :ZBURN => :zburn, :PMECH => :pmech, :PBURN => :pburn,
                 :METH => :meth, :TIME => :time, :XTES => :xtes, :SDIMAX => :xmax)
const _RST_AKV = (:IALN => :ialn, :ESB1 => :esb1, :PNN => :pnn, :PLPROB => :plprob, :NSTORE => :nstore, :PROB1 => :prob1, :XSTORE => :xstore)

function _w_ak!(c::FvsCommon, s::StandState)
    s.variant isa SoutheastAlaska || return
    st = _ak_es_state(s); setval!(c, :IIFORTP, s.plot.inv_forest_type)
    for (f, g) in _RST_AK; setval!(c, f, getfield(st, g)); end
    for (f, g) in _RST_AKV; _rst_copy!(c[f], getfield(st, g)); end
    _rst_copy!(c[:XMAXPT], st.xmaxpt); _rst_copy!(c[:TPAAINV], s.estab.esb_shift_pt)
    return
end

function _r_ak!(c::FvsCommon, s::StandState)
    s.variant isa SoutheastAlaska || return
    st = _ak_es_state(s); s.plot.inv_forest_type = val(c, :IIFORTP)
    for (f, g) in _RST_AK; setfield!(st, g, _rst_from(fieldtype(AKEstabState, g), val(c, f))); end
    for (f, g) in _RST_AKV; a = getfield(st, g); m = min(length(a), length(c[f])); for i in 1:m; a[i] = c[f][i]; end; end
    st.pnone = 1f0 - st.pmech - st.pburn; st.xmaxpt = c[:XMAXPT][1:max(Int(s.plot.points_inv), 1)]
    s.estab.inv_point_baaold = c[:BAAINV][:]; s.estab.esb_shift_pt = c[:TPAAINV][:]
    return
end
