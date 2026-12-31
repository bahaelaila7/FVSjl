# =============================================================================
# restart_organon.jl — ORGANON in the restart files of OC and OP (organon/varput.f, /ORGANON/) ⇄ the calibration state.
# The trees EXECUTE gets are loaded from the FVS arrays at every call (oc/dgdriv.f:262-285); only what one call leaves for the next is here.
# =============================================================================
const _RST_ORG = (:CFTD => :org_cftd, :CFSH => :org_cfsh, :CFTDHW => :org_cftdhw, :LOGTD => :org_logtd, :LOGTA => :org_logta, :LOGSH => :org_logsh, :LOGLL => :org_logll,
                  :LOGML => :org_logml, :LORGANON => :lorganon, :LORGVOLS => :lorgvols)
const _RST_ORGCOM = (:DGRO, :HGRO, :CR2, :MORTEXP)

function _w_organon!(c::FvsCommon, s::StandState, code::Int)
    haskey(c, :LORGANON) || return
    x = s.control; k = s.calib; th = k.organon_thin; r = organon_rvars(s)
    for (f, g) in _RST_ORG; setval!(c, f, getfield(x, g)); end
    copyto!(c[:INDS], x.org_inds); copyto!(c[:RVARS], 1, r, 1, 5); copyto!(c[:ACALIB], k.organon_acalib); copyto!(c[:STOR], k.organon_stor)
    (setval!(c, :SITE_1, r[1]); setval!(c, :SITE_2, r[2]); setval!(c, :MSDI_1, r[3]); setval!(c, :MSDI_2, r[4]); setval!(c, :MSDI_3, r[5]))
    # oc|op/grinit.f: ICL4 = 0, so without a NUMTRIP card no tripling; oc/grinit.f IMODTY = 1, op/sitset.f 2 unless 3
    m = _mrep(s); setval!(c, :ICL4, m === nothing ? 0 : get(m.e, :icl4, 0)); setval!(c, :ITEST, m !== nothing && get(m.e, :itest, false))
    setval!(c, :IMODTY, s.variant isa OregonCoast ? 1 : x.org_imodty == 3 ? 3 : 2); s.variant isa Olympic && setval!(c, :VERSION, op_organon_version(s))
    copyto!(c[:YST], 1, th, 1, 5); copyto!(c[:BART], 1, th, 6, 5); setval!(c, :BABT, th[11]); th[11] > 0f0 && (c[:INDS][7] = 1)
    setval!(c, :OCC, x.ev_x.org_occ); setval!(c, :OAHT, x.ev_x.org_oaht)
    if code == 6 && s.variant isa OregonCoast && k.oc_cr0_cycle == x.cycle                 # CROWN, after this stop point, takes the ORGANON crown; EXECUTE's hook has done it
        t = s.trees; byp = s.fire === nothing ? Int32[] : s.fire.crown_bypass
        for i in 1:min(Int(t.n), length(k.oc_cr0), length(k.op_iorg)); k.op_iorg[i] == 1 && get(byp, i, 0) == 0 && (c[:ICR][i] = k.oc_cr0[i]); end
    end
    _rst_copy!(c[:IORG], k.op_iorg); for (i, f) in enumerate(_RST_ORGCOM); _rst_copy!(c[f], k.organon_com[i]); end
    return
end

function _r_organon!(c::FvsCommon, s::StandState, code::Int)
    haskey(c, :LORGANON) || return
    x = s.control; k = s.calib; th = k.organon_thin; n = Int(s.trees.n); ic = Int(val(c, :ICYC))
    for (f, g) in _RST_ORG; setfield!(x, g, _rst_from(fieldtype(typeof(x), g), val(c, f))); end
    copyto!(x.org_inds, c[:INDS]); k.organon_rvars = c[:RVARS][1:5]; copyto!(k.organon_acalib, c[:ACALIB]); copyto!(k.organon_stor, 1, c[:STOR], 1, length(k.organon_stor))
    x.org_imodty = val(c, :IMODTY); m = _mrep(s); m === nothing || (m.e[:itest] = val(c, :ITEST) != 0)
    copyto!(th, 1, c[:YST], 1, 5); copyto!(th, 6, c[:BART], 1, 5); th[11] = val(c, :BABT)
    (th[12], th[13], th[14]) = (val(c, :OLDBA), Float32(code >= 5 ? ic : ic - 1), Float32(code >= 3 ? ic : ic - 1))
    x.ev_x.org_occ = val(c, :OCC); x.ev_x.org_oaht = val(c, :OAHT)
    m = something(findlast(!iszero, c[:IORG]), 0); k.op_iorg = Int32.(c[:IORG][1:max(m, min(n, length(c[:IORG])))]); append!(k.op_iorg, zeros(Int32, max(n - length(k.op_iorg), 0)))      # the arrays of ORGANON have 2000 places
    k.organon_com = [c[f][1:min(length(c[f]), max(n, something(findlast(!iszero, c[f]), 0)))] for f in _RST_ORGCOM]
    if code >= 5 && s.variant isa Olympic                                                # HTGF, CROWN and MORTS take them from EXECUTE
        k.op_hgro = k.organon_com[2][1:n]; k.op_cr2 = k.organon_com[3][1:n]; k.op_mortexp = k.organon_com[4][1:n]
        k.op_org_ran = any(!iszero, k.op_mortexp)
    end
    if code == 5 && s.variant isa OregonCoast                                           # GRADD's UPDATE and CROWN of the ORGANON trees, as in EXECUTE
        k.op_mortexp = k.organon_com[4][1:n]                                            # its length: the trees whose crown is done here
        t = s.trees; k.op_org_ran = any(!iszero, k.organon_com[4]); k.oc_cr0_cycle = s.control.cycle
        k.oc_dbh0 = t.dbh[1:n]; k.oc_ht0 = reinterpret.(Int32, t.height[1:n]); k.oc_cr0 = t.crown_pct[1:n]; k.oc_nh0 = t.norm_ht[1:n]; k.oc_direct = fill(false, n)
        k.oc_crnew = Float32[i <= length(k.organon_com[3]) ? round(k.organon_com[3][i] * 100f0, RoundNearestTiesAway) : 0f0 for i in 1:n]
        for i in 1:n
            t.dbh[i] > 0f0 || continue
            sp = Int(t.species[i]); d0 = t.dbh[i]; b = oc_bratio(sp, d0); t.vol_bark[i] = b
            _oc_update_record!(s, i, sp, d0, t.height[i], k.oc_nh0[i], k.oc_cr0[i], b, t.diam_growth[i], t.ht_growth[i], nothing, k.oc_crnew[i], k.op_org_ran && k.op_iorg[i] == 1, 5f0)     # gradd.f:78-91 has scaled DG to the cycle already
        end
    end
    return
end
