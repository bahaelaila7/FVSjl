# =============================================================================
# crown.jl (southeastalaska) — AK crown ratio (ak/crown.f + ak/dubscr.f) + point-Zeide density
# (ak/sdical.f SDICAL/SDICLS). Chunk 5.
#
# AK crown is a LOGISTIC on point relative density (PRD), NOT a Weibull rank model:
#   X = CRINT + CRHDR·ln(H·12/D) + CRRD·PRD + CRDQMD·(D/QMDPLT);  CR = 1/(1+exp(X));  clamp[0.05,0.95].
# with PRD = ZRD(point)/XMAXPT(point) — the per-point Zeide relative density. XMAXPT = BA-weighted
# SDIDEF per point (SDICAL); ZRD = Σ TPACRE·(D/10)^1.605 over the point (SDICLS, Zeide method), with
# TPACRE = PROB·(PI−NONSTK). QMDPLT = point QMD (floored at 1).
#   D<1 (or missing CR): ak/dubscr.f — same logistic + a bounded normal random error (bachlo).
#   Change limit: +3%/yr increase, −1%/yr decrease (ak/crown.f:322-323, faster than the usual 1%/1%).
#   Crown-length cap (CRMAX) so new crown ≤ what all HTG could add. Floor [10,95] (CRNMLT=1).
# =============================================================================

# ak/crown.f CRCONS DATA — logistic crown coefficients (intercept, ln HDR, PRD, D/QMD).
const AK_CRINT  = Float32[-2.818788,-2.818788,0.655733,6.469047,-4.02647,-4.02647,-2.781735,-2.818788,-0.425173,-0.449694,-0.364665,-0.47458,-4.026470,0.977291,-2.799049,-1.268650,-1.268650,0.977291,0.802511,0.977291,-2.406592,-2.406592,0.977291]
const AK_CRHDR  = Float32[0.623633,0.623633,-0.064716,-1.495754,0.655230,0.655230,0.438826,0.623633,0.295262,0.104368,0.116994,0.141604,0.655230,-0.314026,0.660530,0.147556,0.147556,-0.314026,-0.143680,-0.314026,0.347417,0.347417,-0.314026]
const AK_CRRD   = Float32[0.952948,0.952948,0.439411,0.913909,0.914077,0.914077,0.970251,0.952948,0.732675,0.557638,0.573079,0.590263,0.914077,0.848483,0.987503,1.092390,1.092390,0.848483,1.023227,0.848483,0.952753,0.952753,0.848483]
const AK_CRDQMD = Float32[-0.174337,-0.174337,-0.174337,-0.051268,-0.051268,-0.051268,-0.051268,-0.174337,-0.174337,-0.174337,-0.174337,-0.174337,-0.051268,-0.051268,-0.174337,-0.051268,-0.051268,-0.051268,-0.051268,-0.051268,-0.051268,-0.051268,-0.051268]
# ak/dubscr.f DATA CRSD — per-species crown-ratio regression standard error (random-error draw).
const AK_CRSD   = Float32[0.1719,0.1719,0.159,0.1645,0.1542,0.1542,0.1894,0.1719,0.1568,0.1811,0.1582,0.155,0.1542,0.1447,0.1447,0.144,0.144,0.1605,0.1356,0.1605,0.0938,0.0938,0.1605]

# ak/ccfcal.f — open-grown crown width (MCW) coefficients + equation-form map for the per-tree CCF.
# EQMAP 1 = Smith/Paine-Hann linear (MCW=B1+B2·D); 2 = Russell-Weiskittel (D in cm: MCW=B1·(D·2.54)^B2·3.28).
const AK_CCF_B1 = Float32[6.1880,6.1880,4.0,0.535,1.50,1.50,0.535,6.5,6.1880,4.0,4.5652,4.5652,1.50,8.0,8.0,1.48,1.48,0.5,1.31,0.5,0.5,0.5,0.5]
const AK_CCF_B2 = Float32[1.0069,1.0069,1.6,0.742,0.496,0.496,0.742,1.8,1.0069,1.6,1.4147,1.4147,0.496,1.53,1.53,0.623,0.623,1.62,0.586,1.62,1.62,1.62,1.62]
const AK_CCF_EQMAP = Int[1,1,1,2,2,2,2,1,1,1,1,1,2,1,1,2,2,1,2,1,1,1,1]

