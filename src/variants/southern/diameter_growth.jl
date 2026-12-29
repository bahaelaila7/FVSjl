# =============================================================================
# diameter_growth.jl — Southern diameter-growth model (DGF + DGCONS)
#
# Ported from: sn/dgf.f.
#
# `dgcons!` builds the per-species site constant DGCON from site index, slope,
# aspect and the ecological-unit (PCOM) physiographic terms. `dgf!` then evaluates
# ln(DDS) (change in squared inside-bark diameter) for every tree into the scratch
# column `wk2`. The stochastic driver (DGDRIV: calibration + serial correlation)
# turns ln(DDS) into per-tree DG and is ported separately.
#
# Coefficient tables live in dgf_coefficients.jl. The species loop is flattened to
# a single per-tree pass (the Fortran species-chain ordering doesn't affect the
# per-tree value).
# =============================================================================

# Per-species GST-calibration BKPT floor (dgdriv.f "FIRST LOOP TO FIND MINIMUM AND MAXIMUM DBH FOR GSTS").
# These encode each variant's HARDCODED CASE floor (small hardwoods → 1.0, else 3.0) — NOT BREAK(ISPC)
# (that's UT/CR, which carry 99 for woodland). Length = variant MAXSP (19). See calibrate_diameter_growth!.
#   CI (ci/dgdriv.f:466-472): CASE(17=CW,19=OH) → 1.0 ; DEFAULT 3.0.
const CI_GST_BKPT = Float32[3,3,3,3,3,3,3,3,3,3,3,3,3,3,3,3,1,3,1]
#   EM (em/dgdriv.f:446-448): ISPC∈{11=GA,13=CW,14=BA,15=PW,16=NC,19=OH} → 1.0 ; else 3.0.
const EM_GST_BKPT = Float32[3,3,3,3,3,3,3,3,3,3,1,3,1,1,1,1,3,3,1]
#   IE (ie/dgdriv.f:436-437): ISPC∈{19=CO,22=OH} → 1.0 ; else 3.0.
const IE_GST_BKPT = Float32[3,3,3,3,3,3,3,3,3,3,3,3,3,3,3,3,3,3,1,3,3,1,3]

"SVAR of dgdriv.f:562. Equal residuals leave only rounding, which can be negative: live then stops in SQRT (SIGFPE); here the variance is 0."
_dg_svar(devsq::Float32, dev::Float32, fn::Float32) = max(devsq - dev^2 / fn, 0f0)

# Forest-type group of IFORTP → which categorical coefficient applies (dgf.f:453).
function _dgf_forest_group(ifortp::Integer)
    ifortp == 701 || ifortp == 801 || ifortp == 805 ? :nohd :
    ifortp in (104,105,121,124) ? :sfhp :
    ifortp in (141,142,161,162,163,164,166) ? :ylpn :
    ifortp in (165,403,404,405,406,407,409) ? :okpn :
    ifortp in (501,502,503,504,505,510,514,515) ? :upok :
    ifortp in (168,508,601,602,605,606,607,608,702,703,704,705,706,708) ? :lohd :
    ifortp in (103,167,181,401,402,506,507,511,512,513,519,520,802,803,807,809) ? :uphd :
    :none
end

# Parse the SN ecological-unit code (PCOM) → physiographic flag symbol (dgf.f:567).
function _dgf_phys_group(pcom::AbstractString)
    s   = rpad(pcom, 5)
    ch1 = s[1]; c234 = s[1:3]; c45 = s[4:5]; c4 = s[4]; c5 = s[5]
    if ch1 == 'M'
        s[2:4] == "221" && return :pm221
        s[2:4] in ("222","223") && return :pm222
        s[2:4] == "231" && return :pm231
        return :none
    end
    if c234 == "221"
        c45 in ("DD","DE") && return :s231t
        c45 in ("EJ","EG","EN") && return :p222
        return :p221
    elseif c234 in ("222","223")
        return :p222
    elseif c234 == "231"
        c4 in ('A','C','D','I') && return :s231t
        c4 in ('B','E','F','G') && return :s231l
        if c4 == 'H'
            c5 in ('A','B','C') && return :s231l
            c5 in ('D','E','F') && return :p222
            c5 in ('H','I') && return :p232
        end
        return :none
    elseif c234 == "232"
        return c45 == "FF" ? :p234 : :p232
    elseif c234 == "234"
        return :p234
    elseif c234 == "251"
        return :p255
    elseif c234 == "255"
        return c45 == "CH" ? :s231l : :p255
    elseif c234 == "411"
        return :p411
    end
    return :none
end

"""
    dgcons!(state)

Load the site-dependent DG constant `calib.dg_const[sp]` and `calib.atten[sp]`
(DGCONS, dgf.f:564). Call once per stand after site variables are known.
"""
# physiographic group symbol → its CSV coefficient-column name.
const _DG_PHYS_COL = Dict(
    :pm221 => :dg_phys_pm221, :pm222 => :dg_phys_pm222, :pm231 => :dg_phys_pm231,
    :p221  => :dg_phys_p221,  :p222  => :dg_phys_p222,  :s231t => :dg_phys_s231t,
    :s231l => :dg_phys_s231l, :p232  => :dg_phys_p232,  :p234  => :dg_phys_p234,
    :p255  => :dg_phys_p255,  :p411  => :dg_phys_p411)

const _DG_PHYS_ORD = (:pm221, :pm222, :pm231, :p221, :p222, :s231t, :s231l, :p232, :p234, :p255, :p411)      # D1-D11 of dgf.f:1147-1157

# forest-type group symbol → its CSV coefficient-column name.
const _DG_FORTYPE_COL = Dict(
    :lohd => :dg_fortype_lowland_hw, :nohd => :dg_fortype_nonoak_hw,
    :okpn => :dg_fortype_oak_pine,   :sfhp => :dg_fortype_softwd_hp,
    :uphd => :dg_fortype_upland_hw,  :upok => :dg_fortype_upland_oak,
    :ylpn => :dg_fortype_yellow_pine)

function dgcons!(s::StandState)
    p, c, sd = s.plot, s.calib, s.coef.species
    prior_obs_count = sd[:dg_prior_obs_count]
    site_coef = sd[:dg_site_index]
    slope_tan = sd[:dg_slope_tan]; slope_cos = sd[:dg_slope_cos_aspect]; slope_sin = sd[:dg_slope_sin_aspect]
    phys = _dgf_phys_group(s.plot.eco_unit)
    phys_coef = haskey(_DG_PHYS_COL, phys) ? sd[_DG_PHYS_COL[phys]] : nothing
    cosa = fcos(p.aspect); sina = fsin(p.aspect)
    bark_a0 = sd[:bark_intercept]; bark_b0 = sd[:bark_slope]
    if dbg(s, "DGF")                                          # dgf.f:1158
        for sp in 1:nspecies(s.variant)
            rpt(s, "(' EUT ,D1,D2,D3,D4,D5,D6,D7,D8,D9,D10,D11 =',/,15F7.3)", (sd[_DG_PHYS_COL[g]][sp] * (g === phys ? 1f0 : 0f0) for g in _DG_PHYS_ORD)...)
        end
    end
    @inbounds for sp in 1:MAXSP
        c.atten[sp] = prior_obs_count[sp]
        base = site_coef[sp] * p.sp_site_index[sp] +
               slope_tan[sp] * p.slope +
               slope_cos[sp] * p.slope * cosa +
               slope_sin[sp] * p.slope * sina
        phys_coef === nothing || (base += phys_coef[sp])
        c.dg_const[sp] = base
        c.bark_a[sp] = bark_a0[sp]; c.bark_b[sp] = bark_b0[sp]   # per-stand bark copy
    end
    # Fort Bragg (IFOR==20, dgf.f:636 / bratio.f:106): override the DG attenuation
    # count for longleaf/loblolly and the special bark equations (sp 5,6,8,11,13).
    if p.forest_idx == 20
        c.atten[8] = 2056f0; c.atten[13] = 689f0
        c.bark_a[5]  = 0.1713f0;  c.bark_b[5]  = 0.87459f0
        c.bark_a[6]  = -0.26207f0; c.bark_b[6] = 0.87347f0
        c.bark_a[8]  = -0.43439f0; c.bark_b[8] = 0.91382f0
        c.bark_a[11] = -0.62033f0; c.bark_b[11]= 0.91645f0
        c.bark_a[13] = -0.4671f0;  c.bark_b[13]= 0.90198f0
    end
    # READCORD (dgf.f:1168): add ln(COR2) to DGCON before the LSTART calibration (READCORH: `htcons!`, htgf.f:332). Default off (terms = 1 ⇒ ln 1 = 0, no-op); guarded > 0 like Fortran.
    ctl = s.control
    if ctl.dg_cor2_on
        @inbounds for sp in 1:MAXSP
            ctl.dg_cor2[sp] > 0f0 && (c.dg_const[sp] += flog(ctl.dg_cor2[sp]))
        end
    end
    return s
end

"""
    dgf!(state)

Evaluate ln(DDS) for every tree into `scratch.wk[2, i]` (DGF, dgf.f:436), using
the current diameters. `cor` is the per-species calibration correction (0 until
calibration runs). Requires `dgcons!` and AVH/BA already set.
"""
function dgf!(s::StandState, ::Southern)
    p, t, c, sd = s.plot, s.trees, s.calib, s.coef.species
    wk2 = view(s.scratch.wk, 2, :)
    intercept = sd[:dg_intercept]; ln_dbh = sd[:dg_ln_dbh]; dbh_sq = sd[:dg_dbh_squared]
    ln_crown = sd[:dg_ln_crown_pct]; rel_ht = sd[:dg_relative_height]
    stand_ba_c = sd[:dg_stand_basal_area]; point_bal = sd[:dg_point_bal]; planted = sd[:dg_planted]
    ftgrp = _dgf_forest_group(p.forest_type)
    ft_coef = haskey(_DG_FORTYPE_COL, ftgrp) ? sd[_DG_FORTYPE_COL[ftgrp]] : nothing
    kplant = p.managed > 0 ? 1f0 : 0f0
    avh = p.avg_height
    D = dbg(s, "DGF"); ord = dbg_ord(s, D); ns = nspecies(s.variant)
    if D                                                      # dgf.f:155-161
        isct = s.control.sp_count_tab
        rpt(s, "(' ENTERING SUBROUTINE DGF  CYCLE =',I5,10I5)", dbg_icyc(s), isct[22, 1], isct[33, 1], isct[90, 1])
        rptl(s, "IN DGF,HTCON=", view(c.htg_cor, 1:ns), "ELEV=", p.elevation, "RELDEN=", p.relative_density, " MANAGD= ", p.managed)
    end
    @inbounds for k in 1:t.n
        i = D ? Int(ord[k]) : k
        d = t.dbh[i]
        d <= 0f0 && continue
        sp = t.species[i]
        conspp = c.dg_const[sp] + c.dg_cor[sp]

        relht = 0f0
        if avh > 0f0
            relht = t.height[i] / avh
            relht > 1.5f0 && (relht = 1.5f0)
        end
        ba_v  = p.basal_area <= 0f0 ? 25f0 : p.basal_area
        icr_i = t.crown_pct[i] <= 0 ? 25 : t.crown_pct[i]
        # DGF competition term: pbal = (point BA)·(1 − PCT/100), where PCT is the
        # CROWN-modeled crown ratio (crown_ratio, set by crown_ratio!). pba=PTBAA.
        bal   = (1f0 - t.crown_ratio[i] / 100f0) * ba_v
        pba   = s.density.point_ba[t.plot_id[i]]
        pba <= 0f0 && (pba = ba_v)
        pbal  = pba * (1f0 - t.crown_ratio[i] / 100f0)
        pbal <= 0f0 && (pbal = bal)

        # dgf.f:290-296 ALOG(D) / ALOG(FLOAT(ICR)) are glibc logf (flog). Julia's native Float32 `log` differs from
        # logf on ~0.26% of inputs (1 ULP): mortmsb.key live FVSsn cycle 14 record 131 D=21.675255 — every DGF input
        # bit-identical, log 3.0761712 vs logf 3.0761714 ⇒ DDS 3.948637 vs live 3.9486375 ⇒ DBH drift from then on.
        dds = conspp + intercept[sp] +
              ln_dbh[sp]     * flog(d) +
              dbh_sq[sp]     * d * d +
              ln_crown[sp]   * flog(Float32(icr_i)) +
              rel_ht[sp]     * relht +
              stand_ba_c[sp] * ba_v +
              point_bal[sp]  * pbal +
              (ft_coef === nothing ? 0f0 : ft_coef[sp]) +
              planted[sp]    * kplant
        D && _dbg_sn_dgf_terms!(s, i, Int(sp), d, conspp, icr_i, relht, ba_v, pbal, ftgrp, kplant)

        # Fort Bragg (IFOR==20, dgf.f:515-537): special longleaf(8)/loblolly(13)
        # diameter-growth equations replace the standard DDS. dg5 is the inside-bark
        # DG; dds = ln(dg5·(2·d_ib + dg5)) re-encodes it for the sqrt growth formula.
        if p.forest_idx == 20 && (sp == 8 || sp == 13)
            bark = bark_ratio(c.bark_a, c.bark_b, sp, d)
            dib  = d * bark
            site = p.sp_site_index[sp]
            pctf = Float32(t.crown_ratio[i])              # PCT (BA percentile)
            cr   = Float32(icr_i) / 100f0
            dg5 = sp == 8 ?
                dib * (-0.4553f0 * (0.09737f0 - fexp(-0.2428f0 * d)) + 0.05574f0 * cr -
                       0.0002965f0 * ba_v - 0.00002481f0 * pba -
                       0.001192f0 * fpow(pctf / 100f0, -0.9663f0) +
                       0.0010110f0 * site - 0.007711f0 * relht) :
                dib * (-0.3428f0 * (-0.1741f0 - fexp(-0.1328f0 * d)) + 0.1145f0 * cr -
                       0.0001682f0 * ba_v - 0.00003978f0 * pba -
                       0.159400f0 * fpow(pctf / 100f0, -0.1299f0) +
                       0.0006204f0 * site + 0.02474f0 * relht)
            dg5 < 0.01f0 && (dg5 = 0.01f0)
            dds = flog(dg5 * (2f0 * dib + dg5))          # dgf.f:361 ALOG/EXP/** = glibc logf/expf/powf
            D && rpt(s, "(' ISPC,I,D,H,BARK,ICR,BA,PBA,PCT,SI,','RELHT,DG5,DDS= ',/,2I5,2F8.2,F8.5,I5,6F10.4,F10.6)", sp, i, d, t.height[i],
                     bark, icr_i, ba_v, pba, t.crown_ratio[i], site, relht, dg5, dds)
        end

        dds < -9.21f0 && (dds = -9.21f0)
        wk2[i] = dds
        if D                                                  # :375-377
            rpt(s, "(' IN DGF, I=',I4,',  ISPC=',I3,',  DDS=',F7.4)", i, sp, dds)
            rptl(s, " IN DGF, DG= ", dbg_dg50(s))
        end
    end
    D && rpt(s, "(' LEAVING SUBROUTINE DGF  CYCLE =',I5)", dbg_icyc(s))
    return s
end

# sn/dgf.f:274-277, :312, :340 for one tree: the terms of DDS
function _dbg_sn_dgf_terms!(s, i::Int, sp::Int, d::Float32, conspp::Float32, icr, relht::Float32, ba::Float32, pbal::Float32, ftgrp::Symbol, kplant::Float32)
    p, sd = s.plot, s.coef.species
    rptl(s, "IN DGF,D=", d, "RELDEN=", p.relative_density, " SI= ", p.sp_site_index[sp], " ISIO= ", sd[:dg_site_index][sp])
    rptl(s, "IN DGF1,BA=", ba, "ICR=", icr, "SLOPE=", p.slope, " ASPECT=", p.aspect)
    rpt(s, "(' IN DGF ,D1,D2,D3,D4,D5,D6,D7,D8,D9,D10,D11=',/,15F7.3)", conspp + sd[:dg_intercept][sp], sd[:dg_ln_dbh][sp] * flog(d),
        sd[:dg_dbh_squared][sp] * d * d, sd[:dg_ln_crown_pct][sp] * flog(Float32(icr)), sd[:dg_relative_height][sp] * relht,
        sd[:dg_site_index][sp] * p.sp_site_index[sp], sd[:dg_stand_basal_area][sp] * ba, sd[:dg_point_bal][sp] * pbal, sd[:dg_slope_tan][sp] * p.slope,
        sd[:dg_slope_cos_aspect][sp] * p.slope * fcos(p.aspect), sd[:dg_slope_sin_aspect][sp] * p.slope * fsin(p.aspect))
    rpt(s, "(' FOREST TYPE D1,D2,D3,D4,D5,D6,D7, D8 =',/,15F7.3)",
        (sd[_DG_FORTYPE_COL[g]][sp] * (g === ftgrp ? 1f0 : 0f0) for g in (:lohd, :nohd, :okpn, :sfhp, :uphd, :upok, :ylpn))..., sd[:dg_planted][sp] * kplant)
    return
end

"Empirical-Bayes prior variance for DG calibration (dgdriv.f PSIGSQ) — SN (90*0.089827273) and AK (23*0.089827273)."
const DG_PSIGSQ = 0.089827273f0

# ws/dgdriv.f, so/dgdriv.f, ec/dgdriv.f DATA PSIGSQ (per species; read from the compiled buildDir sources).
const WS_PSIGSQ = Float32[0.0586, 0.1556, 0.0970, 0.0858, 0.1433, 0.0970, 0.0970, 0.0636, 0.0898, 0.0898,
    0.0586, 0.0898, 0.0970, 0.0898, 0.0898, 0.0898, 0.0898, 0.0636, 0.0898, 0.0898, 0.07, 0.1556, 0.0858,
    0.0586, 0.0898, 0.0898, 0.0898, 0.0636, 0.0636, 0.0636, 0.0636, 0.0636, 0.0636, 0.0858, 0.0858, 0.0858,
    0.0858, 0.0858, 0.0858, 0.0636, 0.0898, 0.0408, 0.0636]
const SO_PSIGSQ = Float32[0.0408, 0.0586, 0.1556, 0.0970, 0.0858, 0.1433, 0.0636, 0.0970, 0.0898, 0.0636,
    0.0858, 0.0970, 0.0970, 0.0970, 0.0898, 0.0408, 0.0586, 0.0858, 0.0898, 0.0898, 0.0898, 0.0898, 0.0898,
    0.1433, 0.0898, 0.0898, 0.0898, 0.0898, 0.0898, 0.0898, 0.0898, 0.1556, 0.0898]
const EC_PSIGSQ = Float32[0.0408, 0.0586, 0.1556, 0.0970, 0.0858, 0.1433, 0.0636, 0.0970, 0.0970, 0.0636,
    0.0898, 0.0858, 0.0898, 0.0898, 0.0898, 0.1433, 0.0898, 0.0898, 0.0898, 0.0898, 0.0898, 0.0898, 0.0898,
    0.0898, 0.0898, 0.0898, 0.0898, 0.0898, 0.0898, 0.0898, 0.0858, 0.0898]

"""dgdriv.f PSIGSQ(ISPC) per variant. Every variant's own DATA statement, verified against the compiled buildDir
sources (2026-09-26). SO/WS/EC used to fall through to SN's 0.089827273, and CS/LS/ON/CA/WC/PN/OC to it
as well where their DATA is exactly 0.0898 — measured on SO WF: WC 0.5701 vs live 0.5783 ⇒ COR −0.06213 vs
live −0.06303 ⇒ a one-signed ~0.1% WF DG drift from the first cycle."""
dg_psigsq(::AbstractVariant, sp::Int) = DG_PSIGSQ                                   # SN, AK
# (per-variant methods live in src/variants/psigsq.jl, included after every variant type is defined)

"""
    calibrate_diameter_growth!(state; scale=1f0)

DGDRIV calibration pass (LSTART, dgdriv.f:150). For each species with enough
measured diameter growth, regress the DGF residuals to get the large-tree
calibration `calib.dg_cor` (COR, empirical-Bayes shrunk) and the attenuation goal
`calib.dg_cor_goal` (WCI). Also seeds the per-tree serial-correlation residual
`trees.old_random` (OLDRN) — measured trees get their residual, calibrated species
fill the rest by regression, and uncalibrated species draw from BACHLO — and the
per-species `calib.vardg` (VARDG). Consumes the RNG, so trees are walked in FVS's
species-sorted order. `scale = YR/FINT` (1 for snt01). Run before `diameter_growth!`.
"""
# GROWTH IDG/IHTG=1/3 (sn/cratet.f:169-180): the input DG/HTG field is a PAST (code 1) or CURRENT
# (code 3) DBH/HT measurement, not the growth increment. Convert it to the increment
# `DG = Q·(DBH − field)` with Q=+1 for code 1 (field = past, current in DBH) and Q=−1 for code 3
# (field = current, past in DBH). A field ≤0 is a MISSING measurement → −1 sentinel (every measured-
# DG consumer filters `≤0`, so the tree falls back to the stand-average backdating); the sentinel is
# essential — without it field=0 would yield the bogus increment DBH−0 = DBH. The diameter
# increment here is OUTSIDE-bark (matching cratet feeding DENSE); the outside→inside BRATIO bark
# correction is applied later, in `calibrate_diameter_growth!` (dgdriv.f:330-333). Height has no
# bark, so the HTG increment is final. Gated: a no-op for the default IDG/IHTG=0.
function _convert_dg_input!(s::StandState)     # cratet.f DO 230: IDG 1/3, past / future DBH ⇒ increment, missing ⇒ −1
    t = s.trees; idg = s.control.growth_idg
    (idg == 1 || idg == 3) || return s
    q = idg == 1 ? 1f0 : -1f0
    @inbounds for i in 1:t.n
        f = t.diam_growth[i]
        t.diam_growth[i] = f <= 0f0 ? -1f0 : q * (t.dbh[i] - f)
    end
    return s
end
"PDBH and PHT (intree.f:528-537): the diameter and the height of the earlier measurement as they were read, for FVSSTAND."
function save_growth_input!(s::StandState)
    t = s.trees; idg = s.control.growth_idg; ihtg = s.control.growth_ihtg
    @inbounds for i in 1:t.n
        (idg == 1 || idg == 3) && (t.prev_dbh[i] = t.diam_growth[i])
        (ihtg == 1 || ihtg == 3) && (t.prev_ht[i] = ihtg == 3 && t.height[i] == 0f0 ? 0f0 : t.ht_growth[i])
    end
    return
