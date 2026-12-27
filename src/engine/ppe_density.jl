# =============================================================================
# ppe_density.jl — NBDENEFF: the density of the neighbouring stands (PDBAN, PDCCFN of HVNEDN, `control.ev_x.ppe_dens`) in the growth of
# a stand. PPDGF adds to ln(DDS), PPREGT changes the height growth of small trees, PPPDEN adds to the plot densities regeneration sees.
#
# Each variant had its own PPDGF and PPREGT (folders ppbm, ppci, ppkt, ppni, ppso; the PPE program for BM took PPREGT from ppso). For all
# other variants they did nothing. The Inland Empire (IE) passes the arguments ppni takes. FVS dropped the calls after 2014.
# =============================================================================
@inline ppe_nbdens(s::StandState) = s.control.ev_x.ppe_dens

"What PPDGF adds to ln(DDS) of each tree, or `nothing`."
ppe_dds(s::StandState, v) = ppe_nbdens(s) === nothing ? nothing : _ppe_dds(s, v)
_ppe_dds(s, v) = nothing
_pp(x::Float32) = max(0f0, x)

# The trees are visited in FVS's order: some species do not set BAL and the point, and use what the tree before left there.
function _ppe_dds_loop(f, s::StandState)
    t = s.trees; x = zeros(Float32, t.n)
    for i in species_major_order(s)
        d = t.dbh[i]; d <= 0f0 && continue
        x[i] = f(i, Int(t.species[i]), flog(max(1f0, d) + 1f0))
    end
    return x
end
_ppe_pccf(s, i) = (pt = Int(s.trees.plot_id[i]); (1 <= pt <= length(s.density.point_ccf)) ? s.density.point_ccf[pt] : 0f0)
_ppe_bal(s, i, ba) = (1f0 - s.trees.crown_ratio[i] / 100f0) * ba

function _ppe_dds(s, ::BlueMountains)                                    # ppbm/src/ppdgf.f, called at bm/dgf.f:538
    (pb, pc) = ppe_nbdens(s); ba = s.plot.basal_area; ccf = s.plot.relative_density; rmai = bm_rmai(s.plot)
    b = _pp(pb - ba); alb = b > 0f0 ? flog(b) : 0f0; bal = 0f0; pccf = 0f0
    return _ppe_dds_loop(s) do i, sp, ld
        sp in (6, 15) || (bal = (sp in (11, 12)) ? _ppe_bal(s, i, ba) / 100f0 : _ppe_bal(s, i, ba))
        sp in (6, 11, 12, 15) || (pccf = _ppe_pccf(s, i))
        brel = sp == 1 ? 0.00001f0 * 0.01f0 * rmai - 0.0000016f0 : 0f0
        bba = sp == 2 ? -0.000695f0 : 0f0
        brel * _pp(pc - ccf) + BM_DGDBAL[sp] * (_pp(pb - bal) / ld) + BM_DGPCCF[sp] * _pp(pc - pccf) + bba * _pp(pb - bal) + BM_DGLBA[sp] * alb
    end
end
function _ppe_dds(s, ::CentralIdaho)                                     # ppci/src/ppdgf.f, ci/dgf.f:499-506
    (pb, pc) = ppe_nbdens(s); ba = s.plot.basal_area; ccf = s.plot.relative_density; pba = s.density.point_ba
    return _ppe_dds_loop(s) do i, sp, ld
        pt = Int(s.trees.plot_id[i])
        bal = sp == 9 ? _ppe_bal(s, i, ba) : _ppe_bal(s, i, (1 <= pt <= length(pba)) ? pba[pt] : 0f0)
        CI_DGLBA[sp] * _pp(pb - ba) + (sp == 9 ? CI_DGBA[sp] : CI_DGDBAL[sp]) * (_pp(pb - bal) / ld) + CI_DGPCCF[sp] * _pp(pc - ccf)
    end
end
function _ppe_dds(s, ::Kootenai)                                         # ppkt/src/ppdgf.f, kt/dgf.f:359-363
    (pb, pc) = ppe_nbdens(s); ba = s.plot.basal_area; ccf = s.plot.relative_density
    return _ppe_dds_loop(s) do i, sp, ld
        bal = _ppe_bal(s, i, ba); sp == 11 && (bal = bal / 100f0)
        KT_DGLBA[sp] * _pp(pb - ba) + KT_DGDBAL[sp] * (_pp((sp == 11 ? pb * 0.01f0 : pb) - bal) / ld) +
            (sp == 11 ? KT_DGCCFA[sp] * 0.01f0 : KT_DGCCFA[sp]) * _pp(pc - ccf) + KT_CCFSQ[sp] * _pp(pc * pc - ccf * ccf)
    end