"""
    ak_tree_ccf(sp, d) -> CCFT (per-tree open-grown CCF, before the ×TPA per-acre expansion)

ak/ccfcal.f (MODE=1): MCW → MCA = π·(MCW/2)² → CCFT = (MCA/43560)·100. `D ≤ 0.1 ⇒ CCFT = 0.001`
(before ×P). EQFORM-2 (`(D·2.54)^B2`) uses the gfortran powf companion `fpow` (doctrine #8). Stand CCF
= Σ ak_tree_ccf·TPA (= RELDEN); the `.sum` reports it (was 0 — the shared crown-width fallback path).
"""
@inline function ak_tree_ccf(sp::Integer, d::Real)::Float32
    d <= 0.1f0 && return 0.001f0
    D = Float32(d)
    mcw = AK_CCF_EQMAP[sp] == 1 ? AK_CCF_B1[sp] + AK_CCF_B2[sp] * D :
          AK_CCF_B1[sp] * fpow(D * 2.54f0, AK_CCF_B2[sp]) * 3.28f0
    mca = 3.14159f0 * (mcw / 2f0)^2
    return (mca / 43560f0) * 100f0
end

"""
    point_zeide!(s) -> (xmaxpt, zrd, xmax)

ak/sdical.f SDICAL(XMAX,XMAXPT) + SDICLS(ZRD). Per point: XMAXPT = BA-weighted SDIDEF; ZRD = Zeide SDI
Σ PROB·(PI−NONSTK)·(D/10)^1.605 (D ≥ DBHZEIDE). XMAX = stand BA-weighted SDIDEF (or 1 if no BA). The
BA weights use raw PROB (0.0054542·D²·PROB) — the PI/GROSPC scaling cancels in the XMAXPT ratio.
"""
function point_zeide!(s::StandState)
    p, t = s.plot, s.trees
    sdidef = p.sp_sdi_def
    # SDICAL/SDICLS sum the UNCHANGED DBH(I) — during DGF calibration the diameters are backdated in
    # DIAM(I) only, so use the stashed CURRENT dbh (calib.calib_dbh) when present. Empty otherwise
    # (growth path + crown init both read the live t.dbh).
    dbharr = isempty(s.calib.calib_dbh) ? t.dbh : s.calib.calib_dbh
    npt = 0
    @inbounds for i in 1:t.n; npt = max(npt, Int(t.plot_id[i])); end
    nsp = length(sdidef)
    # sdical.f DO 30 / SDICLS DO 140 walk IND1 (species-major, each species in its record order) — the Float32
    # accumulation order. SDICAL fills BAXSP(sp) / BAXPSP(sp,pt) per SPECIES, then XMAX = Σ_sp SDIDEF·BAXSP / TOTBA
    # and XMAXPT(pt) = Σ_sp SDIDEF·BAXPSP(sp,pt) / Σ_sp BAXPSP(sp,pt) (DO 60 / DO 64-65). The per-tree Σ SDIDEF·TREEBA
    # in record order rounded differently: FIA 720755825290487 cycle-3 PRD 0.29534918 vs live 0.295348734 ⇒ DG ULPs ⇒
    # TCuFt 1393/1394 at 2049.
    ord = sort!(collect(1:t.n); by = j -> (Int(t.species[j]), t.sort_key[j]))
    baxsp = zeros(Float32, nsp); baxpsp = zeros(Float32, nsp, max(npt, 1))
    zrd = zeros(Float32, npt)
    totba = 0f0
    pifac = p.pi - Float32(p.nonstockable)      # (PI − NONSTK)
    dbhzeide = s.control.dbh_zeide
    nzrd = min(npt, trunc(Int, p.pi))           # DO I1 = 1, INT(PI): with fewer plots than the trees name (NUM_PLOTS 0 ⇒ 1) ZRD of the rest stays 0
    @inbounds for i in ord
        d = dbharr[i]; sp = Int(t.species[i]); ip = Int(t.plot_id[i])
        treeba = 0.0054542f0 * d * d * t.tpa[i]                  # TREEBA = 0.0054542*DBH(I)*DBH(I)*PROB(I)
        baxsp[sp] += treeba
        totba += treeba
        1 <= ip <= npt && (baxpsp[sp, ip] += treeba)
        # SDICLS: TPACRE = PROB·(PI−NONSTK); SDIC2 += TPACRE·(DBH/10.)**1.605 (REAL**REAL = powf) for D ≥ DBHZEIDE
        (1 <= ip <= nzrd && d >= dbhzeide) && (zrd[ip] += t.tpa[i] * pifac * fpow(d / 10f0, 1.605f0))
    end
    local xmax::Float32
    if totba <= 0f0
        xmax = 1f0
    else
        xmax = 0f0
        @inbounds for sp in 1:nsp; xmax += sdidef[sp] * baxsp[sp]; end
        xmax = xmax / totba
    end
    xmaxpt = Vector{Float32}(undef, npt)
    @inbounds for ip in 1:npt
        xm = 0f0; pntba = 0f0
        for sp in 1:nsp
            xm += sdidef[sp] * baxpsp[sp, ip]
            pntba += baxpsp[sp, ip]
        end
        xmaxpt[ip] = pntba == 0f0 ? xmax : xm / pntba
    end
    return xmaxpt, zrd, xmax