end
function apply_growth_input_types!(s::StandState)
    t = s.trees
    _convert_dg_input!(s)
    ihtg = s.control.growth_ihtg
    if ihtg == 1 || ihtg == 3
        q = ihtg == 1 ? 1f0 : -1f0
        # cratet.f (every variant, e.g. tt/cratet.f:704-708): IF(HTG(I).LE.0.) GOTO 233 — a missing past height is
        # LEFT AS IS (0), unlike DG's −1 marker (tt/cratet.f:236); a converted record with HT≤0 gets HTG=0. The −1 here
        # leaked into every H=HT−HTG backdating, e.g. REGENT's stale-H POTHTG for the next UTVAR species
        # (FIA TT 1856015162290487: live H 11.0 / POTHTG 2.725 vs jl 12.0 / 2.6145 ⇒ BI CON 1.5053 vs 1.5534).
        # The LSTART CROWN (cratet.f ~:520, every variant) runs BEFORE this conversion (~:583) and reads the as-read
        # field (cr/crown.f:159 HF = H + HTG(I)); keep it for crown_init_lstart_dead_inclusive!. MEASURED FVScr_up
        # 1928738519290487 (IHTG 1): record 6 (OH D 5.7, HT 26, HTG 25) GEMCR HF 51.0 ⇒ ICR 40; jl HF 27 ⇒ 46.
        s.calib.cratet_htg_in = t.ht_growth[1:t.n]
        @inbounds for i in 1:t.n
            f = t.ht_growth[i]
            f <= 0f0 && continue
            t.ht_growth[i] = t.height[i] <= 0f0 ? 0f0 : q * (t.height[i] - f)
        end
    end
    return
end

# LBKDEN (cratet.f, every variant): `LBKDEN = IDG.LT.2`. With IDG 2 or 3 the calibration density stays on the current DBH,
# and the long-dead (IMC 9) keep theirs (dense.f:76-87 is skipped).
_lbkden(s::StandState) = s.control.growth_idg < 2

# Variants whose dgf.f runs SDICAL + per-point SDICLS on DBH(I) for a point-density PRD (AK, and the RW/GS equation).
_dgf_point_prd(v) = v isa SoutheastAlaska || v isa PacificNorthwest || v isa WestCascades || v isa CentralCalifornia ||
                    v isa WestSierra || v isa Klamath || v isa Olympic || v isa OregonCoast

# Backdate live diameters to the start of the measured-growth period, IN PLACE
# (DENSE/LBKDEN, dense.f:70-128). WK3 = sqrt(d²·r): for a measured-DG tree,
# r = 1−(2·d·gadj − gadj²)/d² (the past inside-bark dbh); unmeasured trees fall back to
# the stand-average BA-growth ratio BAGR. IDG-faithful (dense.f:100-127): exclude only
# MISSING growth (IDG=1/3 missing is already −1 → a genuine 0 is KEPT; IDG=0/2 keep
# input-0 as missing); bark-divide the increment for IDG∈{0,2,3}, SKIP for IDG==1
# (dense.f:101,122). Shared by calibrate_diameter_growth! and init_crown_ratios! so the
# crown's backdated CCF and the DG calibration read ONE backdating — as FVS runs one DENSE.
function _backdate_dbh!(s::StandState)
    _lbkden(s) || return s
    t = s.trees; n = t.n
    bark_a = s.calib.bark_a; bark_b = s.calib.bark_b
    idg = s.control.growth_idg
    _cr_bd = s.variant isa CentralRockies; _cr_bd_imod = _cr_bd ? Int(s.plot.model_type) : 0; sd = s.coef.species
    _tt_bd = s.variant isa Teton
    _bm_bd = s.variant isa BlueMountains   # BM bark = bm_bratio (POWER model DIB=BARK1·D^BARK2, not linear a+b·d)
    _bc_bd = s.variant isa BritishColumbia   # BC bark = bc_bratio (constant; shared bark_a/bark_b=0 ⇒ wrong 0.80 floor)
    _ci_bd = s.variant isa CentralIdaho      # CI bark = ci_bratio (POWER DIB=BARK1·D^BARK2) — MISSING branch left the
                                             # DENSE backdating on the linear default (0.9) ⇒ backdated BA 0.13% high
                                             # ⇒ COR fit vs wrong density ⇒ DG low ⇒ ~2% mortality over-kill.
    _ak_bd = s.variant isa SoutheastAlaska   # AK bark = ak_bratio (3-type: power/linear/power); shared bark_a/bark_b unset
    _wc_bd = s.variant isa WestCascades      # WC bark = wc_bratio (POWER a·Dᵇ, all imap=1) — shared linear floors 0.80,
                                             # corrupting the backdated dbh/density ⇒ wrong WF calibration COR (Δ0.098).
    _pn_bd = s.variant isa PacificNorthwest  # PN bark = wc_bratio (POWER, all imap=1) — same #140/CI class as WC
    _ec_bd = s.variant isa EastCascades      # EC bark = wc_bratio (per-species bark_imap POWER/linear) — same watchpoint
    _ca_bd = s.variant isa CentralCalifornia # CA bark = wc_bratio (per-species bark_imap) — same #140/EC class as WC/EC
    _so_bd = s.variant isa SouthCentralOregon # SO bark = so_bratio (so/bratio.f 3-path: CASE1 BARKB / juniper / BRDAT)
    _op_bd = s.variant isa Olympic            # OP bark = op_bratio (op/bratio.f 3-path) — same watchpoint class as WC (WF COR)
    _bk(sp, d, h) = variant_bratio(s, sp, Float32(d), Float32(h))   # dense.f:102/122 BRATIO(IS,D,HT(I)) — the variant BRATIO
                                             # (shared dispatch; HT only read by ON's metric H/D bark, inert elsewhere)
    # HT(I) as DENSE sees it: this DENSE runs ahead of the missing-height dub (canada/on/cratet.f:160 vs :338), so a missing
    # height is 0 in ON's H/D bark (MEASURED FVSon_up: MV with a missing height, backdated BA ⇒ ICR 22, dubbed height gave 23).
    ht = s.variant isa Ontario && length(s.calib.cratet_ht_in) >= n ? s.calib.cratet_ht_in : t.height
    ismiss = (idg == 1 || idg == 3) ? (g -> g < 0f0) : (g -> g <= 0f0)
    bagr = 0f0; nb = 0f0
    @inbounds for i in 1:n
        g = t.diam_growth[i]; ismiss(g) && continue
        d = t.dbh[i]
        gadj = idg == 1 ? g : g / _bk(t.species[i], d, ht[i])
        gadj > d && continue
        bagr += 1f0 - (2f0 * d * gadj - gadj * gadj) / (d * d); nb += 1f0
    end
    nb > 0f0 && (bagr /= nb)
    @inbounds for i in 1:n
        d = t.dbh[i]; g = t.diam_growth[i]; r = bagr
        if !ismiss(g)
            gadj = idg == 1 ? g : min(g / _bk(t.species[i], d, ht[i]), d)
            rr = 1f0 - (2f0 * d * gadj - gadj * gadj) / (d * d)
            rr > 0f0 && (r = rr)
        end
        r > 0f0 && (t.dbh[i] = sqrt(d * d * r))
    end
    return s
end

# regent.f label 60→80, identical in every variant's LSTART small-tree HEIGHT calibration (and canada/on/rgntsw.f):
#   IF(N.LT.NCALHT) GO TO 80 … CORNEW=SNY/SNX; ≤0 ⇒ 1E−4; HCOR=ALOG(CORNEW); outside [0.0821, 12.1825] ⇒ ERRGRO(.TRUE.,27)
#   (FVS27), CORNEW=1, HCOR=0;  80 CORTEM(IREFI)=CORNEW; NUMCAL(IREFI)=N  — then DBSCALIB(2) writes the FVS_CalibStats
#   'SM' rows (CORTEM≠1 or NUMCAL≥FNMIN). CORNEW is reset to 1 per species, so a species with trees but N<NCALHT
#   records CORTEM=1, NUMCAL=N. NCALHT is CALBSTAT field 3 (default 5, floor 3).
# LHTCAL (regent.f: IF(I1.EQ.0 .OR. .NOT. LHTCAL(ISPC)) skips the species): NOCALIB clears it with LDGCAL (initre.f:2298-2319).
_lhtcal(s::StandState, sp::Integer)::Bool = s.control.dg_calib_sp[sp]

"""
    sm_cal_skip!(s, sp, n) -> Bool

Record NUMCAL=N for the species' small-tree HTG calibration and return `true` when N < NCALHT (no calibration).
"""
@inline function sm_cal_skip!(s::StandState, sp::Integer, n::Integer)::Bool
    s.calib.cal_sm_n[sp] = Int32(n)
    s.calib.cal_sm_cortem[sp] = 1f0
    return n < s.control.cal_ncalht
end

"""
    sm_cal_trap!(s, sp, n, cornew) -> Float32

The regent.f FVS27 trap on a computed small-tree CORNEW (already floored at 1E−4): outside [0.0821, 12.1825] raises
ERRGRO 27 and resets CORNEW to 1. Records CORTEM/NUMCAL for the 'SM' CalibStats row; HCOR = flog(returned CORNEW).
"""
@inline function sm_cal_trap!(s::StandState, sp::Integer, n::Integer, cornew::Float32)::Float32
    if cornew < 0.0821f0 || cornew > 12.1825f0
        errgro!(s, 27); mr_calibration_note!(s, :htg, sp, cornew)
        cornew = 1f0
    end
    s.calib.cal_sm_n[sp] = Int32(n)
    s.calib.cal_sm_cortem[sp] = cornew
    return cornew
end