end
function _ppe_dds(s, ::InlandEmpire)                                     # ppni/src/ppdgf.f, ie/dgf.f:524
    (pb, pc) = ppe_nbdens(s); p = s.plot; ba100 = p.basal_area / 100f0; ccf = p.relative_density
    itype = con_itype(p); (1 <= itype <= 30) || (itype = 1)
    bal = 0f0
    return _ppe_dds_loop(s) do i, sp, ld
        k = Int(IE_MAPCCF[itype, sp]); (1 <= k <= 5) || (k = 1)
        (sp in (15, 16, 18, 19, 20, 21, 22)) || (bal = _ppe_bal(s, i, ba100))
        IE_DGBAL[sp] * _pp(pb * 0.01f0 - bal) + IE_DGDBAL[sp] * (_pp(pb * 0.01f0 - bal) / ld) + (IE_DGCCFA[k, sp] * 0.01f0) * _pp(pc - ccf)
    end
end
function _ppe_dds(s, ::SouthCentralOregon)                               # ppso/src/ppdgf.f, so/dgf.f:669-672
    (pb, pc) = ppe_nbdens(s); ba = s.plot.basal_area; ccf = s.plot.relative_density; rmai = s.plot.mai_adj
    c = _pp(pc - ccf); alc = c > 0f0 ? flog(c) : 0f0; bal = 0f0; blcf = 0f0; bcf2 = 0f0
    return _ppe_dds_loop(s) do i, sp, ld
        pccf = _ppe_pccf(s, i)
        if !(sp in (11, 22, 24))
            bal = _ppe_bal(s, i, ba); sp == 16 && (bal = bal / 100f0)
            blcf = sp == 10 ? -0.20488f0 : 0f0; bcf2 = (sp == 10 && pccf <= 400f0) ? 0.000001f0 : 0f0
        end
        q = _pp(pc - pccf)
        0.01f0 * (SO_DGCCFA[sp] + SO_DGMACC[sp] * rmai) * c + SO_DGDBAL[sp] * (_pp(pb - bal) / ld) + SO_DGPCCF[sp] * q +
            SO_DGBAL[sp] * _pp(pb - bal) + blcf * alc + bcf2 * (q * q)
    end
end

"PPREGT of ppso (also in the BM program): a factor of the height growth. Its bounds are put on another variable and do nothing."
function ppe_regt_pol(s::StandState, avht::Float32, ab, ccf::Float32)::Float32
    nb = ppe_nbdens(s); nb === nothing && return 1f0
    x = (avht / 100f0) * _pp(nb[2] - ccf); x > 300f0 && (x = 300f0)
    return ab[1] + x * (ab[2] + x * (ab[3] + x * (ab[4] + x * (ab[5] + x * ab[6]))))
end
"PPREGT of ppci: added to the height."
function ppe_regt_ci(s::StandState, bao::Float32, balo::Float32, brht::Float32, bsba::Float32, bbal::Float32)::Float32
    nb = ppe_nbdens(s); nb === nothing && return 0f0
    return bsba * _pp(nb[1] - bao) + bbal * _pp(nb[1] - balo) + brht * _pp(nb[1] - balo)
end
"PPREGT of ppkt: added to the height, for species 11 a factor."
function ppe_regt_kt(s::StandState, sp::Int, ccfo::Float32, balo::Float32, albao::Float32, bccf::Float32, bbal::Float32, blba::Float32)::Float32
    nb = ppe_nbdens(s); nb === nothing && return sp == 11 ? 1f0 : 0f0
    al = nb[1] > 0f0 ? flog(nb[1]) : 0f0
    x = blba * _pp(al - albao) + bbal * _pp(nb[1] - balo) + bccf * _pp(nb[2] - ccfo)
    return sp == 11 ? fexp(x) : x
end
"PPREGT of ppni (IE): a factor; the species that use it as something to add get the same number, one foot when no coefficient applies."
function ppe_regt_ni(s::StandState, start::Float32, ccfo::Float32, balo::Float32, bccf::Float32, bbal::Float32)::Float32
    nb = ppe_nbdens(s); nb === nothing && return start
    return fexp(bccf * _pp(nb[2] - ccfo) + bbal * _pp(nb[1] * 0.01f0 - balo))
end

"PPPDEN (pppden.f, gradd.f:200): the point CCF and BAAA regeneration sees."
ppe_pccf!(s::StandState, v::Vector{Float32}) = (nb = ppe_nbdens(s); nb === nothing || (v .+= nb[2]); v)
ppe_baaa!(s::StandState, v::Vector{Float32}) = (nb = ppe_nbdens(s); nb === nothing || (v .+= nb[1]); v)