end

# ak/dubscr.f — logistic crown for D<1 / missing CR with a bounded normal random error.
@inline function ak_dubscr(rng, sp::Integer, d::Float32, h::Float32, prd::Float32, qmd::Float32, st = nothing)::Float32
    cr = AK_CRINT[sp] + AK_CRHDR[sp] * flog(h * 12f0 / d) + AK_CRRD[sp] * prd + AK_CRDQMD[sp] * (d / qmd)
    cr0 = cr; sd = AK_CRSD[sp]
    fcr = bachlo(rng, 0f0, sd)
    while abs(fcr) > sd                          # dubscr.f label 10: reject |FCR|>SD
        fcr = bachlo(rng, 0f0, sd)
    end
    cr = 1f0 / (1f0 + fexp(cr + fcr))
    cr > 0.95f0 && (cr = 0.95f0); cr < 0.05f0 && (cr = 0.05f0)
    st === nothing || dbg_dubscr!(st, sp, Float32(d), Float32(h), 0f0, cr0, fcr, cr; prd = Float32(prd), qmd = Float32(qmd))
    return cr
end

function crown_ratio_update!(s::StandState, ::SoutheastAlaska; fint::Float32 = 10.0f0,
                             lstart::Bool = false, crown_sdi::Float32 = 0f0, kwargs...)
    p, t = s.plot, s.trees
    n = t.n
    if n == 0
        # ak/crown.f:113 IF((ITRN.LE.0).AND.(IREC2.LT.MAXTP1)) GO TO 74: an all-dead inventory still dubs the dead records' crowns.
        lstart && t.ndead > 0 && _ak_dead_crown_dub!(s)
        return s
    end
    xmaxpt, zrd, _ = point_zeide!(s)
    npt = length(xmaxpt)
    pb = s.density.point_ba; ptpa = s.density.point_tpa
    # ak/crown.f DO 70 ISPC … I=IND1(I3): species-major — DUBSCR/RANN draws follow this order.
    cur_year = current_cycle_year(s)   # ak/crown.f CRNMULT block overwrites CRNMLT/DLOW/DHI per species
    # No PROB>0 screen: ak/crown.f DO 60 walks every IND1 record, so a record MORTS just zeroed (PROB=0, still in the
    # list until the next compression) keeps getting its crown updated (FIA 10708179010497 2027: 135 such records live
    # CR 73 = 81·(1−0.01·10), jl kept 81).
    @inbounds for i in species_major_order(s)
        sp = Int(t.species[i]); (sp < 1 || sp > 23) && continue
        icr = Int(t.crown_pct[i])
        (lstart && icr > 0) && continue           # inventory crown present ⇒ keep (ak/crown.f:217)
        dbg_any(s) && dbg_crow!(s, i)
        dubbed = false
        d = t.dbh[i]; h = t.height[i]; ip = Int(t.plot_id[i])
        cmult, cdlow, cdhi = crn_mult_band(s.control, sp, cur_year; lstart = lstart, def_dhi = 999f0)
        inband = cdlow <= d <= cdhi                       # ak/crown.f:330/338/383 `.GE. DLOW .AND. .LE. DHI`
        # BAPLT = PTBAA(ITRE(I)): at LSTART the CRATET DENSE's PTBAL total (live + inventory-dead at READ DBH, the dead
        # PROB ×FINT/FINTM — calib.cratet_ptbaa), else the cycle's DENSE point BA.
        pbl = (lstart && !isempty(s.calib.cratet_ptbaa)) ? s.calib.cratet_ptbaa : pb
        baplt  = (1 <= ip <= length(pbl))  ? pbl[ip]  : 0f0
        tpaplt = (1 <= ip <= length(ptpa)) ? ptpa[ip] : 0f0
        qmdplt = tpaplt > 0f0 ? sqrt((baplt / tpaplt) / 0.005454f0) : 1f0
        qmdplt <= 1f0 && (qmdplt = 1f0)
        xmp = (1 <= ip <= npt) ? xmaxpt[ip] : 0f0
        prd = xmp <= 0f0 ? 0f0 : ((1 <= ip <= npt) ? zrd[ip] : 0f0) / xmp
        dbg_any(s) && dbg_crown_ak!(s, i, prd, baplt, tpaplt, qmdplt, (1 <= ip <= npt) ? zrd[ip] : 0f0, xmp)
        local icri::Int
        if d < 1f0 && lstart
            cr = ak_dubscr(s.rng, sp, d, h, prd, qmdplt, s)
            dbg_any(s) && dbg_crown_dub!(s, i, cr)
            icri = trunc(Int, cr * 100f0 + 0.5f0)
            inband && (icri = trunc(Int, Float32(icri) * cmult))   # ak/crown.f:383-384
            dubbed = true                              # label 58 sits BELOW statement 55
        else
            x = AK_CRINT[sp] + AK_CRHDR[sp] * flog(h * 12f0 / d) + AK_CRRD[sp] * prd +
                AK_CRDQMD[sp] * (d / qmdplt)
            x = 1f0 / (1f0 + fexp(x))
            x < 0.05f0 && (x = 0.05f0); x > 0.95f0 && (x = 0.95f0)
            crnew = Float32(trunc(Int, x * 100f0 + 0.5f0))
            dbg_any(s) && dbg_crown_x!(s, i, x, crnew, icr, lstart)
            dbg_any(s) && dbg_crown_tree!(s, i, crnew, icr, cmult, inband, lstart, fint)
            if !(lstart || icr == 0)               # change limit +3%/yr, −1%/yr (ak/crown.f:319-334)
                chg = crnew - Float32(icr)
                pdifpy = chg / Float32(icr) / fint
                pdifpy > 0.03f0 && (chg = Float32(icr) * 0.03f0 * fint)
                pdifpy < -0.01f0 && (chg = Float32(icr) * (-0.01f0) * fint)
                crnew = Float32(icr) + (inband ? chg * cmult : chg)   # stmt 41, ak/crown.f:330-334
            end
            icri = trunc(Int, crnew + 0.5f0)
            ((lstart || icr == 0) && inband) && (icri = trunc(Int, Float32(icri) * cmult))   # 9052, :336-340
            if !(lstart || icr == 0)                 # crown-length cap CRMAX (ak/crown.f:346-358)
                crln = h * Float32(icr) / 100f0
                htg = t.ht_growth[i]
                crmax = (crln + htg) / (h + htg) * 100f0
                Float32(icri) > crmax && (icri = trunc(Int, crmax + 0.5f0))
                (cmult == 1f0 && icri < 10) && (icri = trunc(Int, crmax + 0.5f0))   # ak/crown.f:358
            end
        end
        # ak/crown.f:362 statement 55 — reached from :345 `IF(LSTART .OR. ICR(I).EQ.0) GO TO 55`;
        # label 58 (DUBSCR) is below it, so a dubbed sub-1" record is not re-expressed.
        (lstart && !dubbed) && (icri = topkill_icri(t, i, icri))
        icri > 95 && (icri = 95)
        (cmult == 1f0 && icri < 10) && (icri = 10)   # stmt 59, ak/crown.f:393
        icri < 1 && (icri = 1)
        t.crown_pct[i] = Int32(icri)
    end
    lstart && t.ndead > 0 && _ak_dead_crown_dub!(s)
    return s
end

# ak/crown.f DO 79 — cycle-0 dead-record DUBSCR with the record's point PRD/QMDPLT.
function _ak_dead_crown_dub!(s::StandState)
    t = s.trees
    pb = s.density.point_ba; ptpa = s.density.point_tpa
    prd, _, _ = point_crown_inputs(s)
    # ak/crown.f DO 79: BAPLT/TPAPLT = the same CRATET PTBAA/PTPA the live dub read (dead-inclusive point BA).
    pbl = isempty(s.calib.cratet_ptbaa) ? pb : s.calib.cratet_ptbaa
    function qmdplt_ak(pt)
        baplt = (1 <= pt <= length(pbl)) ? pbl[pt] : 0f0
        tpaplt = (1 <= pt <= length(ptpa)) ? ptpa[pt] : 0f0
        q = tpaplt > 0f0 ? sqrt((baplt / tpaplt) / 0.005454f0) : 1f0
        q <= 1f0 ? 1f0 : q
    end
    dub_dead_crowns!(s) do i
        pt = Int(t.plot_id[i])
        icri_round(ak_dubscr(s.rng, Int(t.species[i]), t.dbh[i], t.height[i], prd(pt), qmdplt_ak(pt), s))
    end
    return s
end