function calibrate_diameter_growth!(s::StandState; scale::Float32 = 1f0, fnmin::Float32 = s.control.cal_fnmin)
    t, c = s.trees, s.calib
    t.n > 0 && calbstat_head!(s)
    sd = s.coef.species
    bark_a = s.calib.bark_a; bark_b = s.calib.bark_b
    sigmar = s.variant isa Olympic ? OP_DG_SIGMAR :   # OP SIGMAR (op/blkdat.f); OP CSV has no dg_resid_sd column
             s.variant isa Ontario ? ON_DG_SIGMAR :     # ON SIGMAR (canada/on/blkdat.f:268)
             s.variant isa OregonCoast ? OC_DG_SIGMAR : # OC SIGMAR (oc/blkdat.f:233-242)
             s.variant isa CentralRockies ? cr_sigmar(Int(s.plot.model_type)) : sd[:dg_resid_sd]   # cr/sitset.f by IMODTY
    _op_cal = s.variant isa Olympic           # OP bark = op_bratio (op/bratio.f) — same watchpoint class as WC (WF COR)
    _cr_cal = s.variant isa CentralRockies; _cr_cal_imod = _cr_cal ? Int(s.plot.model_type) : 0
    _tt_cal = s.variant isa Teton   # TT bark = tt_bratio (PP sp10 IMAP=4 power model, not linear a+b·d)
    _bm_cal = s.variant isa BlueMountains   # BM bark = bm_bratio (POWER model)
    _em_cal = s.variant isa EasternMontana  # EM GST floor = per-species 1.0/3.0 (em/dgdriv.f:446-448)
    _bc_cal = s.variant isa BritishColumbia   # BC bark = bc_bratio (constant BARK1; shared bark_a/bark_b are 0 → 0.80 floor)
    _ci_cal = s.variant isa CentralIdaho      # CI bark = ci_bratio (POWER) — same missing-branch class as _backdate_dbh!
    _ak_cal = s.variant isa SoutheastAlaska   # AK bark = ak_bratio (3-type); shared bark_a/bark_b unset ⇒ 0.80 floor otherwise
    _wc_cal = s.variant isa WestCascades      # WC bark = wc_bratio (POWER, all imap=1) — shared linear floors 0.80 ⇒ wrong COR
    _pn_cal = s.variant isa PacificNorthwest  # PN bark = wc_bratio (POWER) — apply the WC watchpoint from the start
    _ec_cal = s.variant isa EastCascades      # EC bark = wc_bratio (per-species bark_imap) — WC watchpoint from the start
    _ca_cal = s.variant isa CentralCalifornia # CA bark = wc_bratio (per-species bark_imap) — same #140/EC class (WF COR fix)
    _so_cal = s.variant isa SouthCentralOregon # SO bark = so_bratio (so/bratio.f 3-path)
    isct = s.control.sp_count_tab; ind1 = s.scratch.idx1
    species_sort!(s)

    # Backdate diameters to the start of the measured-growth period (DENSE/LBKDEN,
    # dense.f:70-86): WK3 = sqrt(d²·r). For a tree with measured DG, r=(d−DG/bark)²/d²
    # (so WK3 = past inside-bark-adjusted dbh); unmeasured trees use the stand-average
    # ratio bagr. The calibration DGF predicts from this PAST stand state (past dbh +
    # past BA/PCT/point_ba), EXCEPT the AVHT40 top height (AVH), which stays at the
    # CURRENT stand value — see the dgf! call below.
    saved_dbh = Float32[t.dbh[i] for i in 1:t.n]
    s.variant isa _FINDAG_FIRST && (k0 = dbg_sec!(s, :ages); dbg_findag_all!(s, "CRATET", saved_dbh); dbg_sec!(s, k0))
    # CS/LS: the CRATET-DENSE COMMON BA must be taken BEFORE the IDG=1/3 outside→inside-bark conversion of t.diam_growth below
    # (dense.f backdates with the RAW measured increment ÷ BRATIO), exactly like the init-crown `_cs/_ls_init_crowns!` call.
    bd_ba_cratet = (s.variant isa CentralStates || s.variant isa LakeStates) ? eastern_cratet_ba(s) : 0f0
    _ut_cal = s.variant isa Utah              # #199: UT regent mode-40 small-tree HEIGHT calibration (ut/regent.f:589-766)
    _tt_bd_ba = 0f0; _tt_bd_ccf = 0f0; _tt_bd_pccf = Float32[]   # TT REGCAL stand values (backdated DENSE)
    _bc_bd_ba = 0f0; _bc_bd_relden = 0f0; _bc_bd_pct = Float32[]   # BC: BACKDATED BA/RELDEN/percentile for V2 small-tree HCOR calib (regent.f REGCAL uses the backdated stand)
    # {sn,ne,cs,ls}/cratet.f:529-546 `CALL AVHT40` immediately before the LSTART `CALL DGDRIV`: AVH = the 40-TPA top height walked
    # over CRATET's IND (cratet.f:155-157 `IND=IND1; RDPSRT(.FALSE.)`, or the :245-261 `RDPSRT(.TRUE.)` when dead records were
    # dropped) — bm_cratet_ind!, NOT a fresh gradd.f:186-style sort. The eastern init (init_crown_ratios!'s trailing
    # compute_density!) leaves the FRESH-sort AVH in avg_height, which picks a different record at the 40-TPA boundary on a
    # DBH tie. MEASURED FVSsn_new FIA 164089809010854 (three 8.0" LP: HT 56/60/62): live DGF RELHT AVH 61.53 (the HT-60 record),
    # jl 59.57 ⇒ calibration WK2 +0.0013 on every measured tree ⇒ COR -0.6217 vs jl, cycle-1 DG −0.25% ⇒ 1990 BdFt/TPA.
    _cur_avh = (s.variant isa Southern || s.variant isa Northeast || s.variant isa CentralStates || s.variant isa LakeStates) ?
        stand_top_height(s; cratet_ind = true) : s.plot.avg_height   # current-stand AVHT40 top height (used by the calibration DGF below)
    # NOTRE inflates DEAD-record PROB by FINT/FINTM (cycle-growth period / mortality-observation period) so the
    # recent dead are added back at the right rate to recover the BACKDATED density (notre.f:122-124). FVS keeps
    # that inflation live through calibration and "undoes" it for treelist/FFE uses (FMSSEE/PRTRLS); jl carries
    # the TRUE dead TPA everywhere, so it applies the inflation ONLY here, scoped to the two calibration density
    # passes below, and restores it before returning. Inert when FINTM=FINT (the default).
    _fintr = dead_fintr(s)
    _livec = t.n
    _saved_dead_tpa = (_fintr != 1f0 && t.ndead > 0) ?
        Float32[t.tpa[j] for j in (_livec + 1):(_livec + t.ndead)] : Float32[]
    if _fintr != 1f0
        @inbounds for j in (_livec + 1):(_livec + t.ndead); t.tpa[j] = dead_prob(s, j, _livec); end
    end
    # PTBAA (point basal area) in the calibration prediction uses the CURRENT-DBH
    # point BA (dgf.f:493 reads the live PTBAA the last DENSE pass filled at current
    # diameters). The percentile population is the full ITRN, so recently-dead trees
    # (history≠8) count toward PTBAA at their current dbh too (long-dead history-8 are
    # zeroed). Compute it here with the dead partition exposed at current dbh, then
    # restore. (Stand BA/AVH/PCT stay backdated; only this point-BA total is current.)
    # PTBAA uses CURRENT dbh for ALL dead trees (history 6 and 8) — a prism tree
    # contributes a fixed point-BA regardless of dbh, so even a long-dead snag counts.
    # (Only the BACKDATED percentile zeroes history-8; PTBAA does not.)
    let nlive0 = t.n
        t.n = nlive0 + t.ndead
        # The IND of that DENSE is CRATET's first one (cratet.f:150-157 IND=IND1; RDPSRT(.FALSE.), dead included): equal-DBH ties
        # set the order of the REAL*4 sum (MEASURED FVSsn_up 158217065010854: PTBAA 428958EC, identity-seeded order 428958ED)
        point_basal_area!(s; ind = Int32.(bm_cratet166_ind(s, view(t.dbh, 1:t.n), nlive0, t.n)))
        t.n = nlive0
    end
    cur_point_ba = copy(s.density.point_ba)
    # PTBALT (point BA-in-larger-trees) is CURRENT-dbh in calibration, exactly like PTBAA above.
    # dense.f runs a two-pass backdating: pass-1 (LREDO=T) sets WK5=backdated_dbh²·PROB and feeds
    # PCTILE (the backdated percentile); pass-2 (LREDO=F, dense.f:184) reverts D=DBH(I) so WK5=
    # CURRENT_dbh²·PROB, and PTBAL (dense.f:280, ptbal.f:148 XBALT+=WK5·.005454154·PI/GROSPC) reads
    # that CURRENT WK5. So the calibration DGF's PBAL=PTBALT(I) is current, NOT backdated. jl's
    # compute_density! below overwrites point_bal with the backdated value; capture the current one
    # here (from point_basal_area! above, dead-exposed, same as cur_point_ba) and restore it after.
    # AK-scoped: this is shared-faithful (ptbal.f is common to all western/southern variants) and the
    # same latent gap likely applies cluster-wide, but is validated here only for AK (akt01). On akt01
    # YC (sp3) the omission gave PBAL 52.8 vs live 187.5 (=3×BAF 62.5) ⇒ COR 1.389 vs live 1.434.
    _ak_pbal_fix = s.variant isa SoutheastAlaska
    cur_point_bal = _ak_pbal_fix ? copy(s.density.point_bal) : Float32[]
    # AK: the live records' PTBALT is the one the CRATET DENSE's PTBAL walk left (crown_init: cratet.f:150-157 IND =
    # IND1; RDPSRT(.FALSE.) with the dead interleaved), not point_basal_area!'s identity-seeded RDPSRT(.TRUE.) — the
    # two order equal-DBH live/dead pairs differently. FIA 720755825290487: live WS I=4 (6.3") walks BEFORE dead 2993
    # (6.3") ⇒ PBAL 33.0357 (live DEBUG PTBAL/DGF), jl had 34.3385; I=14 38.0839 vs 39.2656 ⇒ WS COR −0.0306824 vs
    # −0.0306006 ⇒ cycle-1 DG 1e-4 off ⇒ TCuFt 1393/1394 at 2049.
    if _ak_pbal_fix && length(s.calib.cratet_live_ptbal) == t.n
        @inbounds for i in 1:t.n; cur_point_bal[i] = s.calib.cratet_live_ptbal[i]; end
    end
    # #191: stash the CURRENT-stand RMSQD before backdating so the TT aspen DGFASP calibration prediction uses it
    # (FVS uses current RMSQD in the calibration DGFASP, like the AVH exception below; jl's stand_qmd on the
    # backdated stand would under-predict aspen ⇒ measured>>predicted ⇒ COR falsely BOOSTS aspen DG).
    # The calibration DGF runs on the RMSQD that cratet.f's dead-inclusive LSTART DENSE left in the common (dense.f:249-252,
    # current DBH, live+dead) — cratet.f is the bm core in every western variant and dense.f is one source, so this is not
    # IE/EM-specific: MEASURED FVSut_g16 42642675010690 calibration DGFASP RMSQD 402504D0 (2.578, live+dead) vs live-only
    # 2.177 ⇒ UT aspen COR 0.0430 live / 0.0810 jl ⇒ AS DG +5% from cycle 1. Variants whose init never ran that DENSE
    # (cratet_rmsqd unset) keep the current live-only RMSQD. #195/#191: read by the aspen DGFASP calibration (TT/UT/BM/CI/EM/IE/SO).
    s.calib.cur_rmsqd = s.calib.cratet_rmsqd > 0f0 ? s.calib.cratet_rmsqd : stand_qmd(s)
    _rgt = dbg(s, "REGENT"); _rgt && rg_density_now!(s)
    _backdate_dbh!(s)                         # dense.f:70-128 backdating (IDG-faithful); shared w/ init_crown_ratios!
    # The backdated stand BA/AVH still include the dead trees (kept at current dbh):
    # expose the dead partition for this density pass, then restore. (PTBAA itself is
    # overridden below with the live-only current point_ba; only BA/AVH/PCT use this.)
    nlive = t.n
    saved_dead = Float32[t.dbh[j] for j in (nlive + 1):(nlive + t.ndead)]
    @inbounds for j in (nlive + 1):(nlive + t.ndead)
        _lbkden(s) && (t.history[j] == 8 || t.history[j] == 9) && (t.dbh[j] = 0f0)   # dense.f:86 IMC(I)=9 (HISTORY 8 OR 9, dbstreesin.f:246-247) ⇒ WK3=0
    end
    t.n = nlive + t.ndead
    # dense.f sums BA/PCCF over IND1 = SETUP's species-major list in READ order with the dead interleaved (they are
    # deleted only after this DENSE); jl's sort_key files them after the live. Key this pass on the read order.
    _sk_saved = (t.ndead > 0 && length(s.calib.input_seq) == t.n) ? t.sort_key[1:t.n] : nothing
    _sk_saved === nothing || @inbounds(for i in 1:t.n; t.sort_key[i] = Float64(s.calib.input_seq[i]); end)
    # CA/SO/WS: this is the cratet.f:171/:247 DENSE the calibration DGF reads — before the missing-height dub, so
    # its height-dependent R5CRWD CCF (PCCF, RELDEN) sees missing heights as 0 (see _cratet_predub_ccf).
    _ht_swap = _cratet_predub_ccf(s.variant) && length(s.calib.cratet_ht_in) == t.n
    _ht_saved = _ht_swap ? t.height[1:t.n] : Float32[]
    _ht_swap && @inbounds(for i in 1:t.n; t.height[i] = s.calib.cratet_ht_in[i]; end)
    compute_density!(s)                       # past-stand BA/AVH/point_ba/PCT
    _ht_swap && @inbounds(for i in 1:t.n; t.height[i] = _ht_saved[i]; end)
    # TT REGCAL: TEMBA/TEMCCF (=BA/RELDEN) and PCCF of tt/cratet.f:243's backdating DENSE (AVH is AVHT40's, :653)
    _tt_cal && (_tt_bd_ba = s.plot.basal_area; _tt_bd_ccf = stand_ccf(s); _tt_bd_pccf = copy(s.density.point_ccf))
    _sk_saved === nothing || @inbounds(for i in 1:t.n; t.sort_key[i] = _sk_saved[i]; end)
    t.n = nlive
    @inbounds for (k, j) in enumerate((nlive + 1):(nlive + t.ndead))
        t.dbh[j] = saved_dead[k]
    end
    s.density.point_ba .= cur_point_ba        # PTBAA from current DBH, live-only (above)
    _ak_pbal_fix && (s.density.point_bal .= cur_point_bal)   # PTBALT current-dbh too (dense.f pass-2; see above)
    # PCT (BA percentile, dense.f pass-1 PCTILE) accumulates the BACKDATED point-BA
    # weights in the CURRENT-dbh rank order (IND is fixed at setup). The percentile
    # POPULATION is the full ITRN including recently-dead trees (history≠8) at their
    # CURRENT dbh — long-dead (history 8) are in the order but zeroed. Only the live
    # trees' crown_ratio is read downstream by dgf!. compute_density! above re-sorted
    # by backdated dbh; recompute crown_ratio here.
    let nlive2 = t.n, ntot = t.n + t.ndead
        rankd = Float32[i <= nlive2 ? saved_dbh[i] : t.dbh[i] for i in 1:ntot]   # current dbh
        # dense.f:184-186 WK5 = D·(D·P) (D = WK3: backdated live, current dead, 0 for the older dead)
        wk5   = Float32[i <= nlive2 ? t.dbh[i] * (t.dbh[i] * t.tpa[i]) :          # live: backdated
                        ((_lbkden(s) && (t.history[i] == 8 || t.history[i] == 9)) ? 0f0 : t.dbh[i] * (t.dbh[i] * t.tpa[i])) for i in 1:ntot]  # dead: current/0
        # Rank order: FVS's IND from `RDPSRT(ITRN,DBH,IND,.TRUE.)` (gradd.f:186 / dense.f PCTILE) is
        # Scowen's UNSTABLE quicksort — on a current-dbh TIE between a live tree and a same-dbh recently-
        # dead tree, it can order the dead one first, dropping the live tree below 100th percentile. KT
        # needs this exact tie-break (validated: a dead 16.1" ties live tree1, live PCT=89.068 not 100).
        # Every other variant ranks by cratet.f's IND=IND1; RDPSRT(.FALSE.) (bm_cratet166_ind): measured on SN tiered
        # (26735 vs 27063 residual cells with the stable sortperm) and the EC/NC FIA samples (EC 65 -> 69 exact rows).
        if length(s.calib.input_seq) == ntot   # every variant's cratet.f has the IND=IND1; RDPSRT(.FALSE.) block
            # CI: ci/cratet.f:230-233 IND=IND1; RDPSRT(.FALSE.) ahead of the :262 backdating DENSE. FIA 753207086290487
            # DF rec 13 / AF rec 26 both 8.5" now (7.8/8.0 past): the stable sortperm ranked the DF first ⇒ its PCT took
            # the AF's backdated BA (36.45 vs live 33.62) ⇒ DGF BAL 46.94 vs 49.04 ⇒ WK2 2.1206 vs 2.1146 ⇒ DF COR.
            # WC: wc/cratet.f:139-142 `IND(I)=IND1(I); RDPSRT(ITRN,DBH,IND,.FALSE.)` ahead of the :171 LBKDEN DENSE —
            # the BM shape. 302076170489998: SF I=9 / WH I=2 both 10.1" (and RC 13 / WH 4 both 7.1") — live DGF BAL
            # 208.2742/210.4278, stable sortperm swapped them ⇒ SF COR 1.0154053 vs live 1.014536.
            # IE: ie/cratet.f:185-189 is the same IND=IND1; RDPSRT(.FALSE.) (REGCAL fixture: DGF BAL/WK2 on 12-way ties).
            # CA/SO: {ca,so}/cratet.f:139-142, WS: ws/cratet.f:215-218 — the same IND=IND1; RDPSRT(.FALSE.) before the
            # LBKDEN DENSE ({ca,so}:171, ws:247). EC: ec/cratet.f:195-202, the same block ahead of its LBKDEN DENSE.
            # em/cratet.f:150-153 is the same `IND=IND1; RDPSRT(ITRN,DBH,IND,.FALSE.)` ahead of its :182 DENSE (dead
            # deleted only after it). EM REGCAL fixture (12-way DBH ties): the stable sortperm permuted PCT inside each
            # tie ⇒ DGF WK2 ⇒ the DO-220 WK1 dub ⇒ LM/LL Hamilton G 0.1253 vs live 0.1257 (cycle-1 kill 6.941 vs 6.921).
            # bm/cratet.f:163-166 — the calibration DENSE (:195, backdating pass dense.f:241-244) ranks by
            # `IND=IND1; RDPSRT(ITRN,DBH,IND,.FALSE.)`. The dead are still INSIDE ITRN at their input positions
            # (cratet.f:199-215 deletes them AFTER this DENSE) and IND1 is SETUP's (fvs.f:158) species-major list, each
            # species in read order (LNKCHN appends at the tail) ⇒ bm_cratet166_ind. It fixes the order of current-DBH
            # ties (PCT → DGF BAL → calibration COR and the dgdriv.f:735 DO 220 dub). 302098779489998: WL 142 / DF 139
            # both 15.8" — live WK2 2.4820/3.2076, stable sortperm 2.5119/3.1702; 1285593348290487 recs 16/17,
            # 41137341010497 4/5. Live-only or dead-appended seeds break other ties (45074836020004).
            ord = bm_cratet166_ind(s, rankd, nlive2, ntot)
        else
            ord = sortperm(rankd; rev = true)
        end
        # pctile.f exactly: cumulate from the bottom of IND, TOT = the top record's cumulative, PCTIN1 = TOT/100,
        # PCT = cum/PCTIN1, top record = 100 (N=1: PERCNT(1)=100, the array's element 1). `sum`+`cum/tot*100` rounded
        # differently (1 ULP on mid-distribution records ⇒ DGF BAL ⇒ the DO-220 dub WK1).
        if ntot == 1
            nlive2 >= 1 && (t.crown_ratio[1] = 100f0)
        elseif ntot > 1
            cumv = zeros(Float32, ntot); cum = 0f0
            @inbounds for k in ntot:-1:1
                ii = Int(ord[k]); cum += wk5[ii]; cumv[ii] = cum
            end
            i1 = Int(ord[1]); tot = cumv[i1]
            if tot > 0f0
                pctin1 = tot / 100f0
                @inbounds for k in 2:ntot
                    ii = Int(ord[k]); ii <= nlive2 && (t.crown_ratio[ii] = cumv[ii] / pctin1)
                end
                i1 <= nlive2 && (t.crown_ratio[i1] = 100f0)
            end
        end
    end
    _rgt && rg_density_past!(s)
    # BC V2 small-tree HCOR calibration reads the BACKDATED stand (regent.f REGCAL): capture BA/RELDEN/PCT here.
    _bc_cal && (_bc_bd_ba = s.plot.basal_area; _bc_bd_relden = s.plot.relative_density;
                _bc_bd_pct = Float32[t.crown_ratio[i] for i in 1:t.n])
    # CS REGCAL (cs/regent.f:450 BAL=(1-PCT/100)*BA) reads the PCT this same cratet.f:170 LBKDEN DENSE left (pass-1 PCTILE;
    # nothing re-percentiles before cratet.f:576 REGENT) — the faithful pctile above (IMC=9 dead zeroed by dense.f:86,
    # IND=IND1;RDPSRT(.FALSE.) ties, PCT=cum/(TOT/100)). Snapshot it for the CS HCOR block below.
    _cs_bd_pct = s.variant isa CentralStates ? Float32[t.crown_ratio[i] for i in 1:t.n] : Float32[]
    if _fintr != 1f0                          # restore TRUE dead TPA (the FINT/FINTM inflation was calibration-
        @inbounds for (k, j) in enumerate((_livec + 1):(_livec + t.ndead)); t.tpa[j] = _saved_dead_tpa[k]; end
    end                                       # only — covers both density passes AND the PCTILE percentile)
    # GROWTH IDG=1/3 bark correction (dgdriv.f:330-333): the measured increment is now the
    # OUTSIDE-bark DBH difference (DBH−past), which DENSE used to backdast above. Convert it to
    # the INSIDE-bark increment with BRATIO at the CURRENT dbh (`saved_dbh`) before the calibration
    # term, so it matches the IDG=0 inside-bark basis. IDG=0/2 supply the inside increment directly.
    if s.control.growth_idg == 1 || s.control.growth_idg == 3
        @inbounds for i in 1:t.n
            if t.diam_growth[i] > 0f0
                # CR: BRATIO = cr_bratio (bark_a/bark_b are 0 ⇒ bark_ratio floors to 0.80, but cr/bratio.f
                # gives ~0.95). Using the 0.80 floor shrinks the measured inside-bark DG ⇒ the DGSCOR
                # cornew drifts ~0.19 more negative, crossing the exp(-2.5)=0.0821 COR out-of-range trap
                # (dgdriv.f:640) ⇒ COR falsely zeroed for measured-DG species (e.g. aspen sp20), which then
                # over-grows where gemdg is explosive on small DBH. 4th CR variant-bark location.
                bk = variant_bratio(s, t.species[i], saved_dbh[i], t.height[i])   # shared variant BRATIO (dgdriv.f DO 105 BRATIO(ISPC,DBH,HT))
                t.diam_growth[i] *= bk
            end
        end
    end

    # FORTYP is computed in the GROW path (per cycle), AFTER the LSTART calibration,
    # so the calibration prediction must NOT include the forest-type term (kuphd etc.
    # are all 0 at LSTART). Zero it for this dgf!, restore after. (dgf.f:453 reads
    # IFORTP, which is 0 until the first STKVAL/FORTYP call in the cycle loop — or the user's type, set by INITRE.)
    saved_fortype = s.plot.forest_type
    s.plot.forest_type = s.plot.user_forest_type
    # NE: the BAL competition (ne_badist!) uses the CURRENT stand even though the per-tree prediction is at the
    # backdated dbh — FVS NE calib computes BADIST on the current stand (verified EBAU=52). Stash the current dbh
    # for ne_badist! to read; SN ignores it (point_bal-based, never calls ne_badist!). Cleared right after.
    s.variant isa Northeast && (c.calib_dbh = saved_dbh)
    # CS/LS dgf.f: the OB→IB bark conversion reads DBH(I) (current), not DIAM(I) (backdated) — see their dgf!.
    (s.variant isa CentralStates || s.variant isa LakeStates) && (c.calib_dbh = saved_dbh)
    # AK: the DGF's point-Zeide PRD (SDICAL XMAXPT + SDICLS ZRD) reads the UNCHANGED DBH(I) = CURRENT
    # dbh even during calibration (like PTBALT/PTBAA above) — FVS backdates only DIAM(I), not the DBH
    # array SDICAL/SDICLS sum. Stash the current dbh so point_zeide! uses it (else jl computes PRD on
    # the backdated stand: WS D11.5 gave PRD 0.2257 vs live 0.2645). Cleared right after with calib_dbh.
    # NC/OP: nc/dgf.f:274-294 and op/dgf.f carry the same SDICAL + per-point SDICLS ZRD for the RW PRD (NC FIA
    # 301987782489998: calibration PRD 0.21113 on the backdated stand vs live 0.28964 ⇒ RW scale factor 1.418 vs 1.474).
    _dgf_point_prd(s.variant) &&
        (c.calib_dbh = saved_dbh)   # PN/WC dgf.f:352-370, ca/dgf.f:290-306, ws/dgf.f:506-525: the same RW/GS PRD
    # CR/TT/UT dgf.f DSTAG (stag_dstag!): the QMD / SDICAL sums read DBH(I) (current) and, while calibrating (LSTART), add
    # the IMC-7 dead records — calib_dbh non-empty is that LSTART signal (also for the DO-220 second call below).
    # IE and EM call SDICAL there without using its result (ie/dgf.f:431, em/dgf.f:471): for the text of DEBUG only.
    s.variant isa Union{CentralRockies,Teton,Utah,InlandEmpire,EasternMontana} && (c.calib_dbh = saved_dbh)
    # AVH (AVHT40 top height) is NOT backdated during calibration: FVS's DENSE backdating pass
    # updates BA/point_ba/PCT at the past dbh, but the calibration DGF's relative-height term
    # reads the CURRENT-stand AVH (like the current point_ba restored at line 347 and the NE
    # current-stand BADIST above). compute_density! above recomputes AVH at the backdated dbh
    # ranking (too low → relht too high → WK2 too high → COR under-shrunk); restore the current
    # value for the prediction. Validated bit-exact vs live FVSsn (COR 1.548, full .sum) on FIA
    # stand 160545945010854 (missing SITE_INDEX, HB/CW/WI increment cores).
    _saved_avh = s.plot.avg_height
    s.plot.avg_height = _cur_avh
    s.variant isa CentralStates && dbg(s, "DGDRIV") && rptl(s, "ENTERING DGDRIV ICYC= ", dbg_icyc(s))
    s.variant isa LakeStates && dbg(s, "DGDRIV") && rptl(s, "IN DGDRIV CALL DGF(WK3)")
    s.variant isa Union{Southern,CentralStates,LakeStates} && dbg(s, "DGF") && dbg_dg_lstart!(s, saved_dbh)
    calib_dgf!(s)                        # WK2 = DGF prediction at the PAST stand (variant dgf)
    _em_dub_rmsqd = s.calib.cur_rmsqd   # EM's :770 dub DGF runs with the same current-RMSQD stash (aspen DGFASP)
    s.calib.cur_rmsqd = -1.0f0     # #191/#195: clear the current-RMSQD stash (actual growth uses plot.qmd); unconditional to avoid leaks
    s.plot.avg_height = _saved_avh
    c.calib_dbh = Float32[]
    s.plot.forest_type = saved_fortype
    wk2 = view(s.scratch.wk, 2, :)

    # calibration VMLT (autcor LSTART: new=old=YR, the measurement base period — 5 for SN, 10 for NE,
    # NOT the cycle length FINT, which TIMEINT can change; the projection VMLT below uses FINT). YR is
    # the variant's DG model native period (dgdriv.f VMLTYR; NE's YR=10, blkdat DATA YR/10.0/ — SIGMAR
    # is on a 10-yr basis). Hardcoding 5 over-counts NE's vardg (vrnext(5)≈11 vs vrnext(10)≈29.4 ⇒ ssigma
    # 84% high ⇒ a ~0.5% serial-correlation DG error). SN unchanged (htg_period(Southern)=5).
    # SERLCORR can override the ARMA(1,1) phi/theta; recompute BJRHO only when it does.
    bjrho = _stand_bjrho(s)
    yrcal = Int(htg_period(s.variant))
    _, vmlt = autcor(yrcal, yrcal, bjrho); c.vmlt = vmlt

    # per-species DBH range + endpoint predictions over measured trees. The GST (growth-sample-tree)
    # backdated-DBH floor is VARIANT-specific: SN/NE exclude DBH < 3.0 (sn/ne dgdriv.f:392-396), CS
    # excludes DBH < 5.0 (cs/dgdriv.f:380 `IF(WK3.LT.5.0...)`). A too-low floor over-counts the
    # calibration sample (FN) so a species that FVS leaves uncalibrated (FN < FNMIN=5 ⇒ COR=0) gets a
    # spurious COR — exactly the cst01 WO over-growth (debug-stamped: live FN[WO]=2, COR=0).
    # GST eligibility floor (BKPT): SN/NE hardcode WK3<3.0 (sn/ne dgdriv.f:384), CS/LS WK3<5.0. CR uses the
    # PER-SPECIES BREAK(ISPC) (cr/dgdriv.f:410 BKPT=BREAK(ISPC); e.g. ES=1.0) — the flat 3.0 dropped small GSTs
    # (backdated WK3 2.5" ES) from the calibration, shrinking FN and skewing COR → uniform over-growth.
    gst_min = (s.variant isa CentralStates || s.variant isa LakeStates) ? 5f0 : 3f0   # cs/ls dgdriv.f WK3<5.0
    # GST eligibility floor = the PER-SPECIES BREAK(ISPC) (ut/dgdriv.f:450 BKPT=BREAK(ISPC), like CR), NOT
    # the flat 3.0. For UT's WOODLAND species (PI/WJ/GO/PM/RM/UJ/GB/MC/BI/OH — BREAK=99) this excludes EVERY
    # tree from the large-tree DG self-calibration (they grow diameter via the regent HT-DBH path, not DGF),
    # so COR/WCI stay 0 ⇒ regent CON=exp(HCOR)=1. The flat 3.0 spuriously fed the ≥3" woodland cohort into the
    # DG calibration, producing a negative dg_cor_goal that leaked into htg_cor_small (=WCI·(1−CORMLT)) ⇒ a
    # phantom CON<1 that under-grew Gambel-oak/PJ woodland diameter ~21% (stand 471756702489998, GO BREAK=99:
    # oracle COR(13)=HCOR(13)=0 all cycles; jl was calibrating 6 ≥3" GO trees). Matches live FVSut_g16.
    # CI/EM do NOT use BREAK(ISPC) (that's the UT/CR case with woodland=99); their dgdriv.f hardcodes a
    # per-species GST floor of 1.0 for small-statured HARDWOODS, 3.0 otherwise — NEVER 99 (so their woodland
    # junipers/pinyon at BREAK=99 in the regent path still calibrate at the DEFAULT 3.0 floor here, and are
    # NOT excluded). This is a DIFFERENT gap from UT/CR: the flat 3.0 wrongly DROPPED the 1–3" hardwood cohort
    # (CI CW/OH; EM GA/CW/BA/PW/NC/OH) from the calibration, shrinking DN and skewing FN/COR for that species.
    # NOTE the floor only bites a GROWTH-SAMPLE-TREE (measured DG>0) in [bkpt,3.0) — non-GSTs (DG≤0) are skipped
    # both sides anyway (so it is null on stands whose small hardwoods carry no measured increment).
    #   ci/dgdriv.f:466-472  CASE(17=CW,19=OH) BKPT=1.0 ; DEFAULT 3.0
    #   em/dgdriv.f:446-448  ISPC∈{11,13,14,15,16,19} BKPT=1.0 ; else 3.0
    # Do NOT reuse CI_RG_BREAK / TT_RG_BREAK etc. here — those are the regent HT-DBH dubbing breaks (carry 99).
    break_cr = _cr_cal ? sd[:st_break] : _ut_cal ? UT_RG_BREAK :
               _ci_cal ? CI_GST_BKPT : _em_cal ? EM_GST_BKPT :
               s.variant isa InlandEmpire ? IE_GST_BKPT : nothing
    dn = fill(999f0, MAXSP); dx = zeros(Float32, MAXSP)
    pn = zeros(Float32, MAXSP); px = zeros(Float32, MAXSP)
    # dgdriv.f DO 155 / DO 160 walk each species' IND1(ISCT(ISPC,1)..ISCT(ISPC,2)) slice: the strict </> DN/DX
    # tie-break and every REAL*4 running sum (SPOPX/SNX/SNY/SNXX/SNXY/DEV/DEVSQ) follow that order, and
    # EXP/ALOG are glibc expf/logf (ws/dgdriv.f:459-525).
    @inbounds for sp in 1:MAXSP, k in (isct[sp, 1] == 0 ? (1:0) : (isct[sp, 1]:isct[sp, 2]))
        i = ind1[k]
        bkpt = break_cr === nothing ? gst_min : break_cr[sp]
        (t.dbh[i] < bkpt || t.diam_growth[i] <= 0f0) && continue
        if t.dbh[i] < dn[sp]; dn[sp] = t.dbh[i]; pn[sp] = fexp(wk2[i]); end
        if t.dbh[i] > dx[sp]; dx[sp] = t.dbh[i]; px[sp] = fexp(wk2[i]); end
    end

    # per-species sums; remember each measured tree's residual
    D = dbg(s, "DGDRIV") && inventory_ifint(s) != 0
    dtr = D ? [Any[] for _ in 1:MAXSP] : Vector{Any}[]; snyy = D ? zeros(Float32, MAXSP) : Float32[]    # 157 / 9003 of each species, SNYY
    reslog_t = zeros(Float32, t.n); measured = falses(t.n)
    spopn = zeros(Float32, MAXSP); spopx = zeros(Float32, MAXSP)
    dev = zeros(Float32, MAXSP); devsq = zeros(Float32, MAXSP); fn = zeros(Float32, MAXSP)
    snp = zeros(Float32, MAXSP); snx = zeros(Float32, MAXSP); sny = zeros(Float32, MAXSP)
    snxx = zeros(Float32, MAXSP); snxy = zeros(Float32, MAXSP)
    @inbounds for sp in 1:MAXSP, k in (isct[sp, 1] == 0 ? (1:0) : (isct[sp, 1]:isct[sp, 2]))
        i = ind1[k]
        wk3 = t.dbh[i]; dg = t.diam_growth[i]; p = t.tpa[i]
        (wk3 < dn[sp] || wk3 > dx[sp]) && continue
        edds = fexp(wk2[i]); spopn[sp] += p; spopx[sp] += edds * p
        dg <= 0f0 && continue
        bark = variant_bratio(s, sp, saved_dbh[i], t.height[i])   # bark at CURRENT dbh (dgdriv.f:435 BRATIO(ISPC,DBH,HT)) — shared variant BRATIO
        term = dg * (2f0 * bark * wk3 + dg) * scale
        term <= 0f0 && continue
        reslog = flog(term) - wk2[i]
        reslog_t[i] = reslog; measured[i] = true
        fn[sp] += 1f0; dev[sp] += reslog; devsq[sp] += reslog^2
        snp[sp] += p; snx[sp] += p * edds; sny[sp] += p * reslog
        snxx[sp] += p * edds * edds; snxy[sp] += p * reslog * edds   # (P*EDDS)*EDDS left-to-right
        if D
            s.variant isa Southern && push!(dtr[sp], (_F_DGD_157, i, dg, bark, wk3, wk2[i], scale))
            s.control.dg_calib_sp[sp] && (snyy[sp] += p * reslog * reslog;
                push!(dtr[sp], (_dgd_f(s.variant, _F_DGD_OBS), i, sp, dg, term, dev[sp], devsq[sp], reslog)))
        end
    end

    # per-species COR / SIGMA / regression line / VARDG
    slop = zeros(Float32, MAXSP); bnx = zeros(Float32, MAXSP); bny = zeros(Float32, MAXSP)
    calibrated = falses(MAXSP); var_only = falses(MAXSP)
    @inbounds for sp in 1:MAXSP
        c.sigma[sp] = sp <= length(sigmar) ? sigmar[sp] : 0f0    # SIGMA=SIGMAR unless calibrated (dgdriv.f:196)
        if D && isct[sp, 1] != 0
            for a in dtr[sp]; rpt(s, a...); end
            z = s.control.dg_calib_sp[sp] ? 1f0 : 0f0             # NOCALIB: DO 160 leaves before the SNP... sums
            rpt(s, _dgd_f(s.variant, _F_DGD_SUM), sp, spopn[sp], spopx[sp], fn[sp], z * snp[sp], z * snx[sp], z * sny[sp], z * snxx[sp], z * snxy[sp], snyy[sp])
        end
        # NOCALIB (LDGCAL=.FALSE.) suppresses the self-calibration for a species: skip the COR
        # fit so dg_cor / dg_cor_goal stay 0 (dgdriv.f:567 — correction terms not scaled).
        if s.control.dg_calib_sp[sp] && isct[sp, 1] != 0 && fn[sp] >= fnmin && snp[sp] > 0f0
            bnxv = snx[sp] / snp[sp]; bnyv = sny[sp] / snp[sp]
            csnxy = snxy[sp] - bnxv * bnyv * snp[sp]
            csnxx = snxx[sp] - bnxv * bnxv * snp[sp]
            # dgdriv.f:494 `IF(CSNXX .LT. 0.)` ⇒ "POOR SELECTION OF GROWTH SAMPLE TREES", no calibration (GO TO 190).
            # CSNXX = 0 (a zero-variance growth sample, e.g. identical GST records) then divides by zero at :504
            # SLOP=CSNXY/CSNXX — SIGFPE in live FVS; the private oracle guards it as `.LE. 0.` (docs/patches/
            # livecrash_dgdriv_csnxx0.patch; so/dgdriv.f had no guard at all, so CSNXX < 0 trapped there in SQRT).
            if csnxx > 0f0
                slp = csnxy / csnxx
                bpopx = spopx[sp] / spopn[sp]
                sdpred = sqrt(csnxx / (snp[sp] * (1f0 - 1f0 / fn[sp])))
                dist = abs(bpopx - bnxv) / sdpred
                D && rpt(s, _dgd_f(s.variant, "('SLOP RATIO DIST=',3(2X,F10.2))"), slp, bnyv, dist)
                regcor = bnyv + (bpopx - bnxv) * slp
                cornew = dist > 3f0 ? bnyv : dist <= 1f0 ? regcor :
                         bnyv * (dist / 2f0) + regcor * (1f0 - dist / 2f0)
                svar = _dg_svar(devsq[sp], dev[sp], fn[sp])
                svar_v = (svar / (fn[sp] - 1f0)) / fn[sp]
                psigsq = dg_psigsq(s.variant, sp)
                # so/dgdriv.f:584-591 Warm Springs (SO IFOR 10) borrows EC/WC equations ⇒ their PVAR
                if s.variant isa SouthCentralOregon && s.plot.forest_idx == 10
                    sp == 7 && (psigsq = 0.0636f0)
                    sp in (1, 2, 6, 18, 32) && (psigsq = 0.0898f0)
                end
                temp = min(cornew * cornew / psigsq, 72f0)
                wc = 1f0 / (1f0 + fexp(-0.5f0 * temp) * sqrt(svar_v / psigsq))   # gfortran single-precision EXP
                corv = wc * cornew
                D && (s.variant isa Southern ?
                      rpt(s, "('IN DGDRIV 9009,ISPC,COR(ISPC),SVAR,PVAR,TEMP,WC,CORI=',/I5,7F10.3)", sp, corv, svar_v, psigsq, temp, wc, cornew) :
                      rpt(s, _dgd_f(s.variant, "('IN DGDRIV, ISPC=',I3,' COR=',E15.7)"), sp, corv))
                # canada/bc/dgdriv.f:608-615 (BC only): CAP SCALING TERM AT 4 — COR > 1.38629 (ln 4) ⇒ 1.38629 (marked '*'), before
                # the trap below. MEASURED FVSbc_up KAM-MSdk/01 with measured DG on 300 large trees: CORTEM 3.9999824 on all 5 species.
                (s.variant isa BritishColumbia && corv > 1.38629f0) && (corv = 1.38629f0)
                # out-of-range trap (cortem = exp(COR)) — dgdriv.f:603-611 ERRGRO(.TRUE.,27) "FVS27", CORTEM=1, COR=0
                if fexp(corv) < 0.0821f0 || fexp(corv) > 12.1825f0
                    errgro!(s, 27); mr_calibration_note!(s, :dg, sp, fexp(corv))
                    corv = 0f0
                end
                c.dg_cor[sp] = corv
                # modified residual SD only for calibrated species (dgdriv.f:323-325)
                c.sigma[sp] = sqrt((svar + c.atten[sp] * sigmar[sp]^2) / (fn[sp] + c.atten[sp]))
                # FVS_CalibStats (dgdriv.f:896-962): capture NUMCAL/STDRAT/WC for the CALBSTDB DBS report. STDRAT =
                # SQRT(SVAR/SIGMAR²) with the SAMPLE variance SVAR/(FN−1); WC is the weight computed above.
                c.cal_ntree[sp] = round(Int32, fn[sp])
                c.cal_stdrat[sp] = sigmar[sp] > 0f0 && fn[sp] > 1f0 ?
                                   sqrt((svar / (fn[sp] - 1f0)) / sigmar[sp]^2) : 0f0
                c.cal_wci[sp] = wc
                c.cal_cortem[sp] = fexp(corv)     # CORTEM = EXP(COR) at calibration time (before any CORMLT re-scale)
                slop[sp] = slp; bnx[sp] = bnxv; bny[sp] = bnyv; calibrated[sp] = true
            else
                csnxx < 0f0 && mr_calibration_note!(s, :poor, sp)
                # POOR SELECTION (GO TO 190 → 193-194): WCI = WC = 0 (:487), CORTEM = EXP(COR) (COR untouched), STDRAT keeps
                # the DO 150 default 1.0, NUMCAL = N ≥ FNMIN ⇒ DBSCALIB writes the row. Stock FVS then traps there (dbsqlite/
                # dbscalib.f:180 RCORMULT = EXP(LOG(1)/0)); the private oracle reports RCORMULT = CORTEM (docs/FVS_SOURCE_BUGS.md).
                # MEASURED FVSbc_calib KAM-SBSmm/03 + SBS15hd: AT/AC rows NumTrees 13/22, ScaleFactor 1, StdErrRatio 1, Weight 0.
                c.cal_ntree[sp] = round(Int32, fn[sp])
                c.cal_stdrat[sp] = 1f0
                c.cal_wci[sp] = 0f0
                c.cal_cortem[sp] = fexp(c.dg_cor[sp])
            end
        elseif s.variant isa Union{Klamath,BritishColumbia,Ontario} && !s.control.dg_calib_sp[sp] && isct[sp, 1] != 0 && fn[sp] >= fnmin
            # NOCALIB in nc/dgdriv.f, canada/{bc,on}/dgdriv.f goes to statement 180: no correction term, but the variance is estimated.
            # The other variants treat it as too few measurements (GO TO 190).
            svar = devsq[sp] - dev[sp]^2 / fn[sp]
            c.sigma[sp] = sqrt((svar + c.atten[sp] * sigmar[sp]^2) / (fn[sp] + c.atten[sp]))
            c.cal_stdrat[sp] = sqrt((svar / (fn[sp] - 1f0)) / sigmar[sp]^2)
            var_only[sp] = true
        end
        # dgdriv.f:682 VTEMP=EXP(SIGMA**2): gfortran single-precision EXP (native Julia exp is 1 ULP off for some
        # SIGMA, e.g. IE WP 0.2466 ⇒ VARDG 3BC9DD45 vs FVS 3BC9DD39), and VARDG feeds SSIG/RHO/RHOCP ⇒ every DGSCOR draw.
        vtemp = fexp(c.sigma[sp] * c.sigma[sp])
        c.vardg[sp] = (vtemp - 1f0) * vtemp / vmlt
    end

    rpt_on(s) && mr_calibration_dg!(s, [s.control.dg_calib_sp[sp] ? fn[sp] : 0f0 for sp in 1:MAXSP])
    # seed OLDRN in FVS species-sorted RNG order
    oldrn = t.old_random
    @inbounds for sp in 1:MAXSP
        i1 = isct[sp, 1]; i1 == 0 && continue
        i2 = isct[sp, 2]
        if calibrated[sp]
            # dgdriv.f:429 OLDRN(I)=RESLOG and :536-547 (the regression seed) both sit under IF(DGSD.GE.1.0)
            s.control.dg_stddev_bound >= 1f0 || continue
            rx = bny[sp] + (px[sp] - bnx[sp]) * slop[sp]
            rn = bny[sp] + (pn[sp] - bnx[sp]) * slop[sp]
            for k in i1:i2
                i = ind1[k]
                if measured[i]
                    oldrn[i] = reslog_t[i]
                else
                    oldrn[i] = bny[sp] + (fexp(wk2[i]) - bnx[sp]) * slop[sp]
                    t.dbh[i] < dn[sp] && (oldrn[i] = rn)
                    t.dbh[i] > dx[sp] && (oldrn[i] = rx)
                end
            end
        elseif var_only[sp]                               # statement 180 passes the draws by: OLDRN is the measured trees' residual, else 0
            for k in i1:i2; i = ind1[k]; oldrn[i] = s.control.dg_stddev_bound >= 1f0 ? reslog_t[i] : 0f0; end
        elseif s.control.dg_stddev_bound >= 1f0
            # dgdriv.f:190-193 — "FEWER THAN 5 GSTS; ASSIGN OLDRN WITH RANDOM NUMBER GENERATOR. BYPASS
            # ASSIGNMENT IF DGSD < 1": with DGSTDEV/NODGSTDEV below 1 FVS draws NOTHING here. jl drew anyway,
            # so a DGSD<1 run consumed ~3 rann calls per uncalibrated tree that live never spends, putting the
            # whole main stream ahead of live (MEASURED on the EM RD stand with `DGSTDEV 0.`: jl reached
            # REGENT's first SMHTGF ZRAND at rann call 171, live at 27 — the 144-call gap is exactly this loop).
            bound = s.control.dg_stddev_bound * c.sigma[sp]
            for k in i1:i2
                i = ind1[k]
                z = 0f0
                while true
                    z = bachlo(s.rng, 0f0, c.sigma[sp])
                    z <= bound && break
                end
                oldrn[i] = z
            end
        end
    end

    # COR attenuation goal (WCI) + clamp OLDRN to ±DGSD·SIGMA
    @inbounds for sp in 1:MAXSP
        c.dg_cor_goal[sp] = 0.5f0 * c.dg_cor[sp]
    end
    @inbounds for i in 1:t.n
        lim = s.control.dg_stddev_bound * c.sigma[t.species[i]]
        oldrn[i] > lim && (oldrn[i] = lim)
        oldrn[i] < -lim && (oldrn[i] = -lim)
    end

    # BM dgdriv.f:735 — after the correction terms are final (:558/:615/:650) and OLDRN is clamped (DO 202),
    # FVS calls DGF(WK3) AGAIN, still at the backdated diameters WK3 and the calibration-time (backdated)
    # density, with IFORTP still 0 — and DO 220 (:746-769) dubs every unmeasured record from THAT WK2.
    # Stash WK2/WK3 here (same context as the first calibration DGF call above: FORTYP 0, current-stand AVH)
    # for bm_cycle0_dg; re-running dgf! later on the CURRENT stand under-predicts DDS (denser stand).
    # EM (em/dgdriv.f:770 CALL DGF(WK3) → DO 220) is the same second call: after the correction terms are final — em/dgf.f
    # adds COR(ISPC) into CONSPP/DDS (:485/:538/:559), so for a calibrated species the dub is NOT the first call's WK2
    # (which ran with COR=0). Same context: FORTYP 0, current AVH, the current-RMSQD stash for aspen DGFASP.
    # CI, KT and TT likewise (ci/dgdriv.f:795, kt/dgdriv.f:705, tt/dgdriv.f DGF(WK3) then DO 220): their LSTART REGCAL
    # DO 49 reads that DG (ci_do220_dg / kt_do220_dg / tt_do220_dg). IE too (ie/dgdriv.f:759 → DO 220, ie_cycle0_wk1!).
    # ON (canada/on/dgdriv.f:694 CALL DGF(WK3) → DO 220): the dub DG is only reported — it is cycle 1's WK1, the MCuM of
    # a record the first MORTS empties (on_do220_dg).
    if s.variant isa BlueMountains || s.variant isa EasternMontana || s.variant isa CentralIdaho ||
       s.variant isa Kootenai || s.variant isa Teton || s.variant isa InlandEmpire || s.variant isa Ontario ||
       s.variant isa BritishColumbia ||  # canada/bc dgdriv.f:741 DGF(WK3) → DO 220: cycle-1 WK1 (V2 MORTS) and the DG COMPRS sees
       # cr/ut/so/ws/ec/nc/wc/pn dgdriv.f `215 CALL DGF(WK3)` → DO 220: cycle-1 WK1 as the WRD RDPR reads it (rd_cycle_start!)
       s.variant isa CentralRockies || s.variant isa Utah || s.variant isa SouthCentralOregon || s.variant isa WestSierra ||
       s.variant isa EastCascades || s.variant isa Klamath || s.variant isa WestCascades || s.variant isa PacificNorthwest ||
       # oc/op/ca dgdriv.f `215 CALL DGF(WK3)` → DO 220: the DG(I) CRATET leaves is what cycle 1's COMPRS classifies on and
       # its CUTS CutList DG (dbscuts.f:207)
       s.variant isa OregonCoast || s.variant isa Olympic || s.variant isa CentralCalifornia ||
       s.variant isa SoutheastAlaska     # ak/dgdriv.f:737-775, the same form: the inventory DG of the main report
        _wk2_keep = s.scratch.wk[2, 1:t.n]
        s.calib.cur_rmsqd = _em_dub_rmsqd   # the :770 dub DGF sees the calibration's current RMSQD (aspen DGFASP reads it)
        _sft = s.plot.forest_type; _savh = s.plot.avg_height
        s.plot.forest_type = s.plot.user_forest_type; s.plot.avg_height = _cur_avh
        # DSTAG LSTART; the RW/GS PRD reads DBH(I) on this call too
        (s.variant isa Union{CentralRockies,Teton,Utah,InlandEmpire,EasternMontana} || _dgf_point_prd(s.variant)) && (c.calib_dbh = saved_dbh)
        calib_dgf!(s)
        c.calib_dbh = Float32[]
        c.dub_wk2 = Float32[s.scratch.wk[2, i] for i in 1:t.n]
        c.dub_wk3 = Float32[t.dbh[i] for i in 1:t.n]
        s.plot.forest_type = _sft; s.plot.avg_height = _savh
        s.scratch.wk[2, 1:t.n] .= _wk2_keep
        s.calib.cur_rmsqd = -1.0f0
    end
    # SN/CS/LS/NE dgdriv.f `215 CALL DGF(WK3)` (sn :697, cs/ne :698, ls :716) → DO 220: the same re-call after the
    # correction terms, same context as the calibration DGF above (FORTYP 0, current AVH, current-DBH BADIST/bark for
    # NE/CS/LS). Its DG(I) is cycle 1's DG as the event monitor (SPMCDBH attribute 10, evldx.f:370) and the cycle-1
    # CutList read it (eastern_do220_dg). MEASURED FVSsn_up (evldx.f:372 WRITE): unmeasured-DG records 0.528887,
    # 0.551522, 0.107049, 0.185307, 0.682367 at the 1990 EVMON.
    if s.variant isa Southern || s.variant isa CentralStates || s.variant isa LakeStates || s.variant isa Northeast
        _wk2_keep = s.scratch.wk[2, 1:t.n]
        _sft = s.plot.forest_type; _savh = s.plot.avg_height
        s.plot.forest_type = s.plot.user_forest_type; s.plot.avg_height = _cur_avh
        s.variant isa Southern || (c.calib_dbh = saved_dbh)
        calib_dgf!(s)
        c.calib_dbh = Float32[]
        c.dub_wk2 = Float32[s.scratch.wk[2, i] for i in 1:t.n]
        c.dub_wk3 = Float32[t.dbh[i] for i in 1:t.n]
        s.plot.forest_type = _sft; s.plot.avg_height = _savh
        s.scratch.wk[2, 1:t.n] .= _wk2_keep
    end
    dbg_any(s) && delete!(_mrep(s).e, :dbg_dg_lstart)

    mr_calibration_ib!(s, saved_dbh)          # DO 220: "DG IS GREATER THAN IB DBH"
    s.variant isa LakeStates && dbg(s, "DGDRIV") && rptl(s, "EXIT DGDRIVE AT 220")
    s.variant isa _FINDAG_FIRST || (k0 = dbg_sec!(s, :ages2); dbg_findag_all!(s, "CRATET", saved_dbh); dbg_sec!(s, k0))
    dbg_sec!(s, :regent)                      # cratet.f: CALL REGENT(.FALSE.,1) after DGDRIV and the ages

    # Small-tree height-growth calibration: HCOR_init (regent.f:411-516). For each
    # LHTCAL species (all by default) regress measured-vs-predicted small-tree (dbh<5)
    # height growth: HCOR_init = ln( Σ(HTG·P) / Σ(EDH·P) ) when ≥ NCALHT(5) observations,
    # where EDH = HTCALC-predicted increment (mode 0 age → mode 9 HTGR, ≥0.1) and the
    # measured HTG is scaled by SCALE3 = REGYR/FINTH (regent.f:406/462; REGYR=5, FINTH = the
    # GROWTH keyword's height measurement period, default 5 → SCALE3 = 1; RHCON = 1, no HCOR2). This
    # initial value seeds DIFH = HCOR_init − WCI; the per-cycle attenuation (diameter_growth!)
    # rides it like COR. Uses the CURRENT diameters (saved_dbh) for the dbh<5 filter, since
    # the regent calibration is independent of the large-tree diameter backdating.
    # SN-only: the small-tree height calibration uses the SN ht_curve (HTCALC) coefs + the REGENT
    # model. NE's height-dbh/growth model differs (htdbh + the NE htgf), so its small-tree height
    # calibration is a separate NE piece — skip this block for NE (htg_cor_init stays 0).
    s.variant isa Southern && let bc = (sd[:ht_curve_b1], sd[:ht_curve_b2], sd[:ht_curve_b3], sd[:ht_curve_b4], sd[:ht_curve_b5]),
        montane = !isempty(s.plot.eco_unit) && s.plot.eco_unit[1] == 'M'
        scale3 = s.control.growth_finth > 0f0 ? 5f0 / s.control.growth_finth : 1f0  # REGYR/FINTH
        tr = dbg(s, "REGENT"); tr && rg_head(s, s.variant, 0f0, 0f0)
        @inbounds for sp in 1:MAXSP
            i1 = isct[sp, 1]; (i1 == 0 || !_lhtcal(s, sp)) && continue
            i2 = isct[sp, 2]
            si = s.plot.sp_site_index[sp]
            htmax_sp = htcalc_htmax(bc, sp, si, montane)
            snp = 0f0; snx = 0f0; sny = 0f0; nh = 0
            for k in i1:i2
                i = ind1[k]
                saved_dbh[i] >= 5f0 && continue            # large trees excluded
                hh = t.height[i] - t.ht_growth[i]          # start-of-period height (IHTG<2)
                hh < 0.01f0 && continue
                tr && (rptl(s, "IN REGENT 8900 H =", hh); east_rg_htcalc!(s, s.variant, i, sp, hh, 0); east_rg_htcalc!(s, s.variant, i, sp, hh, 9))
                t.ht_growth[i] < 0.001f0 && continue       # no measured height growth
                # htcalc.f:162 `IF(HTMAX-H.LE.1.) GO TO 900` leaves the caller's HTG1/HTGR = 0 (regent.f:437 HTGR=0. before the
                # MODE=9 call) ⇒ regent.f:439 floor 0.1. MEASURED FVSsn_new FIA 1841480025290487 (ISPC 2 H=30, HTMAX 30.605): live EDH 0.100,
                # jl evaluated the Chapman-Richards increment (0.1156) ⇒ HCOR_init 1.3171 vs 1.3186 ⇒ every small-tree HTG 0.14% low.
                htgr = if htmax_sp - hh <= 1f0
                    0.1f0
                else
                    aget = htcalc_age(bc, sp, si, hh, montane)
                    max(htcalc_incr(bc, sp, si, aget, montane), 0.1f0)
                end
                edh = max(htgr * _rhcon(s, sp), 0.1f0)      # sn/regent.f:458-459, {cs,ls,ne}/regent.f:500: RHCON is READCORR's factor
                p = t.tpa[i]
                term = t.ht_growth[i] * scale3            # TERM = HTG·SCALE3 (regent.f:462)
                snp += p; snx += edh * p; sny += term * p; nh += 1
                tr && east_rg_cal!(s, i, sp, hh, edh, term, htgr, scale3, saved_dbh[i])
            end
            tr && rpt(s, _EA_9992, sp, snp, snx, sny)
            sm_cal_skip!(s, sp, nh) && continue
            cornew = (sny / snp) / (snx / snp)              # sn/regent.f:495-500 SNX=SNX/SNP; SNY=SNY/SNP; CORNEW=SNY/SNX
            cornew <= 0f0 && (cornew = 1f-4)
            cornew = sm_cal_trap!(s, sp, nh, cornew)
            c.htg_cor_init[sp] = flog(cornew)              # HCOR(ISPC)=ALOG(CORNEW) → glibc logf
        end
    end

    # TT (tt/regent.f:1095-1380, cratet.f:713): the full LSTART REGCAL — TTVAR (SMHTGF, ZRAND draws), CIVAR (10),
    # UTVAR (POTHTG on the stale H / Sheppard MM) — on the backdated DENSE stand captured above and the AVHT40 AVH.
    s.variant isa Teton && tt_regent_hcor_init!(s, isct, ind1, saved_dbh, _tt_bd_ba, _tt_bd_ccf, _tt_bd_pccf, _cur_avh)

    # IE regent small-tree HEIGHT calibration (ie/regent.f:1138-1337): compute the RAW regent HCOR into
    # htg_cor_init for NIVAR species via the NIVAR EDH model. Without it, IE NIVAR species had htg_cor_init=0,
    # so the shared attenuation below leaked the diameter COR into the regent height CON ⇒ small-tree
    # over-growth on dense stands where the calibration fires (#171). Inert on iet01 (no measured small-tree HTG).
    s.variant isa InlandEmpire && ie_regent_hcor_init!(s, isct, ind1, saved_dbh)
    # CI (ci/regent.f:1305-1500, cratet.f:707): CIVAR/TTVAR/UTVAR REGCAL — had no port (HCOR_init stayed 0).
    s.variant isa CentralIdaho && ci_regent_hcor_init!(s, isct, ind1, saved_dbh)
    # KT (kt/regent.f:674-848, cratet.f:648): same — had no port.
    s.variant isa Kootenai && kt_regent_hcor_init!(s, isct, ind1, saved_dbh)

    # NC (Klamath) regent small-tree HEIGHT calibration (nc/regent.f LSTART DO 90): raw HCOR → htg_cor_small,
    # applied DIRECTLY as CON=exp(HCOR) in the growth loop (no dgdriv attenuation). Without it NC small trees
    # used CON=1 ⇒ ~2× over-prediction of the small-tree HTG/DG (BO CON≈0.50) ⇒ over-growth ⇒ SDI over-thin.
    s.variant isa Klamath && nc_regent_hcor_init!(s, isct, ind1, saved_dbh, _cur_avh)
    # OC (oc/regent.f:407-509, oc/cratet.f:912 REGENT(.FALSE.,1) after DGDRIV): raw small-tree HCOR → htg_cor_init.
    s.variant isa OregonCoast && oc_regent_hcor_init!(s, isct, ind1, saved_dbh, _cur_avh)
    # ON (canada/on/regent.f:419-563): the same LSTART small-tree HCOR, ONSTHG-based EDH.
    s.variant isa Ontario && on_regent_hcor_init!(s, isct, ind1, saved_dbh, _cur_avh)
    # AK (ak/regent.f LSTART, cratet.f:629): HTCALC-predicted vs measured small-tree (DBH<3) height increment.
    s.variant isa SoutheastAlaska && ak_regent_hcor_init!(s, isct, ind1, saved_dbh)
    # CA/SO/WS (ca/cratet.f:571, so/cratet.f:681, ws/cratet.f:770 REGENT(.FALSE.,1) label 40): no port until now ⇒
    # HCOR_init stayed 0 (CA FIA 1123865229290487: live DF small-tree scale factor 0.73, jl 1.00).
    s.variant isa CentralCalifornia && ca_regent_hcor_init!(s, isct, ind1, saved_dbh, _cur_avh)
    s.variant isa SouthCentralOregon && so_regent_hcor_init!(s, isct, ind1, saved_dbh, _cur_avh)
    s.variant isa WestSierra && ws_regent_hcor_init!(s, isct, ind1, saved_dbh, _cur_avh)
    s.variant isa EastCascades && ec_regent_hcor_init!(s, isct, ind1, saved_dbh, _cur_avh)   # ec/cratet.f:726
    (s.variant isa WestCascades || s.variant isa PacificNorthwest || s.variant isa Olympic) &&
        wcpn_regent_hcor_init!(s, isct, ind1, saved_dbh, _cur_avh)   # wc|pn/cratet.f:616, op/cratet.f:946

    # RMSQD for LS balmod (ls/regent.f REGCAL reads COMMON RMSQD): dense.f:216-221 computes it from TSUMD2 of the SECOND
    # (current-DBH) pass over IND1 incl. the cycle-0 dead records (only BA/RELDEN are swapped back to the backdated pass,
    # dense.f:222-232) — so it is the CURRENT-diameter live+dead QMD, NOT the backdated one. MEASURED live FVSls_new FIA
    # 1686722694290487 LSTART DENSE: TSUMD2 33195.79 / TPROB 2708.43 ⇒ RMSQD 3.5009 (jl backdated 2.9848 ⇒ GMOD 0.836 vs
    # 0.611 ⇒ HCOR 0.18 vs 0.10 ⇒ small WC heights 2-3% high from cycle 1).
    rmsqd_bd_hcor = let sd2c = 0f0, tpc = 0f0
        # dense.f DO 50 ISPC / DO 10 I3 over IND1, WK5 = D·(D·P)
        @inbounds for i in _cratet_ind1(s)
            dd = i <= t.n ? saved_dbh[i] : t.dbh[i]; pp = i <= t.n ? t.tpa[i] : dead_prob(s, i, t.n)
            sd2c += dd * (dd * pp); tpc += pp
        end
        tpc > 0f0 ? sqrt(sd2c / tpc) : 0f0
    end
    # restore current diameters + current-stand density (the backdating was local)
    @inbounds for i in 1:t.n; t.dbh[i] = saved_dbh[i]; end
    # CS/LS REGCAL BALMOD BA = the CRATET DENSE's backdated BA over IND1 incl. the cycle-0 dead, IMC=9 (HISTORY 8-9) at D=0
    # (dense.f:11-12 WK3=0), dead P x FINT/FINTM — eastern_cratet_ba (the init-crown COMMON BA). MEASURED live FVSls_new
    # FIA 1831986061290487: BA 54.5269 vs the history-8/9-inclusive sum 57.27 ⇒ EDH 3481 vs 3445 ⇒ HCOR -0.05 vs -0.04.
    bd_ba_hcor = bd_ba_cratet
    compute_density!(s; cratet_ind = s.variant isa BlueMountains)   # BM: CRATET IND ⇒ cycle-0 PCT/AVH (cratet.f:692)
    # BM REGENT(.FALSE.,1) small-tree HEIGHT calibration (bm/regent.f:657-829; cratet.f:667) — current dbh,
    # AVHT40 AVH (cycle-0 CRATET IND), RELDEN from the cratet.f:195 DENSE (stashed by crown_init_lstart_dead_inclusive!).
    s.variant isa BlueMountains && bm_regent_hcor_init!(s, isct, ind1)
    # NE small-tree HCOR height calibration (ne/regent.f:411-547). The Southern block above is SN-model-specific
    # (HTCALC ht_curve + SN REGYR=5); NE uses the NC-128 ne_htcalc + BALMOD·RELHTA and REGYR=10. Runs on the
    # CURRENT (restored) dbh/density — regent uses the current dbh, not the DG-backdated one. Each LHTCAL species
    # (all by default) regresses measured-vs-predicted small-tree (dbh<5) height growth: HCOR_init =
    # ln(Σ(HTG·SCALE3·P)/Σ(EDH·P)) with ≥NCALHT(5) obs; SCALE3=REGYR/FINTH=10/FINTH (default 5 ⇒ 2). Stays 0 for
    # a stand with no measured small-tree HTG (net01 carries measured DG, not HTG) ⇒ SN/CS + net01 unaffected.
    if s.variant isa Northeast
        b3ne = sd[:dg_b3]; avh = _cur_avh   # ne/cratet.f:529 AVHT40 (CRATET IND) feeds REGENT(.FALSE.,1) at :571 — no DENSE between
        ebau = zeros(Float32, 50); ne_badist!(ebau, s)
        scale3 = s.control.growth_finth > 0f0 ? 10f0 / s.control.growth_finth : 2f0   # REGYR(10)/FINTH(default 5)
        site = s.plot.sp_site_index
        let site = site, b3ne = b3ne, ebau = ebau, t = t   # let-bound captures (no Core.Box)
            _eastern_regcal!(s, c, t, isct, ind1, scale3, avh,
                sp -> ne_htcalc_htmax(sp, site[sp]),
                (sp, h) -> ne_htcalc_incr(sp, site[sp], ne_htcalc_age(sp, site[sp], h)),
                (sp, i) -> ne_balmod(b3ne[sp], ebau, t.dbh[i]))             # BALMOD (regent.f:485)
        end
    end
    # CS small-tree HCOR height calibration (cs/regent.f:422-540) — same structure as NE (D22) but cs_htcalc +
    # cs_balmod(b1,b2,b3, BAL, BA, d) with BAL=(1−PCT/100)·BA (PCT = t.crown_ratio, the BA percentile). REGYR=10.
    if s.variant isa CentralStates
        cb1 = sd[:balmod_b1]; cb2 = sd[:balmod_b2]; cb3 = sd[:balmod_b3]
        ba = bd_ba_hcor; avh = _cur_avh    # BACKDATED BA (regent.f reads the backdated stand BA, not current); AVH = cs/cratet.f:534 AVHT40 (CRATET IND)
        scale3 = s.control.growth_finth > 0f0 ? 10f0 / s.control.growth_finth : 2f0   # REGYR(10)/FINTH(default 5)
        site = s.plot.sp_site_index
        # BAL = (1−PCT/100)·BA (regent.f:450) with the BACKDATED PCT of the cratet.f:170 DENSE. Was a separate
        # re-percentile that kept the IMC=9 (FIA HISTORY 8) dead at full dbh (dense.f:86 zeroes it): CS
        # 1822394254290487 OH PCT 18.41 vs live 15.2 ⇒ HCOR −0.4744 vs −0.4723 ⇒ small-tree HTG −0.14% from cycle 1.
        let site = site, cb1 = cb1, cb2 = cb2, cb3 = cb3, pct = _cs_bd_pct, ba = ba, t = t
            _eastern_regcal!(s, c, t, isct, ind1, scale3, avh,
                sp -> cs_htcalc_htmax(sp, site[sp]),
                (sp, h) -> cs_htcalc_incr(sp, site[sp], cs_htcalc_age(sp, site[sp], h)),
                (sp, i) -> cs_balmod(cb1[sp], cb2[sp], cb3[sp], (1f0 - pct[i] / 100f0) * ba, ba, t.dbh[i]); ba = Float32(ba), pct = pct)
        end
    end
    # LS small-tree HCOR height calibration (ls/regent.f:419-560) — same structure as CS (D22) but the LS
    # variant hooks: ls_htcalc (MAPLS/LTBHEC via _ls_htcoef) + ls_balmod(sp, d, BA, RMSQD, ...) which reads the
    # stand BA + QMD (not BAL/PCT). regent.f reads the BACKDATED stand BA/QMD (same as cs/regent.f). REGYR=10,
    # SCALE3 = 10/FINTH. Each LHTCAL species (all by default) with ≥NCALHT(5) measured small-tree (dbh<5) HTG
    # observations gets HCOR_init = ln(Σ(HTG·SCALE3·P)/Σ(EDH·P)). Stays 0 with no measured small-tree HTG.
    # This was the port's LS omission: aspen (746) with measured height growth was under-grown ~1.6× (con=1
    # instead of exp(HCOR)) ⇒ dense aspen regen under-thinned/under-grew vs live FVS.
    # AVH (regent.f RELHTA = HT/AVH): ls/cratet.f:535 `CALL AVHT40` (over CRATET's IND, cratet.f:142/246) precedes the
    # DGDRIV at :540 and this REGENT(.FALSE.,1) at :577 with no DENSE between, so REGENT sees the SAME AVHT40 AVH as the
    # calibration DGF (`_cur_avh`), not the fresh-sort avg_height the compute_density! above leaves (they differ on a DBH
    # tie at the 40-TPA boundary). MEASURED vs FVSls_new: FIA 193770838010661 / 167071378020004 had every cycle-1 small-tree
    # HTG/DG 0.02-0.4% low (via HCOR_init) — bit-exact all cycles with the AVHT40 AVH. NE/CS REGENT calibration: same order.
    if s.variant isa LakeStates
        check = sd[:balmod_check]; mb1 = sd[:balmod_b1]; mb2 = sd[:balmod_b2]; mb3 = sd[:balmod_b3]
        mb4 = sd[:balmod_b4]; mc1 = sd[:balmod_c1]; mc2 = sd[:balmod_c2]; bamax1 = sd[:balmod_bamax1]
        ba = bd_ba_hcor; rmsqd = rmsqd_bd_hcor; avh = _cur_avh   # BACKDATED stand BA/QMD (ls/regent.f reads
        scale3 = s.control.growth_finth > 0f0 ? 10f0 / s.control.growth_finth : 2f0   # the backdated DENSE stand; REGYR(10)/FINTH(default 5)
        site = s.plot.sp_site_index
        let site = site, ba = ba, rmsqd = rmsqd, check = check, mb1 = mb1, mb2 = mb2, mb3 = mb3, mb4 = mb4, mc1 = mc1,
            mc2 = mc2, bamax1 = bamax1, t = t
            _eastern_regcal!(s, c, t, isct, ind1, scale3, avh,
                sp -> ls_htcalc_htmax(sp, site[sp]),
                (sp, h) -> ls_htcalc_incr(sp, site[sp], ls_htcalc_age(sp, site[sp], h)),
                (sp, i) -> ls_balmod(sp, t.dbh[i], ba, rmsqd, check, mb1, mb2, mb3, mb4, mc1, mc2, bamax1); ba = Float32(ba), qmd = Float32(rmsqd))
        end
    end
    # CR small-tree REGENT height calibration (cr/regent.f REGCAL:445-606). EDH = POTHTG·PCTRED·VIGOR·RHCON
    # (GENGYM potential HTG), aspen/paper-birch (sp20/28) use the Sheppard curve. HCOR_init = ln(Σ(HTG·SCALE3·P)/
    # Σ(EDH·P)) with ≥NCALHT(5) measured dbh<5 HTG. Runs on the CURRENT restored stand (regent uses current dbh).
    # Without this jl held con=1.0 (HCOR=0) ⇒ small-tree height under-grew (sp5 WF con 1.0 vs live 1.047).
    tr = s.variant isa CentralRockies && dbg(s, "REGENT"); tr && rg_head(s, s.variant, 0f0, 0f0)
    if s.variant isa CentralRockies && s.control.growth_ifinth != 0             # regent.f:461 IF(IFINTH.EQ.0) GOTO 95
        htadj = sd[:st_htadj]; lo = sd[:site_lo]; hi = sd[:site_hi]
        scale3 = 10f0 / s.control.growth_finth                                          # regent.f:462 SCALE3=REGYR(10)/FINTH
        # regent.f:466 X=AVH·(RELDEN/100). cr/cratet.f runs no AVHT40 before REGENT (:590), so AVH AND RELDEN are both
        # the cratet.f:175 backdating DENSE's (dead-inclusive, IMC=9 at D=0, pre-dub heights) — the crown-init snapshot.
        # The former ad-hoc recompute (stand_ccf/stand_top_height on the backdated list) gave X 1.0441× live's PCTRED
        # on the REGCAL fixture (AVH 61.6009 / RELDEN 159.3665 = live exactly from the snapshot).
        xd = c.cratet_avh * (c.cratet_relden / 100f0); xd > 300f0 && (xd = 300f0)
        pctred = _CR_AB[1] + xd*(_CR_AB[2] + xd*(_CR_AB[3] + xd*(_CR_AB[4] + xd*(_CR_AB[5] + xd*_CR_AB[6]))))
        pctred > 1f0 && (pctred = 1f0); pctred < 0.01f0 && (pctred = 0.01f0)
        tr && t.n > 0 && rpt(s, _RW_9989, c.cratet_avh, c.cratet_relden, xd, pctred)
        @inbounds for sp in 1:MAXSP
            i1 = isct[sp, 1]; (i1 == 0 || !_lhtcal(s, sp)) && continue
            i2 = isct[sp, 2]
            si = s.plot.sp_site_index[sp]
            si > hi[sp] && (si = hi[sp]); si <= lo[sp] && (si = lo[sp] + 0.5f0)
            relsi = (si - lo[sp]) / (hi[sp] - lo[sp]); rsimod = 0.5f0 * (1f0 + relsi)
            pothtg = s.plot.sp_site_index[sp] / (15f0 - 4f0 * relsi) * htadj[sp]        # SITEAR (unclamped), regent.f:534
            ivf = sp in _CR_IVFLAG
            tr && cr_rg_species!(s, sp)
            snx = 0f0; sny = 0f0; snp = 0f0; nh = 0
            for k in i1:i2
                i = ind1[k]
                t.dbh[i] >= 5f0 && continue                       # large trees excluded (regent.f:454)
                hstart = s.control.growth_ihtg < 2 ? t.height[i] - t.ht_growth[i] : t.height[i]   # cr/regent.f:523 IF(IHTG.LT.2) H=H-HTG
                hstart < 0.01f0 && continue
                if sp == 20 || sp == 28                           # aspen/paper birch Sheppard curve (regent.f:542-549)
                    # AG1 = INVERSE Sheppard from the start height H (regent.f:542), NOT birth_age — the
                    # calibration path derives the age from height (the growth path uses ABIRTH; the REGCAL
                    # path inverts the curve). Using birth_age gave a ~30% wrong EDH ⇒ con over-shrunk (0.14
                    # vs live ~0.19) ⇒ aspen regen height under-grew.
                    ag1 = fpow(hstart * 12f0 * 2.54f0 / 26.9825f0, 0.8509f0)
                    ag2 = ag1 + 10f0
                    h2 = 26.9825f0 * fpow(ag2, 1.1752f0) / (2.54f0 * 12f0)
                    edh = (h2 - hstart) * rsimod * _rhcon(s, sp) * 0.75f0
                    edh < 0f0 && (edh = 0f0)
                else
                    xc = Float32(t.crown_pct[i]) / 100f0          # VIGOR from crown ratio (regent.f:531)
                    vigor = 150f0 * fpow(xc, 3f0) * fexp(-6f0 * xc) + 0.3f0
                    vigor > 1f0 && (vigor = 1f0)
                    ivf && (vigor = 1f0 - (1f0 - vigor) / 3f0)
                    edh = pothtg * pctred * vigor * _rhcon(s, sp)  # regent.f:536
                end
                tr && rw_vigor!(s, i, ivf, edh)
                t.ht_growth[i] < 0.001f0 && continue              # no measured HTG (regent.f:551)
                snp += t.tpa[i]                                   # SNP=SNP+P
                snx += edh * t.tpa[i]
                sny += t.ht_growth[i] * scale3 * t.tpa[i]         # TERM = HTG·SCALE3 (regent.f:552)
                nh += 1
                tr && rw_cal!(s, i, sp, hstart, 0f0, edh, t.ht_growth[i] * scale3)
            end
            tr && rpt(s, _EA_9992, sp, snp, snx, sny)
            sm_cal_skip!(s, sp, nh) && continue   # NCALHT
            cornew = (sny / snp) / (snx / snp)                    # cr/regent.f:586-591 SNX=SNX/SNP; SNY=SNY/SNP; CORNEW=SNY/SNX
            cornew <= 0f0 && (cornew = 1f-4)
            cornew = sm_cal_trap!(s, sp, nh, cornew)
            c.htg_cor_init[sp] = flog(cornew)              # HCOR(ISPC)=ALOG(CORNEW) → glibc logf
        end
    end
    # UT regent mode-40 small-tree HEIGHT calibration (ut/regent.f:589-766, LSTART pass). For each species with
    # ≥NCALHT(5) sub-5" trees carrying a measured height increment, HCOR_raw = ln(Σ(HTG·SCALE3·P)/Σ(EDH·P)):
    # observed = the measured increment scaled to 10-yr (HTG·SCALE3, SCALE3=REGYR/FINTH), predicted EDH = the
    # UT small-tree POTHTG·PCTRED·VIGOR on the BACKDATED height H−HTG and BACKDATED stand density (RHCON=1).
    # RAW HCOR → htg_cor_init; the shared dgdriv attenuation below produces htg_cor_small = WCI + cormlt_h·
    # (HCOR_init − WCI). Without it UT small trees ran CON=1 ⇒ up to ~2× under-prediction of the woodland (GO/PJ)
    # small-tree HTG (hence DG, since DG∝HTG on the PJ linear-DK) ⇒ dense woodland stands stalled at QMD ~1.6"
    # instead of self-thinning to ~6" (#199, stand 317272705489998 QMD 1.6 vs live 6.0). Trapped to CORNEW∈
    # [0.0821,12.1825]. Validated vs FVSut_g16 mode-40 dumps: GO N=5, MEANX 0.44181, MEANY 1.11111, CORNEW
    # 2.51492 ⇒ HCOR_raw 0.92224; applied 0.699 ⇒ growth CON 2.012 (bit-exact vs the growth-phase RGDUMP).
    tr = _ut_cal && dbg(s, "REGENT"); tr && rg_head(s, s.variant, 0f0, 0f0)
    if _ut_cal && s.control.growth_ifinth != 0                             # regent.f:596 IF(IFINTH.EQ.0) GOTO 95
        sd_ut = s.coef.species; slo_ut = sd_ut[:site_lo]; shi_ut = sd_ut[:site_hi]
        scale3 = 10f0 / s.control.growth_finth                             # regent.f:597 SCALE3=REGYR(10)/FINTH
        # regent.f:601 X=AVH·(RELDEN/100): AVH = ut/cratet.f:658 AVHT40 (current), RELDEN = the cratet.f:250
        # backdating DENSE's (crown-init snapshot, dead-inclusive).
        xd = _cur_avh * (c.cratet_relden / 100f0); xd > 300f0 && (xd = 300f0)
        ab = UT_RG_AB
        pctred = ab[1] + xd*(ab[2] + xd*(ab[3] + xd*(ab[4] + xd*(ab[5] + xd*ab[6]))))
        pctred > 1f0 && (pctred = 1f0); pctred < 0.01f0 && (pctred = 0.01f0)
        tr && t.n > 0 && rpt(s, _RW_9989, _cur_avh, c.cratet_relden, xd, pctred)
        @inbounds for sp in 1:24
            i1 = isct[sp, 1]; (i1 == 0 || !_lhtcal(s, sp)) && continue
            i2 = isct[sp, 2]
            sj = s.plot.sp_site_index[sp]                     # SITEAR (raw, unclamped) — same as growth path
            si = sj; si > shi_ut[sp] && (si = shi_ut[sp]); si <= slo_ut[sp] && (si = slo_ut[sp] + 0.5f0)
            relsi = (si - slo_ut[sp]) / (shi_ut[sp] - slo_ut[sp]); rsimod = 0.5f0 * (1f0 + relsi)
            isconif = sp <= 5 || (7 <= sp <= 10) || sp == 23
            tr && ut_rg_species!(s, sp, true)
            snx = 0f0; sny = 0f0; snp = 0f0; nh = 0
            for k in i1:i2
                i = ind1[k]
                t.dbh[i] >= 5f0 && continue                   # backdated DBH<5 (regent.f:652)
                hg = t.ht_growth[i]; hg < 0.001f0 && !tr && continue # measured HTG required (regent.f:721)
                hb = s.control.growth_ihtg < 2 ? t.height[i] - hg : t.height[i]   # ut/regent.f:652 IF(IHTG.LT.2) H=H-HTG
                hb < 0.01f0 && continue
                local edh::Float32
                if sp == 6                                    # aspen — Sheppard inverse from backdated H (regent.f:685-693)
                    ag1 = fpow(hb * 12f0 * 2.54f0 / 26.9825f0, 0.8509f0)   # ut/regent.f:685 REAL**REAL = powf
                    ag2 = ag1 + 10f0
                    h2 = (26.9825f0 * fpow(ag2, 1.1752f0)) / (2.54f0 * 12f0)
                    edh = (h2 - hb) * rsimod * _rhcon(s, sp) * 0.75f0; edh < 0f0 && (edh = 0f0)
                else
                    xc = Float32(t.crown_pct[i]) / 100f0
                    vigor = 150f0 * fpow(xc, 3f0) * fexp(-6f0 * xc) + 0.3f0; vigor > 1f0 && (vigor = 1f0)   # ut/regent.f:658 (150.0*(X**3.0)*EXP(-6.0*X))+0.3 — powf/expf
                    (11 <= sp <= 17 || sp == 24) && (vigor = 1f0 - (1f0 - vigor) / 3f0)
                    pothtg = isconif ? sj / 5f0 : (sj / 5f0) * (sj * 1.5f0 - hb) / (sj * 1.5f0) * 0.83f0
                    edh = pothtg * pctred * vigor * _rhcon(s, sp)   # regent.f:676
                end
                if tr
                    rw_vigor!(s, i, _ut_cut(sp), edh); v = _rg_vigor(t.crown_pct[i]); _mrep(s).e[:ut_vigor] = _ut_cut(sp) ? 1f0 - (1f0 - v) / 3f0 : v
                    hg < 0.001f0 && continue
                    rw_cal!(s, i, sp, hb, 0f0, edh, hg * scale3)
                end
                term = hg * scale3
                pr = t.tpa[i]
                snx += edh * pr; sny += term * pr; snp += pr; nh += 1
            end
            tr && rpt(s, _EA_9992, sp, snp, snx, sny)
            sm_cal_skip!(s, sp, nh) && continue   # NCALHT
            snx /= snp; sny /= snp
            cornew = snx != 0f0 ? sny / snx : 1f0
            cornew <= 0f0 && (cornew = 1f-4)
            cornew = sm_cal_trap!(s, sp, nh, cornew)
            c.htg_cor_init[sp] = flog(cornew)              # ut/regent.f:755 HCOR(ISPC)=ALOG(CORNEW) → glibc logf
        end
    end
    # IE PI/JU (sp15/16) small-tree height calib: NO regent HCOR block needed, and it is ALREADY CORRECT.
    # sp15's own regent REGCAL gets N=4 < NCALHT(5) and skips (htg_cor_init=0 — jl matches live). Live's
    # HCOR(15)=0.1436 is a SPILLOVER from the DIAMETER COR (dgdriv.f:183-205: WCI=0.5·COR, HCOR=WCI·(1−CORMLT)),
    # which the htg_cor_small formula below (dg_cor_goal + cormlt_h·(htg_cor_init − dg_cor_goal)) already
    # implements. VERIFIED: jl dg_cor[15]=1.186 / dg_cor_goal=0.593 (=live WCI) ⇒ htg_cor_small[15]=0.14366 ⇒
    # regent CON=1.0·exp=1.15449 == live CON 1.1545 BIT-EXACT. PI/JU is bit-exact-or-cornered: on a PHYSICAL
    # pinyon stand the deterministic HTGR1 (pre-ZZRAN height growth) jl==live to ±0.0001 in the growing regime;
    # per-tree DG + CON also match. The .sum spread is the accepted ZZRAN + tripling residual (ch9) — AMPLIFIED
    # for pinyon because the linear DK maps the ZZRAN-perturbed H→DBH (live draws per-triple-copy, jl once+triples).
    # NOT a growth/calib/crown/mortality bug. See [[fvsjl-ie-variant-port]].
    # BC V2 (LV2ATV) small-tree HEIGHT calibration (regent.f REGCAL:1783-1922). HCOR = ln(Σ(HTG·SCALE3·P)/
    # Σ(EDH·P)) over N≥NCALHT(5) trees with measured HTG>0.001, DBH<5, backdated H≥1.37m. NPER=1 (FINTH=5 ⇒
    # single-subcycle EDH, no density projection): EDH = exp(RHCON + RHLH·ln(H_bd) + RHCCF·RELDEN + RHBAL·BAL),
    # BAL = BA·(100−PCT)·0.0001. HCOR=htg_cor_init; the attenuation below (htg_cor_small) applies it. Without
    # this jl's htg_cor stayed 0 ⇒ V2 small-tree under-grew (essf HCOR(14)=0.5439). VERIFIED via FVSbc RGHCOR14.
    if s.variant isa BritishColumbia
        _bc_zone, _bc_series = bc_stand_zone(s)
        # regent.f:1105-1121 NTYR = IFINTH at LSTART ⇒ NPER 5-year subcycles (KPER), and :1705-1734 (IFINTH > 5) the DO 49 BA/CCF
        # projection to each subcycle's start from the backdated DBH WK3 and the DO-220 DG (CCFCAL at D1 and D2 with PROB).
        _bc_banext, _bc_rdnext = bc_regcal_density(s, _bc_bd_ba, _bc_bd_relden)
        _bc_nper = length(_bc_banext)
        _rgt && bc_rg_cal!(s, _bc_bd_ba, _bc_bd_relden, _bc_nper)
        if bc_lv2atv(_bc_zone)
            ba_c = _bc_bd_ba; relden_c = _bc_bd_relden       # BACKDATED stand (REGCAL uses the past-period stand)
            _bc_pct = _bc_bd_pct                              # BACKDATED percentile
            scale3 = s.control.growth_finth > 0f0 ? 5f0 / s.control.growth_finth : 1f0
            regch = bc_v2_regch(s.plot.aspect, s.plot.slope)
            @inbounds for sp in 1:MAXSP
                _rgt && sp <= 15 && rptl(s, "REGENT: BEFORE GOTO 90 TEST")
                i1 = isct[sp, 1]; (i1 == 0 || !_lhtcal(s, sp)) && continue
                _rgt && rptl(s, "REGENT: LHTCAL(ISPC), STG%FIT(ISPC)", true, s.calib.bc_stg_ip[sp] > 0)
                i2 = isct[sp, 2]
                rhcon_sp = bc_v2_rhcon_sei(s, sp, regch)
                snx = 0f0; sny = 0f0; snp = 0f0; nh = 0
                for k in i1:i2
                    i = ind1[k]
                    t.dbh[i] >= 5f0 && continue
                    h_bd = t.height[i] - t.ht_growth[i]           # backdated H (IHTG<2)
                    h_bd < 1.37f0 * 3.28084f0 && continue         # H ≥ 1.37 m (regent.f:1809; MtoFT)
                    t.ht_growth[i] < 0.001f0 && continue          # measured HTG present
                    # bc/regent.f:1816-1826 DO 55 J=1,NPER: BAL=BAJ·(100−PCT)·0.0001, EDH=EXP(BHAB + BLH*ALOG(HK) + BCCF*RDJ + BBAL*BAL)
                    # (expf/logf), HK=HK+EDH (:1862); then EDH=HK-H (:1865) ⇒ the Float32 round trip, not the sum of the EDHs.
                    hk = h_bd
                    _rgt && bc_rg_cal_rec!(s, i, hk)
                    for j in 1:_bc_nper
                        bal = _bc_banext[j] * (100f0 - _bc_pct[i]) * 0.0001f0; hk0 = hk
                        hk += fexp(rhcon_sp + BC_RG_V2_RHLH[sp]*flog(hk) +
                                   BC_RG_V2_RHCCF[sp]*_bc_rdnext[j] + BC_RG_V2_RHBAL[sp]*bal)
                        if _rgt
                            rptl(s, "REGENT: BAJ= ", _bc_banext[j]); rptl(s, "REGENT: RDJ= ", _bc_rdnext[j]); rptl(s, "REGENT: BAL1= ", bal)
                            rptl(s, "REGENT: EDH1= ", fexp(rhcon_sp + BC_RG_V2_RHLH[sp]*flog(hk0) + BC_RG_V2_RHCCF[sp]*_bc_rdnext[j] + BC_RG_V2_RHBAL[sp]*bal))
                        end
                    end
                    edh = hk - h_bd
                    snp += t.tpa[i]                               # SNP=SNP+P
                    snx += edh * t.tpa[i]
                    sny += t.ht_growth[i] * scale3 * t.tpa[i]
                    nh += 1
                    _rgt && rpt(s, _BC_9001, _nplt(s), i, sp, h_bd, t.dbh[i], Int(t.crown_pct[i]), _bc_pct[i], relden_c, rhcon_sp, edh, t.ht_growth[i] * scale3)
                end
                _rgt && rpt(s, _BC_9010, sp, snp, snx, sny)
                sm_cal_skip!(s, sp, nh) && continue   # NCALHT
                cornew = (sny / snp) / (snx / snp)                # bc/regent.f:1899-1906 SNX=SNX/SNP; SNY=SNY/SNP; CORNEW=SNY/SNX
                cornew <= 0f0 && (cornew = 1f-4)
                cornew = sm_cal_trap!(s, sp, nh, cornew)
                c.htg_cor_init[sp] = flog(cornew)          # bc/regent.f:1908 HCOR(ISPC)=ALOG(CORNEW) → glibc logf
            end
        else
            # V3 (ICH/IDF/SBS/SBPS) small-tree HEIGHT calibration (regent.f:1775-1925): the same sums with the V3 EDH —
            # the log-linear ST_COEF model (:1836-1841) or, in an SBS zone, the logistic one over the SBSCC partition of the
            # CURRENT records (:1748-1772, :1828-1834; no MAX(CCFL,36) floor here). A species without an ST_COEF fit leaves
            # at :1779 (GO TO 90) before N is counted ⇒ no NUMCAL/CORTEM. HCOR is computed but only the V2 growth reads it
            # (regent.f:1301), so for V3 it reaches only the FVS27 trap and the FVS_CalibStats 'SM' rows.
            ba_c = _bc_bd_ba; relden_c = _bc_bd_relden; _bc_pct = _bc_bd_pct
            scale3 = s.control.growth_finth > 0f0 ? 5f0 / s.control.growth_finth : 1f0
            ipst, rhcon = bc_regcons!(s)
            sbs = bc_sthg_logistic(_bc_zone)                  # :1755/:1831 SBS (+ SBPS, the patched routing)
            sbscc1, sbscc2, sbsccf = sbs ? bc_sbs_ccf(s, t.n) : (Float32[], Float32[], 0f0)
            asp = s.plot.aspect; slp = s.plot.slope
            @inbounds for sp in 1:min(MAXSP, length(ipst))
                _rgt && sp <= 15 && rptl(s, "REGENT: BEFORE GOTO 90 TEST")
                i1 = isct[sp, 1]; (i1 == 0 || !_lhtcal(s, sp)) && continue
                ipst[sp] < 1 && continue                          # :1779 .NOT. STG%FIT(ISPC) ⇒ GO TO 90
                _rgt && rptl(s, "REGENT: LHTCAL(ISPC), STG%FIT(ISPC)", true, true)
                i2 = isct[sp, 2]
                snx = 0f0; sny = 0f0; snp = 0f0; nh = 0
                for k in i1:i2
                    i = ind1[k]
                    t.dbh[i] >= 5f0 && continue
                    h_bd = t.height[i] - t.ht_growth[i]
                    h_bd < 1.37f0 * 3.28084f0 && continue
                    t.ht_growth[i] < 0.001f0 && continue
                    hk = h_bd                                     # DO 55 J=1,NPER (:1816-1863): the V3 EDH reads H, not HK
                    _rgt && bc_rg_cal_rec!(s, i, hk)
                    for j in 1:_bc_nper
                        rdj = _bc_rdnext[j]
                        hk += if sbs                              # :1828-1835 CCFS/CCFL with RDJ = RDNEXT(J)
                            bc_v3_sthg_sbs(ipst[sp], h_bd, (sbscc2[i]*rdj)/sbsccf,
                                           ((sbsccf - sbscc1[i])*rdj)/sbsccf, rhcon[sp], asp, slp; ccfl_floor = false)
                        else                                      # :1823 BAL=(1-PCT/100)·BAJ
                            bc_v3_sthg(sp, ipst[sp], h_bd, (1f0 - _bc_pct[i] / 100f0) * _bc_banext[j], rdj, rhcon[sp],
                                       asp, slp; guard = false)
                        end
                        _rgt && bc_rg_cal_edh!(s, sp, ipst[sp], h_bd, _bc_banext[j], rdj, (1f0 - _bc_pct[i] / 100f0) * _bc_banext[j], rhcon[sp],
                                               sbs ? bc_v3_sthg_sbs(ipst[sp], h_bd, (sbscc2[i]*rdj)/sbsccf, ((sbsccf - sbscc1[i])*rdj)/sbsccf, rhcon[sp], asp, slp; ccfl_floor = false) : nothing)
                    end
                    edh = hk - h_bd                               # HK=HK+EDH (:1862); EDH=HK-H (:1865)
                    snp += t.tpa[i]
                    snx += edh * t.tpa[i]
                    sny += t.ht_growth[i] * scale3 * t.tpa[i]
                    nh += 1
                    _rgt && rpt(s, _BC_9001, _nplt(s), i, sp, h_bd, t.dbh[i], Int(t.crown_pct[i]), _bc_pct[i], relden_c, rhcon[sp], edh, t.ht_growth[i] * scale3)
                end
                _rgt && rpt(s, _BC_9010, sp, snp, snx, sny)
                sm_cal_skip!(s, sp, nh) && continue
                cornew = (sny / snp) / (snx / snp)
                cornew <= 0f0 && (cornew = 1f-4)
                sm_cal_trap!(s, sp, nh, cornew)
            end
        end
    end
    return s
