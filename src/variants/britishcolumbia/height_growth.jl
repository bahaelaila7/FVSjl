# =============================================================================
# height_growth.jl (britishcolumbia) — BC large-tree height-growth engine hook (canada/bc/htgf.f).
#
# CHUNK 4. `height_growth!(s, ::BritishColumbia; scale)` fills trees.ht_growth per live tree,
# mirroring dgf!/IE height_growth!. V3 regime (LV2ATV=.FALSE., zones ICH/IDF/SBS/SBPS):
#   HTG(i) = V3HTG(sp, HT, DBH, DG) · Y,  Y = SCALE · XHMULT(sp) · MISHGF   (htgf.f:1612-1635)
# V3HTG (bc_v3_htg) already folds MtoFT·MLT (MLT=HCOR2). MISHGF (mistletoe) = 1 for BC.
# HTG uses chunk-3 DG output (t.diam_growth). V2 regime (ESSF/MS/PP, htgf.f:1618-1622 exp-form) = bc_v2_height_growth!
# below (strict-oracle test: test/integration/test_bcv2sei.jl).
# =============================================================================

# htgf.f:1656-1659 (V2 and V3): SIZE CAP — HT+HTG above SIZCAP(ISPC,4) (999 ft unless SIZECAP) ⇒ HTG = SIZCAP−HT, at least
# 0.1. MEASURED FVSbc_up KAM-SBSmm/03 after NEL-ICHmw2/01 (the carried ICH DG slopes): 2040 FD/OC records cap at 304.4952 m.
@inline function _bc_htg_sizcap!(s::StandState, i::Int, sp::Int)
    t = s.trees; cap = s.control.sp_size_cap[sp, 4]
    if t.height[i] + t.ht_growth[i] > cap
        t.ht_growth[i] = cap - t.height[i]
        t.ht_growth[i] < 0.1f0 && (t.ht_growth[i] = 0.1f0)
    end
    return nothing
end

"""height_growth!(s, ::BritishColumbia; scale) — per-tree periodic height increment → trees.ht_growth (V3)."""
function height_growth!(s::StandState, ::BritishColumbia; scale::Float32 = 1.0f0)
    p, t, ctl = s.plot, s.trees, s.control
    zone, series = bc_stand_zone(s)
    bc_lv2atv(zone) && return bc_v2_height_growth!(s; scale = scale)   # V2 (ESSF/MS/PP): exp-form HTG
    cur_year = current_cycle_year(s)
    nsp = nspecies(BritishColumbia())
    ip = zeros(Int, nsp)
    @inbounds for sp in 1:nsp
        ip[sp] = bc_resolve_lthg(sp, series, zone)
    end
    D = dbg(s, "HTGF"); ord = dbg_ord(s, D)
    @inbounds for k in 1:t.n
        i = D ? Int(ord[k]) : k
        t.ht_growth[i] = 0f0
        t.tpa[i] <= 0f0 && continue
        sp = Int(t.species[i])
        (sp < 1 || sp > nsp) && continue
        d = t.dbh[i]; hti = t.height[i]
        if ip[sp] >= 1 && d > 0f0 && hti > 0f0                   # V3HTG = 0 for LTH%FIT false (htgf.f:2094-2095)
            dg = t.diam_growth[i]
            mlt = ctl.htg_cor2_on && ctl.htg_cor2[sp] > 0f0 ? ctl.htg_cor2[sp] : 1f0    # LTH%MLT = HCOR2 (htgf.f:1809)
            v3  = bc_v3_htg(sp, ip[sp], hti, d, dg; mlt = mlt)
            xht = active_multiplier(ctl, :htg, sp, cur_year)         # XHMULT (HTGMULT keyword)
            y = scale * xht; y = y * mis_hg_mult(s, i)               # htgf.f:1612-1617 Y=SCALE*XHT; Y=Y*MISHGF(I,ISPC)
            t.ht_growth[i] = v3 * y                                  # htgf.f:1630 HTG(I)=V3HTG(...)*Y
        end
        if D                                                     # htgf.f:1647: HTCON, H2COF and HDGCOF belong to V2, here what the last V2 stand left; CON is not set (stack)
            m = dbg_statics(s); g(k) = get(m, k, 0f0)
            rpt(s, _F_HTGF_9000, t.ht_growth[i], 1.0744f0, g(Symbol(:htgf_htcon, sp)), g(:htgf_h2cof), d, t.dg_prev[i], BC_HTG_HGLH,
                hti + t.ht_growth[i], g(:htgf_hdgcof), i, sp)
            dbg_mark(s, i)
        end
        _bc_htg_sizcap!(s, i, sp)
    end
    return s
end

