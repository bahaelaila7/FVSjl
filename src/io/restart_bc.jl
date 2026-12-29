# =============================================================================
# restart_bc.jl — the variables only British Columbia's record has (canada/bc/varput.f): BEC, MORT, LTH, STG, TMRT, /DGCOEFFS/, /CRCOEFFS/, /V2PLOT/.
# FVSjl resolves them anew from the site when it needs them; the kernels are the same here.
# =============================================================================
"The biogeoclimatic unit of the stand (BECSET)."
function _w_bec!(c::FvsCommon, s::StandState)
    (zone, sub, ser, pretty) = bc_becset(s); raw = uppercase(filter(!isspace, String(s.plot.eco_unit))); i = findfirst(r -> occursin(r, raw), BC_HAB_RGN)
    for (f, y) in ((Symbol("BEC%REGION"), i === nothing ? "KAM" : BC_HAB_RGN[i]), (Symbol("BEC%ZONE"), zone), (Symbol("BEC%SUBZONE"), sub), (Symbol("BEC%SERIES"), ser),
                   (Symbol("BEC%FULLNAME"), zone * sub), (Symbol("BEC%PRETTYNAME"), pretty)); setstr!(c, f, y); end
    return
end
function _w_bc!(c::FvsCommon, s::StandState)
    k = s.calib; x = s.control; p = s.plot; n = nspecies(s.variant); _w_bec!(c, s)
    (zone, sub, ser, pretty) = bc_becset(s); v2 = bc_lv2atv(zone); put(f, sp, y) = (c[f][sp] = y; nothing)
    v2 || for f in ("MORT%PRETTYNAME", "LTH%PRETTYNAME"); setstr!(c, Symbol(f), pretty); end
    setval!(c, :LV2ATV, v2); setval!(c, :LV2HTCP, false)
    (h1, h2, dub) = bc_ht_coefs(s)
    for sp in 1:n
        put(:HT1, sp, h1[sp]); put(:HT2, sp, h2[sp]); put(:LMHTDUB, sp, dub[sp]); put(:XHT1B, sp, BC_BLK_HT1[sp]); put(:XHT2B, sp, BC_BLK_HT2[sp])
    end
    if v2
        bc_v2_bec!(s); it = k.bc_itype; ih = BC_HTG_MAPHAB[it]
        setval!(c, :ITYPE, it); setval!(c, :SEISHT, 1f0); setval!(c, :HGHCH, BC_HGHC[ih]); setval!(c, :H2COF, BC_HGH2[ih]); setval!(c, :HDGCOF, BC_HGLDD[ih])
        for sp in 1:n
            put(:LLTDGOK, sp, k.bc_lltdgok[sp]); put(:V2SEICOR, sp, k.bc_v2seicor[sp]); put(:SMCON, sp, 0f0)
            put(:DGCCF, sp, BC_V2_DGCCFA[sp][BC_V2_MAPCCF[sp][it]]); put(:DGDSQ, sp, BC_V2_DGDS[sp][BC_V2_MAPDSQ[sp][BC_V2_IFOR]])
            put(:HTCON, sp, BC_HGHC[ih] + BC_HGSC[sp] + (x.htg_cor2_on && x.htg_cor2[sp] > 0f0 ? flog(x.htg_cor2[sp]) : 0f0))
            put(:RHCON, sp, bc_v2_rhcon_sei(s, sp, 0f0)); put(:CRSD, sp, 6.35f0)
        end
        return
    end
    cr = bc_crcons!(s)
    for (f, a) in zip((:CRCON, :CRHTDBH, :CRHT, :CRDBH2, :CRBAL, :CRLNCCF, :CRSD), cr), sp in 1:n; put(f, sp, a[sp]); end
    bec = bc_beccls(zone, pretty); q = c[:TMRT]
    for i in CartesianIndices(q); q[i] = BC_FMRT[bec, i] / 100f0; end
    (_, rh) = bc_regcons!(s)
    for sp in 1:n
        ip = Int(k.bc_dg_ip[sp])
        if ip > 0
            z = BC_ZNKONST[ip]
            for (f, y) in ((:DGCCF1, z.CCFA), (:DGLD1, z.LD), (:DGBAL1, z.BAL), (:DGCR1, z.CR), (:DGDSQ1, z.DSQ), (:DGDBAL1, z.DBAL1), (:DGDBAL2, z.DBAL2)); put(f, sp, y); end
        end
        j = bc_resolve_lthg(sp, pretty, zone); put(Symbol("LTH%FIT"), sp, j > 0)
        put(Symbol("LTH%MLT"), sp, j > 0 && x.htg_cor2_on && x.htg_cor2[sp] > 0f0 ? x.htg_cor2[sp] : 1f0)
        if j > 0
            l = BC_LTHG[j]; for (a, f) in enumerate(("A1", "B1", "B2")); put(Symbol("LTH%", f), sp, BC_LTSP[sp, a]); end
            for f in (:SI, :B3, :C, :CN, :CNSI, :DG, :DG2, :DBH1, :DBH2, :HT2); put(Symbol("LTH%", f), sp, getfield(l, f)); end
        end
        j = Int(bc_resolve_stcoef(sp, pretty, zone)); put(Symbol("STG%FIT"), sp, j > 0); j > 0 || (j = Int(k.bc_stg_ip[sp]))
        if j > 0
            l = BC_STCOEF[j]; put(Symbol("STG%CON"), sp, bc_stcon(j, p.aspect, p.slope))
            for f in (:LNHT, :HT, :CCF, :BAL, :EXPMLT, :HCCFL, :CCFSL, :SD); put(Symbol("STG%", f), sp, getfield(l, f)); end
        end
        ok = _bc_lmrt_fit(sp); put(Symbol("MORT%FIT"), sp, ok)
        ok && for (a, f) in enumerate(("CON", "INVDBH", "DBH", "DBHSQ", "RDBH", "BAL", "SQRTBA", "SPH")); put(Symbol("MORT%", f), sp, BC_LMRT_COEF[a]); end
        put(:RHCON, sp, rh[sp])
    end
    return