end

"""
    dgdriv_attenuate_cor!(s, elapsed, sfint)

{v}/dgdriv.f:186-205 ({oc,op}/dgdriv.f:494-513): COR and HCOR move from their first value to the goal WCI = COR/2, every variant alike.
`elapsed` = years from the inventory to the start of the cycle.
"""
function dgdriv_attenuate_cor!(s::StandState, elapsed::Float32, sfint::Float32)
    c = s.calib
    cormlt = fexp(-0.02773f0 * elapsed)               # dgdriv.f:192 CORMLT=EXP(-0.02773*SFINT) (expf)
    # The REGENT small-tree height calibration HCOR rides the SAME WCI attenuation as the
    # diameter COR (dgdriv.f:188-194) but on the elapsed-at-END-of-period clock (cycle+1):
    # HCOR = WCI + cormlt_h·DIFH, DIFH = HCOR_init − WCI (set at ICYC=1). This runs for LDGCAL
    # species, and LDGCAL defaults TRUE for ALL species (grinit.f:102; only
    # NOCALIB turns it off), so it always runs here. For a species with NO diameter
    # calibration WCI=0, so the height calibration DECAYS as cormlt_h·HCOR_init (it is NOT held
    # constant — that was the bug); for one with no height calibration HCOR_init=0, reducing to
    # the WCI·(1−cormlt_h) progression. HCOR is SEPARATE from the large-tree HTGF term HTCON
    # (`htg_cor`, from the HCOR2 keyword, 0 for snt01). HCOR_init is computed by the regent
    # regression in `calibrate_diameter_growth!`.
    cormlt_h = fexp(-0.02773f0 * (elapsed + sfint))   # elapsed at END of this period (cumulative)
    # dgdriv.f:186-205 (every variant): `I1=ISCT(ISPC,1); IF(I1.EQ.0) GO TO 50` precedes the attenuation, so a species
    # with no records this cycle keeps its previous COR/HCOR — which ESTAB's REGENT then uses for that species' new
    # regeneration (MEASURED FVSie_g16 1627682513290487 thinbba: the 2031 thin removed every WH, the cycle-2 attenuation
    # skipped WH ⇒ HCOR 0.00339259 (cycle 1) for the new WH seedlings; jl attenuated to 0.0059646 ⇒ HtG +0.26%).
    species_sort!(s)
    isct = s.control.sp_count_tab
    # jl applies dgdriv's attenuation lazily at the START of the next cycle (the COR a cycle's DGF uses is the one the previous
    # cycle's DGDRIV left). dgdriv.f:186-205 updates COR only for a species with records at THAT DGDRIV, so the update for
    # this cycle is applied iff the species was present at the previous one — even when it is absent now (the value then waits
    # for the species' return): MEASURED FVSws_g16 7689398010901 thinbba, species 29 (all thinned at the cycle-2 CUTS, back
    # as sprouts in cycle 3): COR0/COR1 trace -0.0673 (cycle 1) -> -0.05918458 (the cycle-1 update, no update in cycle 2),
    # DGF CONSPP -1.485131 in cycle 3; jl re-curved it to -0.0530 (CONSPP -1.4789) every cycle. The HCOR update is the
    # same-cycle one (ESTAB/REGENT read it after DGDRIV) and needs the species present now.
    @inbounds for sp in 1:MAXSP
        present = !(sp <= size(isct, 1) && isct[sp, 1] == 0)
        if elapsed == 0f0 ? present : c.dg_cor_present[sp]
            c.dg_cor[sp] = c.dg_cor_goal[sp] + cormlt * c.dg_cor_goal[sp]
        end
        present && (c.htg_cor_small[sp] = c.dg_cor_goal[sp] + cormlt_h * (c.htg_cor_init[sp] - c.dg_cor_goal[sp]))
        c.dg_cor_present[sp] = present
    end
    return s