# --- V2 (LV2ATV) height growth (htgf.f:1618-1622) — exp-form: HTG = (exp(CON + HDGCOF·ln(DG)) + BIAS)·Y. ---
# CON = HTCON(sp) + H2COF·HTI² + HGLD(sp)·ln(D) + HGLH·ln(HTI); HTCON(sp) = HGHC(IHT) + HGSC(sp) [+ln(HCOR2)].
# IHT = htgf.f's OWN 1-D MAPHAB(ITYPE) [ITYPE=4 → IHT=2]; H2COF/HDGCOF/HGHC indexed by IHT (habitat class 1-8).
# Y = SCALE·XHMULT·MISHGF (SCALE=FINT/YR, YR=10; MISHGF=1 for BC). Imperial (HTI/HTG in ft). Coeffs = htgf.f DATA.
const BC_HTG_MAPHAB = Int[1,1,2,2,2,2,2,2,2,3,3,4,5,6,7,7,7,7,4,4,1,4,4,8,8,8,1,1,1,1]  # MAPHAB(ITYPE)→IHT
const BC_HGHC  = Float32[2.03035,1.72222,1.19728,1.81759,2.14781,1.76998,2.21104,1.74090]  # HGHC(IHT)
const BC_HGLDD = Float32[0.62144,1.02372,0.85493,0.75756,0.46238,0.49643,0.37042,0.34003]  # HDGCOF(IHT)
const BC_HGH2  = Float32[-13.358f-5,-3.809f-5,-3.715f-5,-2.607f-5,-5.200f-5,-1.605f-5,-3.631f-5,-4.460f-5]  # H2COF(IHT)
const BC_HGSC  = Float32[-.5342,.1433,.1641,-.6458,-.6959,-.9941,-.6004,.2089,-.5478,.7316,-.9941,-.9941,-.9941,.1641,-.9941]
const BC_HGLD  = Float32[-.04935,-.3899,-.4574,-.09775,-.1555,-.1219,-.2454,-.5720,-.1997,-.5657,-.1219,-.1219,-.1219,-.4574,-.1219]
const BC_HTG_BIAS = 0.4809f0
const BC_HTG_HGLH = 0.23315f0

"""BC V2 height growth (htgf.f LV2ATV) — exp(CON + HDGCOF·ln(DG)) + BIAS, scaled by Y. Imperial ft."""
function bc_v2_height_growth!(s::StandState; scale::Float32 = 1.0f0)
    t, ctl = s.trees, s.control
    cur_year = current_cycle_year(s)
    iht = BC_HTG_MAPHAB[bc_v2_bec!(s).bc_itype]               # htgf.f:1710 htgf's own MAPHAB(ITYPE) (BECSET ITYPE)
    hghch = BC_HGHC[iht]; h2cof = BC_HGH2[iht]; hdgcof = BC_HGLDD[iht]
    nsp = nspecies(BritishColumbia())
    htcon = zeros(Float32, nsp)
    @inbounds for sp in 1:nsp
        htcon[sp] = hghch + BC_HGSC[sp]
        ctl.htg_cor2_on && ctl.htg_cor2[sp] > 0f0 && (htcon[sp] += flog(ctl.htg_cor2[sp]))   # LHCOR2 calib (htgf.f:1800)
    end
    D = dbg(s, "HTGF"); ord = dbg_ord(s, D)
    if dbg_any(s)
        m = dbg_statics(s); m[:htgf_h2cof] = h2cof; m[:htgf_hdgcof] = hdgcof
        for sp in 1:nsp; m[Symbol(:htgf_htcon, sp)] = htcon[sp]; end
    end
    @inbounds for k in 1:t.n
        i = D ? Int(ord[k]) : k
        t.ht_growth[i] = 0f0
        t.tpa[i] <= 0f0 && continue
        sp = Int(t.species[i]); d = t.dbh[i]; hti = t.height[i]
        (d <= 0f0 || hti <= 0f0) && continue
        dg = t.diam_growth[i]
        con = htcon[sp] + h2cof*hti*hti + BC_HGLD[sp]*flog(d) + BC_HTG_HGLH*flog(hti)
        hexp = dg > 0f0 ? fexp(con + hdgcof*flog(dg)) : 0f0     # DG>0 (ln); DG≤0 ⇒ exp term 0 (ln→-Inf)
        xht = active_multiplier(ctl, :htg, sp, cur_year)      # XHMULT
        y = scale * xht; y = y * mis_hg_mult(s, i)            # htgf.f:1612-1617 Y=SCALE*XHT; Y=Y*MISHGF(I,ISPC)
        t.ht_growth[i] = (hexp + BC_HTG_BIAS) * y             # htgf.f:1622 HTG(I)=(EXP(...)+BIAS)*Y
        if D
            dbg_statics(s)[:htgf_con] = con; g = t.ht_growth[i]
            rpt(s, _F_HTGF_9000, g, con, htcon[sp], h2cof, d, t.dg_prev[i], BC_HTG_HGLH, hti + g, hdgcof, i, sp); dbg_mark(s, i)
        end
        _bc_htg_sizcap!(s, i, sp)
    end
    return s
end