end

# IOSUM has the values per acre, FVSjl keeps the finished rows of BC and ON per hectare (`metric_sumout`): a row per acre that gives the same one.
function _row_per_acre(m::SummaryRow)
    r = deepcopy(m)
    int(y, g, x0) = (x = max(0, floor(Int, x0) - 2); while g(x) < y; x += 1; end; x)
    ha(x) = trunc(Int, Float32(x) / ACRE_TO_HA); ba(x) = trunc(Int, Float32(x) * FT2PACRE_TO_M2PHA); ht(x) = trunc(Int, Float32(x) * FT_TO_M)
    vol(x) = trunc(Int, Float32(x) * FT3PACRE_TO_M3PHA)
    for (g, u, fs) in ((ha, 1 / ACRE_TO_HA, (:tpa, :sdi, :rem_tpa, :at_sdi)), (ba, FT2PACRE_TO_M2PHA, (:ba, :at_ba)), (ht, FT_TO_M, (:topht, :at_topht)),
                       (vol, FT3PACRE_TO_M3PHA, (:cuft, :mcuft, :scuft, :bdft, :rem_cuft, :rem_mcuft, :rem_scuft, :rem_bdft, :accretion, :mortality)))
        for f in fs; y = getfield(m, f); setfield!(r, f, y <= 0 ? y : int(y, g, y / u)); end
    end
    real(y, u) = (x = Float32(y / u); for z in (x, prevfloat(x), nextfloat(x), prevfloat(x, 2), nextfloat(x, 2)); Float64(z * u) == y && return Float64(z); end; Float64(x))
    r.qmd = real(m.qmd, IN_TO_CM); r.at_qmd = real(m.at_qmd, IN_TO_CM); r.mai = real(m.mai, FT3PACRE_TO_M3PHA)
    return r
end