end

"""
    dgdriv_autcor!(s) -> (corr, pvmlt, vmlt)

dgdriv.f:111-118, every growth cycle: PVMLT = VMLT of the cycle before, CALL AUTCOR(COVMLT,VMLT), CORR = COVMLT/SQRT(VMLT*PVMLT).
"""
function dgdriv_autcor!(s::StandState)
    c = s.calib
    # per-cycle ARMA multipliers: AUTCOR(new, old) where `new` = THIS cycle's period and
    # `old` = the PREVIOUS cycle's period (dgdriv.f). For uniform 5-yr cycles both are 5
    # (unchanged); a non-uniform TIMEINT/CYCLEAT schedule (e.g. a 10-yr cycle following a
    # 5-yr one) needs new=10, old=5 — using the base YR for both under-grows the long cycle.
    # The FIRST cycle's `old` is the MEASUREMENT base period = the variant's YR (5 SN, 10 NE),
    # NOT a hardcoded 5 — covmlt=AUTCOR(YR,YR).covar drives CORR; using 5 for NE under-counts it
    # (corr 0.148 vs FVS 0.181 ⇒ a residual serial-correlation DG error). SN unchanged (YR=5).
    cyc = Int(s.control.cycle)
    newp = max(1, cycle_period_at(s.control, cyc))
    # The FIRST projection cycle's `old` period is the DG MEASUREMENT period (dgdriv PVMLT basis) — the GROWTH
    # keyword FINT when overridden from its universal 5-yr default, else the variant native YR (htg_period:
    # 5 SN / 10 NE). Live-stamped: growth_fint10 (GROWTH 10) ⇒ AUTCOR(new=5, old=10) CORR=0.3906, not
    # AUTCOR(5,5)=0.3196 — the ~0.4% cuft growth_fint residual (D2). Default (growth_fint=5) is unchanged for
    # both variants (SN old=5, NE old=10), so every bit-exact scenario stays bit-exact.
    # Use the EXPLICIT DG measurement period (FVS OLDFNT) when one was given — via a GROWTH card OR the
    # FIA-DB DG_MEASURE column (both set `growth_dg_set`). The old `growth_fint != 5f0` test discarded an
    # explicit 5 (indistinguishable from the universal default 5), wrongly falling back to the variant YR:
    # for LS/CS/NE (htg_period 10) an FIA stand's DG_MEASURE=5 became oldp=10, so the first-cycle serial-
    # correlation CORR used AUTCOR(NOLD=10)=0.181 instead of FVS's AUTCOR(NOLD=5)=0.148 — a ~3% over-high
    # tripled-record DG that over-projected the self-thinning QMD (live dgdriv.f DG(I) stamp; see
    # [[fvsjl-ls-morts-growth-projection-bug]]). `growth_dg_set` distinguishes an explicit 5 from the default.
    # Default = grinit's FINT (grincr.f: ICYC=1 ⇒ OLDFNT=FINT), via dg_measure_period — equal to YR everywhere
    # except NC (YR=5, FINT=10: measured live CORR 0.3906 = AUTCOR(5,10), jl had AUTCOR(5,5)=0.3196).
    # autcor.f:21 `NOLD = INT(OLDFNT)` TRUNCATES: a fractional FIA DG_MEASURE (e.g. 4.9, FIA FVS-prep 3.0.1) gives
    # NOLD=4, not 5. MEASURED FVSls_up/_new FIA 100191223010661 (DG_MEASURE 4.9): live = AUTCOR(NOLD=4); jl rounded to 5.
    meas_fint = (s.control.growth_dg_set && s.control.growth_fint > 0f0) ?
                trunc(Int, s.control.growth_fint) : Int(dg_measure_period(s.variant))
    oldp = cyc == 0 ? meas_fint : max(1, cycle_period_at(s.control, cyc - 1))
    covmlt, vmlt = autcor(newp, oldp, _stand_bjrho(s))
    pvmlt = c.vmlt > 0f0 ? c.vmlt : vmlt
    corr = covmlt / sqrt(vmlt * pvmlt)
    c.vmlt = vmlt   # FVS dgdriv.f:116 PVMLT=VMLT carry (uniform 5-yr unaffected)
    return corr, pvmlt, vmlt
end

"dgdriv.f:153-166 for one species: the standard deviations and the serial correlation of the DDS residual, SSIGMA, RHO and RHOCP."
@inline function dgdriv_sigma(vardg::Float32, corr::Float32, pvmlt::Float32, vmlt::Float32)
    # ssigma/rho `log` routed through the C library (flog) so SSIG matches FVS's ALOG bit-exactly
    # (dgf.f). dgscor's rejection `|FRM|>DGSD·SSIG` is DISCONTINUOUS in SSIG — a libm-log ULP could flip a
    # borderline accept/reject and desync the draw stream — so matching FVS's exact log is the FAITHFUL choice.
    # Proven SAFE + inert (2026-07-05): snt01 bit-exact + full suite unchanged after routing ⇒ the old memory
    # warning "routing ssigma/rho desyncs the RNG" was WRONG (openlibm==gfortran for these vardg ranges), and
    # it DECONFOUNDS the sp33/65 DGSCOR tail: NOT the ssigma log ⇒ it's the upstream WK2 past-dbh/WK3 calib. sqrt stays IEEE.
    evarp1 = (sqrt(1f0 + 4f0 * vardg * pvmlt) + 1f0) / 2f0
    sig1   = sqrt(flog(max(evarp1, 1f0 + eps(Float32))))
    evarp2 = (sqrt(1f0 + 4f0 * vardg * vmlt) + 1f0) / 2f0
    ssigma = sqrt(flog(max(evarp2, 1f0 + eps(Float32))))
    rho = (sig1 > 0f0 && ssigma > 0f0) ?
          flog(1f0 + corr * sqrt((evarp1 - 1f0) * (evarp2 - 1f0))) / (sig1 * ssigma) : 0f0
    rhocp = sqrt(max(1f0 - rho * rho, 0f0))
    return ssigma, rho, rhocp
end

"""
    trip_stash(nlive, dgU, dgL, rnU, rnL) -> NamedTuple

What DGDRIV, HTGF and REGENT set for the two copies of each record before TRIPLE makes them (`triple_records!`).
"""
function trip_stash(nlive::Int, dgU::Vector{Float32}, dgL::Vector{Float32}, rnU::Vector{Float32}, rnL::Vector{Float32})
    # htgU/htgL/is_small carry the small-tree (REGENT) tripled-record overrides that
    # `small_tree_growth!` fills after height growth (large-tree records keep is_small
    # = false and inherit the central HTG via copy_tree!).
    htgU = zeros(Float32, nlive)
    htgL = zeros(Float32, nlive)
    is_small = falses(nlive)
    # htg_copy marks large-tree records whose tripled copies carry a PER-COPY height increment
    # recomputed from the copy's spread DG (htgf.f triple branch, lines 317-347: HTG(ITFN)=
    # EXP(CON+HDGCOF*ALOG(DG(ITFN)))+BIAS for the NI-section species). Only the IE per-copy pass
    # (`ie_triple_htg!`) sets it; other variants leave it false ⇒ their large-tree copies keep the
    # central HTG via copy_tree! exactly as before (gate byte-identical).
    htg_copy = falses(nlive)
    # dbh0/bumpU/bumpL: per-copy direct DBH assignment by REGENT for sub-4.5' records (bm/regent.f:395-397
    # `DG(K)=0; DBH(K)=D+0.001*HK`, K = the copy's future slot — TRIPLE copies neither DBH nor DG). Only BM's
    # small_tree_growth! fills them (dbh0 = the central record's pre-REGENT DBH, 0 = untouched); all-zero
    # leaves triple_records! copying the central DBH exactly as before.
    dbh0  = zeros(Float32, nlive)
    bumpU = zeros(Float32, nlive)
    bumpL = zeros(Float32, nlive)
    # crU/crL: a copy's OWN crown when REGENT's DUBSCR block (ie/regent.f:999-1021 `ICR(K)=ICRK`) gives the copy a
    # crown different from the central's final one; −1 = inherit the central's (copy_tree!). IE only.
    crU = fill(Int32(-1), nlive)
    crL = fill(Int32(-1), nlive)
    # per-copy DIRECT DBH (REGENT HK<4.5 ⇒ DBH(K)=…, DG(K)=0, regent.f:881); −1 = not set (the copy grows by dgU/dgL)
    dbhU = fill(-1f0, nlive)
    dbhL = fill(-1f0, nlive)
    return (nlive = nlive, dgU = dgU, dgL = dgL, rnU = rnU, rnL = rnL,
            htgU = htgU, htgL = htgL, is_small = is_small, htg_copy = htg_copy,
            dbhU = dbhU, dbhL = dbhL,
            dbh0 = dbh0, bumpU = bumpU, bumpL = bumpL, crU = crU, crL = crL)
end

"""
    diameter_growth!(state, ::Southern; sfint=5f0)

Variant hook: compute each tree's periodic diameter growth into `trees.diam_growth`
(DGDRIV growth mode, sn/dgdriv.f). `DG = sqrt(d_ib² + exp(ln DDS)·frm) − d_ib`,
where `frm = exp(raw)`. While tripling is active (snt01 early cycles, `tripling=true`)
the serial-correlation factor is DETERMINISTIC — `raw = FM·ssigma·rhocp + corr·OLDRN`
(dgdriv.f:90,117, FM=−0.14228); once tripling stops it is the stochastic `dgscor!`
(BACHLO + AR(1)). COR is attenuated each cycle toward its goal (WCI). Trees are
walked in species-sorted order to keep any RNG draws bit-exact. `sfint = IY[icyc+1]−IY[1]`.
"""
const DG_FM = -0.14228f0      # tripling mid-record variance factor (dgdriv.f FM)
const DG_FU =  1.271f0        # tripling upper-record factor (dgdriv.f FU)
const DG_FL = -1.549f0        # tripling lower-record factor (dgdriv.f FL)

function diameter_growth!(s::StandState, ::AbstractVariant; sfint::Float32 = 5f0,
                          tripling::Bool = true)
    t, c = s.trees, s.calib
    sd = s.coef.species
    bark_a = s.calib.bark_a; bark_b = s.calib.bark_b
    # CR uses its own IMAP bark (cr_bratio), not the linear calib.bark_a/b (which are 0 for CR ⇒ the
    # DDS→DG conversion would use the 0.80 floor, understating inside-bark dia ⇒ over-high DG). The
    # DDS→DG bark MUST match the bark cr_gemdg used internally.
    _cr_dg = s.variant isa CentralRockies
    _cr_imodty = _cr_dg ? Int(s.plot.model_type) : 0
    _em_dg = s.variant isa EasternMontana   # EM GA/CW/BA/PW/NC/OH DGSCOR-draw cap (em/dgdriv.f:229-238, from CR)
    _ie_dg = s.variant isa InlandEmpire     # IE CO/OH (19/22) DGSCOR-draw cap (ie/dgdriv.f:230-234, from CR)
    _ut_dg = s.variant isa Utah             # UT CR-surrogates GB/NC/FC/BE (17:19,22) cap (ut/dgdriv.f:245-248,282-321)
    _ci_dg = s.variant isa CentralIdaho     # CI CW/OH (17,19) cap (ci/dgdriv.f:256-262, tripling :289-321 re-test DG(I))
    _tt_dg = s.variant isa Teton   # TT bark = tt_bratio (PP sp10 IMAP=4 power model); DDS→DG dib must match
    _bc_dg = s.variant isa BritishColumbia   # BC bark = bc_bratio (constant; calib.bark_a/b=0 ⇒ 0.80 floor otherwise)
    # canada/bc dgdriv.f:236-239: a V2 (LV2ATV) stand's un-tripled DG ×= SEIMORT(ISPC, DBH) after MISDGF (not in the
    # tripling branch, dgdriv.f:257-290).
    _bc_v2 = _bc_dg && bc_lv2atv(bc_becset(s)[1])
    _bc_v2 && bc_v2_bec!(s)
    _bm_dg = s.variant isa BlueMountains     # ★#140: BM bark = bm_bratio (POWER); the linear fallback here gave
                                             # ~0.99 (no linear coeffs) vs POWER ~0.86 ⇒ d_ib too large ⇒ DDS→DG
                                             # 7-8% LOW on EVERY tree ⇒ dq10 low ⇒ self-thin under-kill (the #140
                                             # under-thin). Calibration (line 279) + mortality (_mbark) already use
                                             # bm_bratio; this DDS→DG apply site was the missing branch.
    _ak_dg = s.variant isa SoutheastAlaska   # AK bark = ak_bratio (3-type); shared bark_a/bark_b unset ⇒ 0.80 floor otherwise
    _ci_dg = s.variant isa CentralIdaho      # ★ same class as #140: CI bark = ci_bratio (POWER). Linear fallback
                                             # gave a FLAT ~0.90 vs ci_bratio's per-sp/dbh 0.88-0.93 ⇒ DDS→DG off
                                             # ~2% on species where they diverge (net ~0.3%, small since 0.90 ≈ CI
                                             # POWER bark). Calibration (line 280 _ci_bd) + mortality already use
                                             # ci_bratio; this apply site was missed (the "DDS bit-exact" check
                                             # missed the bark-converted DG, exactly as for BM).
    _wc_dg = s.variant isa WestCascades      # ★ same class as #140/CI: WC bark = wc_bratio (POWER, all imap=1). The
    _pn_dg = s.variant isa PacificNorthwest  # PN bark = wc_bratio (POWER) — the DDS→DG conversion watchpoint (from the start)
    _ec_dg = s.variant isa EastCascades      # EC bark = wc_bratio — DDS→DG conversion watchpoint (from the start)
                                             # linear fallback floors 0.80 vs wc_bratio ~0.83-0.90 ⇒ d_ib understated
    _ca_dg = s.variant isa CentralCalifornia # CA bark = wc_bratio (per-species bark_imap) — SAME class: linear-0.80 floor
    _on_dg = s.variant isa Ontario           # ON bark = on_bratio (canada/on/bratio.f, metric H/D). dgdriv.f:201
                                             # D=DBH·BRATIO(ISPC,DBH,HT) uses the ORIGINAL DBH (NOT the grown D that
                                             # dgf.f:362 used to form DDS) — the DDS→DG round-trip watchpoint: the
                                             # linear fallback (bark_a/bark_b=0) would floor to 0.80 vs on_bratio's
                                             # ~0.91-0.96, understating d_ib ⇒ over-high DG. dgf! formed WK2 with
                                             # on_bratio, so this conversion MUST use on_bratio too (same family).
    _nc_rw_dg = s.variant isa Klamath          # NC redwood (sp12) bark = nc_bratio (POWER, floored 0.80). The
                                               # linear bark_a/bark_b cache cannot encode RW's power form (it holds
                                               # a 0.9 stand-in that no BRATIO consumer reads — UPDATE, MORTS and
                                               # FFERT call variant_bratio), so this conversion uses nc_bratio.
                                               # BO/TO keep the linear cache (bit-exact). nc/dgdriv.f uses BRATIO(ISPC,…).
    _so_dg = s.variant isa SouthCentralOregon # SO bark = so_bratio (so/bratio.f 3-path) — DDS→DG conversion
                                             # understated d_ib ⇒ same DDS gave a LARGER DG ⇒ cat01 ~+6% BA/cyc over-growth
                                             # ⇒ DDS→DG (sqrt(d_ib²+DDS)−d_ib) OVER-predicts ~2%/tree ⇒ the multi-cycle
                                             # BA/QMD over-growth (2090 BA +19%). Calibration/mortality/update already
                                             # use wc_bratio; this DDS→DG conversion was the missing branch.
    yr = htg_period(s.variant)   # DG model native period (gradd.f FINT/YR scale): 5 SN, 10 NE
    # HTGF (DBH10/DIA=DBH+DG/BARK), REGENT (DGGR blend) and MORTS (G=(DG/BARK)·(FINT/YR)) read
    # the YR-year DG through all of GRINCR; gradd.f:79-90 rescales it to FINT only after MORTS+TRIPLE (gradd_dg_scale!).
    # WC links wc/dgbnd.f: DGMAX=7.92·EXP(−0.03·min(DBH,150)) envelope + DG≥0 floor (redwood sp17 exempt) before
    # the SIZCAP cap — NOT the generic SIZCAP-only bound (wc/dgdriv.f:221,266-268). FVSpn compiles the same
    # dgdriv.f/dgbnd.f, so PN takes it too; FVSop links dgbnd.f but has its own hook.
    _wcbnd = _wc_dg || _pn_dg                 # FVSpn links the same dgbnd.f (FVSpn_buildDir/dgbnd.f == wc's)
    _wsbnd = s.variant isa WestSierra         # ws/dgbnd.f per-species DG envelope (ws/dgdriv.f:305, :349-351)
    _onbnd = s.variant isa Ontario            # canada/on/dgbnd.f (no SIZCAP term)
    # Dwarf mistletoe: every western dgdriv.f multiplies DG by MISDGF BEFORE DGBND, on the record and on both tripled
    # copies (wc:216-268, ie:239-316, em:243-326, cr:230-298, canada/bc:229-289), so min(DG*MISDGF, cap), not
    # min(DG, cap)*MISDGF: an infected tree held by a TREESZCP DBH cap still grows DGBND's 0.01 in. START-of-cycle DMR.
    _misdrv = s.variant isa CentralRockies || _dm_effects_on(s)
    _mmaxsp = _mis_tables(s.variant)[4]
    _mdgp = _misdrv ? _mis_dgp(s) : _mis_tables(s.variant)[2]   # misdgf.f:98-148 MISTGMOD folded at the cycle's first MISDGF
    # DGBND DBH-range bounds are SN-only (NE's DGBND is just the SIZCAP cap, ne/dgbnd.f); `nothing`
    # ⇒ the per-tree bound skips the dlo/dhi adjustment and applies only the size cap.
    dlo_v = haskey(sd, :dg_bound_dbh_lo) ? sd[:dg_bound_dbh_lo] : nothing
    dhi_v = haskey(sd, :dg_bound_dbh_hi) ? sd[:dg_bound_dbh_hi] : nothing
    isct = s.control.sp_count_tab; ind1 = s.scratch.idx1
    oldrn = t.old_random
    nlive = t.n
    # tripling scratch: per-tree upper/lower DG + their serial-correlation residual
    do_trip = tripling && 3 * nlive + t.ndead <= length(t.dbh)
    dgU = do_trip ? Vector{Float32}(undef, nlive) : Float32[]
    dgL = do_trip ? Vector{Float32}(undef, nlive) : Float32[]
    rnU = do_trip ? Vector{Float32}(undef, nlive) : Float32[]
    rnL = do_trip ? Vector{Float32}(undef, nlive) : Float32[]

    # Attenuate COR toward the calibration goal before predicting (dgdriv.f:76-79).
    # The attenuation clock is the cumulative elapsed time SINCE the inventory (FVS
    # SFINT = IY(icyc)−IY(1)), so the first projection cycle uses the FULL COR
    # (cormlt=1 at 0 elapsed years) and it decays thereafter. Use the actual elapsed
    # years from the IY schedule (= current_cycle_year − inventory), NOT `sfint·cycle`
    # — the two are equal only for UNIFORM cycles; a TIMEINT/CYCLEAT non-uniform
    # schedule (e.g. a 10-yr cycle 2) needs the true cumulative time (5, not 10).
    # NB (verified the hard way, -1823 tests): a debug-FVS dgdriv COR dump shows COR
    # ONE CYCLE AHEAD (1.0221 at cyc1) because that WRITE fires AFTER dgdriv updates COR
    # for the NEXT cycle, while dgf already baked the CURRENT (pre-update) COR into WK2.
    # jl's dg_cor at cycle N = the value FVS USES for cycle N's DG (the pre-update one) —
    # the START clock here is correct; do NOT "fix" it to elapsed+sfint.
    elapsed = Float32(current_cycle_year(s) - Int(s.control.cycle_year[1]))
    dgdriv_attenuate_cor!(s, elapsed, sfint)

    s.variant isa CentralStates && dbg(s, "DGDRIV") && rptl(s, "ENTERING DGDRIV ICYC= ", dbg_icyc(s))
    dgf!(s, s.variant)
    wk2 = view(s.scratch.wk, 2, :)

    # CI cycle-0 mortality WK1 = the calibration DGF "dub" (ci/dgdriv.f:792-832 "DUB IN DBH INCREMENT
    # FOR TREES ON WHICH IT WAS NOT MEASURED"). On the FIRST cycle FVS has no prior-cycle DG, so
    # ci/morts.f WK1 is NOT 0 — the LSTART calibration pass CALLs DGF(WK3) and, for a FIA stand with no
    # measured increment (DGIN<0) and HT>4.5, sets DG(I)=SQRT(D_ib²+EXP(WK2+OLDRN)·SCALE)−D_ib (dgdriv.f:823),
    # which cycle-1's dgdriv.f:171 WK1(I)=DG(I) then hands to MORTS. HT≤4.5 seedling ⇒ DG=0 (dgdriv.f:820-821).
    # SCALE=FINT/YR=1 for the native 10-yr CI period; OLDRN is a BACHLO(DGSD) RNG residual (mean 0) — the
    # deterministic expected dub SQRT(D_ib²+EXP(WK2))−D_ib is the faithful value (the RNG residual is the
    # irreducible seed noise, +50…+66 BA across RANNSEED). Without this WK1=0 collapsed the small-tree
    # ci/morts.f Hamilton G to the DGT floor (≈½ the dub) ⇒ ~34% cycle-1 dense over-kill on lodgepole
    # (42518341010690: 5248→3491 jl vs →3938 oracle). Cycle-0 ONLY: cycle≥1 WK1 is the post-update snapshot
    # (simulate.jl:948 = this cycle's applied DG). Unlike IE (simulate.jl:711-718, which copies diam_growth),
    # CI's dense small trees grow by the SMALL-tree model, whose DG ≠ the large-tree DGF dub, so WK1 must be
    # the actual DGF value from wk2 here, not diam_growth.
    # Only the FALLBACK now: with the calibration's DO-220 stash present, simulate.jl seeds cycle-1 WK1 from
    # ci_do220_dg BEFORE this call (the measured increment when there is one, the DGF(WK3) dub with the calibration
    # OLDRN otherwise) — this block used to overwrite that with the cycle-1 DGF dub for every record, discarding the
    # measured DG (FIA 753188889290487 LP WK1 1.08 → 0.47 ⇒ cycle-1 LP kill 2× live).
    # (COMPRESS makes fewer records than the stash has and puts their merged DG on dg_prev itself.)
    if s.variant isa CentralIdaho && Int(s.control.cycle) == 0 && length(c.dub_wk2) != nlive && all(iszero, view(t.dg_prev, 1:nlive))
        _ci_scap = s.control.sp_size_cap
        @inbounds for i in 1:nlive
            if t.height[i] <= 4.5f0
                t.dg_prev[i] = 0f0                                 # dgdriv.f:820-821 seedling ⇒ WK1=0
            else
                _spi = Int(t.species[i])
                _dib = t.dbh[i] * ci_bratio(sd, _spi, t.dbh[i])
                _dub = sqrt(_dib * _dib + fexp(wk2[i])) - _dib     # dgdriv.f:823 (OLDRN=0, SCALE=1)
                t.dg_prev[i] = dg_bound(dlo_v, dhi_v, _spi, t.dbh[i], _dub, _ci_scap)  # dgdriv.f:828 DGBND
            end
        end
    end

    cyc = Int(s.control.cycle)
    newp = max(1, cycle_period_at(s.control, cyc))
    # Climate-FVS: dgdriv.f:153 CALL CLGMULT(WK4); :217 DDS=EXP(WK2+XDGROW)·WK4. WK4 multiplies the DDS only —
    # WK2 itself stays the un-multiplied ln(DDS), which DGSCOR reads for its DDS>4/DDS>5 residual damping
    # (dgscor.f:25-29). Folding ln(WK4) into wk2 pushed large trees across those thresholds and zeroed/damped
    # their FRM (EC 212810748020004: 40"+ DF all DG≈0.8 vs live's 0.6–1.4 spread). THISYR = IY(ICYC)+FINT/2.
    s.climate === nothing || clim_acts!(s, 2803)                # CLGMULT's GROWMULT cards, before its LCLIMATE test (clgmult.f:36-54)
    _cw = (s.climate !== nothing && s.climate.active) ?
          climate_growth_wk4!(s, Float32(current_cycle_year(s)) + Float32(newp) / 2f0) : nothing
    dbg_any(s) && _tr_clgmult(s, Float32(current_cycle_year(s)) + Float32(newp) / 2f0, _cw)
    corr, pvmlt, vmlt = dgdriv_autcor!(s)
    # BAIMULT (MULTS kind 1): per-species diameter-growth multiplier scaling DDS
    # (dgdriv.f XDGROW=ln(XDMULT) added to ln(DDS) ⇒ DDS·XDMULT).
    cur_year = current_cycle_year(s)   # IY schedule (TIMEINT/CYCLEAT-aware)
    D = dbg(s, "DGDRIV")
    D && _dbg_dgdriv_head!(s, sp -> active_multiplier(s.control, :bai, sp, cur_year), elapsed + sfint)
    _sn_dg = s.variant isa Southern; _ls_dg = s.variant isa LakeStates

    @inbounds for sp in 1:MAXSP
        D && _ak_dg && _dbg_dgdriv_ak_species!(s, sp, corr, pvmlt, vmlt, flog(active_multiplier(s.control, :bai, sp, cur_year)))
        i1 = isct[sp, 1]; i1 == 0 && continue
        i2 = isct[sp, 2]
        xbai = active_multiplier(s.control, :bai, sp, cur_year)
        xdgrow = flog(xbai)                # dgdriv.f:161 XDGROW=ALOG(XDMULT), computed ONCE per species
        vardg = c.vardg[sp]
        ssigma, rho, rhocp = dgdriv_sigma(vardg, corr, pvmlt, vmlt)
        frmbase = DG_FM * ssigma * rhocp
        fru = DG_FU * ssigma * rhocp           # upper-triple FRM factor (dgdriv.f:91)
        frl = DG_FL * ssigma * rhocp           # lower-triple FRM factor (dgdriv.f:89)
        # dgdriv.f 9011: COR as the next cycle uses it (attenuated here at the start of that cycle, above), HCOR and WCI
        D && s.control.dg_calib_sp[sp] && rpt(s, _dgd_f(s.variant, _F_DGD_ATT), sp, c.dg_cor_goal[sp] + fexp(-0.02773f0 * (elapsed + sfint)) * c.dg_cor_goal[sp], c.htg_cor_small[sp],
                                              c.dg_cor_goal[sp])
        for k in i1:i2
            i = ind1[k]
            D && _ls_dg && rptl(s, "IN DGDRIVE SPECIES LOOP FOR ISPC=", sp)
            bark = variant_bratio(s, sp, t.dbh[i], t.height[i])   # dgdriv.f:201 BRATIO(ISPC,DBH,HT) — shared with UPDATE
            d_ib = t.dbh[i] * bark
            # FVS bounds the 5-yr DG (DGBND, dgdriv.f:255-269) THEN scales to the cycle length
            # (gradd.f:79-90, DDS·(FINT/YR)) WITHOUT re-bounding. So DDS here is the 5-yr basis (BAIMULT
            # only); gradd_dg_scale! does the scaling after GRINCR.
            # dgdriv.f:161+206: DDS=EXP(WK2 + ALOG(XDMULT)) — the BAIMULT enters in LOG-space BEFORE the exp,
            # NOT as a post-exp `EXP(WK2)*XDMULT` (mathematically equal but a different Float32 op — differs ~36%
            # of the time by 1 ULP for xbai=1.5). xbai=1 ⇒ xdgrow=flog(1)=0 ⇒ fexp(wk2+0)=fexp(wk2), bit-identical
            # to the old ·1.0 ⇒ every non-BAIMULT scenario is untouched (verified 0-diff).
            dds5 = fexp(wk2[i] + xdgrow)                    # YR-yr DDS (BAIMULT: EXP(WK2+ln XDMULT)); YR=5 SN / 10 NE
            _cw === nothing || (dds5 *= _cw[i])             # ·WK4 (Climate-FVS TREEMULT; dgdriv.f:217)
            # exp routed through the C library (fexp, doctrine #8): the tripled records carry
            # OLDRN forward, so a 1-ULP openlibm-vs-libm exp diff COMPOUNDS across cycles (the timeint
            # non-native-cycle volume tail). ssigma/rho log IS now routed (flog, see above) — the old
            # "don't route, it desyncs the RNG" note was DISPROVEN (snt01 bit-exact, suite unchanged); it's
            # inert (openlibm==gfortran for these vardg ranges) and faithful to FVS's ALOG.
            size_cap = s.control.sp_size_cap
            # CR (cr/dgdriv.f:223-225,256-258,270-272) caps EACH DG's spread: GDIF=DG−WKI, GLIM=WKI·0.33,
            # IF GDIF>GLIM DG=WKI+GLIM — WKI is the un-FRM'd central DG (dgdriv.f:213 SQRT(DSQ+DDS)−D). Eastern
            # dgdriv.f has NO GLIM (only DGBND); jl's _dgbnd is DGBND only, so CR needs this extra cap
            # BEFORE the bound. Without it CR's upper tripled records over-grow (dense-stand BA ~10% high).
            # CR caps ALL species; EM (em/dgdriv.f:229-238, lifted from CR dgdriv) caps ONLY GA(11)/CW(13)/
            # BA(14)/PW(15)/NC(16)/OH(19) — the hardwood DIAGR species. Without it the uncapped DGSCOR upside
            # (right-truncation is asymmetric: only GDIF>GLIM is clipped) fattens the right tail of the birth-
            # /small-tree DG ⇒ one-directional DG over-prediction ⇒ inflated DQ10 ⇒ Hamilton mortality under-kill
            # (MEASURED FVSem_g16 9866226020004 @cyc2: jl MEANDG 0.678 vs oracle 0.170, +416 TPA whole-stand).
            # IE (ie/dgdriv.f:230-234) caps only CO/OH (19/22). GLIM=WKI·0.33 and the cap is WKI+GLIM (not WKI·1.33:
            # a different Float32 rounding). EM and IE test each tripled COPY against the CENTRAL's DG
            # (`GDIF = DG(I)-WKI` then `IF(GDIF.GT.GLIM) DG(ITRIPU)=WKI+GLIM`, em/ie dgdriv.f), CR against the copy's own.
            # UT (ut/dgdriv.f:245-248 / 282-321) caps its CR-surrogates (17:19,22); in the tripling branch the 2nd/3rd
            # SELECT blocks re-test and re-assign DG(I) — the already-MISDGF'd central — never DG(ITRIPU/ITRIPL), so UT
            # copies are uncapped (FIA UT 2811175010690 cyc3 NC D29.85: live DG 3.2422 = WKI 2.4377·1.33, jl 3.3409).
            # CI (ci/dgdriv.f:256-262, 289-321; "FROM CR VIA IE") is UT's structure for CW/OH (17,19): central capped, the
            # tripling branch's 2nd/3rd SELECT re-test DG(I) ⇒ copies uncapped (FIA CI 387673234489998 cyc3 CW D4.34: live
            # DG 0.6145 = the cap, jl 0.6224 uncapped).
            utcap = (_ut_dg && ((17 <= sp <= 19) || sp == 22)) || (_ci_dg && (sp == 17 || sp == 19))
            crv = _cr_dg || (_em_dg && (sp == 11 || (13 <= sp <= 16) || sp == 19)) ||
                  (_ie_dg && (sp == 19 || sp == 22)) || utcap
            wkicr = crv ? (sqrt(d_ib * d_ib + dds5) - d_ib) : 0f0
            glim = wkicr * 0.33f0; wkcap = wkicr + glim
            if do_trip
                rnpar = oldrn[i]                            # original residual (dgdriv.f:116)
                frmt = frmbase + corr * rnpar; oldrn[i] = frmt
                # canada/on/dgdriv.f (tripling, label 30) has NO RNPAR save: after `OLDRN(I)=FRMT` the upper/lower
                # copies read `FRU+CORR*OLDRN(I)` / `FRL+CORR*OLDRN(I)` = the central's UPDATED residual, unlike
                # sn/ls/ne/cs dgdriv.f (RNPAR=OLDRN(I) before the update). Measured on ont01 cyc1 (PW upper DG .0770
                # with RNPAR vs live .0795).
                _on_dg && (rnpar = frmt)
                dgc = sqrt(d_ib * d_ib + dds5 * fexp(frmt)) - d_ib
                crv && (dgc - wkicr > glim) && (dgc = wkcap)
                _misdrv && (dgc *= _tr_mdg(s, i, ie_dm_dg_mult(_mdgp, _mmaxsp, sp, Int(t.dmr[i]))))
                t.diam_growth[i] = _dgbnd(dlo_v, dhi_v, sp, t.dbh[i], dgc, size_cap, _wcbnd, _wsbnd, _onbnd)
                (_onbnd && t.dbh[i] > 150f0) && (t.dbh[i] = 150f0)      # canada/on/dgbnd.f:12 sets the argument DBH(I) itself
                ru = fru + corr * rnpar; rnU[i] = ru
                dgu = sqrt(d_ib * d_ib + dds5 * fexp(ru)) - d_ib
                crv && !utcap && ((_cr_dg ? dgu : dgc) - wkicr > glim) && (dgu = wkcap)
                _misdrv && (dgu *= _tr_mdg(s, i, ie_dm_dg_mult(_mdgp, _mmaxsp, sp, Int(t.dmr[i]))))
                dgU[i] = _dgbnd(dlo_v, dhi_v, sp, t.dbh[i], dgu, size_cap, _wcbnd, _wsbnd, _onbnd)
                rl = frl + corr * rnpar; rnL[i] = rl
                dgl = sqrt(d_ib * d_ib + dds5 * fexp(rl)) - d_ib
                crv && !utcap && ((_cr_dg ? dgl : dgc) - wkicr > glim) && (dgl = wkcap)
                _misdrv && (dgl *= _tr_mdg(s, i, ie_dm_dg_mult(_mdgp, _mmaxsp, sp, Int(t.dmr[i]))))
                dgL[i] = _dgbnd(dlo_v, dhi_v, sp, t.dbh[i], dgl, size_cap, _wcbnd, _wsbnd, _onbnd)
                if D                                       # 9001
                    u = nlive + 2i - 1
                    rpt(s, _dgd_f(s.variant, _F_DGD_TRIP), sp, d_ib, t.height[i], sqrt(d_ib * d_ib + dds5) - d_ib, i, t.diam_growth[i], frmbase, u, dgU[i], fru,
                        u + 1, dgL[i], frl)
                end
            else
                if tripling
                    frmt = frmbase + corr * oldrn[i]       # deterministic (dgdriv.f:117)
                    oldrn[i] = frmt
                    frm = fexp(frmt)
                else
                    D && _ls_dg && rptl(s, "IN DGDRIVE CALL DGSCOR")
                    frm = dgscor!(s.rng, oldrn, i, ssigma, rho, rhocp, wk2[i];
                                  dgsd = s.control.dg_stddev_bound)
                end
                dgc = sqrt(d_ib * d_ib + dds5 * frm) - d_ib
                if D && _so_dg                             # so/dgdriv.f, behind DGSCOR and behind DG(I)
                    rptl(s, "I,SSIGMA,FRM,RHO,RHOCP,DSQ,DDS= "); rptl(s, i, ssigma, frm, rho, rhocp, d_ib * d_ib, dds5)
                    rptl(s, "DBH(I),D,DDS,DSQ,WK2(I),DG(I),BRATIO1"); rptl(s, t.dbh[i], d_ib, dds5, d_ib * d_ib, wk2[i], dgc, bark)
                end
                D && _ls_dg && rptl(s, "IN DGDRIVE CALL DGBND")
                crv && (dgc - wkicr > glim) && (dgc = wkcap)
                _misdrv && (dgc *= _tr_mdg(s, i, ie_dm_dg_mult(_mdgp, _mmaxsp, sp, Int(t.dmr[i]))))
                _bc_v2 && (dgc *= bc_v2_seimort(s.calib, sp, t.dbh[i]))
                t.diam_growth[i] = _dgbnd(dlo_v, dhi_v, sp, t.dbh[i], dgc, size_cap, _wcbnd, _wsbnd, _onbnd)
                (_onbnd && t.dbh[i] > 150f0) && (t.dbh[i] = 150f0)      # canada/on/dgbnd.f:12 sets the argument DBH(I) itself
                if D                                       # 9000; SN adds MISDGF(I,ISPC)
                    wki = sqrt(d_ib * d_ib + dds5) - d_ib
                    _sn_dg ? rpt(s, _F_DGD_TREE_SN, i, sp, d_ib, t.height[i], wki, t.diam_growth[i], frm,
                                 _misdrv ? ie_dm_dg_mult(_mdgp, _mmaxsp, sp, Int(t.dmr[i])) : 1f0) :
                             rpt(s, _dgd_f(s.variant, _F_DGD_TREE), i, sp, d_ib, t.height[i], wki, t.diam_growth[i], frm)
                    _ls_dg && rptl(s, "IN DGDRIVE GO TO 40 I,I1,I2,I3=", i, Int(i1), Int(i2), k)
                end
            end
        end
        D && _ls_dg && (rptl(s, "IN DGDRIVE AFTER 40"); rptl(s, "IN DGDRIVE BEFORE 50"))
    end
    D && _ls_dg && (rptl(s, "IN DGDRIVE I, ISPC=", nlive == 0 ? 0 : Int(ind1[nlive]), nspecies(s.variant) + 1);
                    rptl(s, "EXIT DGDRIVE AFTER 50"))

    # Record tripling is performed LATER (after height growth + mortality), because
    # FVS runs MORTS before TRIPLE (grincr.f) — VARMRT must distribute mortality over
    # the original ITRN records, not the tripled set. Return the per-tree upper/lower
    # DG + serial-correlation residual so `triple_records!` can build the records.
    return do_trip ? trip_stash(nlive, dgU, dgL, rnU, rnL) : nothing
end

"""
    htgf_cap(htg, ht, cap) -> Float32

The HTGF/REGENT size-cap test every variant repeats per record (e.g. ut/htgf.f:740-743, :751-754, :760-763):
`IF((HT+HTG).GT.SIZCAP(ISPC,4)) THEN HTG=SIZCAP(ISPC,4)-HT; IF(HTG.LT.0.1) HTG=0.1`.
"""
@inline htgf_cap(htg::Float32, ht::Float32, cap::Float32) = (ht + htg) > cap ? max(cap - ht, 0.1f0) : htg

"""
    ni_copy_htg(dgc, con, hdgcof, bias, scale, xht, floor_first) -> Float32

A tripled copy's own NI-form large-tree height increment (ie/htgf.f:321-339, ci/htgf.f:487-507, kt/htgf.f:141-154,
em/htgf.f:394-411): `HTG(ITFN)=EXP(CON+HDGCOF*ALOG(DG(ITFN)))+BIAS` with the central's CON, floored at 0.1 and scaled
by SCALE·XHT — the upper copy floors first, the lower copy (IE/KT/EM) scales first (`floor_first=false`). DG ≤ 0 ⇒ the
EXP term is 0 (docs/FVS_SOURCE_BUGS.md "htgf.f ALOG(DG)"). No MISHGF; the caller applies the stale-slot size cap.
"""
@inline function ni_copy_htg(dgc::Float32, con::Float32, hdgcof::Float32, bias::Float32, scale::Float32, xht::Float32,
                             floor_first::Bool)::Float32
    v = (dgc > 0f0 ? fexp(con + hdgcof * flog(dgc)) : 0f0) + bias
    if floor_first
        v < 0.1f0 && (v = 0.1f0); v = v * scale * xht
    else
        v = v * scale * xht; v < 0.1f0 && (v = 0.1f0)
    end
    return v
end

"""
    htgf_triple_cap!(state, stash)

The LTRIP block that closes every variant's large-tree HTGF record (sn/htgf.f:282-307, ut/htgf.f:736-762,
ie/htgf.f:299-347, nc/htgf.f:277-302, bm/htgf.f:546-571, …): `TEMHTG=HTG(I)` is taken BEFORE the central's size cap,
then `ITFN=ITRN+2*I-1; HTG(ITFN)=TEMHTG` and `HTG(ITFN+1)=TEMHTG`, each capped against `HT(ITFN)` / `HT(ITFN+1)` — the
copies' FUTURE slots, which TRIPLE (grincr.f:543, triple.f:64 `HT(ITFN)=HT(I)`) has not written yet, so the test reads
the height TREDEL left in the slot (`t.stale_ht`, 0 for a slot never used): a copy usually escapes the cap that holds
its central record. Each variant's height_growth! stores TEMHTG in `t.temhtg[i]` (−1 ⇒ the record never reached
the LTRIP block); this pass turns it into the copies' increments (`stash.htgU/htgL`, `htg_copy`), which REGENT's
blends read as HTG(K), FIXHTG scales with the central (grincr.f:516-521) and triple_records! hands to the copies.
Variants whose copies take a per-copy increment from their own DG (IE/CI/KT/EM NI section, WS) overwrite them after.
"""
function htgf_triple_cap!(s::StandState, stash)
    stash === nothing && return s
    t = s.trees; nlive = stash.nlive; sc = s.control.sp_size_cap
    @inbounds for i in 1:nlive
        g = t.temhtg[i]
        g < 0f0 && continue
        cap = sc[t.species[i], 4]
        u = nlive + 2i - 1
        stash.htgU[i] = htgf_cap(g, t.stale_ht[u], cap)
        stash.htgL[i] = htgf_cap(g, t.stale_ht[u + 1], cap)
        stash.htg_copy[i] = true
    end
    return s
end

"""
    triple_records!(state, stash)

TRIPLE (triple.f): split each of the `stash.nlive` original live records into 3
weighted records — central 0.60, upper 0.25 (FU growth), lower 0.15 (FL growth) —
using the DGs stashed by `diameter_growth!`. Run AFTER mortality so the split is of
the post-mortality TPA (matching FVS's MORTS-before-TRIPLE order). Dead records are
pushed to the end. No-op when `stash === nothing`.
"""
function triple_records!(s::StandState, stash)
    stash === nothing && return s
    t = s.trees; nlive = stash.nlive
    dgU = stash.dgU; dgL = stash.dgL; rnU = stash.rnU; rnL = stash.rnL
    htgU = stash.htgU; htgL = stash.htgL; is_small = stash.is_small
    htg_copy = stash.htg_copy
    @inbounds for k in t.ndead:-1:1
        move_dead_record!(t, 3 * nlive + k, nlive + k)   # the slot keeps its stale FMOLDC fields (FVS: dead at MAXTRE)
    end
    nlive >= 2 && triple_fvb6_slot!(t, nlive, nlive - 1)   # triple.f:94-99 (see the loop): before the loop, same result
    @inbounds for i in 1:nlive
        # FVS TRIPLE (triple.f:18) appends BOTH new records per parent contiguously:
        # itfn = ITRN+2i-1 (weight .25), itfn+1 = ITRN+2i (weight .15). This interleaved
        # physical layout (not all-uppers-then-all-lowers) is what TREDEL's swap-from-end
        # walks after a thin, so it must match the oracle's append order exactly.
        u = nlive + 2 * i - 1; l = nlive + 2 * i
        copy_tree!(t, u, i); copy_tree!(t, l, i)
        dbg_any(s) && (_tr_misput(s); _tr_misput(s))             # triple.f:111 MISPUT
        # base/triple.f:94-99 FOLI_BIO … CARB_FRAC(ITRN) = …(I) (an FVS slot defect, docs/FVS_SOURCE_BUGS.md): the copies keep
        # their slots' stale values; slot ITRN ends with record ITRN−1's (written last before I = ITRN copies it onto itself).
        triple_fvb6_slot!(t, u, 0); triple_fvb6_slot!(t, l, 0)
        t.slot_lbirth[u] = t.slot_lbirth[l] = t.slot_lbirth[i]   # triple.f:82 LBIRTH(ITFN)=LBIRTH(I)
        # REGENT's per-copy sub-4.5' DBH(K)=D+0.001*HK (BM; see stash dbh0): copies start from the central
        # record's PRE-REGENT DBH plus their own bump, not the central's already-bumped DBH.
        if haskey(stash, :dbh0) && stash.dbh0[i] > 0f0
            t.dbh[u] = stash.dbh0[i] + stash.bumpU[i]; t.dbh[l] = stash.dbh0[i] + stash.bumpL[i]
        end
        t.tpa[u] = t.tpa[i] * 0.25f0; t.diam_growth[u] = dgU[i]; t.old_random[u] = rnU[i]
        t.tpa[l] = t.tpa[i] * 0.15f0; t.diam_growth[l] = dgL[i]; t.old_random[l] = rnL[i]
        # a small-tree copy's OWN pre-UPDATE DBH (REGENT: direct set with DG=0, or the pre-growth DBH with its increment)
        if hasproperty(stash, :dbhU)
            stash.dbhU[i] >= 0f0 && (t.dbh[u] = stash.dbhU[i])
            stash.dbhL[i] >= 0f0 && (t.dbh[l] = stash.dbhL[i])
        end
        if hasproperty(stash, :crU)
            stash.crU[i] >= 0 && (t.crown_pct[u] = stash.crU[i])
            stash.crL[i] >= 0 && (t.crown_pct[l] = stash.crL[i])
        end
        # the record's period mortality (MortPA) splits with the surviving TPA (0.60/0.25/0.15)
        t.mort_pa[u] = t.mort_pa[i] * 0.25f0; t.mort_pa[l] = t.mort_pa[i] * 0.15f0
        # small-tree records carry per-record height increments (REGENT random effect); large NI-section
        # records carry a per-copy HTG recomputed from the copy's spread DG (htgf.f triple branch, via
        # ie_triple_htg!). Both are stored in htgU/htgL; htg_copy marks the large-tree case.
        # (every large-tree copy whose HTGF reached the LTRIP block has htg_copy set — htgf_triple_cap! / the per-copy
        # DG passes; FIXHTG scaled htgU/htgL with the central, grincr.f:516-521)
        if is_small[i] || htg_copy[i]
            t.ht_growth[u] = htgU[i]; t.ht_growth[l] = htgL[i]
        end
        t.tpa[i] *= 0.60f0; t.mort_pa[i] *= 0.60f0
        # FMTRIP (fmtrip.f:36) FMPROB(ITFN)=FMPROB(I)*WEIGHT for .25/.15, then triple.f:147 FMTRIP(ITFN,I,0.6) with ITFN
        # still the lower copy: its FMPROB ends ×0.6 and the central's is not scaled (FMMAIN resets 1..ITRN before a read).
        t.fm_prob[u] = t.fm_prob[i] * 0.25f0; t.fm_prob[l] = t.fm_prob[i] * 0.6f0
        # lineage keys: upper=3K, central=3K+1, lower=3K+2 → species-sort then visits
        # records in the oracle's LNKCHN order (upper,central,lower depth-first), so the
        # untripled DGSCOR consumes the BACHLO stream in the same sequence (RNG-exact).
        kk = t.sort_key[i]
        t.sort_key[u] = 3 * kk; t.sort_key[i] = 3 * kk + 1; t.sort_key[l] = 3 * kk + 2
    end
    s.variant isa BritishColumbia && dbg_line!(s, :triple, "(' CALLING REASS, CYCLE=',I2)", dbg_icyc(s))      # behind the MISPUT of the copies
    t.n = 3 * nlive
    s.wpbr === nothing || wpbr_brtrip!(s, nlive)   # triple.f BRTRIP (WPBR per-slot state; inert w/o BRUST)
    organon_orgtrip!(s, nlive)                     # triple.f:103 ORGTRIP (OC, OP)
    s.svs === nothing || svs_svtrip!(s, nlive)     # triple.f:47 SVTRIP (SVS live objects split with their record)
    return s
end


"""
    _eastern_regcal!(s, c, t, isct, ind1, scale3, avh, htmaxf, incrf, gmodf)

The NE/CS/LS REGENT(.FALSE.,1) small-tree height calibration ({ne,cs,ls}/regent.f label 40, DO 100 / DO 60): for
each species, every dbh<5 record whose start-of-period height is ≥0.01 gets HTGR = HTCALC's 10-yr increment on the
CURRENT height × (BALMOD·RELHTA-tempered GMOD), floored at 0.1; records with a measured HTG ≥0.001 add EDH=HTGR·P
and TERM=HTG·SCALE3·P to the sums, and a species with ≥NCALHT(5) of them gets HCOR_init = ln(ΣTERM/ΣEDH).

HTGR is regent.f:100's local (HTGR=0.0 at entry) and is never reset in the loop. HTCALC (htcalc.f:389
`IF(HTMAX-H.LE.1.) GO TO 900`) returns WITHOUT assigning its HTG1 output for a tree within 1 ft of the species
asymptote, so such a tree reuses the PREVIOUS calibration record's post-floor HTGR — across species, and updated by
every record that reaches the HTCALC call, including those later skipped for HTG<0.001 (regent.f's HTG test follows
the HTGR computation). MEASURED FVScs_up 1910887002290487: record 14 (sp 91, H 33.0, HTMAX 33.83) reused record 4's
(sp 35) 1.40976 ⇒ EDH 0.976, HCOR 0.2623 (scale 1.30); jl's fresh increment gave 0.304 ⇒ small-tree HTG +4% and a
desynced REGENT RNG from cycle 1 (2075 SCuFt 2495 vs 2531). LS had this carry; NE zeroed it; CS evaluated the curve.
"""
function _eastern_regcal!(s::StandState, c, t, isct, ind1, scale3::Float32, avh::Float32, htmaxf::F1, incrf::F2,
                          gmodf::F3; ba::Float32 = 0f0, qmd::Float32 = 0f0, pct::Vector{Float32} = t.crown_ratio) where {F1, F2, F3}
    htgr_carry = 0f0                                          # regent.f:100 HTGR=0.0
    tr = dbg(s, "REGENT"); tr && rg_head(s, s.variant, 0f0, 0f0)
    @inbounds for sp in 1:MAXSP
        i1 = isct[sp, 1]; (i1 == 0 || !_lhtcal(s, sp)) && continue
        i2 = isct[sp, 2]
        snx = 0f0; sny = 0f0; snp = 0f0; nh = 0; rhcon = _rhcon(s, sp)
        for k in i1:i2
            i = ind1[k]
            t.dbh[i] >= 5f0 && continue                       # IF(DBH(I).GE.5.0.OR.H.LT.0.01) GO TO 60 — before HTCALC
            t.height[i] - t.ht_growth[i] < 0.01f0 && continue  # H=HT−HTG (IHTG<2)
            h = t.height[i]
            tr && (rptl(s, "IN REGENT 8900 H =", h - t.ht_growth[i]); east_rg_htcalc!(s, s.variant, i, sp, h, 0);
                   east_rg_htcalc!(s, s.variant, i, sp, h, 9; htg1 = htgr_carry))
            htgr = htmaxf(sp) - h <= 1f0 ? htgr_carry : incrf(sp, h)   # htcalc.f:389 leaves HTGR stale
            gmod = gmodf(sp, i)
            relht = avh > 0f0 ? min(h / avh, 1f0) : 0f0
            gmod = 1f0 - (1f0 - gmod) * (1f0 - relht)
            tr && east_rg_bal!(s, i, sp, t.dbh[i], h, avh, gmodf(sp, i), gmod, htgr * gmod; ba, qmd, pct = pct[i])
            htgr = max(htgr * gmod, 0.1f0)                    # HTGR=HTGR*GMOD; IF(HTGR.LT..1) HTGR=.1
            htgr_carry = htgr
            t.ht_growth[i] < 0.001f0 && continue              # IF(HTG(I).LT.0.001) GO TO 60 — after HTGR
            p = t.tpa[i]; edh = max(htgr * rhcon, 0.1f0)      # EDH=HTGR*RHCON(ISPC); IF(EDH.LT.0.1) EDH=0.1 ({cs,ls,ne}/regent.f:500-501)
            snp += p; snx += edh * p; sny += t.ht_growth[i] * scale3 * p
            nh += 1
            tr && east_rg_cal!(s, i, sp, h, edh, t.ht_growth[i] * scale3, htgr, scale3)
        end
        tr && rpt(s, _EA_9992, sp, snp, snx, sny)
        sm_cal_skip!(s, sp, nh) && continue   # NCALHT
        cornew = (sny / snp) / (snx / snp)                    # SNX=SNX/SNP; SNY=SNY/SNP; CORNEW=SNY/SNX
        cornew <= 0f0 && (cornew = 1f-4)
        cornew = sm_cal_trap!(s, sp, nh, cornew)
        c.htg_cor_init[sp] = flog(cornew)                     # HCOR(ISPC)=ALOG(CORNEW) → glibc logf
    end
    return c
end
